// Bedienelemente der Leiste: Halten-zum-Freigeben mit sichtbarem Fortschritt und Haptik.

import AppKit

final class HoldButton: NSView {
    var duration: TimeInterval = 0.6
    var command = "git push origin main" { didSet { needsDisplay = true } }
    var onConfirm: (() -> Void)?
    private var start: Date?
    private var progress: CGFloat = 0
    private var flash: CGFloat = 0

    init(width: CGFloat = 210) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 30))
        wantsLayer = true
        allowedTouchTypes = [.direct]
    }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: NSSize { frame.size }

    override func touchesBegan(with event: NSEvent) { start = Date(); log("[Halten] Finger auf") }
    override func touchesEnded(with event: NSEvent) { release("Finger weg") }
    override func touchesCancelled(with event: NSEvent) { release("abgebrochen") }

    private func release(_ why: String) {
        if start != nil { log("[Halten] \(why) bei \(Int(progress * 100)) % (nötig: \(duration) s)") }
        start = nil; progress = 0; needsDisplay = true
    }

    func step() {
        flash = max(0, flash - 1.0 / 60 * 3)
        if let s = start {
            progress = min(1, CGFloat(Date().timeIntervalSince(s) / duration))
            if progress >= 1 {
                log("[Halten] FREIGEGEBEN nach \(duration) s")
                start = nil; progress = 0; flash = 1
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
                onConfirm?()
            }
        }
        if start != nil || flash > 0 { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 1, dy: 1)
        let green = NSColor(srgbRed: 0.30, green: 0.72, blue: 0.40, alpha: 1)
        NSColor(white: 0.20, alpha: 1).setFill()
        NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill()
        if progress > 0 || flash > 0 {
            green.withAlphaComponent(flash > 0 ? flash : 0.9).setFill()
            let w = flash > 0 ? r.width : r.width * progress
            NSBezierPath(roundedRect: NSRect(x: r.minX, y: r.minY, width: w, height: r.height), xRadius: 6, yRadius: 6).fill()
        }
        // Zeile 1: Aktion, Zeile 2: Befehl (gekürzt)
        let title = NSAttributedString(string: "✓ Halten zum Freigeben", attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.white])
        let cmd = NSAttributedString(string: command, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 9.5, weight: .regular),
            .foregroundColor: NSColor(white: 0.85, alpha: 1)])
        title.draw(at: NSPoint(x: 9, y: 14))
        cmd.draw(with: NSRect(x: 9, y: 3, width: r.width - 14, height: 12),
                 options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}
