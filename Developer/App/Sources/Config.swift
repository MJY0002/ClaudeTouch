// Einstellungen von ClaudeTouch: ~/.config/claudetouch/config.json
// Fehlende oder kaputte Felder fallen auf Standardwerte zurück. Änderungen an der Datei
// werden sofort übernommen; das Einstellungsfenster schreibt dieselbe Datei.

import Foundation

struct SlashButton: Codable, Equatable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var text: String
    enum CodingKeys: String, CodingKey { case title, text }
}

struct Config: Codable, Equatable {
    // Figur und Anordnung
    var mascot = "front"                 // front | side
    var mascotSide = "left"              // left | right
    // Wann ClaudeTouch die Leiste belegt
    var idlePosition = "apps"            // apps (links nur in barApps, sonst normale Tasten) | always | controlStrip
    var barApps = [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable",
        "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "com.apple.dt.Xcode", "dev.zed.Zed",
        "com.anthropic.claudefordesktop",
    ]
    var idleBar = "appRegion"            // appRegion (✕ von macOS, echter Control Strip) | fullWidth (kein ✕, eigener Mini-Strip)
    var requestBar = "appRegion"         // gleiche Form wie im Ruhezustand: ein Formwechsel lässt die Leiste rutschen
    // Knöpfe
    /// Bei Freigabe auf der Leiste: approve / deny / always. Esc ist die MacBook-Taste.
    var centerButtons = ["approve", "deny", "always"]
    // Tippen auf Clawd klappt sie in Dreiergruppen nacheinander auf
    var slashButtons = ["/clear", "/compact", "/model", "/resume", "/context", "/cost"].map { SlashButton(title: $0, text: $0) }
    /// Modelle für die Touch-Bar-Chips (`/model …`), Reihenfolge = Anzeige
    var models = ["haiku", "sonnet", "opus"]
    var slashDuringRequest = false
    var holdSeconds = 0.6
    var alwaysAllowHoldSeconds = 1.5
    // Info neben Clawd
    var showTool = true
    var showRuntime = true
    // App
    var visibility = "menubar"           // menubar | dock | hidden
    var launchAtLogin = true
    var language = "system"              // system | de | en
    var greeting = true                  // einmal am Tag
    var greetingName = ""                // leer = Vorname aus macOS
    var sounds = true
    var siriButton = true                // eigener Knopf mit dem neuen Siri-AI-Logo im Control Strip
    var clawdInStrip = false             // in anderen Apps Clawd neben der Siri-Kugel im Control Strip
    var ownStrip = true                  // bei ganzer Breite: Helligkeit, Lautstärke, Stumm, Siri selbst zeichnen

    // MARK: Laden und Speichern

    static func load() -> Config {
        guard let data = try? Data(contentsOf: Paths.config),
              let user = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            if !FileManager.default.fileExists(atPath: Paths.config.path) { Config().save() }
            return Config()
        }
        // Standardwerte mit den Werten des Nutzers überlagern, dann typisiert lesen
        var merged = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(Config()))) as? [String: Any] ?? [:]
        for (k, v) in user where merged[k] != nil { merged[k] = v }
        if let d = try? JSONSerialization.data(withJSONObject: merged),
           var c = try? JSONDecoder().decode(Config.self, from: d) {
            let before = c
            c.normalize()
            if c != before { c.save() }   // z. B. esc → always
            return c
        }
        // Einzelnes Feld mit falschem Typ: feldweise retten (nur gültige Felder übernehmen)
        var good = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(Config()))) as? [String: Any] ?? [:]
        for (k, v) in user where good[k] != nil {
            var probe = good; probe[k] = v
            if let d = try? JSONSerialization.data(withJSONObject: probe), (try? JSONDecoder().decode(Config.self, from: d)) != nil { good = probe }
            else { log("config.json: Feld \(k) ungültig, nutze Standard") }
        }
        var c = (try? JSONSerialization.data(withJSONObject: good)).flatMap { try? JSONDecoder().decode(Config.self, from: $0) } ?? Config()
        let before = c
        c.normalize()
        if c != before { c.save() }
        return c
    }

    /// Unbekannte Werte (z. B. aus der P0-Testversion) auf den Standard zurücksetzen
    mutating func normalize() {
        if !["always", "apps", "controlStrip"].contains(idlePosition) { idlePosition = "apps" }
        if !["front", "side"].contains(mascot) { mascot = "front" }
        if !["left", "right"].contains(mascotSide) { mascotSide = "left" }
        if !["appRegion", "fullWidth"].contains(idleBar) { idleBar = "appRegion" }
        if !["appRegion", "fullWidth"].contains(requestBar) { requestBar = "appRegion" }
        if !["menubar", "dock", "hidden"].contains(visibility) { visibility = "menubar" }
        // Esc ist die MacBook-Taste (B abgelehnt); alte Configs → Immer-Chip (M)
        if centerButtons.contains("esc") {
            centerButtons = centerButtons.filter { $0 != "esc" }
            if !centerButtons.contains("always") { centerButtons.append("always") }
        }
        if centerButtons.isEmpty { centerButtons = ["approve", "deny", "always"] }
        if models.isEmpty { models = ["haiku", "sonnet", "opus"] }
    }

    func save() {
        try? FileManager.default.createDirectory(at: Paths.config.deletingLastPathComponent(), withIntermediateDirectories: true)
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if let d = try? e.encode(self) {
            if d == Config.lastWritten, FileManager.default.fileExists(atPath: Paths.config.path) { return }   // nichts Neues
            Config.lastWritten = d
            try? d.write(to: Paths.config, options: .atomic)
        }
    }

    /// Was die App zuletzt selbst geschrieben hat: diese Änderung meldet der Wächter nicht zurück
    static var lastWritten: Data?
    static var fileIsOwnWrite: Bool {
        guard let d = try? Data(contentsOf: Paths.config) else { return false }
        return d == lastWritten
    }

    /// Welche Felder sich unterscheiden (für das Log)
    func changedKeys(from o: Config) -> [String] {
        let e = JSONEncoder()
        guard let a = (try? e.encode(self)).flatMap({ try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }),
              let b = (try? e.encode(o)).flatMap({ try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }) else { return [] }
        return a.keys.filter { !NSDictionary(dictionary: [$0: a[$0]!]).isEqual(to: [$0: b[$0] ?? NSNull()]) }.sorted()
    }
}

/// Beobachtet config.json und meldet Änderungen (auch wenn Editoren per Umbenennen speichern).
final class ConfigWatcher {
    private var source: DispatchSourceFileSystemObject?
    private var debounce: DispatchWorkItem?
    private var retryWork: DispatchWorkItem?
    private let onChange: () -> Void
    private var stopped = false

    init(onChange: @escaping () -> Void) { self.onChange = onChange; start() }

    deinit { stop() }

    func stop() {
        stopped = true
        debounce?.cancel(); debounce = nil
        retryWork?.cancel(); retryWork = nil
        source?.cancel(); source = nil
    }

    private func start() {
        guard !stopped else { return }
        source?.cancel()
        let fd = open(Paths.config.path, O_EVTONLY)
        guard fd >= 0 else {
            retryWork?.cancel()
            let w = DispatchWorkItem { [weak self] in self?.start() }
            retryWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: w)
            return
        }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        s.setEventHandler { [weak self] in
            guard let self, !self.stopped else { return }
            // Editoren schreiben oft mehrfach: erst nach Ruhe neu laden
            self.debounce?.cancel()
            let w = DispatchWorkItem { [weak self] in
                guard let self, !self.stopped else { return }
                self.start()
                self.onChange()
            }
            self.debounce = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)
        }
        s.setCancelHandler { close(fd) }
        s.resume()
        source = s
    }
}
