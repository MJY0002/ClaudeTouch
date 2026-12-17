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
    /// Letzte Hook-Notification (z. B. Usage-Limit-Text)
    var notification: String?
    /// Sticky: Nutzungslimit aktiv — PostToolUse darf UI nicht wieder auf „läuft“ setzen
    var usageLimited: Bool
    /// Claude-Code-Hintergrundsession / Agent mit eigener session_id
    var agentSession: Bool
    var sessionKind: String?
    var subagentCount: Int
    var launchedBy: String?
    /// Freigabemodus aus Hook (default / plan / acceptEdits / auto / …)
    var permissionMode: String?
    /// Kontext-Füllstand 0…100 (Statusline), nil = unbekannt
    var contextPct: Double?
    /// Anzeigename des Modells (Statusline), z. B. "Sonnet"
    var model: String?
    /// PermissionRequest für ExitPlanMode
    var planExit: Bool
    /// PermissionRequest für AskUserQuestion
    var askUser: Bool
    var transcriptPath: String?

    var project: String { (cwd as NSString).lastPathComponent }

    /// Braucht Nutzer-Eingabe (Freigabe, Plan-Exit, Frage).
    /// Sticky Notification-Ghosts werden in `sessionStillLive` demoted (Hook schreibt JSON vor Pending).
    var needsYou: Bool { state == .approval || planExit || askUser }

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

    /// Je wichtiger, desto weiter vorn (L: needs-you ganz oben)
    var priority: Int {
        if needsYou { return 5 }
        switch state {
        case .approval: return 4
        case .tool, .thinking, .compacting: return 3
        case .done: return 2
        case .idle: return 1
        }
    }

    /// Kurzlabel für den Modus-Chip (I)
    var modeLabel: String {
        switch (permissionMode ?? "default").lowercased() {
        case "default", "manual": return L("Default", "Default")
        case "plan": return L("Plan", "Plan")
        case "acceptedits": return L("Edits", "Edits")
        case "auto": return L("Auto", "Auto")
        case "dontask": return L("DontAsk", "DontAsk")
        case "bypasspermissions": return L("Bypass", "Bypass")
        default: return permissionMode ?? L("Modus", "Mode")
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
        notification = json["notification"] as? String
        usageLimited = json["usage_limited"] as? Bool ?? false
        agentSession = json["agent_session"] as? Bool ?? false
        sessionKind = json["session_kind"] as? String
        subagentCount = json["subagent_count"] as? Int ?? ((json["active_agents"] as? [String: Any])?.count ?? 0)
        launchedBy = json["launched_by"] as? String
        permissionMode = json["permission_mode"] as? String
        if let n = json["context_pct"] as? Double { contextPct = n }
        else if let n = json["context_pct"] as? Int { contextPct = Double(n) }
        else { contextPct = nil }
        model = json["model"] as? String
        planExit = json["plan_exit"] as? Bool ?? (tool == "ExitPlanMode")
        askUser = json["ask_user"] as? Bool ?? (tool == "AskUserQuestion")
        transcriptPath = json["transcript_path"] as? String
    }
}

final class SessionStore {
    private(set) var sessions: [Session] = []
    /// Manuell gewählte Session (Touch-Bar-Liste).
    private(set) var pinnedID: String?
    /// Pin vom Nutzer absichtlich gesetzt → needs-you stiehlt Fokus nicht sofort.
    private(set) var pinIntentional = false
    private var pinAt: Date?
    /// alt, neu – für Animationen bei Zustandswechseln
    var onChange: ((_ old: [Session], _ new: [Session]) -> Void)?
    private var timer: Timer?
    private var dirSource: DispatchSourceFileSystemObject?
    private var reloadDebounce: DispatchWorkItem?

    func start() {
        try? FileManager.default.createDirectory(at: Paths.sessions, withIntermediateDirectories: true)
        reload()
        watchSessionsDir()
        // Sicherheitsnetz: PID/Geister-Cleanup auch ohne Dateiwechsel (früher 0,4 s Dauerpoll)
        let t = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in self?.reload() }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)   // läuft auch, solange ein Menü offen ist
        timer = t
    }

    func stop() {
        timer?.invalidate(); timer = nil
        reloadDebounce?.cancel(); reloadDebounce = nil
        dirSource?.cancel(); dirSource = nil
    }

    deinit { stop() }

    private func watchSessionsDir() {
        dirSource?.cancel()
        let path = Paths.sessions.path
        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.watchSessionsDir() }
            return
        }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .rename, .delete, .attrib], queue: .main)
        s.setEventHandler { [weak self] in
            guard let self else { return }
            // Ordner weg: Source neu aufsetzen (Timer hält Cleanup am Leben)
            if !FileManager.default.fileExists(atPath: path) {
                self.dirSource?.cancel()
                self.dirSource = nil
                try? FileManager.default.createDirectory(at: Paths.sessions, withIntermediateDirectories: true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.watchSessionsDir() }
                return
            }
            self.reloadDebounce?.cancel()
            let w = DispatchWorkItem { [weak self] in self?.reload() }
            self.reloadDebounce = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: w)
        }
        s.setCancelHandler { close(fd) }
        s.resume()
        dirSource = s
    }

    /// Wichtigste Session zuerst
    var sorted: [Session] {
        sessions.sorted { ($0.priority, $0.updated) > ($1.priority, $1.updated) }
    }
    var primary: Session? {
        // L: wartende Session ist primary — außer absichtlicher Pin in den letzten 8 s
        let waiting = sorted.first(where: { $0.needsYou })
        let softPin = pinIntentional && pinAt.map { Date().timeIntervalSince($0) < 8 } == true
        if let w = waiting, !(softPin && pinnedID != nil && pinnedID != w.id) { return w }
        if let id = pinnedID, let s = sessions.first(where: { $0.id == id }) { return s }
        return waiting ?? sorted.first
    }

    /// Nutzer wählt Session in der Liste (absichtlicher Pin)
    func pin(_ id: String?, intentional: Bool = true) {
        guard id != pinnedID || intentional != pinIntentional else { return }
        pinnedID = id
        pinIntentional = intentional && id != nil
        pinAt = intentional ? Date() : nil
        onChange?(sessions, sessions)
    }

    private func alive(_ pid: Int32) -> Bool {
        guard pid > 1 else { return false }
        errno = 0
        return kill(pid, 0) == 0 || errno == EPERM
    }

    private func command(for pid: Int32) -> String? {
        guard pid > 1, alive(pid) else { return nil }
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

    /// Teurer Tree-Scan: höchstens alle 5 s pro Session (sonst Main-Thread-Ruckler)
    private var continuedCheckAt: [String: CFAbsoluteTime] = [:]
    /// App-seitig erkanntes Limit (Transcript/Notification), ohne Session-JSON zu schreiben —
    /// Schreiben ohne Hook-Lock race't mit Hook/Statusline und kann sticky Flags überschreiben.
    private var appUsageLimited: Set<String> = []

    /// Transcript endet mit continued-in → Session wurde fortgeführt, Funke muss weg.
    private func wasContinuedAway(_ id: String) -> Bool {
        let now = CFAbsoluteTimeGetCurrent()
        if let last = continuedCheckAt[id], now - last < 5 { return false }
        continuedCheckAt[id] = now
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

    /// Usage-/5h-Limit in Notification oder Transcript-Ende
    private static let limitPattern = try! NSRegularExpression(
        pattern: #"usage\s*limit|hit\s*your\s*.*limit|rate\s*limit|5-hour\s*limit|kontingent|ausgelastet|erschöpft|quota\s*(reached|exceeded)|limit\s*reached"#,
        options: .caseInsensitive)

    private func looksLikeUsageLimit(_ text: String?) -> Bool {
        guard let text, !text.isEmpty else { return false }
        let r = NSRange(text.startIndex..<text.endIndex, in: text)
        return Self.limitPattern.firstMatch(in: text, range: r) != nil
    }

    private static let limitResetPattern = try! NSRegularExpression(
        pattern: #"usage\s*limit\s*reset|limit\s*has\s*reset"#,
        options: .caseInsensitive)

    private func looksLikeLimitReset(_ text: String?) -> Bool {
        guard let text, !text.isEmpty else { return false }
        let r = NSRange(text.startIndex..<text.endIndex, in: text)
        return Self.limitResetPattern.firstMatch(in: text, range: r) != nil
    }

    /// Transcript endet mit Limit-Meldung (falls Notification ausbleibt).
    private func transcriptShowsUsageLimit(_ s: Session) -> Bool {
        let url: URL?
        if let p = s.transcriptPath, !p.isEmpty { url = URL(fileURLWithPath: p) }
        else { url = nil }
        guard let url, let fh = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? fh.close() }
        let size = (try? fh.seekToEnd()) ?? 0
        if size > 8192 { try? fh.seek(toOffset: size - 8192) } else { try? fh.seek(toOffset: 0) }
        guard let data = try? fh.readToEnd(), let text = String(data: data, encoding: .utf8) else { return false }
        return looksLikeUsageLimit(text)
    }

    /// Sticky Limit nur im Speicher — kein JSON-Write (Hook hält den Lock).
    private func demoteForUsageLimit(_ s: inout Session, source: String) {
        // Datei kann weiter „thinking“ enthalten; nur beim ersten Merken loggen
        let first = !appUsageLimited.contains(s.id)
        appUsageLimited.insert(s.id)
        if s.usageLimited, s.state == .idle || s.state == .done, s.error {
            return
        }
        let note = s.notification ?? s.detail ?? L("Nutzungslimit erreicht", "Usage limit reached")
        s.state = .idle
        s.error = true
        s.usageLimited = true
        s.tool = nil
        s.detail = note
        s.notification = s.notification ?? note
        s.taskStarted = nil
        s.planExit = false
        s.askUser = false
        if first { log("Session \(s.displayName): Limit → idle (\(source))") }
    }

    /// Hook-`usage_limited` / SessionStart / Reset mit App-Sticky abgleichen.
    private func applyUsageLimitSticky(_ s: inout Session, event: String?) {
        if s.usageLimited {
            appUsageLimited.insert(s.id)
        } else if event == "SessionStart" || looksLikeLimitReset(s.notification) {
            appUsageLimited.remove(s.id)
        } else if appUsageLimited.contains(s.id) {
            s.usageLimited = true
        }
    }

    private func sessionStillLive(_ s: inout Session, file: URL, depth: Int = 0) -> Bool {
        // Nutzungslimit: nicht weiter als „läuft“ anzeigen (auch wenn Hook-Events wieder thinking schreiben)
        if s.usageLimited || looksLikeUsageLimit(s.notification) || looksLikeUsageLimit(s.detail) {
            if s.state == .thinking || s.state == .tool || s.state == .compacting || s.state == .approval {
                demoteForUsageLimit(&s, source: s.usageLimited && appUsageLimited.contains(s.id) ? "sticky" : "notification")
            } else if s.usageLimited {
                appUsageLimited.insert(s.id)
            }
        } else if s.state == .thinking || s.state == .tool || s.state == .compacting, transcriptShowsUsageLimit(s) {
            demoteForUsageLimit(&s, source: "transcript")
        }
        // Notification-Ghost: approval ohne wartenden Hook und ohne Plan/Frage → zurück auf thinking
        if s.state == .approval, !s.planExit, !s.askUser, !PermissionGate.isWaiting(s.id),
           Date().timeIntervalSince(s.updated) > 2 {
            s.state = .thinking
        }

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
            } else if daemonHolds(s.id), Date().timeIntervalSince(s.updated) < 10 * 60 {
                // Session lebt im Daemon, PID zeigt nur auf Spare – behalten (max 10 Min ohne Update)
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
                if depth < 3, let real = pidOwning(sessionId: s.id), real != s.pid {
                    s.pid = real
                    return sessionStillLive(&s, file: file, depth: depth + 1)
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
        if daemonHolds(s.id), Date().timeIntervalSince(s.updated) < 10 * 60 {
            if let real = pidOwning(sessionId: s.id) {
                s.pid = real
                return true
            }
            // Ohne echten Prozess nur kurz halten — sonst Geister aus stale Job-Ordnern
            if Date().timeIntervalSince(s.updated) < 90 { return true }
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
            let ev = j["event"] as? String
            // Unvollständige Fremd-Ereignisse ohne state/event von Claude Code
            if let ev {
                let ok = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse",
                          "PermissionRequest", "Notification", "Stop", "PreCompact",
                          "SubagentStart", "SubagentStop"].contains(ev)
                if !ok {
                    try? fm.removeItem(at: f)
                    continue
                }
            }
            applyUsageLimitSticky(&s, event: ev)
            guard sessionStillLive(&s, file: f) else { continue }
            let cmd = command(for: s.pid)
            loaded.append((s, cmd))
        }

        // Top-Level-Sessions listen; Hintergrund-Agenten nur in den Eltern-Zustand spiegeln
        // uniqueKeysWithValues crasht bei Duplikat-IDs — last-wins ist sicher
        var byId = Dictionary(loaded.map { ($0.0.id, $0.0) }, uniquingKeysWith: { _, new in new })
        let agents = loaded.filter { !isTopLevel($0.0, cmd: $0.1) }.map(\.0)
        var tops = loaded.filter { isTopLevel($0.0, cmd: $0.1) }.map(\.0)
        // Sticky-Set auf noch geladene IDs begrenzen (weggeräumte Sessions freigeben)
        let liveIDs = Set(loaded.map(\.0.id))
        appUsageLimited = appUsageLimited.intersection(liveIDs)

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
                    p.planExit = a.planExit
                    p.askUser = a.askUser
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
        // Kontext-% nachziehen, falls Statusline noch nichts schrieb (Transkript-Heuristik)
        for i in next.indices where next[i].contextPct == nil {
            if let est = Self.estimateContextPct(next[i]) { next[i].contextPct = est }
        }
        next.sort { $0.id < $1.id }
        if let id = pinnedID, !next.contains(where: { $0.id == id }) {
            pinnedID = nil; pinIntentional = false; pinAt = nil
        }
        if next != sessions {
            let old = sessions
            sessions = next
            onChange?(old, next)
        }
    }

    /// Grobe Schätzung aus Transkriptgröße (~4 Zeichen/Token, 200k Fenster) — nur Fallback.
    private static func estimateContextPct(_ s: Session) -> Double? {
        guard let path = s.transcriptPath, !path.isEmpty else { return nil }
        let url = URL(fileURLWithPath: path)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber else { return nil }
        let bytes = size.doubleValue
        guard bytes > 2_000 else { return nil }
        let tokens = bytes / 4.0
        let pct = min(99, max(1, tokens / 200_000.0 * 100))
        return pct
    }
}
