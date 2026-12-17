// Onboarding beim ersten Start: führt animiert durch alles, was ClaudeTouch braucht.
// Willkommen → Claude Code verbinden → Bedienungshilfen → Siri → Touch Bar & Start → Fertig.
// Variante B: Hook/AX/Session live spiegeln und erklären — kein Keys.submit / kein Auto-Tippen.
// Berechtigungen und Sessions werden live abgefragt; Häkchen springen von selbst auf.

import AppKit
import SwiftUI

final class OnboardingModel: ObservableObject {
    let app: AppModel
    @Published var step = 0
    @Published var forward = true
    @Published var axTrusted = Keys.trusted()
    @Published var appeared = false
    /// Live: mindestens eine Session-Datei sichtbar (Hook schreibt)
    @Published var sessionVisible = false
    /// Sekunden seit show() — für Messung (Log)
    private(set) var openedAt = Date()
    private var timer: Timer?
    private var loggedHook = false
    private var loggedAX = false
    private var loggedSession = false
    var onFinish: (() -> Void)?

    static let steps = 6
    static let doneKey = "onboardingDone"
    static var isDone: Bool { UserDefaults.standard.integer(forKey: doneKey) >= 1 }

    init(app: AppModel) {
        self.app = app
        // Polling erst in show()/startPolling() — sonst läuft der Timer ewig, wenn Onboarding schon erledigt ist
    }
    deinit { timer?.invalidate() }

    private func elapsed() -> String {
        String(format: "%.1fs", Date().timeIntervalSince(openedAt))
    }

    func startPolling() {
        guard timer == nil else { return }
        openedAt = Date()
        loggedHook = false; loggedAX = false; loggedSession = false
        axTrusted = Keys.trusted()
        app.refreshHookStatus()
        refreshSessionVisible()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            let t = Keys.trusted()
            if t != self.axTrusted {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { self.axTrusted = t }
                if t, !self.loggedAX {
                    self.loggedAX = true
                    log("Onboarding: Bedienungshilfen erlaubt @\(self.elapsed())")
                }
            }
            self.app.refreshHookStatus()
            if self.app.hookStatus == .installed, !self.loggedHook {
                self.loggedHook = true
                log("Onboarding: Hook verbunden @\(self.elapsed())")
            }
            self.refreshSessionVisible()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func refreshSessionVisible() {
        let n = app.sessions.count
        let vis = n > 0
        if vis != sessionVisible {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { sessionVisible = vis }
        }
        if vis, !loggedSession {
            loggedSession = true
            let name = app.sessions.first?.displayName ?? "?"
            log("Onboarding: Session sichtbar (\(name), \(n)) @\(elapsed())")
        }
    }

    func go(_ to: Int) {
        let to = max(0, min(Self.steps - 1, to))
        forward = to > step
        log("Onboarding: Schritt \(step) → \(to) @\(elapsed())")
        withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) { step = to }
    }
    func next() { if step == Self.steps - 1 { finish() } else { go(step + 1) } }
    func back() { go(step - 1) }

    func finish() {
        stopPolling()
        UserDefaults.standard.set(1, forKey: Self.doneKey)
        log("Onboarding abgeschlossen @\(elapsed()) (hook=\(app.hookStatus == .installed) ax=\(axTrusted) session=\(sessionVisible))")
        onFinish?()
    }

    func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    /// Vorschlag für den ersten Claude-Befehl (Zwischenablage, kein Auto-Tippen)
    static let firstPromptHint = "claude"

    /// Terminal öffnen — legt `claude` in die Zwischenablage; Nutzer tippt selbst ⌘V + Return
    func openTerminal(copyHint: Bool = true) {
        log("Onboarding: Terminal öffnen @\(elapsed())")
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
            log("Onboarding: Terminal.app nicht gefunden")
            return
        }
        // Erst Terminal finden, dann Zwischenablage — sonst wird sie bei Fehlschlag unnötig geleert
        if copyHint {
            let pb = NSPasteboard.general
            pb.clearContents()
            if !pb.setString(Self.firstPromptHint, forType: .string) {
                log("Onboarding: Zwischenablage konnte `claude` nicht setzen")
            }
        }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}

final class OnboardingWindow: NSObject, NSWindowDelegate {
    let model: OnboardingModel
    private var window: NSWindow?

    init(app: AppModel) {
        model = OnboardingModel(app: app)
        super.init()
        model.onFinish = { [weak self] in self?.close() }
    }

    func show(step: Int = 0) {
        model.startPolling()
        if window == nil {
            let host = NSHostingController(rootView: OnboardingView(m: model))
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.setContentSize(NSSize(width: 680, height: 540))
            w.center()
            w.delegate = self
            window = w
        }
        model.step = step
        model.appeared = false
        if #available(macOS 14.0, *) { NSApp.activate() }
        else { NSApp.activate(ignoringOtherApps: true) }
        window?.alphaValue = 0
        window?.makeKeyAndOrderFront(nil)
        // Fenster weich einblenden, dann den Inhalt hereinfedern lassen
        NSAnimationContext.runAnimationGroup { ctx in ctx.duration = 0.35; window?.animator().alphaValue = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.75)) { self.model.appeared = true }
        }
    }

    func windowWillClose(_ notification: Notification) {
        model.stopPolling()
    }

    func close() {
        model.stopPolling()
        guard let w = window else { return }
        NSAnimationContext.runAnimationGroup({ ctx in ctx.duration = 0.25; w.animator().alphaValue = 0 },
                                             completionHandler: { w.orderOut(nil) })
    }

    /// Testhilfe: Fensterinhalt als PNG
    func snapshot(to path: String) {
        guard let v = window?.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

// MARK: - Ansichten

struct OnboardingView: View {
    @ObservedObject var m: OnboardingModel
    @ObservedObject var app: AppModel
    init(m: OnboardingModel) { self.m = m; self.app = m.app }

    var body: some View {
        ZStack {
            AnimatedBackdrop(step: m.step)
            VStack(spacing: 0) {
                ZStack {
                    page(m.step)
                        .id(m.step)
                        .transition(.asymmetric(
                            insertion: .offset(x: m.forward ? 80 : -80).combined(with: .opacity),
                            removal: .offset(x: m.forward ? -80 : 80).combined(with: .opacity)))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 48)
                .padding(.top, 40)
                .opacity(m.appeared ? 1 : 0)
                .offset(y: m.appeared ? 0 : 24)

                footer
            }
        }
        .frame(width: 680, height: 540)
    }

    // Fußzeile: Fortschrittspunkte und Knöpfe
    private var footer: some View {
        HStack {
            if m.step > 0 && m.step < OnboardingModel.steps - 1 {
                Button(L("Zurück", "Back")) { m.back() }.buttonStyle(.borderless)
            }
            Spacer()
            HStack(spacing: 7) {
                ForEach(0..<OnboardingModel.steps, id: \.self) { i in
                    Capsule()
                        .fill(i == m.step ? Color.accentColor : Color.primary.opacity(0.18))
                        .frame(width: i == m.step ? 22 : 7, height: 7)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("Schritt \(m.step + 1) von \(OnboardingModel.steps)",
                                  "Step \(m.step + 1) of \(OnboardingModel.steps)"))
            .animation(.spring(response: 0.4, dampingFraction: 0.7), value: m.step)
            Spacer()
            Button(action: { m.next() }) {
                Text(primaryTitle).frame(minWidth: 110)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
        .background(.ultraThinMaterial)
    }

    private var primaryTitle: String {
        switch m.step {
        case 0: return L("Los geht’s", "Get started")
        case OnboardingModel.steps - 1: return L("Fertig", "Done")
        case 1 where app.hookStatus != .installed, 2 where !m.axTrusted: return L("Später", "Later")
        case 3: return L("Überspringen", "Skip")  // Siri optional — Toggle bleibt, CTA = weiter ohne Zwang
        default: return L("Weiter", "Continue")
        }
    }

    @ViewBuilder private func page(_ s: Int) -> some View {
        switch s {
        case 0: WelcomePage(app: app)
        case 1: HookPage(app: app, m: m)
        case 2: AccessibilityPage(m: m)
        case 3: SiriPage(app: app)
        case 4: TouchBarPage(app: app)
        default: DonePage(m: m, app: app)
        }
    }
}

/// Weicher, langsam wandernder Farbhintergrund; die Farben wechseln je Schritt
struct AnimatedBackdrop: View {
    let step: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let palettes: [[Color]] = [
        [Color(red: 0.85, green: 0.47, blue: 0.34), Color(red: 0.98, green: 0.72, blue: 0.45)],
        [Color(red: 0.36, green: 0.52, blue: 0.95), Color(red: 0.55, green: 0.38, blue: 0.92)],
        [Color(red: 0.22, green: 0.70, blue: 0.62), Color(red: 0.32, green: 0.55, blue: 0.95)],
        [Color(red: 0.62, green: 0.36, blue: 0.95), Color(red: 0.95, green: 0.40, blue: 0.62)],
        [Color(red: 0.95, green: 0.55, blue: 0.30), Color(red: 0.85, green: 0.35, blue: 0.45)],
        [Color(red: 0.30, green: 0.75, blue: 0.45), Color(red: 0.85, green: 0.47, blue: 0.34)],
    ]
    var body: some View {
        let p = Self.palettes[min(step, Self.palettes.count - 1)]
        Group {
            if reduceMotion {
                ZStack {
                    Color(nsColor: .windowBackgroundColor)
                    Circle().fill(p[0].opacity(0.18)).frame(width: 420).blur(radius: 90).offset(x: -140, y: -120)
                    Circle().fill(p[1].opacity(0.14)).frame(width: 380).blur(radius: 90).offset(x: 160, y: 100)
                }
            } else {
                TimelineView(.animation) { tl in
                    let t = tl.date.timeIntervalSinceReferenceDate
                    ZStack {
                        Color(nsColor: .windowBackgroundColor)
                        Circle().fill(p[0].opacity(0.22)).frame(width: 420).blur(radius: 90)
                            .offset(x: -170 + cos(t * 0.35) * 50, y: -150 + sin(t * 0.3) * 40)
                        Circle().fill(p[1].opacity(0.18)).frame(width: 380).blur(radius: 90)
                            .offset(x: 190 + sin(t * 0.28) * 60, y: 120 + cos(t * 0.33) * 40)
                    }
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.8), value: step)
        .ignoresSafeArea()
    }
}

/// Großes Symbol, das sanft schwebt
struct FloatingIcon: View {
    let name: String
    let colors: [Color]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let icon = ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 84, height: 84)
                .shadow(color: colors[0].opacity(0.45), radius: 16, y: 8)
            Image(systemName: name).font(.system(size: 38, weight: .semibold)).foregroundStyle(.white)
        }
        Group {
            if reduceMotion {
                icon
            } else {
                TimelineView(.animation) { tl in
                    let t = tl.date.timeIntervalSinceReferenceDate
                    icon
                        .offset(y: sin(t * 1.2) * 2.5)
                        .rotationEffect(.degrees(sin(t * 0.8) * 1.2))
                }
            }
        }
        .frame(height: 100)
    }
}

/// Titel und Text eines Schritts
struct PageHeader: View {
    let title: String
    let text: String
    var body: some View {
        VStack(spacing: 10) {
            Text(title).font(.system(size: 26, weight: .bold, design: .rounded)).multilineTextAlignment(.center)
            Text(text).font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 500)
        }
    }
}

/// Status-Zeile mit Häkchen, das beim Erfüllen aufspringt
struct StatusPill: View {
    let ok: Bool
    let okText: String
    let missingText: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(ok ? Color.green : Color.secondary)
                .scaleEffect(ok ? 1.15 : 1)
                .animation(.spring(response: 0.35, dampingFraction: 0.45), value: ok)
                .accessibilityHidden(true)
            Text(ok ? okText : missingText).font(.callout.weight(.medium))
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Capsule().fill(ok ? Color.green.opacity(0.14) : Color.primary.opacity(0.06)))
        .animation(.easeInOut(duration: 0.3), value: ok)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(ok ? okText : missingText)
    }
}

/// Lebende Touch-Bar-Vorschau mit Begrüßung
struct OnboardingBar: NSViewRepresentable {
    let cfg: Config
    let greeting: String
    func makeNSView(context: Context) -> Playfield {
        let p = Playfield(kind: .preview, width: 560)
        p.cfg = cfg
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { p.mode = .welcome(greeting) }
        return p
    }
    func updateNSView(_ v: Playfield, context: Context) { v.cfg = cfg }
}

func onboardingName(_ cfg: Config) -> String {
    let n = cfg.greetingName.trimmingCharacters(in: .whitespaces)
    if !n.isEmpty { return n }
    return NSFullUserName().split(separator: " ").first.map(String.init) ?? NSUserName()
}

struct WelcomePage: View {
    @ObservedObject var app: AppModel
    var body: some View {
        VStack(spacing: 26) {
            Spacer(minLength: 0)
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Color.black)
                    .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
                OnboardingBar(cfg: app.cfg, greeting: L("Hallo, ", "Hello, ") + onboardingName(app.cfg) + "!")
                    .frame(width: 560, height: 30)
            }
            .frame(width: 576, height: 44)
            PageHeader(title: L("Willkommen — Clawd ist da", "Welcome — Clawd’s here"),
                       text: L("Clawd sitzt auf der Touch Bar und zeigt, was Claude Code gerade tut. Kurz einrichten, dann bist du startklar.",
                               "Clawd lives on the Touch Bar and shows what Claude Code is doing. A short setup, then you’re ready."))
            Picker(L("Sprache", "Language"), selection: $app.cfg.language) {
                Text(L("System", "System")).tag("system")
                Text("Deutsch").tag("de")
                Text("English").tag("en")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 320)
            .accessibilityLabel(L("Sprache", "Language"))
            .id(app.cfg.language)
            Spacer(minLength: 0)
        }
    }
}

struct HookPage: View {
    @ObservedObject var app: AppModel
    @ObservedObject var m: OnboardingModel
    var body: some View {
        VStack(spacing: 18) {
            FloatingIcon(name: "point.3.connected.trianglepath.dotted", colors: [.blue, .purple])
            PageHeader(title: L("Claude Code verbinden", "Connect Claude Code"),
                       text: L("Ein kleiner Hook (mit Sicherung) schreibt nur lokale Statusdateien. Clawd liest mit — wir tippen nichts in dein Terminal.",
                               "A small hook (with backup) only writes local status files. Clawd listens in — we never type into your Terminal."))
            VStack(spacing: 8) {
                StatusPill(ok: app.hookStatus == .installed,
                           okText: L("Hook verbunden — Clawd hört zu", "Hook connected — Clawd is listening"),
                           missingText: app.hookStatus == .partial
                               ? L("Hook teilweise eingerichtet", "Hook partially set up")
                               : L("Hook noch nicht verbunden", "Hook not connected yet"))
                StatusPill(ok: m.sessionVisible,
                           okText: L("Session da — Clawd winkt auf der Leiste", "Session up — Clawd’s on the bar"),
                           missingText: L("Noch keine Session — Terminal öffnen", "No session yet — open Terminal"))
            }
            if app.hookStatus != .installed {
                Button(L("Jetzt verbinden", "Connect now")) { withAnimation { app.installHooks() } }
                    .buttonStyle(.borderedProminent).controlSize(.large)
            } else if !m.sessionVisible {
                VStack(spacing: 8) {
                    Button(L("Terminal öffnen", "Open Terminal")) { m.openTerminal() }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                    Text(L("`claude` liegt in der Zwischenablage — im Terminal ⌘V, dann Return. Danach eine kurze Frage stellen.",
                           "`claude` is on the clipboard — in Terminal press ⌘V, then Return. Then ask a short question."))
                        .font(.caption).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                }
            }
            if let e = app.hookError { Text(e).font(.caption).foregroundStyle(.red) }
        }
    }
}

struct AccessibilityPage: View {
    @ObservedObject var m: OnboardingModel
    var body: some View {
        VStack(spacing: 22) {
            FloatingIcon(name: "hand.tap.fill", colors: [.teal, .blue])
            PageHeader(title: L("Bedienungshilfen erlauben", "Allow Accessibility"),
                       text: L("Damit Clawds Shortcuts (/clear, /model …) und die Siri-Kugel ankommen, braucht ClaudeTouch die Erlaubnis für Tastendrücke.",
                               "So Clawd’s shortcuts (/clear, /model…) and the Siri orb work, ClaudeTouch needs permission to send key presses."))
            StatusPill(ok: m.axTrusted, okText: L("Erlaubt — Shortcuts können tippen", "Allowed — shortcuts can type"), missingText: L("Noch nicht erlaubt", "Not allowed yet"))
            if !m.axTrusted {
                VStack(spacing: 8) {
                    Button(L("Erlauben…", "Allow…")) { _ = Keys.trusted(prompt: true); Keys.openAccessibilitySettings() }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                    Text(L("In der Liste ClaudeTouch einschalten — das Häkchen springt von selbst auf.",
                           "Turn on ClaudeTouch in the list — the check updates by itself."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
    }
}

struct SiriPage: View {
    @ObservedObject var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                if let img = SiriOrbView.sharedOrb {
                    let orb = Image(nsImage: img).resizable().frame(width: 96, height: 96)
                        .shadow(color: .purple.opacity(0.4), radius: 18)
                    if reduceMotion {
                        orb
                    } else {
                        TimelineView(.animation) { tl in
                            let t = tl.date.timeIntervalSinceReferenceDate
                            orb.scaleEffect(1 + sin(t * 2.2) * 0.04)
                        }
                    }
                } else {
                    FloatingIcon(name: "waveform", colors: [.purple, .pink])
                }
            }
            .frame(height: 100)
            PageHeader(title: L("Siri-Kugel (optional)", "Siri orb (optional)"),
                       text: L("Antippen öffnet Siri, Halten startet sie zum Sprechen. Kannst du jederzeit in den Einstellungen ändern — oder überspringen.",
                               "Tap opens Siri, hold starts listening. Change anytime in Settings — or skip this step."))
            Toggle(L("Siri-Kugel zeigen", "Show Siri orb"), isOn: $app.cfg.siriButton).toggleStyle(.switch)
            if app.cfg.siriButton {
                Button(L("Siri-Einstellungen öffnen…", "Open Siri settings…")) {
                    if let u = URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension") { NSWorkspace.shared.open(u) }
                }
                .buttonStyle(.link)
            }
        }
    }
}

struct TouchBarPage: View {
    @ObservedObject var app: AppModel
    var body: some View {
        VStack(spacing: 20) {
            FloatingIcon(name: "slider.horizontal.3", colors: [.orange, .red])
            PageHeader(title: L("Wo Clawd sitzt", "Where Clawd sits"),
                       text: L("Seite, Ansicht und Menüleiste — später jederzeit änderbar.",
                               "Side, view, and menu bar — change anytime later."))
            Form {
                Picker(L("Clawd sitzt", "Clawd sits"), selection: $app.cfg.mascotSide) {
                    Text(L("Links", "Left")).tag("left")
                    Text(L("Rechts", "Right")).tag("right")
                }.pickerStyle(.segmented)
                Picker(L("Ansicht", "View"), selection: $app.cfg.mascot) {
                    Text(L("Vorne", "Front")).tag("front")
                    Text(L("Seitlich", "Side")).tag("side")
                }.pickerStyle(.segmented)
                Picker(L("App zeigen", "Show app"), selection: $app.cfg.visibility) {
                    Text(L("Menüleiste", "Menu bar")).tag("menubar")
                    Text(L("Dock", "Dock")).tag("dock")
                    Text(L("Unsichtbar", "Hidden")).tag("hidden")
                }.pickerStyle(.segmented)
                Toggle(L("Mit dem Mac starten", "Launch at login"), isOn: $app.cfg.launchAtLogin)
                Toggle(L("Begrüßung einmal am Tag", "Daily greeting"), isOn: $app.cfg.greeting)
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .frame(width: 440, height: 230)
        }
    }
}

struct DonePage: View {
    @ObservedObject var m: OnboardingModel
    @ObservedObject var app: AppModel
    var body: some View {
        VStack(spacing: 20) {
            // Weniger Showreel: ein Siegel, kein Partikel-Kreis
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 64))
                .foregroundStyle(.green)
                .frame(height: 90)
            PageHeader(title: L("Clawd ist startklar", "Clawd is ready"),
                       text: L("Touch Bar: Clawd antippen → Shortcuts. Menüleiste: Clawd → Panel.",
                               "Touch Bar: tap Clawd → shortcuts. Menu bar: Clawd → panel."))
            VStack(alignment: .leading, spacing: 8) {
                Button { m.go(1) } label: {
                    StatusPill(ok: app.hookStatus == .installed,
                               okText: L("Claude Code verbunden", "Claude Code connected"),
                               missingText: L("Claude Code nicht verbunden", "Claude Code not connected"))
                }
                .buttonStyle(.plain)
                .accessibilityHint(L("Zurück zum Verbinden", "Go back to connect"))
                Button { m.go(1) } label: {
                    StatusPill(ok: m.sessionVisible,
                               okText: L("Session sichtbar", "Session visible"),
                               missingText: L("Noch keine Session", "No session yet"))
                }
                .buttonStyle(.plain)
                .accessibilityHint(L("Zurück zum Verbinden", "Go back to connect"))
                Button { m.go(2) } label: {
                    StatusPill(ok: m.axTrusted,
                               okText: L("Bedienungshilfen erlaubt", "Accessibility allowed"),
                               missingText: L("Bedienungshilfen fehlen", "Accessibility missing"))
                }
                .buttonStyle(.plain)
                .accessibilityHint(L("Zurück zu Bedienungshilfen", "Go back to Accessibility"))
            }
            if app.hookStatus == .installed && !m.sessionVisible {
                VStack(spacing: 6) {
                    Button(L("Terminal öffnen (`claude` kopiert)", "Open Terminal (`claude` copied)")) { m.openTerminal() }
                        .buttonStyle(.borderedProminent)
                    Text(L("Im Terminal ⌘V, Return — dann eine kurze Frage.",
                           "In Terminal ⌘V, Return — then ask a short question."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
