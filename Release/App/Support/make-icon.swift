#!/usr/bin/env swift
// Zeichnet das ClaudeTouch-App-Icon (Clawd auf dunkler Kachel) und erzeugt AppIcon.iconset + AppIcon.icns.
// Aufruf: swift make-icon.swift [Ausgabeordner]   (Standard: Ordner dieses Skripts)
import AppKit

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1]
    : (URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().path)
let orange = NSColor(srgbRed: 200 / 255, green: 120 / 255, blue: 90 / 255, alpha: 1)   // #C8785A
let shade  = NSColor(srgbRed: 160 / 255, green: 92 / 255, blue: 66 / 255, alpha: 1)

func render(px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: px, height: px)
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    ctx.imageInterpolation = .none
    let s = CGFloat(px) / 1024
    // Kachel nach macOS-Vorlage: 824 von 1024, Radius ca. 185
    let tile = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let path = NSBezierPath(roundedRect: tile, xRadius: 185 * s, yRadius: 185 * s)
    NSGraphicsContext.saveGraphicsState()
    let sh = NSShadow()
    sh.shadowColor = NSColor(white: 0, alpha: 0.45); sh.shadowBlurRadius = 24 * s; sh.shadowOffset = NSSize(width: 0, height: -10 * s)
    sh.set()
    NSColor(white: 0.12, alpha: 1).setFill(); path.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    path.addClip()
    NSGradient(starting: NSColor(white: 0.20, alpha: 1), ending: NSColor(white: 0.09, alpha: 1))!
        .draw(in: tile, angle: -90)
    // warmer Schimmer hinter Clawd
    NSGradient(colors: [orange.withAlphaComponent(0.28), orange.withAlphaComponent(0)])!
        .draw(fromCenter: NSPoint(x: 512 * s, y: 500 * s), radius: 0, toCenter: NSPoint(x: 512 * s, y: 500 * s), radius: 400 * s, options: [])
    // Touch-Bar-Streifen unten
    NSColor(white: 1, alpha: 0.07).setFill()
    NSBezierPath(roundedRect: NSRect(x: 190 * s, y: 190 * s, width: 644 * s, height: 70 * s), xRadius: 22 * s, yRadius: 22 * s).fill()
    NSGraphicsContext.restoreGraphicsState()
    // Clawd: 24 x 16 Feinpixel, 1 Feinpixel = 22 (im 1024er Raster)
    let u = 22 * s, ox = (512 - 12 * 22) * s, oy = (540 - 8 * 22) * s
    func p(_ gx: CGFloat, _ gy: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor) {
        c.setFill()
        NSRect(x: ox + gx * u, y: oy + (16 - gy - h) * u, width: w * u, height: h * u).fill()
    }
    NSGraphicsContext.saveGraphicsState()
    let g = NSShadow(); g.shadowColor = orange.withAlphaComponent(0.55); g.shadowBlurRadius = 40 * s; g.set()
    p(4, 0, 16, 12, orange)
    NSGraphicsContext.restoreGraphicsState()
    for lx: CGFloat in [4, 8, 14, 18] { p(lx, 12, 2, 4, orange) }
    p(4, 0, 16, 12, orange); p(0, 4, 4, 4, orange); p(20, 4, 4, 4, orange)
    p(4, 10, 16, 2, shade.withAlphaComponent(0.5))
    p(6, 2, 2, 2, .black); p(16, 2, 2, 2, .black)
    NSGraphicsContext.current = nil
    return rep.representation(using: .png, properties: [:])!
}

let set = outDir + "/AppIcon.iconset"
try? FileManager.default.removeItem(atPath: set)
try! FileManager.default.createDirectory(atPath: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! render(px: base).write(to: URL(fileURLWithPath: "\(set)/icon_\(base)x\(base).png"))
    try! render(px: base * 2).write(to: URL(fileURLWithPath: "\(set)/icon_\(base)x\(base)@2x.png"))
}
let t = Process(); t.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
t.arguments = ["-c", "icns", set, "-o", outDir + "/AppIcon.icns"]
try! t.run(); t.waitUntilExit()
print("AppIcon.icns exit \(t.terminationStatus)")
