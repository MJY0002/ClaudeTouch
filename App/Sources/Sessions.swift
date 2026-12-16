// Liest die Statusdateien des Hooks, hält pro Session den Zustand und räumt tote Sessions auf.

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

    var project: String { (cwd as NSString).lastPathComponent }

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
    }
}

final class SessionStore {
    private(set) var sessions: [Session] = []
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
    var primary: Session? { sorted.first }

    private func alive(_ pid: Int32) -> Bool {
        guard pid > 1 else { return false }
        return kill(pid, 0) == 0 || errno == EPERM
    }

    func reload() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: Paths.sessions, includingPropertiesForKeys: nil) else { return }
        var next: [Session] = []
        for f in files where f.pathExtension == "json" {
            guard let d = try? Data(contentsOf: f),
                  let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let s = Session(json: j) else { continue }
            if !alive(s.pid) {
                // Prozess weg (Terminal geschlossen, Absturz): Funke verschwindet
                // Frisch geschrieben (Hook, claude --resume)? Dann nicht löschen, nächster Durchlauf prüft erneut
                let mtime = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
                if Date().timeIntervalSince(mtime) < 2 { continue }
                try? fm.removeItem(at: f)
                log("Session \(s.project) beendet (PID \(s.pid) nicht mehr da)")
                continue
            }
            next.append(s)
        }
        next.sort { $0.id < $1.id }
        if next != sessions {
            let old = sessions
            sessions = next
            onChange?(old, next)
        }
    }
}
