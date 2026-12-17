// Liest die Statusdateien des Hooks, hält pro Session den Zustand und räumt tote Sessions auf.
// Filtert Geister: continued-in, bg-spare-PIDs, Fremdhosts, fertige Hintergrund-Agenten.

import Foundation

enum ClawdState: String, CaseIterable {
    case idle, thinking, tool, approval, done, compacting
    var name: String {
        switch self {
        case .idle: return L("Wartet", "Idle")
        case .thinking: return L("Denkt", "Thinking")
        case .tool: return L("Tool läuft", "Running tool")
        case .approval: return L("Freigabe nötig", "Needs approval")
        case .done: return L("Fertig", "Done")
        case .compacting: return L("Komprimiert", "Compacting")
        }
    }
}

struct Session: Equatable {
    var id: String
    var cwd: String
    var pid: Int32
    var tty: String
    var state: ClawdState
    var tool: String?
    var detail: String?
    var error: Bool
    var taskStarted: Date?
    var updated: Date
    /// Claude-Code-Hintergrundsession / Agent mit eigener session_id
    var agentSession: Bool
    var sessionKind: String?
    var subagentCount: Int
    var launchedBy: String?

    var project: String { (cwd as NSString).lastPathComponent }

    /// Anzeigename: Projektordner, sonst kurze Session-ID (kein leeres „Neue Session:  (??)“)
    var displayName: String {
        let p = project.trimmingCharacters(in: .whitespacesAndNewlines)
        if !p.isEmpty { return p }
        return String(id.prefix(8))
    }

    /// TTY fürs Log/UI; „??“ und leer → „—“
    var ttyLabel: String {
        let t = tty.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty || t == "??" { return "—" }
        return t
    }

    /// Pfade (auch in Anführungszeichen, auch mit Leerzeichen) auf den Dateinamen kürzen: `cd "/a b/c"` -> `cd c`
    static func shortenPaths(_ text: String) -> String {
        guard let re = try? NSRegularExpression(pattern: #"["']?(/[^"'\n]*?)["']|(?<![\w.])/[^\s"';|&]+"#) else { return text }
        var out = text
        let ns = text as NSString
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)).reversed() {
            let path = m.range(at: 1).location != NSNotFound ? ns.substring(with: m.range(at: 1)) : ns.substring(with: m.range)
            let name = (path as NSString).lastPathComponent
            out = (out as NSString).replacingCharacters(in: m.range, with: name.isEmpty ? path : name)
        }
        return out
    }

    /// "Bash: npm test" oder "Edit: main.swift"
    var toolLine: String? {
        guard let t = tool, !t.isEmpty else { return nil }
        guard var d = detail, !d.isEmpty else { return t }
        d = Self.shortenPaths(d)
        return "\(t): \(d)"
    }

    /// Je wichtiger, desto weiter vorn
    var priority: Int {
        switch state {
        case .approval: return 4
        case .tool, .thinking, .compacting: return 3
        case .done: return 2
        case .idle: return 1
        }
    }

    init?(json: [String: Any]) {
        guard let id = json["session_id"] as? String else { return nil }
        self.id = id
        cwd = json["cwd"] as? String ?? ""
        pid = Int32(json["pid"] as? Int ?? 0)
        tty = json["tty"] as? String ?? ""
        state = ClawdState(rawValue: json["state"] as? String ?? "") ?? .idle
        tool = json["tool"] as? String
        // Eine Zeile: Zeilenumbrüche und Mehrfach-Leerzeichen zusammenfassen
        detail = (json["detail"] as? String).map {
            $0.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        }
        error = json["error"] as? Bool ?? false
        taskStarted = (json["task_started"] as? Double).map { Date(timeIntervalSince1970: $0) }
        updated = Date(timeIntervalSince1970: json["updated"] as? Double ?? 0)
        agentSession = json["agent_session"] as? Bool ?? false
        sessionKind = json["session_kind"] as? String
        subagentCount = json["subagent_count"] as? Int ?? ((json["active_agents"] as? [String: Any])?.count ?? 0)
        launchedBy = json["launched_by"] as? String
    }
}

final class SessionStore {
    private(set) var sessions: [Session] = []
    /// Manuell gewählte Session (Touch-Bar-Liste); Freigaben überschreiben das.
    private(set) var pinnedID: String?
    /// alt, neu – für Animationen bei Zustandswechseln
    var onChange: ((_ old: [Session], _ new: [Session]) -> Void)?
    private var timer: Timer?

    func start() {
        try? FileManager.default.createDirectory(at: Paths.sessions, withIntermediateDirectories: true)
        reload()
        let t = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in self?.reload() }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)   // läuft auch, solange ein Menü offen ist
        timer = t
    }

    /// Wichtigste Session zuerst
    var sorted: [Session] {
        sessions.sorted { ($0.priority, $0.updated) > ($1.priority, $1.updated) }
    }
    var primary: Session? {
        if let a = sorted.first(where: { $0.state == .approval }) { return a }
        if let id = pinnedID, let s = sessions.first(where: { $0.id == id }) { return s }
        return sorted.first
    }

    func pin(_ id: String?) {
        guard id != pinnedID else { return }
        pinnedID = id
        onChange?(sessions, sessions)
    }

    private func alive(_ pid: Int32) -> Bool {
        guard pid > 1 else { return false }
        return kill(pid, 0) == 0 || errno == EPERM
    }

    private func command(for pid: Int32) -> String? {
        guard pid > 1 else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-p", "\(pid)", "-o", "command="]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        let s = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (s?.isEmpty == false) ? s : nil
    }

    /// Prozess mit `--session-id <id>` suchen (Hintergrund-Agenten).
    private func pidOwning(sessionId: String) -> Int32? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        p.arguments = ["-f", "--", "--session-id \(sessionId)"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        p.waitUntilExit()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        guard let line = String(data: data, encoding: .utf8)?
            .split(whereSeparator: \.isNewline).first,
              let v = Int32(line) else { return nil }
        return v
    }

    private func isInfraProcess(_ cmd: String) -> Bool {
        cmd.contains("bg-spare") || cmd.contains("bg-pty-host") || cmd.contains("daemon run")
            || cmd.contains("grok-agents") || cmd.contains("cursor-agent")
            || cmd.contains("ClaudeTouch")
    }

    private func looksLikeClaude(_ cmd: String) -> Bool {
        let base = (cmd as NSString).lastPathComponent
        return cmd.contains("/claude") || cmd.hasPrefix("claude ") || base == "claude"
            || cmd.contains("Claude Code") || cmd.contains("ClaudeCode")
    }

    /// Daemon hält die Session noch (Job-Ordner oder Gateway-Route).
    private func daemonHolds(_ id: String) -> Bool {
        let short = String(id.prefix(8))
        let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude")
        let jobs = home.appendingPathComponent("jobs/\(short)")
        let route = home.appendingPathComponent("daemon/gateway-routed/\(short)")
        return FileManager.default.fileExists(atPath: jobs.path)
            || FileManager.default.fileExists(atPath: route.path)
    }

    /// Transcript endet mit continued-in → Session wurde fortgeführt, Funke muss weg.
    private func wasContinuedAway(_ id: String) -> Bool {
        let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return false }
        let name = "\(id).jsonl"
        var url: URL?
        for case let f as URL in enumerator where f.lastPathComponent == name {
            url = f; break
        }
        guard let url, let fh = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? fh.close() }
        let size = (try? fh.seekToEnd()) ?? 0
        if size > 4096 { try? fh.seek(toOffset: size - 4096) } else { try? fh.seek(toOffset: 0) }
        guard let data = try? fh.readToEnd(), let text = String(data: data, encoding: .utf8) else { return false }
        guard let last = text.split(whereSeparator: \.isNewline).last,
              let j = try? JSONSerialization.jsonObject(with: Data(last.utf8)) as? [String: Any] else { return false }
        return j["type"] as? String == "continued-in"
    }

    /// Zählt als eigene Session in Badge/Liste? Hintergrund-Agenten hängen an der Eltern-Session.
    private func isTopLevel(_ s: Session, cmd: String?) -> Bool {
        if s.agentSession { return false }
        if let lb = s.launchedBy, !lb.isEmpty, lb != "," { return false }
        if let c = cmd, c.contains("--session-id \(s.id)"), c.contains("--agent") { return false }
        // Idle-Bg-Agent ohne echte Arbeit: nicht als eigene Session
        if s.sessionKind == "bg", s.state == .idle, s.taskStarted == nil, s.tool == nil { return false }
        return true
    }

    private func sessionStillLive(_ s: inout Session, file: URL) -> Bool {
        if wasContinuedAway(s.id) {
            try? FileManager.default.removeItem(at: file)
            log("Session \(s.displayName) beendet (in \(s.id.prefix(8))… fortgeführt)")
            return false
        }

        var cmd = command(for: s.pid)
        // Falsche PID (bg-spare): echten Besitzer suchen
        if let c = cmd, isInfraProcess(c) || !looksLikeClaude(c) {
            if let real = pidOwning(sessionId: s.id) {
                s.pid = real
                cmd = command(for: real)
            } else if daemonHolds(s.id), Date().timeIntervalSince(s.updated) < 45 * 60 {
                // Session lebt im Daemon, PID zeigt nur auf Spare – behalten
                if s.sessionKind == nil { s.sessionKind = "bg" }
                return true
            } else {
                let mtime = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                if Date().timeIntervalSince(mtime) < 2 { return false } // frisch, nächster Tick
                try? FileManager.default.removeItem(at: file)
                log("Session \(s.displayName) beendet (kein Claude-Prozess, PID \(s.pid))")
                return false
            }
        }

        if let c = cmd {
            if !looksLikeClaude(c) || isInfraProcess(c) {
                try? FileManager.default.removeItem(at: file)
                log("Session \(s.displayName) beendet (fremder Prozess)")
                return false
            }
            // PID-Wiederverwendung: lebender Claude-Prozess gehört einer anderen Session
            if c.contains("--session-id"), !c.contains("--session-id \(s.id)") {
                if let real = pidOwning(sessionId: s.id), real != s.pid {
                    s.pid = real
                    return sessionStillLive(&s, file: file)
                }
                try? FileManager.default.removeItem(at: file)
                log("Session \(s.displayName) beendet (PID \(s.pid) gehört anderer Session)")
                return false
            }
            if c.contains("--session-id \(s.id)"), c.contains("--agent") {
                s.agentSession = true
            }
            if c.contains("--session-id") { s.sessionKind = s.sessionKind ?? "bg" }
            return true
        }

        // PID tot
        if daemonHolds(s.id), Date().timeIntervalSince(s.updated) < 45 * 60 {
            if let real = pidOwning(sessionId: s.id) {
                s.pid = real
                return true
            }
            return true
        }
        let mtime = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        if Date().timeIntervalSince(mtime) < 2 { return false }
        try? FileManager.default.removeItem(at: file)
        log("Session \(s.displayName) beendet (PID \(s.pid) nicht mehr da)")
        return false
    }

    func reload() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: Paths.sessions, includingPropertiesForKeys: nil) else { return }
        var loaded: [(Session, String?)] = []
        for f in files where f.pathExtension == "json" {
            // Lock-Ordner und Tempdateien ignorieren
            if f.lastPathComponent.hasPrefix(".") { continue }
            guard let d = try? Data(contentsOf: f),
                  let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  var s = Session(json: j) else { continue }
            // Unvollständige Fremd-Ereignisse ohne state/event von Claude Code
            if let ev = j["event"] as? String {
                let ok = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse",
                          "PermissionRequest", "Notification", "Stop", "PreCompact",
                          "SubagentStart", "SubagentStop"].contains(ev)
                if !ok {
                    try? fm.removeItem(at: f)
                    continue
                }
            }
            guard sessionStillLive(&s, file: f) else { continue }
            let cmd = command(for: s.pid)
            loaded.append((s, cmd))
        }

        // Top-Level-Sessions listen; Hintergrund-Agenten nur in den Eltern-Zustand spiegeln
        var byId = Dictionary(uniqueKeysWithValues: loaded.map { ($0.0.id, $0.0) })
        let agents = loaded.filter { !isTopLevel($0.0, cmd: $0.1) }.map(\.0)
        var tops = loaded.filter { isTopLevel($0.0, cmd: $0.1) }.map(\.0)

        for a in agents {
            let parentKey = a.launchedBy?
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .first { !$0.isEmpty && byId[$0] != nil }
            // Fallback: aktivste Top-Session mit gleichem Projektordner
            let parentId = parentKey ?? tops
                .filter { $0.cwd == a.cwd || $0.project == a.project }
                .sorted { $0.updated > $1.updated }
                .first?.id

            if let pid = parentId, var p = byId[pid] {
                if a.priority > p.priority || (a.priority == p.priority && a.updated > p.updated) {
                    p.state = a.state
                    p.tool = a.tool
                    p.detail = a.detail
                    p.error = a.error
                    p.taskStarted = a.taskStarted ?? p.taskStarted
                    p.updated = max(p.updated, a.updated)
                }
                p.subagentCount = max(p.subagentCount, 1)
                byId[pid] = p
            } else if a.state != .idle && a.state != .done {
                // Aktiver Agent ohne Eltern: kurz selbst zeigen
                tops.append(a)
                byId[a.id] = a
            }

            if a.state == .done {
                try? fm.removeItem(at: Paths.sessions.appendingPathComponent("\(a.id).json"))
            }
        }

        var next = tops.compactMap { byId[$0.id] }
        next.sort { $0.id < $1.id }
        if let id = pinnedID, !next.contains(where: { $0.id == id }) { pinnedID = nil }
        if next != sessions {
            let old = sessions
            sessions = next
            onChange?(old, next)
        }
    }
}
