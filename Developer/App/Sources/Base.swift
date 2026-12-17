// Grundlagen: Pfade, Log, private DFR-Funktion, Übersetzung.

import AppKit

/// PID des ControlStrip-Prozesses von macOS. Ändert sie sich, hat er neu gestartet
/// und alle eigenen Einträge vergessen.
func controlStripPID() -> pid_t {
    NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlstrip").first?.processIdentifier ?? 0
}

enum Paths {
    static let support = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/ClaudeTouch")
    static let sessions = support.appendingPathComponent("sessions")
    /// PermissionRequest wartet hier auf Touch-Bar-Entscheidung
    static let pending = support.appendingPathComponent("pending")
    static let decisions = support.appendingPathComponent("decisions")
    static let bin = support.appendingPathComponent("bin")
    static let hook = bin.appendingPathComponent("claudetouch-hook")
    static let statusline = bin.appendingPathComponent("claudetouch-statusline")
    static let log = support.appendingPathComponent("claudetouch.log")
    static let config = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/claudetouch/config.json")
    static let claudeSettings = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/settings.json")
}

/// Freigabe von der Touch Bar: schreibt die Entscheidung, die der Hook liest.
enum PermissionGate {
    static func isWaiting(_ sessionID: String) -> Bool {
        FileManager.default.fileExists(atPath: Paths.pending.appendingPathComponent(sessionID).path)
    }

    /// `allow`, `deny` oder `always` — ohne Antwort nach Timeout zeigt Claude Code den normalen Dialog.
    /// `always` = allow + Allow-Regel (Hook liest permission_suggestions).
    /// Schreibt nur, wenn noch eine Pending-Datei existiert (sonst Orphan nach Timeout).
    @discardableResult
    static func decide(_ behavior: String, sessionID: String) -> Bool {
        let fm = FileManager.default
        let pending = Paths.pending.appendingPathComponent(sessionID)
        guard fm.fileExists(atPath: pending.path) else {
            log("Freigabe \(behavior) verworfen: keine Pending-Datei für \(sessionID.prefix(8))…")
            return false
        }
        try? fm.createDirectory(at: Paths.decisions, withIntermediateDirectories: true)
        let url = Paths.decisions.appendingPathComponent(sessionID)
        try? behavior.data(using: .utf8)?.write(to: url, options: .atomic)
        log("Freigabe \(behavior) → Session \(sessionID.prefix(8))…")
        return true
    }
}

private let logFormatter: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"; return f }()
private let logQueue = DispatchQueue(label: "de.mjy.claudetouch.log")

func log(_ s: String) {
    let line = "\(logFormatter.string(from: Date()))  \(s)\n"
    print(line, terminator: "")
    logQueue.async {
        try? FileManager.default.createDirectory(at: Paths.support, withIntermediateDirectories: true)
        if let h = try? FileHandle(forWritingTo: Paths.log) {
            h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
        } else {
            try? Data(line.utf8).write(to: Paths.log)
        }
    }
}

// MARK: - DFRFoundation (nicht im SDK, daher dlsym)

private let dfr = dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_NOW)
private typealias SetPresenceFn = @convention(c) (NSString, Bool) -> Void

func setControlStripPresence(_ id: NSTouchBarItem.Identifier, _ on: Bool) {
    guard let sym = dlsym(dfr, "DFRElementSetControlStripPresenceForIdentifier") else { return }
    unsafeBitCast(sym, to: SetPresenceFn.self)(id.rawValue as NSString, on)
}

// MARK: - Sprache

enum Lang {
    static var setting = "system"
    static var isGerman: Bool {
        switch setting {
        case "de": return true
        case "en": return false
        default: return Locale.preferredLanguages.first?.hasPrefix("de") ?? false
        }
    }
}

/// Text in der gewählten Sprache: L("Hallo", "Hello")
func L(_ de: String, _ en: String) -> String { Lang.isGerman ? de : en }

/// Private Touch-Bar-Schnittstellen mit Vorabprüfung: fehlt ein Selektor (macOS-Update), bleibt die App
/// als Menüleisten-App lauffähig, statt mit "unrecognized selector" abzustürzen.
enum TouchBarSPI {
    static let ok: Bool = {
        let ok = NSTouchBar.responds(to: NSSelectorFromString("presentSystemModalTouchBar:placement:systemTrayItemIdentifier:"))
            && NSTouchBar.responds(to: NSSelectorFromString("dismissSystemModalTouchBar:"))
            && NSTouchBarItem.responds(to: NSSelectorFromString("addSystemTrayItem:"))
            && NSTouchBarItem.responds(to: NSSelectorFromString("removeSystemTrayItem:"))
        if !ok { log("Touch-Bar-Schnittstelle fehlt (macOS-Update?): Leiste bleibt aus") }
        return ok
    }()
    static func add(_ i: NSTouchBarItem) { if ok { NSTouchBarItem.addSystemTrayItem(i) } }
    static func remove(_ i: NSTouchBarItem) { if ok { NSTouchBarItem.removeSystemTrayItem(i) } }
    static func present(_ b: NSTouchBar, placement: Int64, id: NSTouchBarItem.Identifier) {
        if ok { NSTouchBar.presentSystemModalTouchBar(b, placement: placement, systemTrayItemIdentifier: id) }
    }
    static func dismiss(_ b: NSTouchBar) { if ok { NSTouchBar.dismissSystemModalTouchBar(b) } }
}

/// Logs als ZIP in den Downloads-Ordner packen, damit man sie weitergeben kann.
enum LogExport {
    /// Log beim Start auf die letzten ~512 KB kürzen, damit die Datei nicht endlos wächst.
    /// Auf derselben Warteschlange wie `log`, sonst Rennen zwischen Kürzen und erstem Schreiben.
    static func trimLog(maxBytes: Int = 1_000_000, keep: Int = 512_000) {
        logQueue.sync {
            guard let d = try? Data(contentsOf: Paths.log), d.count > maxBytes else { return }
            var tail = d.suffix(keep)
            if let nl = tail.firstIndex(of: 10) { tail = tail[tail.index(after: nl)...] }   // ab voller Zeile
            try? Data(tail).write(to: Paths.log, options: .atomic)
        }
    }

    static func systemInfo() -> String {
        let info = Bundle.main.infoDictionary
        var arch = "unbekannt"
        #if arch(arm64)
        arch = "arm64"
        #elseif arch(x86_64)
        arch = "x86_64"
        #endif
        return """
        ClaudeTouch \(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))
        Bundle-ID: \(Bundle.main.bundleIdentifier ?? "?")
        macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)
        Architektur: \(arch)
        Bedienungshilfen erlaubt: \(Keys.trusted())
        Hook-Status: \(HookInstaller.status())
        Touch-Bar-Schnittstelle: \(TouchBarSPI.ok)
        Sprache: \(Lang.isGerman ? "de" : "en")
        Erstellt: \(Date())
        """
    }

    /// Erzeugt ~/Downloads/ClaudeTouch-Logs-<Zeitstempel>.zip mit Log, config.json und System-Infos.
    @discardableResult
    static func export() throws -> URL {
        let fm = FileManager.default
        let stamp: String = { let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"; return f.string(from: Date()) }()
        let stage = fm.temporaryDirectory.appendingPathComponent("ClaudeTouch-Logs-\(stamp)")
        try? fm.removeItem(at: stage)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }
        try systemInfo().write(to: stage.appendingPathComponent("system-info.txt"), atomically: true, encoding: .utf8)
        if fm.fileExists(atPath: Paths.log.path) { try fm.copyItem(at: Paths.log, to: stage.appendingPathComponent("claudetouch.log")) }
        if fm.fileExists(atPath: Paths.config.path) { try fm.copyItem(at: Paths.config, to: stage.appendingPathComponent("config.json")) }
        let downloads = fm.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
        let zip = downloads.appendingPathComponent("ClaudeTouch-Logs-\(stamp).zip")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-c", "-k", "--norsrc", "--keepParent", stage.path, zip.path]
        try p.run(); p.waitUntilExit()
        guard p.terminationStatus == 0, fm.fileExists(atPath: zip.path) else {
            throw NSError(domain: "ClaudeTouch", code: 3, userInfo: [NSLocalizedDescriptionKey: L("ZIP konnte nicht erstellt werden.", "Could not create the ZIP.")])
        }
        log("Logs exportiert: \(zip.path)")
        return zip
    }
}
