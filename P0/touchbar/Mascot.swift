// Clawd als Pixel-Figur für die Touch Bar.
// Raster: 24 x 16 Feinpixel, 1 Feinpixel = 1,5 pt (3 Gerätepixel), Figur also 36 x 24 pt.
// Zwei Ansichten: .front (Vorderansicht) und .side (Seitenansicht, schaut nach links, dunkle Flanke).
// Bewegungen laufen über Federn (60 Hz), Posen wechseln in Pixel-Schritten.

import AppKit

enum MascotVariant: String, CaseIterable {
    case front, side
    var title: String { self == .front ? "Vorderansicht" : "Seitenansicht" }
}

enum SparkState: Int, CaseIterable {
    case idle, thinking, tool, approval, done
    var name: String { ["Idle", "Denkt", "Tool läuft", "Freigabe nötig", "Fertig"][rawValue] }
}

let clawdOrange = NSColor(srgbRed: 215 / 255, green: 119 / 255, blue: 87 / 255, alpha: 1)
let clawdShade  = NSColor(srgbRed: 160 / 255, green: 84 / 255, blue: 58 / 255, alpha: 1)
let clawdEye    = NSColor.black

final class MascotView: NSView {
    // Raster
    let u: CGFloat = 1.5
    let gridW: CGFloat = 24, gridH: CGFloat = 16
    var homeX: CGFloat = 4

    var variant: MascotVariant { didSet { needsDisplay = true } }
    var state: SparkState = .idle {
        didSet { if state != oldValue { stateChanged() } }
    }
    let label: String
    var badge = 1
    var onTap: (() -> Void)?

    // Bewegung
    var x: CGFloat = 0, vx: CGFloat = 0, tx: CGFloat = 0
    var stiffness: CGFloat = 170, damping: CGFloat = 14       // Überschwung ca. 0,13
    var hopY: CGFloat = 0, hopV: CGFloat = 0
    var facingRight = false
    var restFacingRight = false
    var greetingOnLeft = false

    // Zeit und Effekte
    var t: CGFloat = 0, stateT: CGFloat = 0
    var squintUntil: CGFloat = -1
    var waveUntil: CGFloat = -1
    var glassesT: CGFloat = -1
    var glow: CGFloat = 0, badgePop: CGFloat = 0
    var greeting: String?, greetingStart: CGFloat = 0

    // Bildraten-Messung
    var frames = 0, lastReport = Date()

    init(label: String, width: CGFloat, variant: MascotVariant) {
        self.label = label
        self.variant = variant
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 30))
        wantsLayer = true
        allowedTouchTypes = [.direct]
        let tap = NSClickGestureRecognizer(target: self, action: #selector(tapped))
        tap.allowedTouchTypes = [.direct]
        addGestureRecognizer(tap)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: NSSize { frame.size }

    @objc func tapped() { log("[\(label)] Clawd angetippt"); squint(0.6); hop(); onTap?() }

    // MARK: Aktionen

    func hop(_ height: CGFloat = 4) { hopV = sqrt(2 * 900 * height) }
    func squint(_ d: CGFloat) { squintUntil = t + d }
    func wave(_ d: CGFloat) { waveUntil = t + d }
    func flyOut(by d: CGFloat) { tx = d; log("[\(label)] Rausfliegen \(Int(d)) pt") }
    func flyBack() {
        tx = 0; glow = 1; badgePop = 1; squint(0.9)
        log("[\(label)] Rückflug (Feder, Glühen, Zahl-Pop, > <)")
    }
    func greet(_ text: String) { greeting = text; greetingStart = t }

    private func stateChanged() {
        stateT = 0
        if state == .done { glassesT = 0 } else { glassesT = -1 }
        needsDisplay = true
    }

    // MARK: Takt

    func step(dt: CGFloat) {
        t += dt; stateT += dt
        let a = -stiffness * (x - tx) - damping * vx
        vx += a * dt; x += vx * dt
        if vx > 25 { facingRight = true } else if vx < -25 { facingRight = false }
        if abs(vx) < 2 && abs(x - tx) < 0.5 && tx == 0 { facingRight = restFacingRight }

        if hopV != 0 || hopY > 0 {
            hopV -= 900 * dt; hopY += hopV * dt
            if hopY <= 0 { hopY = 0; hopV = 0 }
        }
        if glassesT >= 0 {
            let before = glassesT
            glassesT += dt
            if before < 0.45 && glassesT >= 0.45 { hop(3); glow = 0.8 }   // Brille sitzt -> kleiner Hüpfer
        }
        glow = max(0, glow - dt * 2.2)
        badgePop = max(0, badgePop - dt * 4)
        needsDisplay = true
    }

    // MARK: Zeichnen

    private func snap(_ v: CGFloat) -> CGFloat { (v * 2).rounded() / 2 }   // auf Gerätepixel

    override func draw(_ dirtyRect: NSRect) {
        frames += 1
        if Date().timeIntervalSince(lastReport) >= 5 {
            log("[\(label)] gezeichnete Bilder/s: \(String(format: "%.1f", Double(frames) / Date().timeIntervalSince(lastReport)))")
            frames = 0; lastReport = Date()
        }
        NSColor.black.setFill(); dirtyRect.fill()

        let walking = state == .tool || abs(vx) > 15
        let idleSquash = state == .idle && t.truncatingRemainder(dividingBy: 2.4) < 0.18 && hopY == 0
        let squash: CGFloat = idleSquash ? 1 : 0
        let ox = snap(homeX + x)
        let oy = snap(1 + hopY)
        let flip = variant == .side && facingRight

        if glow > 0 {
            clawdOrange.withAlphaComponent(0.30 * glow).setFill()
            NSBezierPath(roundedRect: NSRect(x: ox - 4, y: oy - 2, width: gridW * u + 8, height: gridH * u + 4),
                         xRadius: 8, yRadius: 8).fill()
        }

        // Rechteck im Raster, gy von oben gezählt
        func px(_ gx: CGFloat, _ gy: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor) {
            let X = flip ? gridW - gx - w : gx
            c.setFill()
            NSRect(x: ox + X * u, y: oy + (gridH - gy - h) * u, width: w * u, height: h * u).fill()
        }

        let stepA = Int(t * 8) % 2 == 0          // Laufschritt
        let waving = state == .approval || t < waveUntil
        let waveA = Int(t * 5) % 2 == 0

        // Beine (unten verankert, Körper sinkt beim Einfedern)
        let legs: [(CGFloat, NSColor)] = variant == .front
            ? [(4, clawdOrange), (8, clawdOrange), (14, clawdOrange), (18, clawdOrange)]
            : [(5, clawdOrange), (9, clawdOrange), (13, clawdOrange), (17, clawdShade)]
        for (i, (lx, c)) in legs.enumerated() {
            let lifted = walking && ((i % 2 == 0) == stepA)
            let top: CGFloat = 12 + squash + (lifted ? 1 : 0)
            px(lx, top, 2, 16 - top - (lifted ? 1 : 0), c)
        }

        let by = squash   // Körper-Versatz nach unten
        if variant == .front {
            px(4, by, 16, 12, clawdOrange)                                      // Körper
            let lUp: CGFloat = waving && waveA ? -2 : 0
            let rUp: CGFloat = waving && !waveA ? -2 : 0
            px(0, 4 + by + lUp, 4, 4, clawdOrange)                              // Arm links
            px(20, 4 + by + rUp, 4, 4, clawdOrange)                             // Arm rechts
        } else {
            px(4, by, 12, 12, clawdOrange)                                      // Front
            px(16, by, 4, 12, clawdShade)                                       // Flanke
            let up: CGFloat = waving && waveA ? -3 : 0
            px(0, 5 + by + up, 4, 4, clawdOrange)                               // Arm/Schnauze vorne
        }

        // Augen
        let eyes: [CGFloat] = variant == .front ? [6, 16] : [6, 12]
        let eyeY: CGFloat = (variant == .front ? 2 : 3) + by
        let glassesOn = glassesT >= 0
        if t < squintUntil {
            // > <  wie bei der Figur
            let l = eyes[0], r = eyes[1]
            px(l, eyeY - 1, 1, 1, clawdEye); px(l + 1, eyeY, 1, 1, clawdEye); px(l, eyeY + 1, 1, 1, clawdEye)
            px(r + 1, eyeY - 1, 1, 1, clawdEye); px(r, eyeY, 1, 1, clawdEye); px(r + 1, eyeY + 1, 1, 1, clawdEye)
        } else if !glassesOn {
            let blink = state != .approval && t.truncatingRemainder(dividingBy: 3.7) < 0.12
            var dx: CGFloat = 0, dy: CGFloat = 0
            if state == .thinking { dx = Int(stateT / 0.8) % 2 == 0 ? -1 : 1; dy = -1 }
            if state == .approval { dy = -1 }
            for e in eyes {
                if blink { px(e + dx, eyeY + 1, 2, 1, clawdEye) }
                else { px(e + dx, eyeY + dy, 2, 2, clawdEye) }
            }
        }

        // Sonnenbrille fällt in Pixelschritten von oben
        if glassesOn {
            let p = min(1, glassesT / 0.45)
            let drop = (((1 - p) * 10) / 2).rounded(.down) * 2
            let gy = eyeY - 1 - drop
            let white = NSColor.white
            if variant == .front {
                px(4, gy, 16, 1, clawdEye)                       // Bügel/Steg
                px(5, gy, 5, 3, clawdEye); px(14, gy, 5, 3, clawdEye)
                px(6, gy + 1, 1, 1, white); px(8, gy + 1, 1, 1, white)
                px(15, gy + 1, 1, 1, white); px(17, gy + 1, 1, 1, white)
            } else {
                px(4, gy, 16, 1, clawdEye)
                px(5, gy, 4, 3, clawdEye); px(11, gy, 4, 3, clawdEye)
                px(6, gy + 1, 1, 1, white); px(12, gy + 1, 1, 1, white)
            }
        }

        // Rechts neben der Figur: Denk-Punkte, Ausrufezeichen, Zahl
        let rx = ox + gridW * u + 3
        if state == .thinking {
            let lit = Int(t * 3) % 4
            for i in 0..<3 {
                (i < lit ? NSColor(white: 0.85, alpha: 1) : NSColor(white: 0.3, alpha: 1)).setFill()
                NSRect(x: rx + CGFloat(i) * 3, y: oy + 4, width: 1.5, height: 1.5).fill()
            }
        }
        if state == .approval && Int(t * 4) % 2 == 0 {
            NSColor(srgbRed: 1, green: 0.8, blue: 0.2, alpha: 1).setFill()
            NSRect(x: rx, y: oy + 9, width: 3, height: 10.5).fill()
            NSRect(x: rx, y: oy + 3, width: 3, height: 3).fill()
        }
        if badge > 1 {
            let fs: CGFloat = 12 + 5 * badgePop
            let s = NSAttributedString(string: "\(badge)", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: fs, weight: .bold),
                .foregroundColor: NSColor.white])
            s.draw(at: NSPoint(x: ox + gridW * u, y: bounds.height - fs - 2))
        }

        // Begrüßung im Schreibmaschinen-Stil
        if let g = greeting {
            let n = min(g.count, max(0, Int((t - greetingStart) * 20)))
            let s = NSAttributedString(string: String(g.prefix(n)), attributes: [
                .font: NSFont.systemFont(ofSize: 17, weight: .semibold),
                .foregroundColor: NSColor.white])
            let gx = greetingOnLeft ? ox - 14 - s.size().width : ox + gridW * u + 14
            s.draw(at: NSPoint(x: gx, y: (bounds.height - s.size().height) / 2))
        }
    }
}
