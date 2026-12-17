// Onboarding beim ersten Start: führt animiert durch alles, was ClaudeTouch braucht.
// Willkommen → Claude Code verbinden → Bedienungshilfen → Siri → Touch Bar & Start → Fertig.
// Berechtigungen werden live abgefragt; sobald macOS sie erteilt, springt das Häkchen auf.

import AppKit
import SwiftUI

final class OnboardingModel: ObservableObject {
    let app: AppModel
    @Published var step = 0
    @Published var forward = true
    @Published var axTrusted = Keys.trusted()
    @Published var appeared = false
    private var timer: Timer?
    var onFinish: (() -> Void)?

    static let steps = 6
    static let doneKey = "onboardingDone"
    static var isDone: Bool { UserDefaults.standard.integer(forKey: doneKey) >= 1 }

    init(app: AppModel) {
        self.app = app
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            let t = Keys.trusted()
            if t != self.axTrusted {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { self.axTrusted = t }
                if t { log("Onboarding: Bedienungshilfen erlaubt") }
            }
            if self.step == 1 { self.app.refreshHookStatus() }
        }
    }
    deinit { timer?.invalidate() }

    func go(_ to: Int) {
        let to = max(0, min(Self.steps - 1, to))
        forward = to > step
        withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) { step = to }
    }
    func next() { if step == Self.steps - 1 { finish() } else { go(step + 1) } }
    func back() { go(step - 1) }

    func finish() {
        UserDefaults.standard.set(1, forKey: Self.doneKey)
        log("Onboarding abgeschlossen")
        onFinish?()
    }
}

final class OnboardingWindow {
    let model: OnboardingModel
    private var window: NSWindow?

    init(app: AppModel) {
        model = OnboardingModel(app: app)
        model.onFinish = { [weak self] in self?.close() }
    }

    func show(step: Int = 0) {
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
            window = w
        }
        model.step = step
        model.appeared = false
        NSApp.activate(ignoringOtherApps: true)
        window?.alphaValue = 0
        window?.makeKeyAndOrderFront(nil)
        // Fenster weich einblenden, dann den Inhalt hereinfedern lassen
        NSAnimationContext.runAnimationGroup { ctx in ctx.duration = 0.35; window?.animator().alphaValue = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.75)) { self.model.appeared = true }
        }
    }

    func close() {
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
        .id("lang-" + app.cfg.language)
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
        default: return L("Weiter", "Continue")
        }
    }

    @ViewBuilder private func page(_ s: Int) -> some View {
        switch s {
        case 0: WelcomePage(app: app)
        case 1: HookPage(app: app)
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
        .animation(.easeInOut(duration: 0.8), value: step)
        .ignoresSafeArea()
    }
}

/// Großes Symbol, das sanft schwebt
struct FloatingIcon: View {
    let name: String
    let colors: [Color]
    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 84, height: 84)
                    .shadow(color: colors[0].opacity(0.45), radius: 16, y: 8)
                Image(systemName: name).font(.system(size: 38, weight: .semibold)).foregroundStyle(.white)
            }
            .offset(y: sin(t * 1.6) * 4)
            .rotationEffect(.degrees(sin(t * 1.1) * 2))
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
            Text(ok ? okText : missingText).font(.callout.weight(.medium))
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Capsule().fill(ok ? Color.green.opacity(0.14) : Color.primary.opacity(0.06)))
        .animation(.easeInOut(duration: 0.3), value: ok)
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
            PageHeader(title: L("Willkommen bei ClaudeTouch", "Welcome to ClaudeTouch"),
                       text: L("Clawd zeigt dir auf der Touch Bar, was Claude Code gerade macht, und gibt dir Shortcuts an die Hand. In ein paar Schritten ist alles eingerichtet.",
                               "Clawd shows on your Touch Bar what Claude Code is doing and gives you shortcuts. A few steps and you’re set."))
            Picker("", selection: $app.cfg.language) {
                Text(L("Wie macOS", "Like macOS")).tag("system")
                Text("Deutsch").tag("de")
                Text("English").tag("en")
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 380)
            .id(app.cfg.language)
            Spacer(minLength: 0)
        }
    }
}

struct HookPage: View {
    @ObservedObject var app: AppModel
    var body: some View {
        VStack(spacing: 22) {
            FloatingIcon(name: "point.3.connected.trianglepath.dotted", colors: [.blue, .purple])
            PageHeader(title: L("Claude Code verbinden", "Connect Claude Code"),
                       text: L("ClaudeTouch trägt einen kleinen Hook in ~/.claude/settings.json ein (mit Sicherungskopie). Er schreibt nur lokale Statusdateien und verändert Claude Code nicht.",
                               "ClaudeTouch adds a small hook to ~/.claude/settings.json (with backup). It only writes local status files and doesn’t change Claude Code."))
            StatusPill(ok: app.hookStatus == .installed,
                       okText: L("Verbunden", "Connected"),
                       missingText: app.hookStatus == .partial ? L("Teilweise eingerichtet", "Partially set up") : L("Noch nicht verbunden", "Not connected yet"))
            if app.hookStatus != .installed {
                Button(L("Jetzt verbinden", "Connect now")) { withAnimation { app.installHooks() } }
                    .buttonStyle(.bordered).controlSize(.large)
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
                       text: L("Damit die Shortcuts wie /clear in der Claude-App und im Terminal ankommen und die Siri-Kugel Siri zum Sprechen starten kann, muss ClaudeTouch Tastendrücke senden dürfen.",
                               "So shortcuts like /clear reach the Claude app and Terminal, and the Siri orb can start Siri, ClaudeTouch needs to send key presses."))
            StatusPill(ok: m.axTrusted, okText: L("Erlaubt", "Allowed"), missingText: L("Noch nicht erlaubt", "Not allowed yet"))
            if !m.axTrusted {
                VStack(spacing: 8) {
                    Button(L("Erlauben…", "Allow…")) { _ = Keys.trusted(prompt: true); Keys.openAccessibilitySettings() }
                        .buttonStyle(.bordered).controlSize(.large)
                    Text(L("In der Liste ClaudeTouch einschalten – das Häkchen hier springt dann von selbst auf.",
                           "Switch on ClaudeTouch in the list – the check here updates by itself."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
    }
}

struct SiriPage: View {
    @ObservedObject var app: AppModel
    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                if let img = SiriOrbView.sharedOrb {
                    TimelineView(.animation) { tl in
                        let t = tl.date.timeIntervalSinceReferenceDate
                        Image(nsImage: img).resizable().frame(width: 96, height: 96)
                            .scaleEffect(1 + sin(t * 2.2) * 0.04)
                            .shadow(color: .purple.opacity(0.4), radius: 18)
                    }
                } else {
                    FloatingIcon(name: "waveform", colors: [.purple, .pink])
                }
            }
            .frame(height: 100)
            PageHeader(title: L("Siri-Kugel", "Siri orb"),
                       text: L("Die neue Siri-Kugel sitzt in deiner Touch Bar. Antippen öffnet Siri, Halten startet sie direkt zum Sprechen.",
                               "The new Siri orb lives in your Touch Bar. Tap opens Siri, hold starts it listening right away."))
            Toggle(L("Siri-Kugel zeigen", "Show Siri orb"), isOn: $app.cfg.siriButton).toggleStyle(.switch)
            Button(L("Siri-Einstellungen öffnen…", "Open Siri settings…")) {
                if let u = URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension") { NSWorkspace.shared.open(u) }
            }
            .buttonStyle(.link)
        }
    }
}

struct TouchBarPage: View {
    @ObservedObject var app: AppModel
    var body: some View {
        VStack(spacing: 20) {
            FloatingIcon(name: "slider.horizontal.3", colors: [.orange, .red])
            PageHeader(title: L("Deine Touch Bar", "Your Touch Bar"),
                       text: L("Wähle, wo Clawd sitzt und wie ClaudeTouch auftritt. Alles lässt sich später in den Einstellungen ändern.",
                               "Choose where Clawd sits and how ClaudeTouch appears. You can change all of it later in Settings."))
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
                    Text("Dock").tag("dock")
                    Text(L("Versteckt", "Hidden")).tag("hidden")
                }.pickerStyle(.segmented)
                Toggle(L("Beim Anmelden starten", "Start at login"), isOn: $app.cfg.launchAtLogin)
                Toggle(L("Täglich begrüßen", "Greet daily"), isOn: $app.cfg.greeting)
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
        VStack(spacing: 22) {
            TimelineView(.animation) { tl in
                let t = tl.date.timeIntervalSinceReferenceDate
                ZStack {
                    ForEach(0..<10, id: \.self) { i in
                        let a = Double(i) / 10 * .pi * 2 + t * 0.6
                        Circle().fill([Color.orange, .pink, .purple, .blue, .green][i % 5])
                            .frame(width: 8, height: 8)
                            .offset(x: cos(a) * 62, y: sin(a) * 62)
                            .opacity(0.8)
                    }
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 64)).foregroundStyle(.green)
                        .scaleEffect(1 + sin(t * 2) * 0.03)
                }
            }
            .frame(height: 140)
            PageHeader(title: L("Alles bereit!", "All set!"),
                       text: L("Tippe auf der Touch Bar auf Clawd, um Shortcuts aufzuklappen. Klick in der Menüleiste auf Clawd öffnet das Panel.",
                               "Tap Clawd on the Touch Bar to reveal shortcuts. Click Clawd in the menu bar to open the panel."))
            VStack(alignment: .leading, spacing: 8) {
                StatusPill(ok: app.hookStatus == .installed, okText: L("Claude Code verbunden", "Claude Code connected"), missingText: L("Claude Code nicht verbunden", "Claude Code not connected"))
                    .onTapGesture { m.go(1) }
                StatusPill(ok: m.axTrusted, okText: L("Bedienungshilfen erlaubt", "Accessibility allowed"), missingText: L("Bedienungshilfen fehlen", "Accessibility missing"))
                    .onTapGesture { m.go(2) }
            }
        }
    }
}
