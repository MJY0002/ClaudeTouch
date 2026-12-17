// Einstellungsfenster (SwiftUI). Schreibt config.json; die Datei bleibt für Profis erhalten.

import AppKit
import SwiftUI
import ServiceManagement

final class AppModel: ObservableObject {
    @Published var cfg: Config { didSet { if cfg != oldValue { cfg.save(); onChange?(cfg) } } }
    @Published var hookStatus: HookInstaller.Status = HookInstaller.status()
    @Published var hookError: String?
    @Published var exportResult: String?
    @Published var confirmInstall = false
    @Published var sessions: [Session] = []
    var onChange: ((Config) -> Void)?
    var onGreet: (() -> Void)?
    var onSettings: (() -> Void)?
    var onOnboarding: (() -> Void)?
    /// Session auf der Touch Bar anpinnen (wie Session-Picker)
    var onPin: ((String) -> Void)?

    /// Bringt das Fenster nach vorn, in dem die Session läuft (Terminal, iTerm, Claude-App …):
    /// vom Prozess der Session die Elternprozesse hochgehen, bis eine echte App kommt.
    func focus(_ s: Session) {
        // Touch-Bar an diese Session koppeln (wie Session-Picker), nicht nur App vorholen
        onPin?(s.id)
        var pid = s.pid
        for _ in 0..<12 where pid > 1 {
            if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular {
                Self.activateRunning(app)
                log("Session vorgeholt: \(s.project) -> \(app.bundleIdentifier ?? "?")"); return
            }
            pid = parentPID(pid)
        }
        if let claude = NSRunningApplication.runningApplications(withBundleIdentifier: "com.anthropic.claudefordesktop").first {
            Self.activateRunning(claude)
        }
    }
    /// macOS 14+: `activate()`; 13: IgnoringOtherApps, sonst bleibt Terminal oft hinten
    private static func activateRunning(_ app: NSRunningApplication) {
        if #available(macOS 14.0, *) { _ = app.activate() }
        else { _ = app.activate(options: [.activateIgnoringOtherApps]) }
    }
    private func parentPID(_ pid: pid_t) -> pid_t {
        var info = kinfo_proc(); var size = MemoryLayout<kinfo_proc>.size
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return 0 }
        return info.kp_eproc.e_ppid
    }

    init(cfg: Config) { self.cfg = cfg }

    func refreshHookStatus() { hookStatus = HookInstaller.status() }

    func installHooks() {
        do { try HookInstaller.install(); hookError = nil } catch { hookError = error.localizedDescription; log("Hook-Installation fehlgeschlagen: \(error)") }
        refreshHookStatus()
    }
    func uninstallHooks() {
        do { try HookInstaller.uninstall(); hookError = nil } catch { hookError = error.localizedDescription }
        refreshHookStatus()
    }
}

/// Vorschau der Touch Bar im Fenster: dasselbe Spielfeld wie auf der echten Leiste
struct TouchBarPreview: NSViewRepresentable {
    let cfg: Config
    func makeNSView(context: Context) -> Playfield {
        let p = Playfield(kind: .preview, width: 685)
        p.session = nil
        return p
    }
    func updateNSView(_ v: Playfield, context: Context) { v.cfg = cfg }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section {
                ZStack {
                    RoundedRectangle(cornerRadius: 8).fill(Color.black)
                    TouchBarPreview(cfg: model.cfg).frame(width: 685, height: 30)
                }
                .frame(height: 44)
                Text(L("Vorschau – antippen lässt Clawd hüpfen.", "Preview – click to make Clawd hop.")).font(.caption).foregroundStyle(.secondary)
            }

            Section(L("Claude Code verbinden", "Connect Claude Code")) {
                HStack {
                    HStack(spacing: 8) {
                        Circle().fill(statusColor).frame(width: 10, height: 10)
                            .accessibilityHidden(true)
                        Text(statusText)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(statusText)
                    Spacer()
                    if model.hookStatus != .installed {
                        Button(L("Einrichten…", "Set up…")) { model.confirmInstall = true }.buttonStyle(.borderedProminent)
                    } else {
                        Button(L("Entfernen", "Remove")) { model.uninstallHooks() }
                    }
                }
                Text(L("ClaudeTouch trägt einen eigenen Hook in ~/.claude/settings.json ein. Vorher wird eine Sicherungskopie angelegt, fremde Einträge bleiben unverändert. „Entfernen“ nimmt genau diese Einträge wieder heraus. Neue Claude-Code-Sessions werden danach angezeigt, laufende erst nach einem Neustart.",
                       "ClaudeTouch adds its own hook to ~/.claude/settings.json. A backup is made first, other entries stay untouched. “Remove” takes exactly these entries out again. New Claude Code sessions show up afterwards, running ones after a restart."))
                    .font(.caption).foregroundStyle(.secondary)
                if let e = model.hookError { Text(e).foregroundStyle(.red).font(.caption) }
            }

            Section("Clawd") {
                Picker(L("Ansicht", "View"), selection: $model.cfg.mascot) {
                    Text(L("Vorne", "Front")).tag("front")
                    Text(L("Seitlich", "Side")).tag("side")
                }.pickerStyle(.segmented)
                Picker(L("Seite (links für Linkshänder)", "Side of the bar (left for left-handers)"), selection: $model.cfg.mascotSide) {
                    Text(L("Links", "Left")).tag("left")
                    Text(L("Rechts", "Right")).tag("right")
                }.pickerStyle(.segmented)
                Toggle(L("Aktuelles Tool neben Clawd zeigen", "Show current tool next to Clawd"), isOn: $model.cfg.showTool)
                Toggle(L("Laufzeit der Aufgabe zeigen", "Show task runtime"), isOn: $model.cfg.showRuntime)
            }

            Section(L("Leiste", "Touch Bar")) {
                Picker(L("ClaudeTouch belegt die Leiste", "ClaudeTouch takes the bar"), selection: $model.cfg.idlePosition) {
                    Text(L("In Terminals, Editoren und Claude (sonst normale Tasten)", "In terminals, editors and Claude (normal keys elsewhere)")).tag("apps")
                    Text(L("Immer, Clawd bleibt links", "Always, Clawd stays left")).tag("always")
                    Text(L("Nur bei Anfragen", "Only for requests")).tag("controlStrip")
                }
                Text(L("Bei „Immer“ verdeckt Clawd die Touch-Bar-Tasten anderer Apps. Mit dem ✕ links blendest du ihn für die aktuelle App aus; beim nächsten App-Wechsel ist er wieder da. Sonst wohnt er rechts im Control Strip.",
                       "With “Always” Clawd covers other apps’ Touch Bar keys. The ✕ on the left hides him for the current app; he returns on the next app switch. Otherwise he lives in the Control Strip on the right."))
                    .font(.caption).foregroundStyle(.secondary)
                Picker(L("Im Ruhezustand", "When idle"), selection: $model.cfg.idleBar) {
                    Text(L("Control Strip von macOS bleibt (mit ✕)", "Keep macOS Control Strip (with ✕)")).tag("appRegion")
                    Text(L("Ganze Breite, eigener Strip, ohne ✕", "Full width, own strip, no ✕")).tag("fullWidth")
                }
                Toggle(L("In anderen Apps Clawd neben der Siri-Kugel im Control Strip", "In other apps, Clawd next to the Siri orb in the Control Strip"), isOn: $model.cfg.clawdInStrip)
                Toggle(L("Eigener Mini-Strip rechts (Siri, Helligkeit, Lautstärke, Stumm)", "Own mini strip on the right (Siri, brightness, volume, mute)"), isOn: $model.cfg.ownStrip)
                Picker(L("Bei Anfragen", "For requests"), selection: $model.cfg.requestBar) {
                    Text(L("Ganze Breite (Knöpfe in der Mitte)", "Full width (buttons centered)")).tag("fullWidth")
                    Text(L("Control Strip bleibt", "Keep Control Strip")).tag("appRegion")
                }
                Toggle(L("Shortcut-Tasten auch während Anfragen", "Shortcut keys during requests"), isOn: $model.cfg.slashDuringRequest)
            }

            Section(L("Shortcut-Tasten", "Shortcut keys")) {
                if model.cfg.slashButtons.isEmpty {
                    Text(L("Noch keine Shortcut-Tasten. Füge welche hinzu – sie erscheinen auf der Touch Bar neben Clawd.",
                           "No shortcut keys yet. Add some – they appear on the Touch Bar next to Clawd."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach($model.cfg.slashButtons) { $b in
                    HStack {
                        TextField(L("Titel", "Title"), text: $b.title).frame(width: 120)
                        TextField(L("Text ans Terminal", "Text sent to terminal"), text: $b.text)
                        Button(role: .destructive) { model.cfg.slashButtons.removeAll { $0.id == b.id } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(L("Taste \(b.title) entfernen", "Remove key \(b.title)"))
                    }
                }
                Button(L("Taste hinzufügen", "Add key")) { model.cfg.slashButtons.append(SlashButton(title: "/model", text: "/model")) }
            }

            Section(L("Freigabe", "Approval")) {
                Text(L("Schilder: Erlauben · Ablehnen · Immer (config: centerButtons). Plan-Exit ohne Immer.",
                       "Chips: Allow · Deny · Always (config: centerButtons). Plan exit omits Always."))
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Text(L("Haltezeit Freigeben", "Hold time approve"))
                    Slider(value: $model.cfg.holdSeconds, in: 0.3...1.5, step: 0.1)
                        .accessibilityLabel(L("Haltezeit Freigeben", "Hold time approve"))
                        .accessibilityValue(String(format: "%.1f s", model.cfg.holdSeconds))
                    Text(String(format: "%.1f s", model.cfg.holdSeconds)).monospacedDigit().frame(width: 44)
                        .accessibilityHidden(true)
                }
                HStack {
                    Text(L("Haltezeit Immer erlauben", "Hold time always allow"))
                    Slider(value: $model.cfg.alwaysAllowHoldSeconds, in: 1...3, step: 0.1)
                        .accessibilityLabel(L("Haltezeit Immer erlauben", "Hold time always allow"))
                        .accessibilityValue(String(format: "%.1f s", model.cfg.alwaysAllowHoldSeconds))
                    Text(String(format: "%.1f s", model.cfg.alwaysAllowHoldSeconds)).monospacedDigit().frame(width: 44)
                        .accessibilityHidden(true)
                }
            }

            Section(L("App", "App")) {
                Picker(L("Sichtbar", "Visible"), selection: $model.cfg.visibility) {
                    Text(L("In der Menüleiste", "In the menu bar")).tag("menubar")
                    Text(L("Im Dock", "In the Dock")).tag("dock")
                    Text(L("Unsichtbar", "Hidden")).tag("hidden")
                }
                if model.cfg.visibility == "hidden" {
                    Text(L("Dieses Fenster öffnest du dann über ClaudeTouch im Programme-Ordner oder Spotlight.",
                           "Open this window again via ClaudeTouch in Applications or Spotlight.")).font(.caption).foregroundStyle(.secondary)
                }
                Toggle(L("Mit dem Mac starten", "Launch at login"), isOn: $model.cfg.launchAtLogin)
                Picker(L("Sprache", "Language"), selection: $model.cfg.language) {
                    Text(L("Wie macOS", "Like macOS")).tag("system")
                    Text("Deutsch").tag("de")
                    Text("English").tag("en")
                }
                Toggle(L("Siri-Kugel", "Siri orb"), isOn: $model.cfg.siriButton)
                Text(L("Antippen öffnet Siri AI, Halten startet sie zum Sprechen (braucht die Erlaubnis „Bedienungshilfen“, ebenso die Shortcuts).", "Tap opens Siri AI, hold starts it listening (needs Accessibility permission, as do the shortcuts)."))
                    .font(.caption).foregroundStyle(.secondary)
                Button(L("Bedienungshilfen öffnen…", "Open Accessibility…")) { _ = Keys.trusted(prompt: true); Keys.openAccessibilitySettings() }
                Toggle(L("Begrüßung einmal am Tag", "Daily greeting"), isOn: $model.cfg.greeting)
                HStack {
                    TextField(L("Name (leer = aus macOS)", "Name (empty = from macOS)"), text: $model.cfg.greetingName)
                    Button(L("Jetzt zeigen", "Show now")) { model.onGreet?() }
                }
            }

            Section {
                HStack {
                    Button(L("config.json öffnen", "Open config.json")) { NSWorkspace.shared.open(Paths.config) }
                    Button(L("Log zeigen", "Show log")) { NSWorkspace.shared.activateFileViewerSelecting([Paths.log]) }
                    Button(L("Logs exportieren…", "Export logs…")) {
                        do { let z = try LogExport.export(); model.exportResult = nil; NSWorkspace.shared.activateFileViewerSelecting([z]) }
                        catch { model.exportResult = error.localizedDescription }
                    }
                    .help(L("Packt Log, config.json und System-Infos als ZIP in den Ordner Downloads. Das Log enthält Projektnamen.",
                            "Packs log, config.json and system info as a ZIP into Downloads. The log contains project names."))
                    Spacer()
                    Button(L("ClaudeTouch beenden", "Quit ClaudeTouch")) { NSApp.terminate(nil) }
                }
                if let e = model.exportResult { Label(e, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.red) }
            }

            Section {
                Text(aboutLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .accessibilityLabel(aboutLine)
            }
        }
        .formStyle(.grouped)
        .frame(width: 760)
        .frame(minHeight: 560)
        .alert(L("Claude Code verbinden?", "Connect Claude Code?"), isPresented: $model.confirmInstall) {
            Button(L("Einrichten", "Set up")) { model.installHooks() }
            Button(L("Abbrechen", "Cancel"), role: .cancel) {}
        } message: {
            Text(L("ClaudeTouch ergänzt ~/.claude/settings.json um seinen Hook (mit Sicherungskopie). Der Hook schreibt nur lokale Statusdateien und beeinflusst Claude Code nicht.",
                   "ClaudeTouch adds its hook to ~/.claude/settings.json (with backup). The hook only writes local status files and does not affect Claude Code."))
        }
    }

    private var statusColor: Color {
        switch model.hookStatus { case .installed: return .green; case .partial: return .orange; case .notInstalled: return .gray }
    }
    private var statusText: String {
        switch model.hookStatus {
        case .installed: return L("Verbunden", "Connected")
        case .partial: return L("Teilweise eingerichtet", "Partially set up")
        case .notInstalled: return L("Noch nicht verbunden", "Not connected yet")
        }
    }

    /// Version + Credit (Lizenz verlangt Namensnennung)
    private var aboutLine: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "ClaudeTouch \(v) (\(b) · MJY)"
    }
}

final class SettingsWindow {
    private var window: NSWindow?
    let model: AppModel
    init(model: AppModel) { self.model = model }

    /// Schreibt das Fenster als PNG (für Tests, ohne Bildschirmaufnahme-Recht)
    func snapshot(to url: URL) {
        guard let v = window?.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    func show() {
        model.refreshHookStatus()
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            w.title = L("ClaudeTouch – Einstellungen", "ClaudeTouch Settings")
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.setContentSize(NSSize(width: 760, height: 560))
            w.center()
            window = w
        }
        if #available(macOS 14.0, *) { NSApp.activate() }
        else { NSApp.activate(ignoringOtherApps: true) }
        window?.makeKeyAndOrderFront(nil)
    }
}

enum LoginItem {
    static func apply(_ on: Bool) {
        let s = SMAppService.mainApp
        do {
            if on, s.status != .enabled { try s.register(); log("Anmeldeobjekt registriert") }
            if !on, s.status == .enabled { try s.unregister(); log("Anmeldeobjekt entfernt") }
        } catch { log("Anmeldeobjekt: \(error.localizedDescription)") }
    }
}
