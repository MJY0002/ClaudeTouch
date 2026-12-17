#!/usr/bin/env swift
// Zeichnet das Hintergrundbild für DMG und PKG: dmg-background.png (660x400) und dmg-background@2x.png (1320x800).
// Layout: App-Symbol links (180,170), Programme-Ordner rechts (480,170), Pfeil dazwischen.
import AppKit

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1]
    : (URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().path)
let orange = NSColor(srgbRed: 200 / 255, green: 120 / 255, blue: 90 / 255, alpha: 1)

func render(scale: Int) -> Data {
    let W = 660 * scale, H = 400 * scale
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: 660, height: 400)   // 144 dpi bei @2x
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let t = NSAffineTransform(); t.scaleX(by: CGFloat(scale), yBy: CGFloat(scale)); t.concat()
    let full = NSRect(x: 0, y: 0, width: 660, height: 400)
    NSGradient(starting: NSColor(white: 0.17, alpha: 1), ending: NSColor(white: 0.09, alpha: 1))!.draw(in: full, angle: -90)
    NSGradient(colors: [orange.withAlphaComponent(0.10), orange.withAlphaComponent(0)])!
        .draw(fromCenter: NSPoint(x: 330, y: 330), radius: 0, toCenter: NSPoint(x: 330, y: 330), radius: 300, options: [])

    // Heller Streifen unter den Finder-Symbolbeschriftungen (dunkler Text auf dunklem Grund war unlesbar)
    // Icon-Mitte y≈170 von oben → Beschriftung darunter ≈ y 70…130 von unten
    let labelBand = NSRect(x: 0, y: 68, width: 660, height: 72)
    NSGradient(starting: NSColor(white: 0.88, alpha: 0.92), ending: NSColor(white: 0.14, alpha: 0))!
        .draw(in: labelBand, angle: 90)

    // Clawd (klein) + Titel oben mittig; Koordinaten y von unten
    let u: CGFloat = 2, cw = 24 * u, cx = 330 - cw / 2 - 90, cy: CGFloat = 340
    func p(_ gx: CGFloat, _ gy: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor) {
        c.setFill(); NSRect(x: cx + gx * u, y: cy + (16 - gy - h) * u - 16 * u / 2, width: w * u, height: h * u).fill()
    }
    for lx: CGFloat in [4, 8, 14, 18] { p(lx, 12, 2, 4, orange) }
    p(4, 0, 16, 12, orange); p(0, 4, 4, 4, orange); p(20, 4, 4, 4, orange)
    p(6, 2, 2, 2, .black); p(16, 2, 2, 2, .black)
    let title = NSAttributedString(string: "ClaudeTouch", attributes: [
        .font: NSFont.systemFont(ofSize: 30, weight: .semibold), .foregroundColor: NSColor(white: 0.96, alpha: 1)])
    title.draw(at: NSPoint(x: cx + cw + 14, y: cy - 18))

    // Pfeil von App (x 180) zu Programme (x 480), Höhe y=230 von unten (Finder y=170 von oben)
    let ay: CGFloat = 400 - 170
    orange.withAlphaComponent(0.9).setStroke(); orange.withAlphaComponent(0.9).setFill()
    let line = NSBezierPath(); line.lineWidth = 6; line.lineCapStyle = .round
    line.move(to: NSPoint(x: 260, y: ay)); line.line(to: NSPoint(x: 385, y: ay)); line.stroke()
    let head = NSBezierPath(); head.lineWidth = 6; head.lineCapStyle = .round; head.lineJoinStyle = .round
    head.move(to: NSPoint(x: 372, y: ay + 16)); head.line(to: NSPoint(x: 394, y: ay)); head.line(to: NSPoint(x: 372, y: ay - 16)); head.stroke()

    // Hinweis unten, zweisprachig
    let para = NSMutableParagraphStyle(); para.alignment = .center
    let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor(white: 0.62, alpha: 1), .paragraphStyle: para]
    NSAttributedString(string: "Zum Installieren ClaudeTouch auf Programme ziehen.", attributes: a)
        .draw(in: NSRect(x: 0, y: 52, width: 660, height: 18))
    NSAttributedString(string: "Drag ClaudeTouch onto Applications to install.", attributes: a)
        .draw(in: NSRect(x: 0, y: 34, width: 660, height: 18))
    NSGraphicsContext.current = nil
    return rep.representation(using: .png, properties: [:])!
}
try! render(scale: 1).write(to: URL(fileURLWithPath: outDir + "/dmg-background.png"))
try! render(scale: 2).write(to: URL(fileURLWithPath: outDir + "/dmg-background@2x.png"))
print("ok")
