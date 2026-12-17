// Das Spielfeld: Die ganze Leiste ist eine einzige, selbst gezeichnete Fläche.
// Nur so können Dinge quer über die Leiste fliegen (Shortcuts kommen aus Clawd heraus).
// Dieselbe Klasse zeichnet den Control-Strip-Eintrag (compact) und die Vorschau im Einstellungsfenster.
//
// Aufbau der Leiste (Clawd links):
//   [Clawd][ Text  oder  Shortcuts, die aus Clawd herausfliegen ][Mini-Strip: Siri · Helligkeit · Lautstärke · Stumm]
// Der Mini-Strip ersetzt den Control Strip, wenn ClaudeTouch die ganze Breite nutzt (dann kein ✕ von macOS).

import AppKit

/// Gemeinsamer ~60-Hz-Takt für alle Spielfelder (echte Δt, damit Dropped Frames nicht ruckeln)
final class Clock {
    static let shared = Clock()
    private var views = NSHashTable<Playfield>.weakObjects()
    private var timer: Timer?
    private var lastMediaTime: CFTimeInterval = 0
    func add(_ v: Playfield) {
        views.add(v)
        if timer == nil {
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                guard let self else { return }
                let now = ProcessInfo.processInfo.systemUptime
                let raw = self.lastMediaTime > 0 ? now - self.lastMediaTime : 1.0 / 60
                self.lastMediaTime = now
                // Cap: ein Frame max. 50 ms (vermeidet Sprünge nach Sleep), min. halb 60 Hz
                let dt = CGFloat(min(0.05, max(1.0 / 120, raw)))
                self.views.allObjects.forEach { $0.tick(dt: dt) }
            }
            t.tolerance = 1.0 / 180
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }
}

final class Playfield: NSView {
    enum Kind { case bar, compact, preview }
    enum Mode: Equatable { case idle, request, welcome(String) }
    enum StripItem: Equatable { case siri, brightness, volume, mute }
    /// Chips statt Idle-Chrome / Shortcuts (Sessions · Modelle · Modi)
    enum Picker: Equatable { case none, sessions, models, modes }

    /// Feste Reihenfolge für /model-Chips (Config kann erweitern)
    static let defaultModels: [(id: String, label: String)] = [
        ("haiku", "Haiku"), ("sonnet", "Sonnet"), ("opus", "Opus"),
    ]

    /// Anzeigename Haiku/Sonnet/Opus (nie rohe API-IDs in der UI)
    static func modelLabel(for raw: String?, choices: [(id: String, label: String)] = defaultModels) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        let lower = raw.lowercased()
        let pool = choices.isEmpty ? defaultModels : choices
        if let hit = pool.first(where: { lower.contains($0.id) }) { return hit.label }
        if let hit = defaultModels.first(where: { lower.contains($0.id) }) { return hit.label }
        let seps = CharacterSet(charactersIn: " -/_")
        let token = raw.components(separatedBy: seps).last(where: { !$0.isEmpty }) ?? raw
        guard let first = token.first else { return raw }
        return String(first).uppercased() + token.dropFirst().lowercased()
    }
    /// Claude-Code-Zyklus für Shift+Tab (Reihenfolge = Tasten-Reihenfolge)
    static let modeCycle: [(id: String, labelDE: String, labelEN: String)] = [
        ("default", "Default", "Default"),
        ("plan", "Plan", "Plan"),
        ("acceptEdits", "Edits", "Edits"),
        ("auto", "Auto", "Auto"),
    ]

    let kind: Kind
    let clawd = Clawd()
    var cfg = Config() { didSet { applyConfig() } }
    var mode: Mode = .idle { didSet { if mode != oldValue { modeChanged(oldValue) } } }
    var session: Session? {
        didSet { clawd.subagentCount = session?.subagentCount ?? 0 }
    }
    /// Alle Sessions für die Touch-Bar-Liste (P3)
    var sessions: [Session] = []
    var sessionCount = 0 {
        didSet {
            guard sessionCount != oldValue else { return }
            clawd.badge = sessionCount
            if sessionCount > oldValue && oldValue > 0 { clawd.badgePop = 1; clawd.glow = 1 }
            needsDisplay = true
        }
    }
    /// L: wie viele Sessions gerade brauchen dich
    var needsYouCount = 0
    /// Eigenen Mini-Strip rechts zeichnen (nur wenn die Leiste die ganze Breite hat)
    var showStrip = false
    /// Aktiver Chip-Picker (höchstens einer)
    private(set) var picker: Picker = .none
    /// Abwärtskompatibel für BarController-Logs
    var pickingSessions: Bool { picker == .sessions }
    /// Modelle auf der Leiste (ggf. aus Config)
    var modelChoices: [(id: String, label: String)] = Playfield.defaultModels
    /// I/N: Optimistic-UI bis Hook/Statusline nachzieht (nicht sofort überschreiben)
    var optimisticMode: String? {
        didSet { if optimisticMode != nil { optimisticModeUntil = clawd.t + 4 } }
    }
    var optimisticModel: String? {
        didSet { if optimisticModel != nil { optimisticModelUntil = clawd.t + 8 } }
    }
    private var optimisticModeUntil: CGFloat = -1
    private var optimisticModelUntil: CGFloat = -1

    static func normalizeMode(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        switch raw.lowercased() {
        case "default", "manual": return "default"
        case "plan": return "plan"
        case "acceptedits", "accept_edits", "accept-edits": return "acceptEdits"
        case "auto": return "auto"
        default: return raw
        }
    }

    /// Anzeigbarer Modus: frische Optimistic-UI, sonst Session/Statusline
    func resolvedMode() -> String {
        if let opt = Self.normalizeMode(optimisticMode), clawd.t <= optimisticModeUntil {
            return opt
        }
        return Self.normalizeMode(session?.permissionMode)
            ?? Self.normalizeMode(optimisticMode)
            ?? "default"
    }

    /// Anzeigbares Modell: frische Optimistic-UI, sonst Session/Statusline
    func resolvedModelId(fallback: String? = nil) -> String? {
        if let opt = optimisticModel, clawd.t <= optimisticModelUntil {
            return opt.lowercased()
        }
        if let m = session?.model, !m.isEmpty { return m.lowercased() }
        return optimisticModel?.lowercased() ?? fallback?.lowercased()
    }

    /// Session-Werte übernehmen; Mode nach kurzer Grace an Statusline koppeln
    func syncOptimistic(mode: String?, model: String?) {
        if let mode, let normalized = Self.normalizeMode(mode) {
            let opt = Self.normalizeMode(optimisticMode)
            let graceOver = clawd.t > optimisticModeUntil
            if opt == nil || opt == normalized || graceOver {
                // didSet setzt Timeout neu — nur schreiben wenn nötig
                if optimisticMode != normalized {
                    optimisticMode = normalized
                } else if graceOver {
                    optimisticModeUntil = clawd.t  // sofort soft-synced
                }
            }
        }
        if let model {
            let opt = optimisticModel?.lowercased()
            if opt == nil || model.lowercased().contains(opt!) || clawd.t > optimisticModelUntil {
                optimisticModel = model
            }
        }
    }

    // Rückmeldungen an den Controller
    var onClawdTap: (() -> Void)?
    var onSlash: ((SlashButton) -> Void)?
    /// Freigabe: "approve", "deny", "always"
    var onCenter: ((String) -> Void)?
    var onSelectSession: ((Session) -> Void)?
    /// I: Modus gewählt (id aus modeCycle)
    var onSelectMode: ((String) -> Void)?
    /// G: Kontext-Balken tippen → /compact
    var onContextTap: (() -> Void)?
    /// N: über /model wischen (−1 / +1)
    var onModelSwipe: ((Int) -> Void)?
    /// N: Modell-Chip gewählt (haiku/sonnet/opus)
    var onSelectModel: ((String) -> Void)?

    // Treffer-Flächen, werden beim Zeichnen bestimmt
    private enum Target: Equatable {
        case clawd, slash(Int), strip(StripItem), slider, closeSlider
        case center(String), session(Int), mode, context
        case modelChip(Int), modeChip(Int)
    }
    private var targets: [(NSRect, Target)] = []
    private var pressed: Target?
    private var pressT: CGFloat = 0
    private var holdFired = false
    private var welcomeStart: CGFloat = 0
    private var left: Bool { cfg.mascotSide != "right" }
    // N: Wisch auf /model
    private var modelSwipeIndex: Int?
    private var modelSwipeStartX: CGFloat = 0
    private var modelSwipeMoved = false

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
    static let eatPixelate: CGFloat = 0.22     // so lange wird die Taste gröber
    static let eatFly: CGFloat = 0.48          // so lange fliegt ein Pixel
    var eatSendDelay: Double { 0.55 }          // erst nach Pixel-Flug abschicken

    private var flashText: String?
    private var flashUntil: CGFloat = -1
    /// N: Chip-/Button-FX während Modellwechsel (siehe Clawd.modelSwitchDuration)
    private var modelFxId: String?
    private var modelFxUntil: CGFloat = -1
    /// Picker erst nach FX (+ kurze Nachlaufzeit) schließen, damit Chip-Burst sichtbar bleibt
    private var pendingCloseModels = false
    private var modelFxCloseAt: CGFloat = -1
    /// Residual-Flash erst nach Modell-FX (sonst verdeckt gelber Text den Burst)
    private static let modelFxFlashTail: CGFloat = 2.6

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
            // Schwerer Einschub: mehr Masse, dann Arbeitsfeder + Landungs-Squash
            clawd.stiffness = 22; clawd.damping = 11
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
                guard let self, case .welcome = self.mode else { return }
                self.clawd.stiffness = Clawd.workStiffness
                self.clawd.damping = Clawd.workDamping
                self.clawd.hop(5); self.clawd.squint(0.9); self.clawd.wave(1.6)
                self.welcomeStart = self.clawd.t
            }
        case .request: collapse(animated: true); closePickers(); clawd.returnHome()
        case .idle: break
        }
    }

    func tick(dt: CGFloat) {
        clawd.step(dt: dt)
        let t = clawd.t
        var hwDirty = false
        // Nur wenn Mini-Strip sichtbar und View an ein Fenster gehängt ist
        if showStrip, window != nil, t - hwReadT > 0.3 || hwReadT < 0 {
            hwReadT = t
            let bOK = Hardware.brightnessAvailable
            let vOK = Hardware.volumeAvailable
            let b = bOK ? Hardware.brightness : hwBrightness
            let v = vOK ? Hardware.volume : hwVolume
            let m = vOK ? Hardware.muted : hwMuted
            hwDirty = bOK != hwBrightnessOK || vOK != hwVolumeOK
                || (bOK && abs(b - hwBrightness) > 0.002)
                || (vOK && (abs(v - hwVolume) > 0.002 || m != hwMuted))
            hwBrightnessOK = bOK; hwVolumeOK = vOK
            if bOK { hwBrightness = b }
            if vOK { hwVolume = v; hwMuted = m }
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
        // Regler auf- und zuklappen (0,2 s); nach 6 s ohne Berührung schließt er wie in macOS
        if expanded != nil, slideItem == nil, t - lastTouch > 6 { expanded = nil }
        let goal: CGFloat = expanded != nil ? 1 : 0
        let expandWasMoving = abs(goal - expandProgress) >= 0.002
        expandProgress += (goal - expandProgress) * min(1, dt * 14)
        if abs(goal - expandProgress) < 0.002 { expandProgress = goal }
        if let e = eat, t - e.t0 > Self.eatPixelate + Self.eatFly + 0.28 {
            eat = nil
            clawd.returnHome(); clawd.hop(3); clawd.squint(0.5); clawd.glow = 0.8
        }
        // Shortcuts / Chip-Picker klappen nach 8 s ohne Berührung von selbst zu
        // Modell-FX: Picker offen lassen (sonst bricht Chip-Burst ab)
        if expandLevel > 0, t - lastTouch > 8 { collapse(animated: true) }
        if picker != .none, t - lastTouch > 8, !modelFxActive, modelFxCloseAt < 0 {
            closePickers()
        }
        // FX-Ende: Picker noch kurz offen (Flash erst danach), sonst bricht der Burst ab
        if modelFxId != nil, t >= modelFxUntil, modelFxCloseAt < 0 {
            if pendingCloseModels {
                modelFxCloseAt = t + 0.22
            } else {
                modelFxId = nil
            }
        }
        if modelFxCloseAt >= 0, t >= modelFxCloseAt {
            modelFxCloseAt = -1
            pendingCloseModels = false
            modelFxId = nil
            if picker == .models { picker = .none }
        }
        // Nur neuzeichnen wenn sich etwas Sichtbares ändert (Akku: kein Blind-60-Hz im Idle)
        let uiActive = eat != nil || expandLevel > 0 || picker != .none || pressed != nil
            || expandWasMoving || mode != .idle
            || (flashText != nil && t < flashUntil)
            || modelFxId != nil || modelFxCloseAt >= 0
            || !appearT.isEmpty
        if clawd.visuallyActive || uiActive || hwDirty {
            needsDisplay = true
        }
    }

    // MARK: Shortcuts auf- und zuklappen

    private var groupCount: Int { (cfg.slashButtons.count + groupSize - 1) / groupSize }

    private func tapClawd() {
        clawd.squint(0.5); clawd.hop()
        lastTouch = clawd.t
        // Während Freigabe: nur bei slashDuringRequest Shortcuts aufklappen
        if mode == .request {
            guard cfg.slashDuringRequest else { onClawdTap?(); return }
            if expandLevel > 0 {
                collapse(animated: true)
            } else {
                expandLevel = 1
                let upTo = min(groupSize, cfg.slashButtons.count)
                for i in 0..<upTo where appearT[i] == nil { appearT[i] = clawd.t + CGFloat(i % groupSize) * 0.06 }
                needsDisplay = true
            }
            onClawdTap?()
            return
        }
        guard mode == .idle else { onClawdTap?(); return }

        // Offener Chip-Picker: erst schließen
        if picker != .none {
            closePickers()
            onClawdTap?()
            return
        }
        // Mehrere Sessions: erst Liste, dann Shortcuts
        if sessions.count > 1, expandLevel == 0 {
            openPicker(.sessions)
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
            closePickers()
            let upTo = min(expandLevel * groupSize, cfg.slashButtons.count)
            for i in 0..<upTo where appearT[i] == nil { appearT[i] = clawd.t + CGFloat(i % groupSize) * 0.06 }
            clawd.wave(0.6)
        }
        onClawdTap?()
    }

    func closeSessionPicker() { if picker == .sessions { picker = .none; needsDisplay = true } }
    func closePickers() {
        pendingCloseModels = false
        modelFxCloseAt = -1
        picker = .none
        needsDisplay = true
    }

    /// Modell-Chip gewählt: Picker offen lassen bis Rollenwechsel-FX zu Ende ist
    func closeModelPickerAfterFx() {
        guard picker == .models else { return }
        // modelFxId zählt auch in der Nachlauf-Phase vor dem Schließen
        if modelFxActive || modelFxId != nil || modelFxCloseAt >= 0 {
            pendingCloseModels = true
        } else {
            picker = .none
        }
        needsDisplay = true
    }

    func openPicker(_ kind: Picker) {
        guard kind != .none else { picker = .none; needsDisplay = true; return }
        collapse(animated: false)
        pendingCloseModels = false
        modelFxCloseAt = -1
        picker = kind
        lastTouch = clawd.t
        needsDisplay = true
    }

    func openModelPicker() { openPicker(picker == .models ? .none : .models) }
    func openModePicker() { openPicker(picker == .modes ? .none : .modes) }

    /// Text neben Clawd zeigen (während Modell-FX: Residual erst danach, sonst verdeckt er Burst/Chips)
    func flash(_ text: String) {
        flashText = text
        if modelFxId != nil {
            flashUntil = modelFxUntil + Self.modelFxFlashTail
        } else {
            flashUntil = clawd.t + 4
        }
        clawd.squint(0.6)
        needsDisplay = true
    }

    /// N: Rollenwechsel — Clawd-Outfit + Chip/Button-Burst in Modellfarbe (auch wenn Picker schon zu)
    func playModelSwitch(to id: String) {
        let name = id.lowercased()
        let dur = Clawd.modelSwitchDuration
        modelFxId = name
        modelFxUntil = clawd.t + dur
        modelFxCloseAt = -1
        clawd.playModelSwitch(name)
        lastTouch = clawd.t
        // Flash-Text merken, Anzeige erst nach FX (showFlash prüft !modelFxActive)
        if let label = Self.modelLabel(for: name, choices: modelChoices) {
            flashText = L("Modell → \(label)", "Model → \(label)")
            flashUntil = clawd.t + dur + Self.modelFxFlashTail
        }
        needsDisplay = true
    }

    /// true während Outfit/Burst und kurzer Picker-Nachlaufzeit (Flash bleibt aus)
    private var modelFxActive: Bool {
        guard modelFxId != nil else { return false }
        if modelFxCloseAt >= 0 { return true }
        return clawd.t < modelFxUntil
    }

    private func modelAccent(for id: String) -> NSColor {
        Clawd.accent(for: Clawd.persona(forModelId: id))
    }

    private var modelFxAge: CGFloat {
        clawd.t - (modelFxUntil - Clawd.modelSwitchDuration)
    }

    /// Pixel-Funken um ein Chip-/Button-/Clawd-Rechteck (prozedural, ~60 Hz)
    private func drawModelBurst(around r: NSRect, accent: NSColor, age: CGFloat) {
        // Länger sichtbar: erst ab ~70 % der Dauer stark ausblenden
        let life = max(0, min(1, age / Clawd.modelSwitchDuration))
        let fade = life < 0.7 ? 1 : max(0, 1 - (life - 0.7) / 0.3)
        let n = 12
        for i in 0..<n {
            let ang = CGFloat(i) * (.pi * 2 / CGFloat(n)) + clawd.t * 5.5
            let rad = 4 + life * 20
            let twinkle = 0.6 + 0.4 * abs(sin(clawd.t * 9 + CGFloat(i) * 1.3))
            let alpha = fade * 0.85 * twinkle
            guard alpha > 0.08 else { continue }
            accent.withAlphaComponent(alpha).setFill()
            let sx = r.midX + cos(ang) * rad
            let sy = r.midY + sin(ang) * rad * 0.55
            let sz: CGFloat = life < 0.45 ? 3.5 : (life < 0.75 ? 2.5 : 2)
            NSRect(x: (sx * 2).rounded() / 2, y: (sy * 2).rounded() / 2, width: sz, height: sz).fill()
        }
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
        let clawdRect = NSRect(x: home + clawd.x - 2, y: baseY - 1, width: Clawd.width + 4, height: Clawd.height + 4)
        _ = clawd.draw(homeX: home, baseY: baseY)
        clawdCenterX = home + clawd.x + Clawd.width / 2
        mouth = NSPoint(x: clawdCenterX, y: baseY + clawd.hopY + 13)
        // Tap inkl. Traumblase zur Inhaltsseite (links: Pad rechts; rechts: Pad links)
        let dreamPad = clawd.dreamReserve
        let clawdTapPad: CGFloat = max(16, dreamPad)
        let tapX = left ? home - 4 : home - clawdTapPad
        let tapW = Clawd.width + clawdTapPad + (left ? 0 : 4)
        targets.append((NSRect(x: tapX, y: 0, width: tapW, height: 30), .clawd))
        // Burst immer um Clawd — sichtbar auch wenn Picker/`/model`-Taste schon weg sind
        if modelFxActive, let fx = modelFxId {
            drawModelBurst(around: clawdRect, accent: modelAccent(for: fx), age: modelFxAge)
        }

        // Bereich neben Clawd: Text, Shortcuts oder Regler.
        // Clawd spaziert bis zu wanderRange zum Text hin und lehnt sich höchstens an.
        // Traumblase: dreamReserve auch während Aufsteh-Fade (nicht nur usageLimited).
        let reach = clawd.wander && !clawd.usageLimited ? clawd.wanderRange : 0
        let regionStart = left ? home + Clawd.width + reach + 8 + dreamPad : home - 8 - reach - dreamPad
        let regionEnd = left ? contentRight : 4

        // Während Modell-FX: Chips / Shortcuts / Burst haben Vorrang vor Flash-Text
        let showFlash = flashText != nil && t < flashUntil && !modelFxActive
        if showFlash, let f = flashText {
            drawText(f, size: 13, weight: .semibold, color: NSColor.systemYellow, x: regionStart,
                     alignRight: !left, maxWidth: abs(regionEnd - regionStart) - 8)
        } else if case .welcome(let text) = mode {
            let n = min(text.count, max(0, Int((t - welcomeStart) * 20)))
            drawText(String(text.prefix(n)), size: 17, weight: .semibold, color: .white, x: regionStart, alignRight: !left)
        } else if mode == .idle {
            switch picker {
            case .sessions:
                _ = drawSessionPicker(regionStart: regionStart, regionEnd: regionEnd)
            case .models:
                _ = drawModelPicker(regionStart: regionStart, regionEnd: regionEnd)
            case .modes:
                _ = drawModePicker(regionStart: regionStart, regionEnd: regionEnd)
            case .none:
                let shortcutsShown = drawShortcuts(regionStart: regionStart, regionEnd: regionEnd, t: t)
                if !shortcutsShown, let s = session {
                    drawIdleChrome(s, regionStart: regionStart, regionEnd: regionEnd)
                }
            }
        }

        // Freigabe / Plan-Exit: Schilder ✓ / ✗ / Immer
        // slashDuringRequest: aufgeklappte Shortcuts ersetzen kurz die Schilder (Clawd tippen)
        if mode == .request, let s = session {
            if cfg.slashDuringRequest, expandLevel > 0 {
                _ = drawShortcuts(regionStart: regionStart, regionEnd: regionEnd, t: t)
            } else {
                drawApproval(s, contentRight: contentRight, regionStart: regionStart, regionEnd: regionEnd)
            }
        }
        // Zuletzt, damit die Pixel über allem fliegen
        if eat != nil { drawEat(t: t) }
    }

    /// Idle: Infotext + Modus-Chip (I) + Kontext-% (G)
    private func drawIdleChrome(_ s: Session, regionStart: CGFloat, regionEnd: CGFloat) {
        let dir: CGFloat = regionEnd >= regionStart ? 1 : -1
        var x = regionStart
        let modeName = Self.modeLabel(for: resolvedMode()) ?? s.modeLabel
        // Modus-Chip (Tipp öffnet Mode-Picker)
        let modeTitle = "⇄ " + modeName
        let modeAttr = NSAttributedString(string: modeTitle, attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.white])
        let modeW = max(52, modeAttr.size().width + 14)
        let modeSlot = dir > 0 ? x : x - modeW
        if dir > 0 ? modeSlot + modeW < regionEnd - 40 : modeSlot > regionEnd + 40 {
            let r = NSRect(x: modeSlot, y: 3, width: modeW, height: 24)
            let fill = NSColor(srgbRed: 0.18, green: 0.28, blue: 0.42, alpha: 1)
            (pressed == .mode ? fill.blended(withFraction: 0.2, of: .white) ?? fill : fill).setFill()
            NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill()
            modeAttr.draw(at: NSPoint(x: r.midX - modeAttr.size().width / 2, y: (30 - modeAttr.size().height) / 2))
            targets.append((r, .mode))
            x = dir > 0 ? r.maxX + 6 : r.minX - 6
        }
        // Kontext-Balken / Zahl
        let pct = s.contextPct
        let ctxW: CGFloat = 56
        let ctxSlot = dir > 0 ? x : x - ctxW
        if dir > 0 ? ctxSlot + ctxW < regionEnd - 20 : ctxSlot > regionEnd + 20 {
            let r = NSRect(x: ctxSlot, y: 3, width: ctxW, height: 24)
            let hot = (pct ?? 0) >= 75
            let fill = hot ? NSColor(srgbRed: 0.45, green: 0.22, blue: 0.08, alpha: 1)
                : NSColor(white: 0.22, alpha: 1)
            (pressed == .context ? fill.blended(withFraction: 0.2, of: .white) ?? fill : fill).setFill()
            NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill()
            // Füllstand
            if let p = pct {
                let bar = NSRect(x: r.minX + 4, y: r.minY + 4, width: (r.width - 8) * CGFloat(min(1, p / 100)), height: 4)
                (hot ? NSColor.systemOrange : NSColor(white: 0.55, alpha: 1)).setFill()
                NSBezierPath(roundedRect: bar, xRadius: 2, yRadius: 2).fill()
                let label = String(format: "%.0f%%", p)
                let a = NSAttributedString(string: label, attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium),
                    .foregroundColor: hot ? NSColor.systemOrange : NSColor(white: 0.85, alpha: 1)])
                a.draw(at: NSPoint(x: r.midX - a.size().width / 2, y: r.minY + 8))
            } else {
                let a = NSAttributedString(string: "—%", attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium),
                    .foregroundColor: NSColor(white: 0.5, alpha: 1)])
                a.draw(at: NSPoint(x: r.midX - a.size().width / 2, y: (30 - a.size().height) / 2))
            }
            targets.append((r, .context))
            x = dir > 0 ? r.maxX + 8 : r.minX - 8
        }
        // Rest: Infotext
        let maxW = abs(regionEnd - x) - 8
        guard maxW > 40 else { return }
        var line = infoLine(s)
        if let label = Self.modelLabel(for: resolvedModelId() ?? s.model, choices: modelChoices) {
            line += " · " + label
        }
        if s.subagentCount > 0 {
            let n = s.subagentCount
            line += " · " + L(n == 1 ? "1 Agent" : "\(n) Agenten", n == 1 ? "1 agent" : "\(n) agents")
        }
        if needsYouCount > 0 {
            line += " · " + L("braucht dich", "needs you")
        }
        drawText(line, size: 12, weight: .medium, color: NSColor(white: 0.8, alpha: 1), x: x,
                 alignRight: !left, maxWidth: maxW)
    }

    private func drawApproval(_ s: Session, contentRight: CGFloat, regionStart: CGFloat, regionEnd: CGFloat) {
        // K: Plan-Exit ohne „Immer“ (Regel speichern macht dort keinen Sinn)
        var buttons = cfg.centerButtons.isEmpty ? ["approve", "deny", "always"] : cfg.centerButtons.filter { $0 != "esc" }
        if s.planExit { buttons = buttons.filter { $0 != "always" } }
        if buttons.isEmpty { buttons = ["approve", "deny"] }
        let btnW: CGFloat = buttons.count >= 3 ? 78 : 84
        let gap: CGFloat = 8
        let totalW = CGFloat(buttons.count) * btnW + CGFloat(max(0, buttons.count - 1)) * gap
        var x = max(4, (contentRight - totalW) / 2)
        let info: String
        if s.planExit {
            info = L("Plan bereit", "Plan ready") + " · " + s.displayName
        } else if s.askUser {
            info = L("Frage", "Question") + " · " + s.displayName
        } else {
            info = (s.tool ?? L("Freigabe", "Approval")) + " · " + s.displayName
        }
        let infoMax = x - regionStart - 10
        if infoMax > 60 {
            drawText("⚠︎ " + info, size: 11, weight: .semibold, color: NSColor.systemYellow,
                     x: regionStart, maxWidth: infoMax)
        }
        for id in buttons {
            switch id {
            case "approve":
                let title = s.planExit
                    ? "✓ " + L("Starten", "Start")
                    : "✓ " + L("Erlauben", "Allow")
                drawCenterButton(id: "approve", title: title,
                                 fill: NSColor(srgbRed: 0.12, green: 0.42, blue: 0.22, alpha: 1),
                                 x: x, width: btnW, holdable: true)
            case "deny":
                let title = s.planExit
                    ? "✗ " + L("Überarbeiten", "Revise")
                    : "✗ " + L("Ablehnen", "Deny")
                drawCenterButton(id: "deny", title: title,
                                 fill: NSColor(srgbRed: 0.5, green: 0.14, blue: 0.14, alpha: 1),
                                 x: x, width: btnW)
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
        // Freigabe: Schilder sitzen fest (kein Float); Druck = hellere Fläche + Hold-Füllung
        (pressedHere ? fill.blended(withFraction: 0.22, of: .white) ?? fill : fill).setFill()
        NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5).fill()
        if holdable, pressedHere, !holdFired {
            let need = id == "always" ? cfg.alwaysAllowHoldSeconds : cfg.holdSeconds
            let raw = min(1, Double(clawd.t - pressT) / need)
            // Ease-in: Füllung wirkt „schwer“, springt nicht linear
            let p = raw * raw
            NSColor.white.withAlphaComponent(0.32).setFill()
            NSRect(x: r.minX, y: r.minY, width: r.width * CGFloat(p), height: r.height).fill()
            // Untere Kante als „Einrast“-Markierung
            NSColor.white.withAlphaComponent(0.5).setFill()
            NSRect(x: r.minX, y: r.minY, width: r.width * CGFloat(p), height: 2).fill()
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
            let mark = s.needsYou ? "!" : (s.subagentCount > 0 ? "✦" : "·")
            let title = "\(mark) \(s.displayName)"
            let a = NSAttributedString(string: title, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: s.needsYou ? .bold : .medium), .foregroundColor: NSColor.white])
            let bw = max(52, min(130, a.size().width + 18))
            let slot = dir > 0 ? x : x - bw
            if dir > 0 ? slot + bw > regionEnd : slot < regionEnd { break }
            x = dir > 0 ? slot + bw + 6 : slot - 6
            let r = NSRect(x: slot, y: 2, width: bw, height: 26)
            let active = session?.id == s.id
            let fill: NSColor = s.needsYou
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

    /// N: Haiku / Sonnet / Opus als Chips; aktuelles Modell heller + Wechsel-Burst
    private func drawModelPicker(regionStart: CGFloat, regionEnd: CGFloat) -> Bool {
        let curRaw = (resolvedModelId() ?? "").lowercased()
        let fx = modelFxActive ? modelFxId : nil
        let dir: CGFloat = regionEnd >= regionStart ? 1 : -1
        var x = regionStart
        var shown = 0
        for (i, m) in modelChoices.enumerated() {
            let a = NSAttributedString(string: m.label, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.white])
            let bw = max(56, a.size().width + 20)
            let slot = dir > 0 ? x : x - bw
            if dir > 0 ? slot + bw > regionEnd : slot < regionEnd { break }
            x = dir > 0 ? slot + bw + 6 : slot - 6
            let r = NSRect(x: slot, y: 2, width: bw, height: 26)
            let active = !curRaw.isEmpty && curRaw.contains(m.id)
            let switching = fx.map { $0.contains(m.id) || m.id.contains($0) } ?? false
            let accent = modelAccent(for: m.id)
            var fill: NSColor
            if switching {
                let pulse = 0.5 + 0.5 * abs(sin(clawd.t * 10))
                fill = accent.blended(withFraction: 1 - pulse, of: NSColor(white: 0.18, alpha: 1)) ?? accent
            } else if active {
                fill = accent.blended(withFraction: 0.55, of: NSColor(white: 0.16, alpha: 1))
                    ?? NSColor(srgbRed: 0.22, green: 0.38, blue: 0.28, alpha: 1)
            } else {
                fill = NSColor(white: 0.22, alpha: 1)
            }
            (pressed == .modelChip(i) ? fill.blended(withFraction: 0.2, of: .white) ?? fill : fill).setFill()
            NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill()
            if switching {
                accent.withAlphaComponent(0.55).setStroke()
                let path = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
                path.lineWidth = 1
                path.stroke()
                drawModelBurst(around: r, accent: accent, age: modelFxAge)
            }
            a.draw(at: NSPoint(x: r.midX - a.size().width / 2, y: (30 - a.size().height) / 2))
            targets.append((r, .modelChip(i)))
            shown += 1
        }
        return shown > 0
    }

    /// I: Default / Plan / Edits / Auto; Ist-Mode heller
    private func drawModePicker(regionStart: CGFloat, regionEnd: CGFloat) -> Bool {
        let cur = resolvedMode().lowercased()
        let dir: CGFloat = regionEnd >= regionStart ? 1 : -1
        var x = regionStart
        var shown = 0
        for (i, m) in Self.modeCycle.enumerated() {
            let label = L(m.labelDE, m.labelEN)
            let a = NSAttributedString(string: label, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.white])
            let bw = max(56, a.size().width + 18)
            let slot = dir > 0 ? x : x - bw
            if dir > 0 ? slot + bw > regionEnd : slot < regionEnd { break }
            x = dir > 0 ? slot + bw + 6 : slot - 6
            let r = NSRect(x: slot, y: 2, width: bw, height: 26)
            let active = cur == m.id.lowercased()
            let fill = active
                ? NSColor(srgbRed: 0.18, green: 0.28, blue: 0.42, alpha: 1)
                : NSColor(white: 0.22, alpha: 1)
            (pressed == .modeChip(i) ? fill.blended(withFraction: 0.2, of: .white) ?? fill : fill).setFill()
            NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill()
            a.draw(at: NSPoint(x: r.midX - a.size().width / 2, y: (30 - a.size().height) / 2))
            targets.append((r, .modeChip(i)))
            shown += 1
        }
        return shown > 0
    }

    static func modeLabel(for id: String) -> String? {
        guard let m = modeCycle.first(where: { $0.id.lowercased() == id.lowercased() }) else { return nil }
        return L(m.labelDE, m.labelEN)
    }

    private func isModelButton(_ i: Int) -> Bool {
        guard i < cfg.slashButtons.count else { return false }
        let t = cfg.slashButtons[i].text.lowercased()
        return t.hasPrefix("/model") || cfg.slashButtons[i].title.lowercased().contains("model")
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
            var label = all[i].title
            let isModel = isModelButton(i)
            if isModel, let shown = Self.modelLabel(for: resolvedModelId() ?? session?.model, choices: modelChoices) {
                label = shown
            }
            let title = NSAttributedString(string: label, attributes: [
                .font: NSFont.systemFont(ofSize: 14, weight: .regular), .foregroundColor: NSColor.white])
            let bw = max(56, title.size().width + 28)
            let slot = dir > 0 ? x : x - bw
            if dir > 0 ? slot + bw > regionEnd : slot < regionEnd { break }   // kein Platz mehr
            x = dir > 0 ? slot + bw + 8 : slot - 8
            shown += 1

            // Während Fressen: Taste nicht doppelt zeichnen (drawEat übernimmt)
            if eat?.index == i { continue }
            // Flug: aus Clawd heraus einrasten (Werkbank: wenig Float, kurzer Settle)
            var p: CGFloat
            if collapsing { p = 1 - min(1, (t - collapseT) / 0.22) }
            else { p = max(0, min(1, (t - (appearT[i] ?? t)) / 0.28)) }
            let e = collapsing ? p * p : easeSnapIn(p)
            let fromX = clawdCenterX - bw / 2
            let cx = fromX + (slot - fromX) * e
            let scale = 0.55 + 0.45 * min(1, max(0, e))
            let r = NSRect(x: cx + bw * (1 - scale) / 2, y: 15 - 15 * scale, width: bw * scale, height: 30 * scale)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current?.cgContext.setAlpha(min(1, max(0, p * 1.4)))
            var fill = pressed == .slash(i) ? NSColor(white: 0.45, alpha: 1) : NSColor(white: 0.23, alpha: 1)
            // N: /model-Taste pulsiert in Modellfarbe (sin, kein 1-Frame-Flackern bei Dropped Frames)
            if isModel, modelFxActive, let fx = modelFxId {
                let accent = modelAccent(for: fx)
                let pulse = 0.5 + 0.5 * sin(clawd.t * 11)
                fill = accent.blended(withFraction: 0.3 + 0.35 * pulse, of: NSColor(white: 0.14, alpha: 1))
                    ?? accent
            }
            fill.setFill()
            NSBezierPath(roundedRect: r, xRadius: 6 * scale, yRadius: 6 * scale).fill()
            if isModel, modelFxActive, let fx = modelFxId, scale > 0.75 {
                drawModelBurst(around: r, accent: modelAccent(for: fx), age: modelFxAge)
            }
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
        appearT[i] = t + Self.eatPixelate + Self.eatFly + 0.45
        lastTouch = t
        // Clawd beugt sich zur Taste und macht den Mund auf (schwere Arbeitsfeder)
        clawd.stiffness = Clawd.workStiffness; clawd.damping = Clawd.workDamping
        clawd.tx = (rect.midX > mouth.x ? 1 : -1) * 6
        clawd.chomp(Self.eatPixelate + Self.eatFly + 0.28)
        clawd.glow = max(clawd.glow, 0.6)
        needsDisplay = true
        if cfg.sounds, let snd = NSSound(named: "Pop") {
            snd.volume = 0.25
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(Self.eatPixelate + 0.2)) { snd.play() }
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
        let flyDur = max(0.18, Self.eatFly - 0.08)
        var anyIncoming = false
        for b in e.bits {
            let p = max(0, min(1, (ft - b.delay) / flyDur))
            if p >= 1 { continue }
            anyIncoming = true
            let q = p * p * (3 - 2 * p) * 0.3 + p * p * 0.7         // erst zögerlich, dann schnell hinein
            let cx = (b.x0 + target.x) / 2, cy = min(28, max(b.y0, target.y) + b.arc)
            let x = (1 - q) * (1 - q) * b.x0 + 2 * (1 - q) * q * cx + q * q * target.x
            let y = (1 - q) * (1 - q) * b.y0 + 2 * (1 - q) * q * cy + q * q * target.y
            let size = max(1.2, e.block * (1 - 0.5 * q))
            let col = b.color.blended(withFraction: min(1, q * 1.25), of: clawdOrange) ?? b.color
            col.withAlphaComponent(p > 0.88 ? (1 - p) / 0.12 : 1).setFill()
            // Auf Gerätepixel einrasten, damit es pixelig bleibt
            NSRect(x: (x * 2).rounded() / 2, y: (y * 2).rounded() / 2, width: size, height: size).fill()
        }
        // Lichtschein am Mund, solange Pixel ankommen
        if anyIncoming || ft < Self.eatFly + 0.12 {
            clawdOrange.withAlphaComponent(anyIncoming ? 0.35 : 0.18).setFill()
            NSBezierPath(ovalIn: NSRect(x: target.x - 7, y: target.y - 5, width: 14, height: 11)).fill()
        }
    }

    /// Einrasten statt Float: ease-out + winziger Rebound, dann hart am Slot
    private func easeSnapIn(_ p: CGFloat) -> CGFloat {
        let t = max(0, min(1, p))
        // cubic ease-out bis ~0,85, dann 4 % Überschwung und Settle
        if t < 0.85 {
            let u = t / 0.85
            return 1 - pow(1 - u, 3)
        }
        let u = (t - 0.85) / 0.15
        let over: CGFloat = 1.04
        return over - (over - 1) * (u * u * (3 - 2 * u))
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

    /// Symbolbilder je Name/Größe/Farbe (keine Neu-Allokation pro Frame)
    private static var symbolCache: [String: NSImage] = [:]

    private func drawSymbol(_ name: String, in r: NSRect, color: NSColor = .white, size: CGFloat = 20, palette: [NSColor]? = nil) {
        let colors = palette ?? [color]
        // description statt RGB-Komponenten: Catalog-Farben (.white, .systemRed) crashen sonst
        let key = "\(name)|\(Int(size * 10))|" + colors.map(\.description).joined(separator: ",")
        let img: NSImage
        if let cached = Self.symbolCache[key] {
            img = cached
        } else {
            guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: size, weight: .regular).applying(.init(paletteColors: colors))) else { return }
            Self.symbolCache[key] = base
            img = base
        }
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
        let limitNote = s.notification ?? s.detail
        let isLimit = s.error && (limitNote?.range(of: #"limit|quota|kontingent|ausgelastet"#, options: [.regularExpression, .caseInsensitive]) != nil)
        if isLimit, let n = limitNote, !n.isEmpty {
            parts.append(String(n.prefix(48)))
        } else if cfg.showTool, s.state == .tool, let t = s.toolLine { parts.append(t) }
        else if s.state != .idle { parts.append(s.state.name) }
        if cfg.showRuntime, let st = s.taskStarted, s.state != .idle, s.state != .done {
            let sec = Int(Date().timeIntervalSince(st))
            parts.append(String(format: "%d:%02d", sec / 60, sec % 60))
        }
        return parts.joined(separator: "  ·  ")
    }

    private static var fontCache: [String: NSFont] = [:]
    private static let truncateStyle: NSParagraphStyle = {
        let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail; return p
    }()

    private static func cachedFont(size: CGFloat, weight: NSFont.Weight, mono: Bool) -> NSFont {
        let key = "\(mono ? "m" : "s")|\(Int(size * 10))|\(weight.rawValue)"
        if let f = fontCache[key] { return f }
        let f = mono ? NSFont.monospacedSystemFont(ofSize: size, weight: weight)
            : NSFont.systemFont(ofSize: size, weight: weight)
        fontCache[key] = f
        return f
    }

    private func drawText(_ s: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, x: CGFloat,
                          y: CGFloat? = nil, alignRight: Bool = false, maxWidth: CGFloat = 600, mono: Bool = false) {
        let font = Self.cachedFont(size: size, weight: weight, mono: mono)
        let a = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: Self.truncateStyle])
        let sz = a.size()
        let w = max(0, min(maxWidth, sz.width + 2))
        let h = sz.height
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
        modelSwipeIndex = nil; modelSwipeMoved = false
        if pressed == .slider, let item = expanded {
            slideItem = item; slideAbsolute = true; setSlider(item, sliderValue(at: p.x))
        } else if case .strip(let it) = pressed, it == .brightness || it == .volume {
            slideItem = it; lastSliderItem = it; slideAbsolute = false; slideMoved = false
            slideStartX = p.x; slideStartValue = it == .brightness ? hwBrightness : hwVolume
        } else if case .slash(let i) = pressed, isModelButton(i) {
            modelSwipeIndex = i; modelSwipeStartX = p.x; modelSwipeMoved = false
        }
    }

    private func moved(to p: NSPoint) {
        if let item = slideItem {
            if slideAbsolute { setSlider(item, sliderValue(at: p.x)); return }
            let dx = p.x - slideStartX
            if abs(dx) > 4, !slideMoved { slideMoved = true; expanded = item }
            if slideMoved { setSlider(item, slideStartValue + Float(dx / 260)) }
            return
        }
        // N: über /model wischen
        if modelSwipeIndex != nil {
            let dx = p.x - modelSwipeStartX
            if abs(dx) > 18 { modelSwipeMoved = true }
        }
    }

    private func ended(at p: NSPoint) {
        let t = clawd.t
        lastTouch = t
        defer {
            pressed = nil
            modelSwipeIndex = nil
            modelSwipeMoved = false
        }
        if let item = slideItem {
            // Antippen ohne Wischen öffnet den Regler; er bleibt offen, bis ⊗ oder 6 s Ruhe
            if !slideAbsolute && !slideMoved { expanded = item }
            lastSliderItem = item
            slideItem = nil
            return
        }
        // Modell: Wischen zyklisiert; Tippen öffnet Chip-Leiste
        if let i = modelSwipeIndex, isModelButton(i) {
            if modelSwipeMoved {
                let dir = p.x >= modelSwipeStartX ? 1 : -1
                onModelSwipe?(dir)
                return
            }
            openModelPicker()
            clawd.wave(0.4)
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
        case .center(let id):
            // approve/always werden per Halten ausgelöst; deny (und Taps ohne Hold) hier
            if holdFired { break }
            if id == "approve" || id == "always" {
                // Kurzer Tap reicht nicht — Fortschrittsbalken zeigt die Haltezeit
                clawd.squint(0.4)
            } else {
                onCenter?(id)
            }
        case .session(let i):
            guard i < sessions.count else { break }
            onSelectSession?(sessions[i])
            closePickers()
        case .modelChip(let i):
            guard i < modelChoices.count else { break }
            onSelectModel?(modelChoices[i].id)
            closeModelPickerAfterFx()
        case .modeChip(let i):
            guard i < Self.modeCycle.count else { break }
            onSelectMode?(Self.modeCycle[i].id)
            closePickers()
        case .mode: openModePicker(); clawd.wave(0.35)
        case .context: onContextTap?()
        case .strip, .slider: break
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
