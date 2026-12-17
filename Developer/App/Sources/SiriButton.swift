// Eigener Siri-Knopf im Control Strip mit dem neuen Siri-AI-Logo.
// Den System-Knopf kann man nicht umgestalten (zeichnet der ControlStrip-Prozess von macOS),
// darum ein eigener Knopf. Das Logo kommt zur Laufzeit aus /System/Applications/Siri AI.app:
// die Kugel aus dem App-Symbol, kreisrund ausgeschnitten.

import AppKit

final class SiriOrbView: NSView {
    private let orb: NSImage?
    var onTap: (() -> Void)?
    var onHold: (() -> Void)? = { SiriButton.listen() }
    private var pressed = false { didSet { needsDisplay = true } }
    private var holdTimer: Timer?
    private var held = false

    init(appURL: URL?) {
        if let url = appURL {
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: 256, height: 256)
            orb = icon
        } else { orb = nil }
        super.init(frame: NSRect(x: 0, y: 0, width: Self.keyWidth, height: 30))
        allowedTouchTypes = [.direct]
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Breite wie die Systemtasten im Control Strip (gemessen: ca. 68 pt)
    static let keyWidth: CGFloat = 68
    /// Allein im Control Strip: graue Tastenfläche wie die Systemtasten (#464646). Neben Clawd: ohne.
    var drawsKeyBackground = true
    override var intrinsicContentSize: NSSize { NSSize(width: drawsKeyBackground ? Self.keyWidth : 24, height: 30) }

    override func draw(_ dirtyRect: NSRect) {
        // Tastenfläche wie die Systemknöpfe; gedrückt heller
        if drawsKeyBackground || pressed {
            // 0.213 ergibt auf der Touch Bar gemessen #464646 wie die Systemtasten (sie rechnet die Farbe um)
            let g = 0.213
            NSColor(srgbRed: g, green: g, blue: g, alpha: 1).setFill()
            if pressed { NSColor(white: 0.42, alpha: 1).setFill() }
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 0), xRadius: 6, yRadius: 6).fill()
        }
        let d: CGFloat = min(24, bounds.width - 2)
        let r = NSRect(x: (bounds.width - d) / 2, y: (bounds.height - d) / 2, width: d, height: d)
        Self.drawOrb(in: r, image: orb)
    }

    static let sharedOrb: NSImage? = SiriButton.appURL.map {
        let i = NSWorkspace.shared.icon(forFile: $0.path); i.size = NSSize(width: 256, height: 256); return i
    }

    /// Die Kugel kreisrund in r zeichnen
    static func drawOrb(in r: NSRect, image: NSImage? = sharedOrb) {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(ovalIn: r).addClip()
        if let orb = image {
            // Im App-Symbol sitzt die Kugel mittig mit ca. 64 % der Kantenlänge
            let s = orb.size.width, side = s * 0.64
            orb.draw(in: r, from: NSRect(x: (s - side) / 2, y: (s - side) / 2, width: side, height: side),
                     operation: .sourceOver, fraction: 1)
        } else {
            NSGradient(colors: [.systemPurple, .systemBlue, .systemTeal])?.draw(in: r, angle: 45)
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    // Tippen: Siri AI öffnen. Halten (0,45 s): Siri zum Sprechen, wie „Hey Siri“.
    override func touchesBegan(with event: NSEvent) {
        pressed = true; held = false
        holdTimer?.invalidate()
        // Touch-Bar-Tracking läuft oft nicht in .default — sonst feuert Halten nie
        let t = Timer(timeInterval: 0.45, repeats: false) { [weak self] _ in
            guard let self, self.pressed else { return }
            self.held = true
            self.onHold?()
        }
        RunLoop.main.add(t, forMode: .common)
        holdTimer = t
    }
    override func touchesEnded(with event: NSEvent) {
        holdTimer?.invalidate(); holdTimer = nil; pressed = false
        if !held { onTap?() }
    }
    override func touchesCancelled(with event: NSEvent) {
        holdTimer?.invalidate(); holdTimer = nil; pressed = false
    }
    override func mouseDown(with event: NSEvent) { onTap?() }
}

/// Control-Strip-Eintrag von ClaudeTouch: Clawd, wahlweise mit Siri-Kugel daneben.
/// macOS gibt Apps im Control Strip nur einen Platz, darum teilen sich beide einen Eintrag.
final class TrayBox: NSView {
    let clawd: NSView
    let orb = SiriOrbView(appURL: SiriButton.appURL)
    var showOrb = false { didSet { if showOrb != oldValue { layoutBox() } } }

    init(clawd: NSView) {
        self.clawd = clawd
        super.init(frame: NSRect(x: 0, y: 0, width: 52, height: 30))
        orb.onTap = { SiriButton.open() }
        orb.drawsKeyBackground = false
        clawd.frame = NSRect(x: 0, y: 0, width: 52, height: 30)
        addSubview(clawd)
        layoutBox()
    }
    required init?(coder: NSCoder) { fatalError() }

    // macOS gibt dem Eintrag eine feste Breite von rund 64 pt: Clawd 40 + Kugel 24
    private func layoutBox() {
        if showOrb {
            clawd.frame = NSRect(x: 0, y: 0, width: 40, height: 30)
            orb.frame = NSRect(x: 40, y: 0, width: 24, height: 30); addSubview(orb)
        } else {
            clawd.frame = NSRect(x: 0, y: 0, width: 52, height: 30)
            orb.removeFromSuperview()
        }
        setFrameSize(intrinsicContentSize)
        invalidateIntrinsicContentSize()
    }
    override var intrinsicContentSize: NSSize { NSSize(width: showOrb ? 64 : 52, height: 30) }
}

final class SiriButton {
    /// true, wenn die Kugel einen eigenen Control-Strip-Eintrag braucht (Clawd-Leiste sichtbar,
    /// dann ist Clawds Eintrag ausgeblendet). Sonst steckt sie in Clawds Eintrag.
    var standalone: () -> Bool = { true }
    private var shown: Bool?
    static let id = NSTouchBarItem.Identifier("de.mjy.claudetouch.siri")
    static let appURL: URL? = {
        let u = URL(fileURLWithPath: "/System/Applications/Siri AI.app")
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }()

    private var item: NSCustomTouchBarItem?
    private var timer: Timer?

    var enabled = false {
        didSet { if enabled != oldValue { enabled ? add() : remove() } }
    }

    private func add() {
        let v = SiriOrbView(appURL: Self.appURL)
        v.onTap = { Self.open() }
        let it = NSCustomTouchBarItem(identifier: Self.id)
        it.view = v
        it.customizationLabel = "Siri AI"
        TouchBarSPI.add(it)
        item = it
        // Der Control Strip vergisst eigene Einträge gelegentlich (z. B. nach dem Schließen einer Leiste)
        var pid = controlStripPID()
        // Sofort melden — sonst bis zu 1 s unsichtbar / falsch, bis der Poll greift
        let initial = standalone()
        setControlStripPresence(Self.id, initial)
        shown = initial
        // 1 s reicht: Control-Strip-Neustarts sind selten; standalone ändert sich nur bei Leisten-Wechsel
        let poll = Timer(timeInterval: 1.0, repeats: true) { [unowned self] _ in
            let now = controlStripPID()
            if now != 0, now != pid {          // ControlStrip neu gestartet: Eintrag neu anlegen
                pid = now
                log("Control Strip neu gestartet, Siri-AI-Knopf in 2 s wieder eintragen")
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    guard self.item === it else { return }   // inzwischen abgeschaltet: nicht zurückholen
                    TouchBarSPI.remove(it)
                    TouchBarSPI.add(it)
                    let want = self.standalone()
                    setControlStripPresence(Self.id, want)
                    self.shown = want
                }
            }
            let want = self.standalone()
            if want != self.shown { setControlStripPresence(Self.id, want); self.shown = want }
        }
        RunLoop.main.add(poll, forMode: .common)
        timer = poll
        log("Siri-AI-Knopf im Control Strip")
    }

    private func remove() {
        timer?.invalidate(); timer = nil
        if let it = item { TouchBarSPI.remove(it) }
        setControlStripPresence(Self.id, false)
        item = nil
    }

    static func open() {
        log("Siri AI geöffnet")
        if let url = URL(string: "siri://"), NSWorkspace.shared.urlForApplication(toOpen: url) != nil {
            NSWorkspace.shared.open(url)
        } else if let app = appURL {
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        }
    }

    /// Sprach-Siri starten (das System-Siri, das auch „Hey Siri“ öffnet)
    /// Halten: die neue Siri zum Sprechen starten. Siri AI hat dafür keinen öffentlichen Aufruf,
    /// und nachgemachte Doppeldrücke (Command, 🌐) erkennt macOS nicht. Darum: Siri AI öffnen und dort
    /// per Bedienungshilfen den Mikrofon-Schalter (voiceModeButton) einschalten.
    static var onNeedsPermission: (() -> Void)?
    static func listen() {
        guard Keys.trusted(prompt: true) else {
            log("Siri halten: Bedienungshilfen fehlen, öffne Siri AI normal")
            onNeedsPermission?(); open(); return
        }
        open()
        pressMic(tries: 0)
    }

    private static func pressMic(tries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            guard let app = AX.app("com.apple.campo"),
                  let mic = AX.find(app, { (AX.attr($0, kAXIdentifierAttribute) as? String) == "voiceModeButton" }) else {
                if tries < 20 { pressMic(tries: tries + 1) } else { log("Siri halten: Mikrofon-Schalter nicht gefunden") }
                return
            }
            if (AX.attr(mic, kAXValueAttribute) as? Int) == 1 { log("Siri hört schon zu"); return }
            let r = AXUIElementPerformAction(mic, kAXPressAction as CFString)
            log("Siri zum Sprechen: Mikrofon eingeschaltet (\(r == .success ? "ok" : "Fehler \(r.rawValue)"))")
        }
    }

    func shutdown() { remove() }
}
