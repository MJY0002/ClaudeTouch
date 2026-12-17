// Menü-Panel: Klick auf Clawd in der Menüleiste lässt ein Panel von oben herunterklappen.
// Inhalt: Mini-Vorschau der Leiste, laufende Sessions, Schnellschalter, Knopf zu den Einstellungen.

import AppKit
import SwiftUI

final class MenuPanel {
    let model: AppModel
    private var panel: NSPanel?
    private var monitors: [Any] = []
    private var closing = false
    var isOpen: Bool { panel?.isVisible == true && !closing }

    init(model: AppModel) { self.model = model }

    func toggle(from button: NSStatusBarButton) { isOpen ? close() : open(from: button) }

    func open(from button: NSStatusBarButton) {
        guard let bw = button.window else { return }
        panel?.orderOut(nil); panel = nil
        let host = NSHostingView(rootView: MenuPanelView(model: model, close: { [weak self] in self?.close() }))
        let size = host.fittingSize

        // Glas-Hintergrund mit runden Ecken; Inhalt oben angeheftet, damit er beim Aufklappen von oben erscheint
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        container.wantsLayer = true
        container.layer?.cornerRadius = 14
        container.layer?.masksToBounds = true
        let glass = NSVisualEffectView(frame: container.bounds)
        glass.material = .popover; glass.blendingMode = .behindWindow; glass.state = .active
        glass.autoresizingMask = [.width, .height]
        container.addSubview(glass)
        host.frame = NSRect(origin: .zero, size: size)
        host.autoresizingMask = [.minYMargin]
        container.addSubview(host)

        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true
        p.level = .popUpMenu
        p.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        p.contentView = container

        let b = bw.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = (bw.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let x = min(max(b.midX - size.width / 2, screen.minX + 8), screen.maxX - size.width - 8)
        let top = b.minY - 6
        let end = NSRect(x: x, y: top - size.height, width: size.width, height: size.height)
        p.setFrame(NSRect(x: x, y: top - 1, width: size.width, height: 1), display: false)
        p.alphaValue = 0
        p.orderFrontRegardless()
        panel = p; closing = false

        // Von oben nach unten aufklappen
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1.0)
            p.animator().setFrame(end, display: true)
            p.animator().alphaValue = 1
        }, completionHandler: { p.invalidateShadow() })

        // Klick daneben oder Esc schließt
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.close() } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if e.keyCode == 53 { self?.close(); return nil }; return e } as Any)
    }

    /// Testhilfe: Panel-Inhalt als PNG speichern (mit dunklem Hintergrund statt Glas)
    func snapshot(to path: String) {
        guard let v = panel?.contentView else { log("Panel-Snapshot: kein Panel"); return }
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        log("Panel-Snapshot: \(path) \(Int(v.bounds.width))x\(Int(v.bounds.height)), Fenster \(panel!.frame)")
    }

    func close() {
        guard let p = panel, !closing else { return }
        closing = true
        monitors.forEach { NSEvent.removeMonitor($0) }; monitors.removeAll()
        var f = p.frame; f.origin.y = f.maxY - 1; f.size.height = 1
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            p.animator().setFrame(f, display: true)
            p.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            p.orderOut(nil)
            if self?.panel === p { self?.panel = nil }
            self?.closing = false
        })
    }
}

/// Kleine Live-Vorschau der Leiste
struct MiniBarPreview: NSViewRepresentable {
    let cfg: Config
    let session: Session?
    let count: Int
    func makeNSView(context: Context) -> Playfield { Playfield(kind: .preview, width: 316) }
    func updateNSView(_ v: Playfield, context: Context) {
        v.cfg = cfg
        v.showStrip = false
        v.session = nil   // nur Clawd, Text steht in der Sessionliste darunter
        v.sessionCount = count
        v.clawd.state = session?.state ?? .idle
    }
}

struct MenuPanelView: View {
    @ObservedObject var model: AppModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(Color.black)
                MiniBarPreview(cfg: model.cfg, session: model.sessions.first, count: model.sessions.count)
                    .frame(width: 316, height: 30)
            }
            .frame(height: 42)

            header(L("Sessions", "Sessions"))
            if model.sessions.isEmpty {
                Text(L("Gerade läuft keine Claude-Code-Session.", "No Claude Code session running."))
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                ForEach(model.sessions, id: \.id) { s in
                    Button { model.focus(s); close() } label: {
                        SessionRow(s: s).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(s.displayName), \(s.state.name)")
                    .accessibilityValue(s.toolLine ?? "")
                }
            }

            Divider()
            header(L("Schnellschalter", "Quick settings"))
            Picker("", selection: $model.cfg.mascotSide) {
                Text(L("Clawd links", "Clawd left")).tag("left")
                Text(L("Clawd rechts", "Clawd right")).tag("right")
            }.pickerStyle(.segmented).labelsHidden()
            Picker("", selection: $model.cfg.mascot) {
                Text(L("Vorne", "Front")).tag("front")
                Text(L("Seitlich", "Side")).tag("side")
            }.pickerStyle(.segmented).labelsHidden()
            switchRow(L("Siri-Kugel", "Siri orb"), $model.cfg.siriButton)
            switchRow(L("Begrüßung einmal am Tag", "Daily greeting"), $model.cfg.greeting)
            switchRow(L("Töne", "Sounds"), $model.cfg.sounds)

            Divider()
            HStack {
                Button(L("Einstellungen…", "Settings…")) { close(); model.onSettings?() }
                Button(L("Einrichtung…", "Setup…")) { close(); model.onOnboarding?() }
                Spacer()
                Button(L("Beenden", "Quit")) { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless).foregroundStyle(.primary)
        }
        .padding(14)
        .frame(width: 344)
    }

    private func header(_ t: String) -> some View {
        Text(t.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
    }

    private func switchRow(_ title: String, _ on: Binding<Bool>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Toggle("", isOn: on).labelsHidden().toggleStyle(.switch).controlSize(.mini)
        }
    }
}

struct SessionRow: View {
    let s: Session
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(color).frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(s.displayName).font(.body.weight(.medium)).lineLimit(1)
                Text(subtitle)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
            }
            Spacer()
            if let st = s.taskStarted, s.state != .idle, s.state != .done {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    let sec = Int(Date().timeIntervalSince(st))
                    Text(String(format: "%d:%02d", sec / 60, sec % 60)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 3)
    }
    private var subtitle: String {
        let base: String
        switch s.state {
        case .tool: base = s.toolLine ?? s.state.name
        case .approval: base = s.toolLine.map { "\(s.state.name) · \($0)" } ?? s.state.name
        default: base = s.state.name
        }
        if s.subagentCount > 0 {
            let n = s.subagentCount
            let extra = L(n == 1 ? "1 Agent" : "\(n) Agenten", n == 1 ? "1 agent" : "\(n) agents")
            return "\(base) · \(extra)"
        }
        return base
    }
    private var symbol: String {
        switch s.state {
        case .approval: return "exclamationmark.circle.fill"
        case .thinking: return "ellipsis.circle.fill"
        case .tool: return "gearshape.fill"
        case .compacting: return "arrow.down.right.and.arrow.up.left.circle.fill"
        case .done: return "checkmark.circle.fill"
        case .idle: return "moon.zzz.fill"
        }
    }
    private var color: Color {
        switch s.state {
        case .approval: return .orange
        case .thinking, .tool, .compacting: return .blue
        case .done: return .green
        case .idle: return .gray
        }
    }
}
