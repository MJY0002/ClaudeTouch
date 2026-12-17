// Clawd als Pixel-Figur (Sprite), wird vom Spielfeld gezeichnet.
// Raster 24 x 16 Feinpixel, 1 Feinpixel = 1,5 pt (3 Gerätepixel) -> 36 x 24 pt.
// Vorderansicht (.front) und Seitenansicht (.side, dunkle Flanke, kann sich umdrehen).
// Bewegungen über Federn (60 Hz), Posen in Pixel-Schritten.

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

    var variant: ClawdVariant = .front
    var state: ClawdState = .idle { didSet { if state != oldValue { stateChanged(from: oldValue) } } }
    var badge = 1
    /// Aktive Subagenten der Session (Funken neben Clawd)
    var subagentCount = 0

    // Bewegung (x relativ zum Heimatplatz)
    var x: CGFloat = 0, vx: CGFloat = 0, tx: CGFloat = 0
    var stiffness: CGFloat = 170, damping: CGFloat = 14      // Überschwung ca. 0,13
    var hopY: CGFloat = 0, hopV: CGFloat = 0
    var facingRight = false
    var restFacingRight = false

    // Zeit und Effekte
    private(set) var t: CGFloat = 0
    private var stateT: CGFloat = 0
    private var squintUntil: CGFloat = -1
    private var waveUntil: CGFloat = -1
    private var sadUntil: CGFloat = -1
    private var glassesT: CGFloat = -1
    var glow: CGFloat = 0, badgePop: CGFloat = 0

    // Spazieren im Ruhezustand
    var wander = true
    var wanderRange: CGFloat = 26
    private var nextWander: CGFloat = 4

    // MARK: Aktionen

    func hop(_ height: CGFloat = 4) { hopV = sqrt(2 * 900 * height) }
    func squint(_ d: CGFloat) { squintUntil = t + d }
    func wave(_ d: CGFloat) { waveUntil = t + d }
    func sad(_ d: CGFloat = 1.6) { sadUntil = t + d; hop(1.5) }
    /// Mund auf und zu (Fressen der Schnellbefehle)
    func chomp(_ d: CGFloat) { chompUntil = t + d }
    private var chompUntil: CGFloat = -1
    var chomping: Bool { t < chompUntil }
    /// Genüsslich die Augen schließen (Streicheleinheiten)
    func petEyes(_ d: CGFloat = 1.4) { petUntil = t + d; squint(d) }
    private var petUntil: CGFloat = -1
    var beingPetted: Bool { t < petUntil }
    /// Kichern beim Kitzeln
    func giggle(_ d: CGFloat = 0.9) { giggleUntil = t + d; hop(2.5) }
    private var giggleUntil: CGFloat = -1
    var giggling: Bool { t < giggleUntil }
    func flyBack() { tx = 0; glow = 1; badgePop = 1; squint(0.9) }
    func returnHome() { tx = 0 }

    private func stateChanged(from old: ClawdState) {
        stateT = 0
        glassesT = state == .done ? 0 : -1
        if state != .idle { returnHome() }           // bei Aktivität sofort zurück an den Platz
        if state == .approval { hop() }
    }

    // MARK: Takt

    func step(dt: CGFloat) {
        t += dt; stateT += dt
        let a = -stiffness * (x - tx) - damping * vx
        vx += a * dt; x += vx * dt
        if vx > 12 { facingRight = true } else if vx < -12 { facingRight = false }
        if abs(vx) < 2 && abs(x - tx) < 0.5 { facingRight = (tx == 0) ? restFacingRight : facingRight }

        if hopV != 0 || hopY > 0 {
            hopV -= 900 * dt; hopY += hopV * dt
            if hopY <= 0 { hopY = 0; hopV = 0 }
        }
        if glassesT >= 0 {
            let before = glassesT
            glassesT += dt
            if before < 0.45 && glassesT >= 0.45 { hop(3); glow = 0.8 }
        }
        // Spazieren: gemächlich, kritisch gedämpft, im Ruhezustand oder fertig
        if wander && (state == .idle || state == .done) && t > nextWander {
            stiffness = 14; damping = 7.5
            tx = tx == 0 ? CGFloat.random(in: wanderRange * 0.4...wanderRange) * (restFacingRight ? 1 : -1) : 0
            nextWander = t + CGFloat.random(in: 5...10)
        }
        if state != .idle && state != .done && stiffness != 170 { stiffness = 170; damping = 14 }
        glow = max(0, glow - dt * 2.2)
        badgePop = max(0, badgePop - dt * 4)
    }

    var walking: Bool { state == .tool || abs(vx) > 6 }

    // MARK: Zeichnen

    private func snap(_ v: CGFloat) -> CGFloat { (v * 2).rounded() / 2 }   // auf Gerätepixel

    /// Zeichnet Clawd mit linker unterer Ecke bei (homeX + x, baseY). Gibt die rechte Kante der Figur zurück.
    @discardableResult
    func draw(homeX: CGFloat, baseY: CGFloat) -> CGFloat {
        let u = Clawd.u, gridW = Clawd.gridW, gridH = Clawd.gridH
        let idleSquash = state == .idle && t.truncatingRemainder(dividingBy: 2.4) < 0.18 && hopY == 0
        let compactSquash: CGFloat = state == .compacting ? (Int(t * 3) % 2 == 0 ? 2 : 1) : 0
        let squash: CGFloat = (idleSquash ? 1 : 0) + compactSquash
        let ox = snap(homeX + x)
        let oy = snap(baseY + hopY)
        let flip = variant == .side && facingRight

        if glow > 0 {
            clawdOrange.withAlphaComponent(0.30 * glow).setFill()
            NSBezierPath(roundedRect: NSRect(x: ox - 4, y: oy - 2, width: gridW * u + 8, height: gridH * u + 4),
                         xRadius: 8, yRadius: 8).fill()
        }

        func px(_ gx: CGFloat, _ gy: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor) {
            let X = flip ? gridW - gx - w : gx
            c.setFill()
            NSRect(x: ox + X * u, y: oy + (gridH - gy - h) * u, width: w * u, height: h * u).fill()
        }

        let stepA = Int(t * 8) % 2 == 0
        let waving = state == .approval || t < waveUntil
        let waveA = Int(t * 5) % 2 == 0

        // Beine
        let legs: [(CGFloat, NSColor)] = variant == .front
            ? [(4, clawdOrange), (8, clawdOrange), (14, clawdOrange), (18, clawdOrange)]
            : [(5, clawdOrange), (9, clawdOrange), (13, clawdOrange), (17, clawdShade)]
        for (i, (lx, c)) in legs.enumerated() {
            let lifted = walking && ((i % 2 == 0) == stepA)
            let top: CGFloat = 12 + squash + (lifted ? 1 : 0)
            px(lx, top, 2, max(1, 16 - top - (lifted ? 1 : 0)), c)
        }

        // Körper und Arme
        let by = squash
        let bodyH = 12 - (compactSquash > 0 ? compactSquash : 0)
        if variant == .front {
            px(4, by, 16, bodyH, clawdOrange)
            let lUp: CGFloat = waving && waveA ? -2 : 0
            let rUp: CGFloat = waving && !waveA ? -2 : 0
            px(0, 4 + by + lUp, 4, 4, clawdOrange)
            px(20, 4 + by + rUp, 4, 4, clawdOrange)
        } else {
            px(4, by, 12, bodyH, clawdOrange)
            px(16, by, 4, bodyH, clawdShade)
            let up: CGFloat = waving && waveA ? -3 : 0
            px(0, 5 + by + up, 4, 4, clawdOrange)
        }

        // Augen
        let eyes: [CGFloat] = variant == .front ? [6, 16] : [6, 12]
        let eyeY: CGFloat = (variant == .front ? 2 : 3) + by
        let glassesOn = glassesT >= 0
        if t < sadUntil {
            for e in eyes {   // X-Augen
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

        // Mund beim Fressen oder Kichern
        if t < chompUntil || t < giggleUntil {
            let open = Int(t * 10) % 2 == 0
            let mx: CGFloat = variant == .front ? 10 : 8
            px(mx, 6 + by, 4, open ? 3 : 1, clawdEye)
            if open { px(mx + 1, 7 + by, 2, 1, NSColor(srgbRed: 0.55, green: 0.18, blue: 0.16, alpha: 1)) }
        }

        // Sonnenbrille fällt in Pixelschritten
        if glassesOn && t >= sadUntil {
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

        // Rauchwölkchen bei Fehler
        if t < sadUntil {
            let k = (sadUntil - t)
            NSColor(white: 0.55, alpha: min(1, k)).setFill()
            let sx = ox + gridW * u - 4, sy = oy + gridH * u - 2 + (1.6 - k) * 4
            NSRect(x: snap(sx), y: snap(sy), width: 3, height: 3).fill()
            NSRect(x: snap(sx + 3), y: snap(sy + 2), width: 1.5, height: 1.5).fill()
        }

        let right = ox + gridW * u
        // Denkpunkte
        if state == .thinking || state == .compacting {
            let lit = Int(t * 3) % 4
            for i in 0..<3 {
                (i < lit ? NSColor(white: 0.85, alpha: 1) : NSColor(white: 0.3, alpha: 1)).setFill()
                NSRect(x: right + 3 + CGFloat(i) * 3, y: oy + 4, width: 1.5, height: 1.5).fill()
            }
        }
        // Subagenten: kleine Funken neben dem Körper
        if subagentCount > 0 {
            let n = min(3, subagentCount)
            for i in 0..<n {
                let phase = t * 4 + CGFloat(i) * 1.7
                let spark = 0.45 + 0.55 * abs(sin(phase))
                NSColor(srgbRed: 1, green: 0.85, blue: 0.35, alpha: spark).setFill()
                let sx = right + 2 + CGFloat(i) * 3.5
                let sy = oy + 14 + sin(phase * 1.3) * 2.5
                NSRect(x: snap(sx), y: snap(sy), width: 2, height: 2).fill()
            }
        }
        // Ausrufezeichen
        if state == .approval && Int(t * 4) % 2 == 0 {
            NSColor(srgbRed: 1, green: 0.8, blue: 0.2, alpha: 1).setFill()
            NSRect(x: right + 3, y: oy + 9, width: 3, height: 10.5).fill()
            NSRect(x: right + 3, y: oy + 3, width: 3, height: 3).fill()
        }
        // Zahl der Sessions
        if badge > 1 {
            let fs: CGFloat = 12 + 5 * badgePop
            let s = NSAttributedString(string: "\(badge)", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: fs, weight: .bold), .foregroundColor: NSColor.white])
            s.draw(at: NSPoint(x: right, y: oy + gridH * u - fs + 4))
        }
        return right
    }
}
