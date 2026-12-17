// Menü-Panel: Klick auf Clawd in der Menüleiste lässt ein Panel von oben herunterklappen.
// Inhalt: Mini-Vorschau der Leiste, laufende Sessions, Schnellschalter, Knopf zu den Einstellungen.

import AppKit
import SwiftUI

/// Panel muss Tastaturfenster werden können, sonst kommt Esc nie an.
private final class KeyableMenuPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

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
        // Vorherige Monitore/Panel wegräumen (auch wenn open() ohne close() erneut kommt)
        monitors.forEach { NSEvent.removeMonitor($0) }; monitors.removeAll()
        panel?.orderOut(nil); panel = nil
        closing = false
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

        let p = KeyableMenuPanel(contentRect: NSRect(origin: .zero, size: size),
                                 styleMask: [.borderless, .nonactivatingPanel],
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
        // Kurz aktivieren, damit Esc den Local-Monitor erreicht (Panel bleibt nonactivating)
        if #available(macOS 14.0, *) { NSApp.activate() }
        else { NSApp.activate(ignoringOtherApps: true) }
        p.makeKeyAndOrderFront(nil)
        panel = p; closing = false

        // Von oben nach unten aufklappen
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1.0)
            p.animator().setFrame(end, display: true)
            p.animator().alphaValue = 1
        }, completionHandler: { p.invalidateShadow() })

        // Klick daneben oder Esc schließt (Esc nur, wenn Panel Tastaturfenster ist)
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.close() } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard e.keyCode == 53, self?.panel?.isKeyWindow == true else { return e }
            self?.close(); return nil
        } as Any)
    }

    /// Testhilfe: Panel-Inhalt als PNG speichern (mit dunklem Hintergrund statt Glas)
    func snapshot(to path: String) {
        guard let p = panel, let v = p.contentView,
              let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else {
            log("Panel-Snapshot: kein Panel"); return
        }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        log("Panel-Snapshot: \(path) \(Int(v.bounds.width))x\(Int(v.bounds.height)), Fenster \(p.frame)")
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

/// Kleine Live-Vorschau der Leiste (nur Clawd; Text steht in der Sessionliste darunter)
struct MiniBarPreview: NSViewRepresentable {
    let cfg: Config
    let session: Session?
    let count: Int
    let needsYou: Bool
    func makeNSView(context: Context) -> Playfield { Playfield(kind: .preview, width: 316) }
    func updateNSView(_ v: Playfield, context: Context) {
        v.cfg = cfg
        v.showStrip = false
        v.session = nil   // nur Clawd, Text steht in der Sessionliste darunter
        v.sessionCount = count
        v.clawd.state = session?.state ?? .idle
        v.clawd.subagentCount = session?.subagentCount ?? 0
        v.clawd.needsYou = needsYou || session?.needsYou == true
        let limited = session?.usageLimited == true
        v.clawd.hasError = session?.error == true && !limited
        v.clawd.usageLimited = limited
    }
}

struct MenuPanelView: View {
    @ObservedObject var model: AppModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(Color.black)
                MiniBarPreview(cfg: model.cfg,
                               session: model.sessions.first(where: \.needsYou) ?? model.sessions.first,
                               count: model.sessions.count,
                               needsYou: model.sessions.contains(where: \.needsYou))
                    .frame(width: 316, height: 30)
            }
            .frame(height: 42)

            header(L("Sessions", "Sessions"))
            if model.sessions.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("Gerade läuft keine Claude-Code-Session.", "No Claude Code session running."))
                        .font(.callout).foregroundStyle(.secondary)
                    Text(model.hookStatus == .installed
                         ? L("Starte Claude Code in einem Terminal oder in der Claude-App – dann erscheint die Session hier.",
                             "Start Claude Code in a terminal or the Claude app – the session will show up here.")
                         : L("Zuerst Claude Code verbinden (Einrichtung), dann eine Session starten.",
                             "Connect Claude Code first (Setup), then start a session."))
                        .font(.caption).foregroundStyle(.secondary)
                    if model.hookStatus != .installed {
                        Button(L("Einrichtung öffnen…", "Open setup…")) { close(); model.onOnboarding?() }
                            .buttonStyle(.borderless)
                    }
                }
            } else {
                ForEach(model.sessions, id: \.id) { s in
                    let row = SessionRow(s: s)
                    Button { model.focus(s); close() } label: {
                        row.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(s.displayName), \(row.subtitleForAccess)")
                    .accessibilityHint(L("Öffnet das Fenster der Session", "Brings the session window forward"))
                }
            }

            Divider()
            header(L("Schnellschalter", "Quick settings"))
            Picker(L("Seite", "Side"), selection: $model.cfg.mascotSide) {
                Text(L("Clawd links", "Clawd left")).tag("left")
                Text(L("Clawd rechts", "Clawd right")).tag("right")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel(L("Clawd-Seite", "Clawd side"))
            Picker(L("Ansicht", "View"), selection: $model.cfg.mascot) {
                Text(L("Vorne", "Front")).tag("front")
                Text(L("Seitlich", "Side")).tag("side")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityLabel(L("Ansicht", "View"))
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
            .accessibilityAddTraits(.isHeader)
    }

    private func switchRow(_ title: String, _ on: Binding<Bool>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Toggle("", isOn: on)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .accessibilityLabel(title)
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
    /// Für VoiceOver außerhalb der Zeile (Button-Label)
    var subtitleForAccess: String { subtitle }
    private var subtitle: String {
        let base: String
        if s.planExit { base = L("Plan bereit", "Plan ready") }
        else if s.askUser { base = L("Frage", "Question") }
        else {
            switch s.state {
            case .tool: base = s.toolLine ?? s.state.name
            case .approval: base = s.toolLine.map { "\(s.state.name) · \($0)" } ?? s.state.name
            default: base = s.state.name
            }
        }
        var parts = [base]
        if let pct = s.contextPct { parts.append(String(format: "%.0f%%", pct)) }
        if let label = Playfield.modelLabel(for: s.model) { parts.append(label) }
        if s.subagentCount > 0 {
            let n = s.subagentCount
            parts.append(L(n == 1 ? "1 Agent" : "\(n) Agenten", n == 1 ? "1 agent" : "\(n) agents"))
        }
        return parts.joined(separator: " · ")
    }
    private var symbol: String {
        if s.needsYou { return "exclamationmark.circle.fill" }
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
        if s.needsYou { return .orange }
        switch s.state {
        case .approval: return .orange
        case .thinking, .tool, .compacting: return .blue
        case .done: return .green
        case .idle: return .gray
        }
    }
}
