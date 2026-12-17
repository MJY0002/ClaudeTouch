// Trägt den ClaudeTouch-Hook in ~/.claude/settings.json ein und wieder aus.
// Regeln (Plan Abschnitt 6): nur nach Einwilligung, vorher Backup, nur eigene Einträge ergänzen,
// nie fremde ersetzen, Deinstallation entfernt genau die eigenen Einträge.
// Eigene Einträge erkennt man am Befehl, der "claudetouch-hook" enthält.

import Foundation

enum HookInstaller {
    /// Ereignis und ob es einen Tool-Matcher braucht
    /// Pflicht-Ereignisse: ohne sie gilt der Hook als nicht vollständig.
    static let events: [(name: String, matcher: Bool)] = [
        ("SessionStart", false), ("SessionEnd", false), ("UserPromptSubmit", false),
        ("PreToolUse", true), ("PostToolUse", true), ("PermissionRequest", true),
        ("Notification", false), ("Stop", false), ("PreCompact", false),
    ]
    /// Zusätzlich: Subagenten (fehlen dürfen den Status „installiert“ nicht kippen).
    static let optionalEvents: [(name: String, matcher: Bool)] = [
        ("SubagentStart", false), ("SubagentStop", false),
    ]
    static let command = "\"$HOME/Library/Application Support/ClaudeTouch/bin/claudetouch-hook\""
    static let statusLineCommand = "\"$HOME/Library/Application Support/ClaudeTouch/bin/claudetouch-statusline\""

    enum Status { case installed, partial, notInstalled }

    static func isOurs(_ hook: Any) -> Bool {
        ((hook as? [String: Any])?["command"] as? String)?.contains("claudetouch-hook") ?? false
    }

    static func isOurStatusLine(_ cmd: String) -> Bool {
        cmd.contains("claudetouch-statusline")
    }

    static func read(_ url: URL) throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
        let d = try Data(contentsOf: url)
        if d.isEmpty { return [:] }
        guard let j = try JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            throw NSError(domain: "ClaudeTouch", code: 1, userInfo: [NSLocalizedDescriptionKey: L("~/.claude/settings.json ist kein gültiges JSON-Objekt. Bitte reparieren und erneut versuchen.", "~/.claude/settings.json is not a valid JSON object. Please fix it and try again.")])
        }
        return j
    }

    static func status(_ url: URL = Paths.claudeSettings) -> Status {
        guard let s = try? read(url), let hooks = s["hooks"] as? [String: Any] else { return .notInstalled }
        let found = events.filter { ev in
            ((hooks[ev.name] as? [[String: Any]]) ?? []).contains { (($0["hooks"] as? [Any]) ?? []).contains(where: isOurs) }
        }.count
        return found == events.count ? .installed : (found == 0 ? .notInstalled : .partial)
    }

    /// Kopiert Hook- und Statusline-Skript aus dem App-Bündel nach ~/Library/Application Support/ClaudeTouch/bin
    static func installScript() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: Paths.bin, withIntermediateDirectories: true)
        for name in ["claudetouch-hook", "claudetouch-statusline"] {
            guard let src = Bundle.main.url(forResource: name, withExtension: nil) else {
                if name == "claudetouch-hook" {
                    throw NSError(domain: "ClaudeTouch", code: 2, userInfo: [NSLocalizedDescriptionKey: L("Hook-Skript fehlt im App-Bündel. Bitte ClaudeTouch neu installieren.", "Hook script missing from the app bundle. Please reinstall ClaudeTouch.")])
                }
                continue
            }
            let dest = Paths.bin.appendingPathComponent(name)
            try? fm.removeItem(at: dest)
            try fm.copyItem(at: src, to: dest)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dest.path)
        }
    }

    /// statusLine nur setzen, wenn noch keine eigene existiert (Kontext-% für Feature G).
    private static func ensureStatusLine(_ s: inout [String: Any]) -> Bool {
        if let existing = s["statusLine"] as? [String: Any],
           let cmd = existing["command"] as? String, !cmd.isEmpty {
            // Eigene weiterlaufen lassen; nur aktualisieren, wenn schon unsere
            if isOurStatusLine(cmd), cmd != statusLineCommand {
                s["statusLine"] = ["type": "command", "command": statusLineCommand]
                return true
            }
            return false
        }
        s["statusLine"] = ["type": "command", "command": statusLineCommand]
        log("statusLine für Kontext-% eingetragen")
        return true
    }

    private static func write(_ s: [String: Any], to url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: url.path) {
            let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"
            let stem = "\(url.lastPathComponent).claudetouch-backup-\(f.string(from: Date()))"
            var backup = url.deletingLastPathComponent().appendingPathComponent(stem)
            var n = 2
            while fm.fileExists(atPath: backup.path) {      // mehrere Änderungen in derselben Sekunde
                backup = url.deletingLastPathComponent().appendingPathComponent("\(stem)-\(n)"); n += 1
            }
            try fm.copyItem(at: url, to: backup)
            log("Backup: \(backup.path)")
        }
        let d = try JSONSerialization.data(withJSONObject: s, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try d.write(to: url, options: .atomic)
    }

    /// Ergänzt fehlende eigene Einträge. Gibt true zurück, wenn etwas geändert wurde.
    @discardableResult
    static func install(_ url: URL = Paths.claudeSettings, copyScript: Bool = true) throws -> Bool {
        if copyScript { try installScript() }
        var s = try read(url)
        var hooks = s["hooks"] as? [String: Any] ?? [:]
        var changed = false
        for ev in events + optionalEvents {
            if let existing = hooks[ev.name], !(existing is [[String: Any]]) { continue }   // fremdes Format nicht überschreiben
            var groups = hooks[ev.name] as? [[String: Any]] ?? []
            if groups.contains(where: { (($0["hooks"] as? [Any]) ?? []).contains(where: isOurs) }) { continue }
            var g: [String: Any] = ["hooks": [["type": "command", "command": command]]]
            if ev.matcher { g["matcher"] = "*" }
            groups.append(g)
            hooks[ev.name] = groups
            changed = true
        }
        let statusChanged = ensureStatusLine(&s)
        if changed || statusChanged {
            if changed { s["hooks"] = hooks }
            try write(s, to: url)
            log("Hooks\(statusChanged ? " + statusLine" : "") eingetragen in \(url.path)")
        }
        return changed || statusChanged
    }

    /// Entfernt nur die eigenen Einträge.
    @discardableResult
    static func uninstall(_ url: URL = Paths.claudeSettings) throws -> Bool {
        var s = try read(url)
        guard var hooks = s["hooks"] as? [String: Any] else { return false }
        var changed = false
        for (name, value) in hooks {
            guard let groups = value as? [[String: Any]] else { continue }
            var kept: [[String: Any]] = []
            for var g in groups {
                let hs = g["hooks"] as? [Any] ?? []
                let rest = hs.filter { !isOurs($0) }
                if rest.count != hs.count { changed = true }
                if rest.isEmpty { continue }
                g["hooks"] = rest
                kept.append(g)
            }
            if kept.isEmpty { hooks.removeValue(forKey: name) } else { hooks[name] = kept }
        }
        guard changed else { return false }
        if hooks.isEmpty { s.removeValue(forKey: "hooks") } else { s["hooks"] = hooks }
        try write(s, to: url)
        log("Hooks entfernt aus \(url.path)")
        return true
    }
}
