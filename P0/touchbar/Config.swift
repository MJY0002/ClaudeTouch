// Einstellungen von ClaudeTouch, als JSON unter ~/.config/claudetouch/config.json.
// Fehlende Felder bekommen Standardwerte; die Datei wird beim Speichern neu eingelesen.

import Foundation

struct SlashButton: Codable, Equatable {
    var title: String
    var text: String
}

struct Config: Codable, Equatable {
    /// "front" oder "side"
    var mascot: String = "front"
    /// Wo Clawd in der Leiste sitzt: "left" (Linkshänder) oder "right"
    var mascotSide: String = "left"
    /// Ruhezustand: "left" = ClaudeTouch belegt die Leiste dauerhaft, Clawd links
    ///              "controlStrip" = Clawd sitzt klein im Control Strip, die Leiste der aktiven App bleibt
    var idlePosition: String = "left"
    /// Leiste im Ruhezustand "left": "appRegion" (Control Strip bleibt) oder "fullWidth" (ganze Leiste, kein System-✕)
    var idleBar: String = "appRegion"
    /// Bei Anfrage: "fullWidth" (ganze Leiste, Knöpfe in der echten Mitte) oder "appRegion" (Control Strip bleibt)
    var requestBar: String = "fullWidth"
    /// Slash-Commands auch während einer Anfrage zeigen (in "appRegion" wird es sonst zu eng)
    var slashDuringRequest: Bool = false
    /// Hauptknöpfe in der Mitte, Reihenfolge frei: "approve", "deny", "esc", "focus"
    var centerButtons: [String] = ["approve", "deny", "esc"]
    /// Eigene Slash-Commands, sitzen auf der Seite gegenüber von Clawd
    var slashButtons: [SlashButton] = [
        SlashButton(title: "/clear", text: "/clear"),
        SlashButton(title: "/compact", text: "/compact"),
    ]
    /// Haltezeit für Freigeben in Sekunden
    var holdSeconds: Double = 0.6
    /// Begrüßung beim Start
    var greeting: Bool = true
    /// Leer = Vorname aus dem macOS-Benutzerkonto
    var greetingName: String = ""

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        let def = Config()
        mascot = (try? c.decode(String.self, forKey: .mascot)) ?? def.mascot
        mascotSide = (try? c.decode(String.self, forKey: .mascotSide)) ?? def.mascotSide
        idlePosition = (try? c.decode(String.self, forKey: .idlePosition)) ?? def.idlePosition
        idleBar = (try? c.decode(String.self, forKey: .idleBar)) ?? def.idleBar
        requestBar = (try? c.decode(String.self, forKey: .requestBar)) ?? def.requestBar
        slashDuringRequest = (try? c.decode(Bool.self, forKey: .slashDuringRequest)) ?? def.slashDuringRequest
        centerButtons = (try? c.decode([String].self, forKey: .centerButtons)) ?? def.centerButtons
        slashButtons = (try? c.decode([SlashButton].self, forKey: .slashButtons)) ?? def.slashButtons
        holdSeconds = (try? c.decode(Double.self, forKey: .holdSeconds)) ?? def.holdSeconds
        greeting = (try? c.decode(Bool.self, forKey: .greeting)) ?? def.greeting
        greetingName = (try? c.decode(String.self, forKey: .greetingName)) ?? def.greetingName
    }

    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/claudetouch/config.json")

    static func load() -> Config {
        guard let data = try? Data(contentsOf: url) else {
            let c = Config(); c.save(); return c
        }
        do { return try JSONDecoder().decode(Config.self, from: data) }
        catch { log("config.json fehlerhaft, nutze Standard: \(error)"); return Config() }
    }

    func save() {
        try? FileManager.default.createDirectory(at: Self.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let d = try? e.encode(self) { try? d.write(to: Self.url) }
    }
}

/// Beobachtet config.json und ruft bei Änderungen onChange auf.
final class ConfigWatcher {
    private var source: DispatchSourceFileSystemObject?
    private var fd: Int32 = -1
    let onChange: () -> Void

    init(onChange: @escaping () -> Void) { self.onChange = onChange; start() }

    private func start() {
        source?.cancel()
        fd = open(Config.url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        s.setEventHandler { [weak self] in
            guard let self else { return }
            // Editoren speichern oft per Umbenennen -> neu öffnen
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.start(); self.onChange() }
        }
        let f = fd
        s.setCancelHandler { close(f) }
        s.resume()
        source = s
    }
}
