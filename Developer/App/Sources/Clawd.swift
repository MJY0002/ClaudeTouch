// Clawd als Pixel-Figur (Sprite), wird vom Spielfeld gezeichnet.
// Raster 24 x 16 Feinpixel, 1 Feinpixel = 1,5 pt (3 Gerätepixel) -> 36 x 24 pt.
// Vorderansicht (.front) und Seitenansicht (.side, dunkle Flanke, kann sich umdrehen).
// Bewegungsmetapher: schweres Pixel-Objekt — Masse, Rebound, Idle-Atemung.
// Nutzungslimit: Hinsetzen → Schlafen + Traumblase (Code-Schnipsel), bis Reset.
// Federn bei 60 Hz, Posen in Pixel-Schritten; Idle nur zeichnen wenn visuallyActive.

import AppKit

enum ClawdVariant: String, CaseIterable { case front, side }

let clawdOrange = NSColor(srgbRed: 215 / 255, green: 119 / 255, blue: 87 / 255, alpha: 1)
let clawdShade  = NSColor(srgbRed: 160 / 255, green: 84 / 255, blue: 58 / 255, alpha: 1)
let clawdEye    = NSColor.black

final class Clawd {
    static let u: CGFloat = 1.5
    static let gridW: CGFloat = 24, gridH: CGFloat = 16
    static var width: CGFloat { gridW * u }
    static var height: CGFloat { gridH * u }

    /// Arbeitsfeder: klarer Überschwung, dann hartes Einrasten
    static let workStiffness: CGFloat = 210
    static let workDamping: CGFloat = 18
    /// Spazieren: schwer, kritisch gedämpft (kein Flattern)
    static let wanderStiffness: CGFloat = 11
    static let wanderDamping: CGFloat = 8.5
    /// Nutzungslimit: sehr schwer, kaum Überschwung
    static let heavyStiffness: CGFloat = 55
    static let heavyDamping: CGFloat = 22

    var variant: ClawdVariant = .front
    var state: ClawdState = .idle { didSet { if state != oldValue { stateChanged(from: oldValue) } } }
    var badge = 1
    /// Aktive Subagenten der Session (Funken neben Clawd)
    var subagentCount = 0
    /// L: irgendeine Session braucht Eingabe
    var needsYou = false
    /// O: Tool-Fehler → kleine Wolke
    var hasError = false
    /// Sticky Nutzungslimit: hinsetzen, schlafen, Traumblase — kein Spazieren
    var usageLimited = false {
        didSet {
            guard usageLimited != oldValue else { return }
            if usageLimited { enterHeavyLimit() } else { leaveHeavyLimit() }
        }
    }
    /// 0 = stehend, 1 = fest eingeschlafen (animiert)
    private var limitSit: CGFloat = 0
    private var limitSitTarget: CGFloat = 0
    /// Index der Traum-Schnipsel (wechselt im Takt)
    private var dreamIndex = 0
    private var nextDreamSwap: CGFloat = 0
    private static let dreamSnippets = ["{}", "</>", "fn", "λ", "01", "=>", "[]", "⌘", "…", "AI", "git", "◆"]

    // Bewegung (x relativ zum Heimatplatz)
    var x: CGFloat = 0, vx: CGFloat = 0, tx: CGFloat = 0
    var stiffness: CGFloat = Clawd.workStiffness, damping: CGFloat = Clawd.workDamping
    var hopY: CGFloat = 0, hopV: CGFloat = 0
    /// Landungs-Squash nach Hop (Masse)
    private var landSquash: CGFloat = 0
    var facingRight = false
    var restFacingRight = false

    // Zeit und Effekte
    private(set) var t: CGFloat = 0
    private var stateT: CGFloat = 0
    private var squintUntil: CGFloat = -1
    private var waveUntil: CGFloat = -1
    private var sadUntil: CGFloat = -1
    private var glassesT: CGFloat = -1
    /// N: kurzer Modell-Rollenwechsel (Outfit) nach /model
    enum ModelPersona { case haiku, sonnet, opus }
    private(set) var modelPersona: ModelPersona?
    private var modelPersonaUntil: CGFloat = -1
    private var modelPersonaNextHop: CGFloat = -1
    private var modelPersonaHopsLeft = 0
    var glow: CGFloat = 0, badgePop: CGFloat = 0
    /// Akzentfarbe während Modell-FX (auch für Chip-Leiste)
    var modelAccent: NSColor { Self.accent(for: modelPersona) }

    static func accent(for p: ModelPersona?) -> NSColor {
        switch p {
        case .haiku: return NSColor(srgbRed: 0.35, green: 0.78, blue: 0.72, alpha: 1)   // flinkes Türkis
        case .sonnet: return NSColor(srgbRed: 0.40, green: 0.68, blue: 0.42, alpha: 1)  // cooles Grün
        case .opus: return NSColor(srgbRed: 0.90, green: 0.68, blue: 0.22, alpha: 1)    // schweres Gold
        case nil: return clawdOrange
        }
    }

    static func persona(forModelId id: String) -> ModelPersona {
        let s = id.lowercased()
        if s.contains("haiku") { return .haiku }
        if s.contains("opus") { return .opus }
        return .sonnet
    }

    // Spazieren im Ruhezustand
    var wander = true
    var wanderRange: CGFloat = 26
    private var nextWander: CGFloat = 4

    // MARK: Aktionen

    func hop(_ height: CGFloat = 4) {
        // Unter Limit: nur schweres Wippen, kein freudiger Hop
        if usageLimited { hopV = sqrt(2 * 520 * min(height, 1.2)); return }
        hopV = sqrt(2 * 980 * height)
    }
    func squint(_ d: CGFloat) { squintUntil = t + d }
    func wave(_ d: CGFloat) { waveUntil = t + d }
    func sad(_ d: CGFloat = 1.6) { sadUntil = t + d; hop(1.5) }
    /// Mund auf und zu (Fressen der Schnellbefehle)
    func chomp(_ d: CGFloat) { chompUntil = t + d }
    private var chompUntil: CGFloat = -1
    var chomping: Bool { t < chompUntil }
    func flyBack() { tx = 0; glow = 1; badgePop = 1; squint(0.9) }
    func returnHome() { tx = 0 }

    /// Sticky Limit: heimkehren, hinsetzen, einschlafen
    func enterHeavyLimit() {
        stiffness = Self.heavyStiffness
        damping = Self.heavyDamping
        tx = 0
        limitSitTarget = 1
        // Kurzes „och nö“ beim Absacken, dann Schlaf-Augen
        sadUntil = t + 0.85
        glow = 0.25
        hop(0.9)
        landSquash = 1.4
        dreamIndex = Int.random(in: 0..<Self.dreamSnippets.count)
        nextDreamSwap = t + 2.4
    }
    private func leaveHeavyLimit() {
        // Aufstehen + kurzes Aufatmen — kein langes Trauern nach Reset
        limitSitTarget = 0
        sadUntil = t + 0.35
        stiffness = Self.workStiffness
        damping = Self.workDamping
        glow = max(glow, 0.9)
        hop(3.5)
        landSquash = 0.8
        squint(0.5)
    }

    /// Dauer des Rollenwechsel-FX (Playfield hält parallel modelFxUntil)
    static let modelSwitchDuration: CGFloat = 2.35

    /// N: ~2,35 s Outfit je Modell — Haiku hopst, Sonnet Brille, Opus Krone (bewusst stark sichtbar)
    func playModelSwitch(_ id: String) {
        guard !usageLimited else { return }
        let p = Self.persona(forModelId: id)
        modelPersona = p
        modelPersonaUntil = t + Self.modelSwitchDuration
        glow = 2.8
        squint(1.0)
        switch p {
        case .haiku:
            if state != .done { glassesT = -1 }
            hop(7)
            modelPersonaHopsLeft = 5
            modelPersonaNextHop = t + 0.2
            wave(1.2)
        case .sonnet:
            glassesT = 0
            hop(4)
            modelPersonaHopsLeft = 2
            modelPersonaNextHop = t + 0.4
            wave(0.9)
        case .opus:
            if state != .done { glassesT = -1 }
            hop(9)
            modelPersonaHopsLeft = 2
            modelPersonaNextHop = t + 0.32
            badgePop = 1.6
            wave(0.8)
        }
    }

    private func stateChanged(from old: ClawdState) {
        stateT = 0
        glassesT = state == .done ? 0 : -1
        if state != .idle { returnHome() }           // bei Aktivität sofort zurück an den Platz
        if state == .approval {
            hop(usageLimited ? 1.2 : 3.5)
            landSquash = 0.8
        }
        if !usageLimited, state != .idle, state != .done {
            stiffness = Self.workStiffness
            damping = Self.workDamping
        }
    }

    // MARK: Takt

    func step(dt: CGFloat) {
        t += dt; stateT += dt
        let a = -stiffness * (x - tx) - damping * vx
        vx += a * dt; x += vx * dt
        if vx > 12 { facingRight = true } else if vx < -12 { facingRight = false }
        if abs(vx) < 2 && abs(x - tx) < 0.5 { facingRight = (tx == 0) ? restFacingRight : facingRight }

        if hopV != 0 || hopY > 0 {
            // Limit: schwächere Gravitation → dumpfes Absacken
            let g: CGFloat = usageLimited ? 620 : 980
            hopV -= g * dt; hopY += hopV * dt
            if hopY <= 0 {
                // Landungs-Rebound: kleine Masse-Antwort, dann Settle
                if hopV < -40 {
                    landSquash = min(2.2, abs(hopV) / 90)
                    hopV = usageLimited ? 0 : -hopV * 0.18
                    hopY = 0
                    if abs(hopV) < 28 { hopV = 0 }
                } else {
                    hopY = 0; hopV = 0
                }
            }
        }
        if landSquash > 0 {
            landSquash = max(0, landSquash - dt * 6)
        }
        if glassesT >= 0 {
            let before = glassesT
            glassesT += dt
            if before < 0.45 && glassesT >= 0.45 { hop(3); glow = 0.8 }
        }
        // Extra-Hüpfer im Takt während Modell-FX
        if modelPersona != nil, modelPersonaHopsLeft > 0, t >= modelPersonaNextHop {
            hop(modelPersona == .haiku ? 5 : 3.5)
            modelPersonaHopsLeft -= 1
            modelPersonaNextHop = t + (modelPersona == .haiku ? 0.22 : 0.36)
            glow = max(glow, 1.6)
        }
        if modelPersona != nil, t >= modelPersonaUntil {
            modelPersona = nil
            // Sonnet-Brille nur für den Wechsel — Done-Sonnenbrille bleibt
            if state != .done { glassesT = -1 }
        }
        // Spazieren: schwer, kritisch gedämpft — nie unter Limit / Modell-FX
        if !usageLimited, wander, modelPersona == nil, (state == .idle || state == .done), t > nextWander {
            stiffness = Self.wanderStiffness
            damping = Self.wanderDamping
            tx = tx == 0 ? CGFloat.random(in: wanderRange * 0.4...wanderRange) * (restFacingRight ? 1 : -1) : 0
            nextWander = t + CGFloat.random(in: 6...12)
        }
        if usageLimited {
            stiffness = Self.heavyStiffness
            damping = Self.heavyDamping
            if abs(tx) > 0.1 { tx = 0 }
        } else if state != .idle && state != .done {
            if stiffness != Self.workStiffness { stiffness = Self.workStiffness; damping = Self.workDamping }
        }
        // Hinsetzen / Aufstehen (ease-ish linear, ~1,1 s runter, ~0,45 s hoch)
        if limitSit < limitSitTarget {
            limitSit = min(limitSitTarget, limitSit + dt / 1.15)
        } else if limitSit > limitSitTarget {
            limitSit = max(limitSitTarget, limitSit - dt / 0.45)
        }
        if usageLimited, t >= nextDreamSwap {
            dreamIndex = (dreamIndex + 1) % Self.dreamSnippets.count
            nextDreamSwap = t + CGFloat.random(in: 2.2...3.4)
        }
        // Während Modell-FX Glow + Badge länger halten (sonst nach <0,5 s unsichtbar)
        let glowFade: CGFloat = modelPersona != nil ? 0.4 : 2.2
        glow = max(0, glow - dt * glowFade)
        let popFade: CGFloat = modelPersona != nil ? 1.1 : 4
        badgePop = max(0, badgePop - dt * popFade)
    }

    var walking: Bool { state == .tool || abs(vx) > 6 }

    /// Platz neben Clawd für Traumblase (0 wenn nicht schlafend) — Layout/Tap in Playfield
    var dreamReserve: CGFloat { limitSit > 0.55 ? 40 : 0 }

    /// Etwas bewegt sich sichtbar → Playfield soll neuzeichnen (sonst Idle-Throttle)
    var visuallyActive: Bool {
        hopY > 0 || hopV != 0 || landSquash > 0.05 || glow > 0 || badgePop > 0
            || t < waveUntil || t < squintUntil || t < sadUntil || t < chompUntil
            || modelPersona != nil
            || abs(vx) > 0.5 || abs(x - tx) > 0.5
            // Sonnenbrille fällt in ~0,45 s — sonst eingefrorene Frames zwischen Blinzeln
            || (glassesT >= 0 && glassesT < 0.5)
            // thinking: Blick wandert; tool: Beine; compacting: Squash; approval: Winken/Puls
            || state == .approval || state == .tool || state == .compacting || state == .thinking
            || subagentCount > 0 || needsYou || hasError || usageLimited
            // Idle-Atemzug alle 2,8 s (schwerer); Blinzeln alle 3,7 s
            || (state == .idle && !usageLimited && t.truncatingRemainder(dividingBy: 2.8) < 0.28)
            || (usageLimited && (limitSit < 0.99 || t.truncatingRemainder(dividingBy: 2.8) < 0.35))
            || (limitSit > 0.01 && limitSit < 0.99)
            || (state != .approval && t.truncatingRemainder(dividingBy: 3.7) < 0.14)
    }

    // MARK: Zeichnen

    private func snap(_ v: CGFloat) -> CGFloat { (v * 2).rounded() / 2 }   // auf Gerätepixel

    /// Zeichnet Clawd mit linker unterer Ecke bei (homeX + x, baseY). Gibt die rechte Kante der Figur zurück.
    @discardableResult
    func draw(homeX: CGFloat, baseY: CGFloat) -> CGFloat {
        let u = Clawd.u, gridW = Clawd.gridW, gridH = Clawd.gridH
        let sit = max(0, min(1, limitSit))
        // sit > 0,55: Schlafpose (auch kurz beim Aufstehen nach Reset)
        let sleeping = sit > 0.55
        // Schwerer Atem: unter Limit langsamer (Schlaf); beim Hinsetzen tiefer
        let breathPeriod: CGFloat = sleeping ? 4.2 : (usageLimited ? 3.6 : 2.8)
        let breathWin: CGFloat = sleeping ? 0.35 : (usageLimited ? 0.28 : 0.22)
        let breathPhase = t.truncatingRemainder(dividingBy: breathPeriod)
        let idleSquash = (state == .idle || usageLimited || sit > 0.2) && breathPhase < breathWin && hopY == 0
        let breathAmt: CGFloat = sleeping ? 1.8 : (usageLimited ? 1.5 : 1)
        let compactSquash: CGFloat = state == .compacting ? (Int(t * 3) % 2 == 0 ? 2 : 1) : 0
        let landAmt = min(2, landSquash)
        let sitSquash = sit * 3.2   // Körper sackt in die Hocke
        let squash: CGFloat = (idleSquash ? breathAmt : 0) + compactSquash + landAmt + sitSquash
        let ox = snap(homeX + x)
        let oy = snap(baseY + hopY - landAmt * 0.5 - sit * 1.5)
        let flip = variant == .side && facingRight

        if glow > 0 {
            let gc = modelPersona != nil ? modelAccent : (usageLimited ? NSColor(white: 0.55, alpha: 1) : clawdOrange)
            let g = min(1.8, glow)
            // Äußerer Halo (Modellwechsel bewusst fett)
            if modelPersona != nil {
                gc.withAlphaComponent(0.28 * g).setFill()
                NSBezierPath(roundedRect: NSRect(x: ox - 9, y: oy - 4, width: gridW * u + 18, height: gridH * u + 9),
                             xRadius: 10, yRadius: 10).fill()
            }
            gc.withAlphaComponent(0.42 * min(1, g)).setFill()
            NSBezierPath(roundedRect: NSRect(x: ox - 5, y: oy - 2, width: gridW * u + 10, height: gridH * u + 5),
                         xRadius: 8, yRadius: 8).fill()
        }

        func px(_ gx: CGFloat, _ gy: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor) {
            let X = flip ? gridW - gx - w : gx
            c.setFill()
            NSRect(x: ox + X * u, y: oy + (gridH - gy - h) * u, width: w * u, height: h * u).fill()
        }

        let stepA = Int(t * 8) % 2 == 0
        let waving = !sleeping && (state == .approval || t < waveUntil)
        let waveA = Int(t * 5) % 2 == 0

        // Beine — beim Sitzen eingeklappt / Stummel
        let legs: [(CGFloat, NSColor)] = variant == .front
            ? [(4, clawdOrange), (8, clawdOrange), (14, clawdOrange), (18, clawdOrange)]
            : [(5, clawdOrange), (9, clawdOrange), (13, clawdOrange), (17, clawdShade)]
        for (i, (lx, c)) in legs.enumerated() {
            if sit > 0.35 {
                // Hocke: kurze Beinstummel unten
                let stubTop: CGFloat = 14 + squash * 0.15
                px(lx, stubTop, 2, max(1, 16 - stubTop), c)
            } else {
                let lifted = walking && ((i % 2 == 0) == stepA)
                let top: CGFloat = 12 + squash + (lifted ? 1 : 0)
                px(lx, top, 2, max(1, 16 - top - (lifted ? 1 : 0)), c)
            }
        }

        // Körper und Arme
        let by = squash
        let bodyH = max(7, 12 - (compactSquash > 0 ? compactSquash : 0) - sit * 1.5)
        if variant == .front {
            px(4, by, 16, bodyH, clawdOrange)
            if sleeping {
                // Arme auf dem Schoß
                px(1, 7 + by, 4, 3, clawdOrange)
                px(19, 7 + by, 4, 3, clawdOrange)
            } else {
                let lUp: CGFloat = waving && waveA ? -2 : 0
                let rUp: CGFloat = waving && !waveA ? -2 : 0
                px(0, 4 + by + lUp, 4, 4, clawdOrange)
                px(20, 4 + by + rUp, 4, 4, clawdOrange)
            }
        } else {
            px(4, by, 12, bodyH, clawdOrange)
            px(16, by, 4, bodyH, clawdShade)
            if sleeping {
                px(0, 7 + by, 4, 3, clawdOrange)
            } else {
                let up: CGFloat = waving && waveA ? -3 : 0
                px(0, 5 + by + up, 4, 4, clawdOrange)
            }
        }

        // Augen
        let eyes: [CGFloat] = variant == .front ? [6, 16] : [6, 12]
        let eyeY: CGFloat = (variant == .front ? 2 : 3) + by
        let glassesOn = glassesT >= 0
        if sleeping {
            // Geschlossene Schlaf-Augen (eine Linie + weiche Lider)
            for e in eyes {
                px(e, eyeY + 1, 2, 1, clawdEye)
                px(e - 1, eyeY, 1, 1, clawdShade.withAlphaComponent(0.55))
                px(e + 2, eyeY, 1, 1, clawdShade.withAlphaComponent(0.55))
            }
        } else if t < sadUntil {
            // Kurzes „och nö“ beim Absacken
            for e in eyes {
                px(e - 1, eyeY - 1, 1, 1, clawdEye); px(e + 1, eyeY - 1, 1, 1, clawdEye)
                px(e, eyeY, 1, 1, clawdEye)
                px(e - 1, eyeY + 1, 1, 1, clawdEye); px(e + 1, eyeY + 1, 1, 1, clawdEye)
            }
        } else if t < squintUntil {
            let l = eyes[0], r = eyes[1]
            px(l, eyeY - 1, 1, 1, clawdEye); px(l + 1, eyeY, 1, 1, clawdEye); px(l, eyeY + 1, 1, 1, clawdEye)
            px(r + 1, eyeY - 1, 1, 1, clawdEye); px(r, eyeY, 1, 1, clawdEye); px(r + 1, eyeY + 1, 1, 1, clawdEye)
        } else if !glassesOn {
            let blink = state != .approval && t.truncatingRemainder(dividingBy: 3.7) < 0.12
            var dx: CGFloat = 0, dy: CGFloat = 0
            if state == .thinking || state == .compacting { dx = Int(stateT / 0.8) % 2 == 0 ? -1 : 1; dy = -1 }
            if state == .approval { dy = -1 }
            for e in eyes {
                if blink { px(e + dx, eyeY + 1, 2, 1, clawdEye) } else { px(e + dx, eyeY + dy, 2, 2, clawdEye) }
            }
        }

        // Mund beim Fressen
        if t < chompUntil {
            let open = Int(t * 10) % 2 == 0
            let mx: CGFloat = variant == .front ? 10 : 8
            px(mx, 6 + by, 4, open ? 3 : 1, clawdEye)
            if open { px(mx + 1, 7 + by, 2, 1, NSColor(srgbRed: 0.55, green: 0.18, blue: 0.16, alpha: 1)) }
        }

        // Sonnenbrille fällt in Pixelschritten (Done oder Sonnet) — nie über Schlaf-Augen
        if glassesOn, !sleeping, t >= sadUntil {
            let p = min(1, glassesT / 0.45)
            let drop = (((1 - p) * 10) / 2).rounded(.down) * 2
            let gy = eyeY - 1 - drop
            if variant == .front {
                px(4, gy, 16, 1, clawdEye)
                px(5, gy, 5, 3, clawdEye); px(14, gy, 5, 3, clawdEye)
                px(6, gy + 1, 1, 1, .white); px(8, gy + 1, 1, 1, .white)
                px(15, gy + 1, 1, 1, .white); px(17, gy + 1, 1, 1, .white)
            } else {
                px(4, gy, 16, 1, clawdEye)
                px(5, gy, 4, 3, clawdEye); px(11, gy, 4, 3, clawdEye)
                px(6, gy + 1, 1, 1, .white); px(12, gy + 1, 1, 1, .white)
            }
        }

        // N: Modell-Outfit — Haiku Antenne+Streifen, Opus Goldkrone
        if let persona = modelPersona, t < modelPersonaUntil {
            let accent = modelAccent
            let age = t - (modelPersonaUntil - Self.modelSwitchDuration)
            switch persona {
            case .haiku:
                // flinke Antenne (größer)
                px(11, by - 2, 1, 3, accent)
                px(12, by - 4, 2, 1, accent)
                px(13, by - 5, 1, 1, .white)
                px(10, by - 1, 1, 1, accent)
                // Speed-Linien links/rechts
                let a = accent.withAlphaComponent(0.9)
                px(-3, 5 + by, 3, 1, a); px(-4, 8 + by, 3, 1, a); px(-2, 11 + by, 2, 1, a)
                px(24, 6 + by, 3, 1, a); px(25, 9 + by, 3, 1, a); px(24, 12 + by, 2, 1, a)
            case .sonnet:
                // extra Pixel-Glanz an der Brille
                if glassesOn {
                    accent.withAlphaComponent(0.55 + 0.35 * abs(sin(t * 12))).setFill()
                    NSRect(x: ox - 1, y: oy + (gridH - 5) * u, width: gridW * u + 2, height: 1.5).fill()
                }
            case .opus:
                let gold = accent
                px(7, by - 1, 2, 1, gold); px(10, by - 3, 2, 1, gold); px(13, by - 3, 2, 1, gold); px(16, by - 1, 2, 1, gold)
                px(8, by, 9, 1, gold)
                px(9, by - 1, 1, 1, .white); px(12, by - 2, 1, 1, .white); px(15, by - 1, 1, 1, .white)
                // Bodenschlag-Ringe (~1,1 s sichtbar)
                let fade = max(0, 1 - age / 1.1)
                if fade > 0.05 {
                    gold.withAlphaComponent(0.5 * fade).setFill()
                    let ring = NSRect(x: ox - 5, y: oy - 2, width: gridW * u + 10, height: 3)
                    NSRect(x: snap(ring.minX), y: snap(ring.minY), width: ring.width, height: ring.height).fill()
                }
            }
        }

        // Kurz traurige Wolke nur beim Absacken; Fehler = gelbe Wolke; Schlaf = zzz
        if !sleeping, (t < sadUntil || hasError) {
            let k: CGFloat = t < sadUntil ? min(1, sadUntil - t) : (0.7 + 0.3 * abs(sin(t * 2)))
            NSColor(white: 0.45, alpha: min(1, k)).setFill()
            let bob = hasError ? sin(t * 1.8) : (1.6 - k) * 4
            let sx = ox + gridW * u - 6, sy = oy + gridH * u - 1 + bob
            NSRect(x: snap(sx), y: snap(sy), width: 5, height: 3).fill()
            NSRect(x: snap(sx + 1), y: snap(sy + 2.5), width: 3, height: 2).fill()
            NSRect(x: snap(sx + 5), y: snap(sy + 1), width: 2, height: 2).fill()
            if hasError {
                NSColor(srgbRed: 0.9, green: 0.75, blue: 0.2, alpha: 0.9).setFill()
                NSRect(x: snap(sx + 2), y: snap(sy - 1), width: 1.5, height: 2).fill()
            }
        }

        let right = ox + gridW * u

        // Schlaf: zzz + Traumblase mit Code-Schnipseln
        if sleeping {
            drawSleepDream(ox: ox, oy: oy, right: right, sit: sit)
        }

        // Denkpunkte (unter Limit aus — Clawd schläft)
        if !usageLimited, state == .thinking || state == .compacting {
            let lit = Int(t * 3) % 4
            for i in 0..<3 {
                (i < lit ? NSColor(white: 0.85, alpha: 1) : NSColor(white: 0.3, alpha: 1)).setFill()
                NSRect(x: right + 3 + CGFloat(i) * 3, y: oy + 4, width: 1.5, height: 1.5).fill()
            }
        }
        // Subagenten / Bang / Badge: nicht über Traumblase legen
        if !sleeping, subagentCount > 0 {
            let n = min(3, subagentCount)
            for i in 0..<n {
                let phase = t * 2.1 + CGFloat(i) * 1.7
                let spark = 0.65 + 0.35 * abs(sin(phase))
                NSColor(srgbRed: 1, green: 0.88, blue: 0.4, alpha: spark).setFill()
                let sx = right + 2 + CGFloat(i) * 4
                let sy = oy + 12 + sin(phase * 0.9) * 2
                let sz: CGFloat = 2.5
                NSRect(x: snap(sx), y: snap(sy), width: sz, height: sz).fill()
            }
        }
        // Ausrufezeichen (Freigabe / Braucht-dich): weicher Puls statt hartem Blinken
        if !sleeping, state == .approval || needsYou {
            let pulse = 0.55 + 0.45 * abs(sin(t * 2.4))
            NSColor(srgbRed: 1, green: 0.8, blue: 0.2, alpha: pulse).setFill()
            let bangH: CGFloat = 9 + 1.5 * pulse
            NSRect(x: right + 3, y: oy + 9, width: 3, height: bangH).fill()
            NSRect(x: right + 3, y: oy + 3, width: 3, height: 3).fill()
        }
        // Zahl der Sessions
        if !sleeping, badge > 1 {
            let fs: CGFloat = 12 + 5 * badgePop
            let s = NSAttributedString(string: "\(badge)", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: fs, weight: .bold), .foregroundColor: NSColor.white])
            s.draw(at: NSPoint(x: right, y: oy + gridH * u - fs + 4))
        }
        // Rechte Kante inkl. Traumblase (wenn sie zur Inhaltsseite rechts liegt)
        if sleeping, restFacingRight { return right + dreamReserve }
        return right
    }

    /// zzz + Traumblase — seitlich neben dem Körper (30-pt-Leiste: kein Überstand nach oben)
    private func drawSleepDream(ox: CGFloat, oy: CGFloat, right: CGFloat, sit: CGFloat) {
        let fade = max(0, min(1, (sit - 0.55) / 0.35))
        guard fade > 0.05 else { return }
        let towardContent = restFacingRight   // links sitzt → Blase rechts; rechts sitzt → Blase links
        let headX = towardContent ? right : ox
        let u = Clawd.u
        let bodyTop = oy + Clawd.gridH * u

        // zzz knapp unter der Leistenkante (baseY≈3 → Top≈27 bei Höhe 30)
        let zAlpha = 0.45 + 0.4 * abs(sin(t * 1.1))
        let zBob = sin(t * 1.3) * 0.8
        let z1x = towardContent ? headX - 2 : headX - 6
        let zStr = NSAttributedString(string: "z", attributes: [
            .font: NSFont.systemFont(ofSize: 7 + abs(sin(t * 0.9)), weight: .bold),
            .foregroundColor: NSColor(white: 0.85, alpha: zAlpha * fade)
        ])
        zStr.draw(at: NSPoint(x: z1x, y: bodyTop - 8 + zBob))
        let z2 = NSAttributedString(string: "z", attributes: [
            .font: NSFont.systemFont(ofSize: 5.5, weight: .semibold),
            .foregroundColor: NSColor(white: 0.75, alpha: zAlpha * 0.7 * fade)
        ])
        z2.draw(at: NSPoint(x: z1x + (towardContent ? 6 : -6),
                            y: bodyTop - 4 + zBob * 0.5))

        // Traumblase (lavendel) neben dem Rumpf — Höhe passt in 30 pt
        let bubbleW: CGFloat = 28, bubbleH: CGFloat = 14
        let bx = towardContent ? headX + 8 : headX - 8 - bubbleW
        let by = oy + 4 + sin(t * 0.7) * 0.8
        let lavender = NSColor(srgbRed: 0.72, green: 0.68, blue: 0.92, alpha: 0.92 * fade)
        let cream = NSColor(srgbRed: 0.96, green: 0.94, blue: 1.0, alpha: 0.95 * fade)
        cream.setFill()
        NSBezierPath(roundedRect: NSRect(x: snap(bx), y: snap(by), width: bubbleW, height: bubbleH),
                     xRadius: 5, yRadius: 5).fill()
        lavender.setStroke()
        let stroke = NSBezierPath(roundedRect: NSRect(x: snap(bx), y: snap(by), width: bubbleW, height: bubbleH),
                                  xRadius: 5, yRadius: 5)
        stroke.lineWidth = 1
        stroke.stroke()
        // Verbindungs-Blasen zum Körper (Mitte der Blasenhöhe)
        cream.setFill()
        if towardContent {
            NSRect(x: snap(bx - 3), y: snap(by + 4), width: 3, height: 3).fill()
            NSRect(x: snap(bx - 5), y: snap(by + 2), width: 2, height: 2).fill()
        } else {
            NSRect(x: snap(bx + bubbleW), y: snap(by + 4), width: 3, height: 3).fill()
            NSRect(x: snap(bx + bubbleW + 3), y: snap(by + 2), width: 2, height: 2).fill()
        }

        // Code-Schnipsel im Traum (sanfter Wechsel)
        let snippet = Self.dreamSnippets[dreamIndex % Self.dreamSnippets.count]
        let untilSwap = max(0.01, nextDreamSwap - t)
        let swapFade: CGFloat = untilSwap < 0.35 ? untilSwap / 0.35 : 1
        let ink = NSColor(srgbRed: 0.35, green: 0.28, blue: 0.55, alpha: 0.95 * fade * max(0.4, swapFade))
        let code = NSAttributedString(string: snippet, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 9, weight: .bold),
            .foregroundColor: ink
        ])
        let sz = code.size()
        code.draw(at: NSPoint(x: snap(bx + (bubbleW - sz.width) / 2),
                              y: snap(by + (bubbleH - sz.height) / 2 - 0.5)))
    }
}
