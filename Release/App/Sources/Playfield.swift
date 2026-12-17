// Das Spielfeld: Die ganze Leiste ist eine einzige, selbst gezeichnete Fläche.
// Nur so können Dinge quer über die Leiste fliegen (Shortcuts kommen aus Clawd heraus).
// Dieselbe Klasse zeichnet den Control-Strip-Eintrag (compact) und die Vorschau im Einstellungsfenster.
//
// Aufbau der Leiste (Clawd links):
//   [Clawd][ Text  oder  Shortcuts, die aus Clawd herausfliegen ][Mini-Strip: Siri · Helligkeit · Lautstärke · Stumm]
// Der Mini-Strip ersetzt den Control Strip, wenn ClaudeTouch die ganze Breite nutzt (dann kein ✕ von macOS).

import AppKit

/// Gemeinsamer 60-Hz-Takt für alle Spielfelder
final class Clock {
    static let shared = Clock()
    private var views = NSHashTable<Playfield>.weakObjects()
    private var timer: Timer?
    func add(_ v: Playfield) {
        views.add(v)
        if timer == nil {
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                self?.views.allObjects.forEach { $0.tick(dt: 1.0 / 60) }
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }
}

final class Playfield: NSView {
    enum Kind { case bar, compact, preview }
    enum Mode: Equatable { case idle, request, welcome(String) }
    enum StripItem: Equatable { case siri, brightness, volume, mute }

    let kind: Kind
    let clawd = Clawd()
    var cfg = Config() { didSet { applyConfig() } }
    var mode: Mode = .idle { didSet { if mode != oldValue { modeChanged(oldValue) } } }
    var session: Session? {
        didSet { clawd.subagentCount = session?.subagentCount ?? 0 }
    }
    /// Alle Sessions für die Touch-Bar-Liste (P3)
    var sessions: [Session] = []
    var sessionCount = 0 { didSet { if sessionCount != oldValue { clawd.badge = sessionCount; if sessionCount > oldValue && oldValue > 0 { clawd.badgePop = 1; clawd.glow = 1 } } } }
    /// Eigenen Mini-Strip rechts zeichnen (nur wenn die Leiste die ganze Breite hat)
    var showStrip = false
    /// Session-Chips statt Shortcuts
    private(set) var pickingSessions = false

    // Rückmeldungen an den Controller
    var onClawdTap: (() -> Void)?
    var onSlash: ((SlashButton) -> Void)?
    /// Freigabe / Stopp: "approve", "deny", "esc", "always"
    var onCenter: ((String) -> Void)?
    var onSelectSession: ((Session) -> Void)?

    // Treffer-Flächen, werden beim Zeichnen bestimmt
    private enum Target: Equatable {
        case clawd, slash(Int), strip(StripItem), slider, closeSlider
        case center(String), session(Int)
    }
    private var targets: [(NSRect, Target)] = []
    private var pressed: Target?
    private var pressT: CGFloat = 0
    private var holdFired = false
    private var welcomeStart: CGFloat = 0
    private var left: Bool { cfg.mascotSide != "right" }

    // Streicheln / Kitzeln
    private var petLast: NSPoint?
    private var petPath: CGFloat = 0
    private var petReversals = 0
    private var petDir: CGFloat = 0
    private var didPet = false
    private struct Heart { var x: CGFloat, y: CGFloat, age: CGFloat, life: CGFloat, drift: CGFloat }
    private var hearts: [Heart] = []

    // Shortcuts stufenweise: jede Stufe bringt eine Gruppe von 3
    private let groupSize = 3
    private var expandLevel = 0
    private var appearT: [Int: CGFloat] = [:]      // wann Taste i herausgeflogen ist
    private var collapseT: CGFloat = -10           // wann eingeklappt wurde
    private var collapsedCount = 0
    private var lastTouch: CGFloat = 0
    private var slotX: [Int: CGFloat] = [:]        // Ziel-x der Tasten (aus dem letzten Zeichnen)
    private var clawdCenterX: CGFloat = 0

    // Regler für Helligkeit/Lautstärke
    private var slideItem: StripItem?
    private var slideAbsolute = false
    private var slideStartX: CGFloat = 0
    private var slideStartValue: Float = 0
    private var slideMoved = false
    private var sliderRect = NSRect.zero
    // Aufgeklappter Regler wie in macOS (ersetzt rechts den Strip)
    private var expanded: StripItem?
    private var expandT: CGFloat = -10
    private var expandProgress: CGFloat = 0     // 0 = Strip, 1 = Regler ganz offen
    // Kurzer Hinweistext auf der Leiste (z. B. fehlende Erlaubnis)
    // Fressen: angetippter Schnellbefehl wird verpixelt und zu Clawd gesaugt
    private struct Bit { let x0: CGFloat, y0: CGFloat, color: NSColor, delay: CGFloat, arc: CGFloat }
    private struct Eat { let index: Int; let t0: CGFloat; let rect: NSRect; let block: CGFloat
                         let bits: [Bit]; let mosaics: [NSImage]; let crisp: NSImage }
    private var eat: Eat?
    private var mouth = NSPoint.zero
    static let eatPixelate: CGFloat = 0.20     // so lange wird die Taste gröber
    static let eatFly: CGFloat = 0.42          // so lange fliegt ein Pixel
    var eatSendDelay: Double { 0.45 }          // dann wird der Befehl abgeschickt

    private var flashText: String?
    private var flashUntil: CGFloat = -1

    // Werte der Hardware, alle 0,3 s gelesen
    private var hwBrightness: Float = 0.5, hwVolume: Float = 0.5, hwMuted = false
    private var hwBrightnessOK = true, hwVolumeOK = true
    private var hwReadT: CGFloat = -1

    init(kind: Kind, width: CGFloat) {
        self.kind = kind
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 30))
        wantsLayer = true
        allowedTouchTypes = [.direct]
        Clock.shared.add(self)
        applyConfig()
    }
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        kind == .bar ? NSSize(width: NSView.noIntrinsicMetric, height: 30) : frame.size
    }

    private func applyConfig() {
        clawd.variant = ClawdVariant(rawValue: cfg.mascot) ?? .front
        clawd.restFacingRight = left
        clawd.wander = kind != .compact
        if kind == .preview { showStrip = cfg.idleBar == "fullWidth" && cfg.ownStrip }
        needsDisplay = true
    }

    private func modeChanged(_ old: Mode) {
        switch mode {
        case .welcome:
            collapse(animated: false)
            welcomeStart = clawd.t
            clawd.x = left ? -70 : 70; clawd.vx = 0; clawd.tx = 0
            clawd.stiffness = 28; clawd.damping = 10.6
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
                guard let self, case .welcome = self.mode else { return }
                self.clawd.stiffness = 170; self.clawd.damping = 14
                self.clawd.hop(); self.clawd.squint(0.9); self.clawd.wave(1.6)
                self.welcomeStart = self.clawd.t
            }
        case .request: collapse(animated: true); pickingSessions = false; clawd.returnHome()
        case .idle: break
        }
    }

    func tick(dt: CGFloat) {
        clawd.step(dt: dt)
        let t = clawd.t
        if showStrip, t - hwReadT > 0.3 || hwReadT < 0 {
            hwReadT = t
            hwBrightnessOK = Hardware.brightnessAvailable
            hwVolumeOK = Hardware.volumeAvailable
            if hwBrightnessOK { hwBrightness = Hardware.brightness }
            if hwVolumeOK { hwVolume = Hardware.volume; hwMuted = Hardware.muted }
        }
        // Siri: Halten startet die Sprach-Siri
        if pressed == .strip(.siri), !holdFired, t - pressT > 0.45 { holdFired = true; SiriButton.listen() }
        // Freigeben halten / Immer erlauben länger halten
        if case .center(let id) = pressed, !holdFired {
            let need: CGFloat = id == "always" ? CGFloat(cfg.alwaysAllowHoldSeconds)
                : id == "approve" ? CGFloat(cfg.holdSeconds) : 0
            if need > 0, t - pressT >= need {
                holdFired = true
                onCenter?(id == "always" ? "always" : "approve")
            }
        }
        // Herzchen steigen lassen
        for i in hearts.indices.reversed() {
            hearts[i].age += dt
            hearts[i].y += dt * 18
            hearts[i].x += hearts[i].drift * dt
            if hearts[i].age >= hearts[i].life { hearts.remove(at: i) }
        }
        // Regler auf- und zuklappen (0,2 s); nach 6 s ohne Berührung schließt er wie in macOS
        if expanded != nil, slideItem == nil, t - lastTouch > 6 { expanded = nil }
        let goal: CGFloat = expanded != nil ? 1 : 0
        expandProgress += (goal - expandProgress) * min(1, dt * 14)
        if abs(goal - expandProgress) < 0.002 { expandProgress = goal }
        if let e = eat, t - e.t0 > Self.eatPixelate + Self.eatFly + 0.22 {
            eat = nil
            clawd.returnHome(); clawd.hop(3); clawd.squint(0.5); clawd.glow = 0.8
        }
        // Shortcuts / Session-Liste klappen nach 8 s ohne Berührung von selbst zu
        if expandLevel > 0, t - lastTouch > 8 { collapse(animated: true) }
        if pickingSessions, t - lastTouch > 8 { pickingSessions = false }
        if window != nil || kind == .preview { needsDisplay = true }
    }

    // MARK: Shortcuts auf- und zuklappen

    private var groupCount: Int { (cfg.slashButtons.count + groupSize - 1) / groupSize }

    private func tapClawd() {
        clawd.squint(0.5); clawd.hop()
        lastTouch = clawd.t
        guard mode == .idle else { onClawdTap?(); return }

        // Mehrere Sessions: erst Liste, dann Shortcuts
        if pickingSessions {
            pickingSessions = false
            onClawdTap?()
            return
        }
        if sessions.count > 1, expandLevel == 0 {
            pickingSessions = true
            collapse(animated: false)
            clawd.wave(0.5)
            onClawdTap?()
            return
        }

        guard !cfg.slashButtons.isEmpty else { onClawdTap?(); return }
        let shownNow = visibleSlashCount
        if expandLevel >= groupCount || (expandLevel > 0 && shownNow < min(expandLevel * groupSize, cfg.slashButtons.count)) {
            collapse(animated: true)      // alles offen (oder kein Platz mehr): zuklappen
        } else {
            expandLevel += 1
            pickingSessions = false
            let upTo = min(expandLevel * groupSize, cfg.slashButtons.count)
            for i in 0..<upTo where appearT[i] == nil { appearT[i] = clawd.t + CGFloat(i % groupSize) * 0.06 }
            clawd.wave(0.6)
        }
        onClawdTap?()
    }

    func closeSessionPicker() { pickingSessions = false }

    /// Text 4 s lang neben Clawd zeigen
    func flash(_ text: String) {
        flashText = text; flashUntil = clawd.t + 4
        clawd.squint(0.6)
    }

    /// Testbefehl: Regler öffnen wie beim Antippen
    func simulateOpenSlider(volume: Bool) { lastTouch = clawd.t; expanded = volume ? .volume : .brightness }

    /// Testbefehl: Schnellbefehl i fressen lassen, ohne ihn abzuschicken
    func simulateEat(_ i: Int) {
        if expandLevel == 0 { tapClawd() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, let r = self.targets.first(where: { $0.1 == .slash(i) })?.0 else { log("Fressen: Taste \(i) nicht sichtbar"); return }
            self.startEat(i, rect: r)
        }
    }

    /// Testbefehl: wie ein Tippen auf Clawd
    func simulateClawdTap() { tapClawd() }

    private func collapse(animated: Bool) {
        guard expandLevel > 0 else { return }
        collapsedCount = animated ? appearT.count : 0
        collapseT = clawd.t
        expandLevel = 0
        appearT.removeAll()
    }

    /// Wie viele Tasten tatsächlich Platz hatten (aus dem letzten Zeichnen)
    private var visibleSlashCount = 0

    // MARK: Zeichnen

    private let itemW: CGFloat = 64          // wie die Systemtasten im Control Strip
    private func stripItems() -> [StripItem] {
        var items: [StripItem] = cfg.siriButton ? [.siri] : []
        if hwBrightnessOK { items.append(.brightness) }
        if hwVolumeOK { items.append(.volume); items.append(.mute) }
        return items
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill(); bounds.fill()
        targets.removeAll()
        let w = bounds.width
        let baseY: CGFloat = 3
        let t = clawd.t

        if kind == .compact {
            let home = max(0, (w - Clawd.width) / 2 - 4)
            clawd.draw(homeX: home, baseY: baseY)
            targets.append((bounds, .clawd))
            return
        }

        // Mini-Strip rechts, klappt beim Antippen von Lautstärke/Helligkeit zum Regler auf
        var contentRight = w
        if showStrip {
            let items = stripItems()
            let stripW = CGFloat(items.count) * itemW
            let sliderW = min(520, w * 0.52)
            let e = expandProgress * expandProgress * (3 - 2 * expandProgress)
            let pw = stripW + (sliderW - stripW) * e
            let r0 = NSRect(x: w - pw, y: 0, width: pw, height: 30)
            contentRight = r0.minX - 10
            NSColor(white: 0.2, alpha: 1).setFill()
            NSBezierPath(roundedRect: r0, xRadius: 6, yRadius: 6).fill()
            if e < 0.5 {
                let a = 1 - e * 2
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current?.cgContext.setAlpha(a)
                for (i, it) in items.enumerated() {
                    let r = NSRect(x: r0.maxX - stripW + CGFloat(i) * itemW, y: 0, width: itemW, height: 30)
                    if pressed == .strip(it) {
                        NSColor(white: 0.42, alpha: 1).setFill()
                        NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 0), xRadius: 6, yRadius: 6).fill()
                    }
                    if i > 0 { NSColor(white: 0.12, alpha: 1).setFill(); NSRect(x: r.minX, y: 6, width: 1, height: 18).fill() }
                    drawStripIcon(it, in: r)
                    if expanded == nil { targets.append((r, .strip(it))) }
                }
                NSGraphicsContext.restoreGraphicsState()
            }
            if e > 0.5, let item = expanded ?? lastSliderItem {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current?.cgContext.setAlpha((e - 0.5) * 2)
                drawExpandedSlider(item, in: r0)
                NSGraphicsContext.restoreGraphicsState()
            }
        }

        // Clawd auf seiner Seite
        let home = left ? 6 : contentRight - 6 - Clawd.width - 12
        _ = clawd.draw(homeX: home, baseY: baseY)
        clawdCenterX = home + clawd.x + Clawd.width / 2
        mouth = NSPoint(x: clawdCenterX, y: baseY + clawd.hopY + 13)
        targets.append((NSRect(x: home - 4, y: 0, width: Clawd.width + 16, height: 30), .clawd))

        // Bereich neben Clawd: Text, Shortcuts oder Regler.
        // Clawd spaziert bis zu wanderRange zum Text hin und lehnt sich höchstens an.
        let reach = clawd.wander ? clawd.wanderRange : 0
        let regionStart = left ? home + Clawd.width + reach + 8 : home - 8 - reach
        let regionEnd = left ? contentRight : 4

        if let f = flashText, t < flashUntil {
            drawText(f, size: 13, weight: .semibold, color: NSColor.systemYellow, x: regionStart,
                     alignRight: !left, maxWidth: abs(regionEnd - regionStart) - 8)
        } else if case .welcome(let text) = mode {
            let n = min(text.count, max(0, Int((t - welcomeStart) * 20)))
            drawText(String(text.prefix(n)), size: 17, weight: .semibold, color: .white, x: regionStart, alignRight: !left)
        } else if mode == .idle {
            if pickingSessions {
                _ = drawSessionPicker(regionStart: regionStart, regionEnd: regionEnd)
            } else {
                let shortcutsShown = drawShortcuts(regionStart: regionStart, regionEnd: regionEnd, t: t)
                if !shortcutsShown, let s = session {
                    let stopW: CGFloat = (cfg.showStopButton && isWorking(s)) ? 52 : 0
                    let maxW = abs(regionEnd - regionStart) - 8 - stopW
                    drawText(infoLine(s), size: 12, weight: .medium, color: NSColor(white: 0.8, alpha: 1), x: regionStart,
                             alignRight: !left, maxWidth: maxW)
                    if stopW > 0 {
                        let sx = left ? regionEnd - stopW - 4 : regionEnd + 4
                        drawCenterButton(id: "esc", title: "✋",
                                         fill: NSColor(srgbRed: 0.55, green: 0.12, blue: 0.12, alpha: 1),
                                         x: left ? sx : sx, width: stopW)
                    }
                }
            }
        }

        // Freigabe: Schilder ✓ / ✗ (+ optional Esc / Immer)
        if mode == .request, let s = session {
            drawApproval(s, contentRight: contentRight, regionStart: regionStart, regionEnd: regionEnd)
        }
        drawHearts()
        // Zuletzt, damit die Pixel über allem fliegen
        if eat != nil { drawEat(t: t) }
    }

    private func isWorking(_ s: Session) -> Bool {
        s.state == .thinking || s.state == .tool || s.state == .compacting
    }

    private func drawApproval(_ s: Session, contentRight: CGFloat, regionStart: CGFloat, regionEnd: CGFloat) {
        let buttons = cfg.centerButtons.isEmpty ? ["approve", "deny", "esc"] : cfg.centerButtons
        let btnW: CGFloat = 72
        let gap: CGFloat = 8
        let totalW = CGFloat(buttons.count) * btnW + CGFloat(max(0, buttons.count - 1)) * gap
        var x = max(4, (contentRight - totalW) / 2)
        // Kurzinfo links vom ersten Schild, wenn Platz
        let info = (s.tool ?? L("Freigabe", "Approval")) + " · " + s.displayName
        let infoMax = x - regionStart - 10
        if infoMax > 60 {
            drawText("⚠︎ " + info, size: 11, weight: .semibold, color: NSColor.systemYellow,
                     x: regionStart, maxWidth: infoMax)
        }
        for id in buttons {
            switch id {
            case "approve":
                drawCenterButton(id: "approve", title: "✓ " + L("Erlauben", "Allow"),
                                 fill: NSColor(srgbRed: 0.12, green: 0.42, blue: 0.22, alpha: 1),
                                 x: x, width: btnW, holdable: true)
            case "deny":
                drawCenterButton(id: "deny", title: "✗ " + L("Ablehnen", "Deny"),
                                 fill: NSColor(srgbRed: 0.5, green: 0.14, blue: 0.14, alpha: 1),
                                 x: x, width: btnW)
            case "esc":
                drawCenterButton(id: "esc", title: "Esc",
                                 fill: NSColor(white: 0.22, alpha: 1), x: x, width: btnW)
            case "always":
                drawCenterButton(id: "always", title: L("Immer", "Always"),
                                 fill: NSColor(srgbRed: 0.15, green: 0.32, blue: 0.48, alpha: 1),
                                 x: x, width: btnW, holdable: true)
            default: break
            }
            x += btnW + gap
        }
        if let d = s.detail, !d.isEmpty {
            drawText(d, size: 9, weight: .regular, color: NSColor(white: 0.75, alpha: 1),
                     x: regionStart, y: 1, maxWidth: abs(regionEnd - regionStart) - 8, mono: true)
        }
    }

    private func drawCenterButton(id: String, title: String, fill: NSColor, x: CGFloat, width: CGFloat, holdable: Bool = false) {
        let r = NSRect(x: x, y: 2, width: width, height: 26)
        let pressedHere = pressed == .center(id)
        (pressedHere ? fill.blended(withFraction: 0.25, of: .white) ?? fill : fill).setFill()
        NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill()
        if holdable, pressedHere, !holdFired {
            let need = id == "always" ? cfg.alwaysAllowHoldSeconds : cfg.holdSeconds
            let p = min(1, Double(clawd.t - pressT) / need)
            NSColor.white.withAlphaComponent(0.28).setFill()
            NSRect(x: r.minX, y: r.minY, width: r.width * CGFloat(p), height: r.height).fill()
        }
        drawText(title, size: 12, weight: .semibold, color: .white,
                 x: r.midX, y: (30 - 14) / 2, alignRight: false, maxWidth: width - 6)
        // zentrieren: drawText links; manuell mittig
        let font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        let a = NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: NSColor.white])
        let tw = a.size().width
        a.draw(at: NSPoint(x: r.midX - tw / 2, y: (30 - a.size().height) / 2))
        targets.append((r, .center(id)))
    }

    private func drawSessionPicker(regionStart: CGFloat, regionEnd: CGFloat) -> Bool {
        let dir: CGFloat = regionEnd >= regionStart ? 1 : -1
        var x = regionStart
        var shown = 0
        for (i, s) in sessions.enumerated() {
            let mark = s.state == .approval ? "!" : (s.subagentCount > 0 ? "✦" : "·")
            let title = "\(mark) \(s.project)"
            let a = NSAttributedString(string: title, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white])
            let bw = max(52, min(120, a.size().width + 18))
            let slot = dir > 0 ? x : x - bw
            if dir > 0 ? slot + bw > regionEnd : slot < regionEnd { break }
            x = dir > 0 ? slot + bw + 6 : slot - 6
            let r = NSRect(x: slot, y: 2, width: bw, height: 26)
            let active = session?.id == s.id
            let fill: NSColor = s.state == .approval
                ? NSColor(srgbRed: 0.45, green: 0.32, blue: 0.08, alpha: 1)
                : (active ? NSColor(white: 0.38, alpha: 1) : NSColor(white: 0.22, alpha: 1))
            (pressed == .session(i) ? fill.blended(withFraction: 0.2, of: .white) ?? fill : fill).setFill()
            NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill()
            a.draw(at: NSPoint(x: r.midX - a.size().width / 2, y: (30 - a.size().height) / 2))
            targets.append((r, .session(i)))
            shown += 1
        }
        return shown > 0
    }

    private func drawHearts() {
        for h in hearts {
            let a = max(0, 1 - h.age / h.life)
            NSColor(srgbRed: 1, green: 0.35, blue: 0.45, alpha: a).setFill()
            let s: CGFloat = 3 + 2 * a
            // einfaches Pixel-Herz (zwei Quadrate + Raute)
            NSRect(x: h.x, y: h.y + s * 0.35, width: s * 0.45, height: s * 0.45).fill()
            NSRect(x: h.x + s * 0.55, y: h.y + s * 0.35, width: s * 0.45, height: s * 0.45).fill()
            let path = NSBezierPath()
            path.move(to: NSPoint(x: h.x + s * 0.5, y: h.y))
            path.line(to: NSPoint(x: h.x + s, y: h.y + s * 0.45))
            path.line(to: NSPoint(x: h.x + s * 0.5, y: h.y + s * 0.9))
            path.line(to: NSPoint(x: h.x, y: h.y + s * 0.45))
            path.close()
            path.fill()
        }
    }

    private func spawnHeart(at p: NSPoint) {
        guard hearts.count < 12 else { return }
        hearts.append(Heart(x: p.x + CGFloat.random(in: -6...6),
                            y: p.y + 4,
                            age: 0, life: CGFloat.random(in: 0.7...1.2),
                            drift: CGFloat.random(in: -8...8)))
    }

    private func trackPet(at p: NSPoint) {
        guard let last = petLast else { petLast = p; return }
        let dx = p.x - last.x
        let dy = p.y - last.y
        let dist = hypot(dx, dy)
        guard dist > 1.5 else { return }
        petPath += dist
        if abs(dx) > abs(dy) {
            let dir: CGFloat = dx >= 0 ? 1 : -1
            if petDir != 0, dir != petDir { petReversals += 1 }
            petDir = dir
        }
        petLast = p
        didPet = true
        // Langsames Streicheln → Herzen; schnelles Hin und Her → Kitzeln
        let speed = dist  // pt seit letztem Move (bei ~60 Hz grob)
        if petReversals >= 3, petPath > 40 {
            clawd.giggle(0.7)
            clawd.vx += (petDir >= 0 ? 40 : -40)
            petReversals = 0
            petPath = 0
        } else if speed < 12, petPath > 8 {
            clawd.petEyes(1.1)
            spawnHeart(at: NSPoint(x: clawdCenterX, y: 18))
            petPath = max(0, petPath - 14)
        }
    }

    /// Zeichnet die herausgeflogenen Shortcuts. Gibt true zurück, wenn welche zu sehen sind.
    private func drawShortcuts(regionStart: CGFloat, regionEnd: CGFloat, t: CGFloat) -> Bool {
        let all = cfg.slashButtons
        let dir: CGFloat = regionEnd >= regionStart ? 1 : -1
        let collapsing = t - collapseT < 0.25 && collapsedCount > 0
        let count = expandLevel > 0 ? min(expandLevel * groupSize, all.count) : (collapsing ? min(collapsedCount, all.count) : 0)
        guard count > 0 else { visibleSlashCount = 0; return false }

        var x = regionStart
        var shown = 0
        for i in 0..<count {
            let title = NSAttributedString(string: all[i].title, attributes: [
                .font: NSFont.systemFont(ofSize: 14, weight: .regular), .foregroundColor: NSColor.white])
            let bw = max(56, title.size().width + 28)
            let slot = dir > 0 ? x : x - bw
            if dir > 0 ? slot + bw > regionEnd : slot < regionEnd { break }   // kein Platz mehr
            x = dir > 0 ? slot + bw + 8 : slot - 8
            shown += 1

            // Flug: aus Clawd heraus zum Platz, beim Zuklappen zurück
            var p: CGFloat
            if collapsing { p = 1 - min(1, (t - collapseT) / 0.25) }
            else { p = max(0, min(1, (t - (appearT[i] ?? t)) / 0.35)) }
            let e = collapsing ? p * p : easeOutBack(p)
            let fromX = clawdCenterX - bw / 2
            let cx = fromX + (slot - fromX) * e
            let scale = 0.4 + 0.6 * min(1, max(0, e))
            let r = NSRect(x: cx + bw * (1 - scale) / 2, y: 15 - 15 * scale, width: bw * scale, height: 30 * scale)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current?.cgContext.setAlpha(min(1, max(0, p * 1.4)))
            (pressed == .slash(i) ? NSColor(white: 0.45, alpha: 1) : NSColor(white: 0.23, alpha: 1)).setFill()
            NSBezierPath(roundedRect: r, xRadius: 6 * scale, yRadius: 6 * scale).fill()
            if scale > 0.75 { title.draw(at: NSPoint(x: r.midX - title.size().width / 2, y: (30 - title.size().height) / 2)) }
            NSGraphicsContext.restoreGraphicsState()
            if !collapsing && p >= 1 { targets.append((NSRect(x: slot, y: 0, width: bw, height: 30), .slash(i))) }
        }
        visibleSlashCount = shown
        return true
    }

    // MARK: Fressen

    /// Taste als Bild, so wie sie gerade aussieht
    private func buttonImage(_ title: String, size: NSSize) -> NSImage {
        NSImage(size: size, flipped: false) { r in
            NSColor(white: 0.45, alpha: 1).setFill()
            NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill()
            let a = NSAttributedString(string: title, attributes: [
                .font: NSFont.systemFont(ofSize: 14, weight: .regular), .foregroundColor: NSColor.white])
            a.draw(at: NSPoint(x: r.midX - a.size().width / 2, y: (r.height - a.size().height) / 2))
            return true
        }
    }

    /// Bild in grobe Blöcke rechnen (block in pt); liefert Bitmap mit 1 Pixel je Block
    private func mosaic(_ img: NSImage, size: NSSize, block: CGFloat) -> NSBitmapImageRep? {
        let w = max(1, Int((size.width / block).rounded())), h = max(1, Int((size.height / block).rounded()))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        img.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private func startEat(_ i: Int, rect: NSRect) {
        guard i < cfg.slashButtons.count else { return }
        let t = clawd.t
        let title = cfg.slashButtons[i].title
        let size = rect.size
        let crisp = buttonImage(title, size: size)
        // Stufen: immer gröber (in Gerätepixeln 3, 4, 6)
        let blocks: [CGFloat] = [1.5, 2, 3]
        var mosaics: [NSImage] = []
        var last: NSBitmapImageRep?
        for b in blocks {
            guard let rep = mosaic(crisp, size: size, block: b) else { continue }
            let im = NSImage(size: size); im.addRepresentation(rep); mosaics.append(im); last = rep
        }
        var bits: [Bit] = []
        if let rep = last {
            let blk = blocks.last!
            let maxD = max(1, abs(rect.midX - mouth.x) + rect.width / 2)
            for py in 0..<rep.pixelsHigh { for px in 0..<rep.pixelsWide {
                guard let c = rep.colorAt(x: px, y: py), c.alphaComponent > 0.3 else { continue }
                let x0 = rect.minX + CGFloat(px) * blk
                let y0 = rect.minY + CGFloat(rep.pixelsHigh - 1 - py) * blk
                // Nahe Pixel zuerst (wie eingesaugt), etwas Zufall gegen den Gleichschritt
                let d = abs(x0 - mouth.x) / maxD
                bits.append(Bit(x0: x0, y0: y0, color: c, delay: d * 0.16 + CGFloat.random(in: 0...0.07),
                                arc: CGFloat.random(in: 4...12)))
            } }
        }
        guard !mosaics.isEmpty else { return }
        eat = Eat(index: i, t0: t, rect: rect, block: blocks.last!, bits: bits, mosaics: mosaics, crisp: crisp)
        // Taste ist weg und fliegt nachher neu aus Clawd heraus
        appearT[i] = t + Self.eatPixelate + Self.eatFly + 0.55
        lastTouch = t
        // Clawd beugt sich zur Taste und macht den Mund auf
        clawd.stiffness = 170; clawd.damping = 14
        clawd.tx = (rect.midX > mouth.x ? 1 : -1) * 5
        clawd.chomp(Self.eatPixelate + Self.eatFly + 0.2)
        if cfg.sounds, let snd = NSSound(named: "Pop") {
            snd.volume = 0.25
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(Self.eatPixelate + 0.25)) { snd.play() }
        }
    }

    private func drawEat(t: CGFloat) {
        guard let e = eat else { return }
        let dt = t - e.t0
        let ctx = NSGraphicsContext.current
        ctx?.imageInterpolation = .none
        if dt < Self.eatPixelate {
            // 1) Verpixeln: scharf -> grob, Taste wird dabei leicht größer
            let stage = Int(dt / Self.eatPixelate * CGFloat(e.mosaics.count + 1))
            let img = stage == 0 ? e.crisp : e.mosaics[min(stage - 1, e.mosaics.count - 1)]
            let grow = 1 + 0.06 * sin(dt / Self.eatPixelate * .pi)
            let r = e.rect.insetBy(dx: -e.rect.width * (grow - 1) / 2, dy: 0)
            img.draw(in: r)
            return
        }
        // 2) Pixel fliegen im Bogen in Clawds Mund und werden orange
        let ft = dt - Self.eatPixelate
        let target = mouth
        for b in e.bits {
            let p = max(0, min(1, (ft - b.delay) / (Self.eatFly - 0.12)))
            if p >= 1 { continue }
            let q = p * p * (3 - 2 * p) * 0.35 + p * p * 0.65         // erst zögerlich, dann schnell hinein
            let cx = (b.x0 + target.x) / 2, cy = min(28, max(b.y0, target.y) + b.arc)
            let x = (1 - q) * (1 - q) * b.x0 + 2 * (1 - q) * q * cx + q * q * target.x
            let y = (1 - q) * (1 - q) * b.y0 + 2 * (1 - q) * q * cy + q * q * target.y
            let size = e.block * (1 - 0.55 * q)
            let col = b.color.blended(withFraction: min(1, q * 1.3), of: clawdOrange) ?? b.color
            col.withAlphaComponent(p > 0.85 ? (1 - p) / 0.15 : 1).setFill()
            // Auf Gerätepixel einrasten, damit es pixelig bleibt
            NSRect(x: (x * 2).rounded() / 2, y: (y * 2).rounded() / 2, width: size, height: size).fill()
        }
        // kleiner Lichtschein am Mund, solange etwas ankommt
        if ft < Self.eatFly + 0.1 {
            clawdOrange.withAlphaComponent(0.25).setFill()
            NSBezierPath(ovalIn: NSRect(x: target.x - 6, y: target.y - 5, width: 12, height: 10)).fill()
        }
    }

    private func easeOutBack(_ p: CGFloat) -> CGFloat {
        let c1: CGFloat = 1.4, c3 = c1 + 1
        return 1 + c3 * pow(p - 1, 3) + c1 * pow(p - 1, 2)
    }

    private var lastSliderItem: StripItem?

    private func drawStripIcon(_ it: StripItem, in r: NSRect) {
        switch it {
        case .siri:
            SiriOrbView.drawOrb(in: NSRect(x: r.midX - 13, y: r.midY - 13, width: 26, height: 26))
        case .brightness: drawSymbol("sun.max.fill", in: r)
        case .volume: drawSymbol(hwVolume < 0.01 || hwMuted ? "speaker.fill" : hwVolume < 0.5 ? "speaker.wave.1.fill" : "speaker.wave.2.fill", in: r)
        case .mute: drawSymbol(hwMuted ? "speaker.slash.fill" : "speaker.slash", in: r, color: hwMuted ? NSColor.systemRed : .white)
        }
    }

    private func drawSymbol(_ name: String, in r: NSRect, color: NSColor = .white, size: CGFloat = 20, palette: [NSColor]? = nil) {
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: .regular).applying(.init(paletteColors: palette ?? [color]))) else { return }
        let s = img.size
        img.draw(in: NSRect(x: r.midX - s.width / 2, y: r.midY - s.height / 2, width: s.width, height: s.height))
    }

    /// Regler wie in macOS: [⊗] [leise] [━━━━●───] [laut]
    private func drawExpandedSlider(_ item: StripItem, in r0: NSRect) {
        let value = CGFloat(item == .brightness ? hwBrightness : hwVolume)
        let close = NSRect(x: r0.minX, y: 0, width: 44, height: 30)
        if pressed == .closeSlider {
            NSColor(white: 0.42, alpha: 1).setFill()
            NSBezierPath(roundedRect: close.insetBy(dx: 1, dy: 0), xRadius: 6, yRadius: 6).fill()
        }
        drawSymbol("xmark.circle.fill", in: close, size: 20, palette: [NSColor(white: 0.12, alpha: 1), NSColor(white: 0.72, alpha: 1)])
        targets.append((close, .closeSlider))
        let lo = item == .brightness ? "sun.min.fill" : "speaker.fill"
        let hi = item == .brightness ? "sun.max.fill" : "speaker.wave.3.fill"
        drawSymbol(lo, in: NSRect(x: close.maxX, y: 0, width: 30, height: 30), size: 16)
        drawSymbol(hi, in: NSRect(x: r0.maxX - 40, y: 0, width: 36, height: 30), size: 18)
        let track = NSRect(x: close.maxX + 36, y: 13, width: max(40, r0.maxX - 46 - (close.maxX + 36)), height: 4)
        sliderRect = NSRect(x: track.minX - 14, y: 0, width: track.width + 28, height: 30)
        NSColor(white: 0.38, alpha: 1).setFill(); NSBezierPath(roundedRect: track, xRadius: 2, yRadius: 2).fill()
        NSColor.white.setFill()
        NSBezierPath(roundedRect: NSRect(x: track.minX, y: track.minY, width: track.width * value, height: 4), xRadius: 2, yRadius: 2).fill()
        let knob = NSRect(x: track.minX + track.width * value - 11, y: 4, width: 22, height: 22)
        NSColor(white: 0.95, alpha: 1).setFill(); NSBezierPath(ovalIn: knob).fill()
        targets.insert((sliderRect, .slider), at: 0)
    }

    private func infoLine(_ s: Session) -> String {
        var parts: [String] = [s.displayName]
        if cfg.showTool, s.state == .tool, let t = s.toolLine { parts.append(t) }
        else if s.state != .idle { parts.append(s.state.name) }
        if cfg.showRuntime, let st = s.taskStarted, s.state != .idle, s.state != .done {
            let sec = Int(Date().timeIntervalSince(st))
            parts.append(String(format: "%d:%02d", sec / 60, sec % 60))
        }
        return parts.joined(separator: "  ·  ")
    }

    private func drawText(_ s: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, x: CGFloat,
                          y: CGFloat? = nil, alignRight: Bool = false, maxWidth: CGFloat = 600, mono: Bool = false) {
        let font = mono ? NSFont.monospacedSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
        let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail
        let a = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
        let w = max(0, min(maxWidth, a.size().width + 2))
        let h = a.size().height
        let rx = alignRight ? x - w : x
        a.draw(with: NSRect(x: rx, y: y ?? (30 - h) / 2, width: w, height: h), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    // MARK: Berührungen

    private func target(at p: NSPoint) -> Target? { targets.first { $0.0.contains(p) }?.1 }

    private func setSlider(_ item: StripItem, _ v: Float) {
        let v = min(1, max(0, v))
        if item == .brightness {
            guard hwBrightnessOK else { return }
            Hardware.brightness = v; hwBrightness = v
        } else {
            guard hwVolumeOK else { return }
            Hardware.volume = v; hwVolume = v; if v > 0 { hwMuted = false }
        }
    }
    private func sliderValue(at x: CGFloat) -> Float {
        let track = sliderRect.insetBy(dx: 14, dy: 0)
        return Float((x - track.minX) / max(1, track.width))
    }

    private func began(at p: NSPoint) {
        let t = clawd.t
        lastTouch = t
        pressed = target(at: p); pressT = t; holdFired = false
        if pressed == .slider, let item = expanded {
            slideItem = item; slideAbsolute = true; setSlider(item, sliderValue(at: p.x))
        } else if case .strip(let it) = pressed, it == .brightness || it == .volume {
            slideItem = it; lastSliderItem = it; slideAbsolute = false; slideMoved = false
            slideStartX = p.x; slideStartValue = it == .brightness ? hwBrightness : hwVolume
        }
    }

    private func moved(to p: NSPoint) {
        guard let item = slideItem else { return }
        if slideAbsolute { setSlider(item, sliderValue(at: p.x)); return }
        let dx = p.x - slideStartX
        if abs(dx) > 4, !slideMoved { slideMoved = true; expanded = item }   // Halten und Wischen zeigt den Regler wie in macOS
        if slideMoved { setSlider(item, slideStartValue + Float(dx / 260)) }
    }

    private func ended(at p: NSPoint) {
        let t = clawd.t
        lastTouch = t
        defer { pressed = nil }
        if let item = slideItem {
            // Antippen ohne Wischen öffnet den Regler; er bleibt offen, bis ⊗ oder 6 s Ruhe
            if !slideAbsolute && !slideMoved { expanded = item }
            lastSliderItem = item
            slideItem = nil
            return
        }
        let hit = target(at: p)
        guard let hit, hit == pressed else { return }
        switch hit {
        case .clawd: tapClawd()
        case .slash(let i):
            guard i < cfg.slashButtons.count else { break }
            let b = cfg.slashButtons[i]
            if let r = targets.first(where: { $0.1 == .slash(i) })?.0 { startEat(i, rect: r) }
            DispatchQueue.main.asyncAfter(deadline: .now() + eatSendDelay) { [weak self] in self?.onSlash?(b) }
        case .strip(.mute): Hardware.muted.toggle(); hwMuted = Hardware.muted
        case .strip(.siri): if !holdFired { SiriButton.open() }
        case .closeSlider: expanded = nil
        case .strip, .slider, .center, .session: break
        }
    }

    override func touchesBegan(with event: NSEvent) {
        guard kind != .preview, let t = event.touches(matching: .began, in: self).first else { return }
        began(at: t.location(in: self))
    }
    override func touchesMoved(with event: NSEvent) {
        guard let t = event.touches(matching: .moved, in: self).first else { return }
        moved(to: t.location(in: self))
    }
    override func touchesEnded(with event: NSEvent) {
        guard let t = event.touches(matching: .ended, in: self).first else { return }
        ended(at: t.location(in: self))
    }
    override func touchesCancelled(with event: NSEvent) { pressed = nil; slideItem = nil }

    // Maus in der Vorschau (Einstellungsfenster, Menü-Panel): Clawd antippen klappt Shortcuts auf
    override func mouseDown(with event: NSEvent) {
        guard kind == .preview else { return }
        let p = convert(event.locationInWindow, from: nil)
        if target(at: p) == .clawd { tapClawd() } else { clawd.squint(0.5); clawd.hop() }
    }
}
