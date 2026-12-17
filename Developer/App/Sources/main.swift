// ClaudeTouch: zeigt Claude-Code-Sessions als Clawd auf der Touch Bar.

import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    var cfg = Config.load()
    let store = SessionStore()
    var controller: BarController!
    var model: AppModel!
    var settings: SettingsWindow!
    var watcher: ConfigWatcher?
    var status: NSStatusItem?
    let siri = SiriButton()
    var panel: MenuPanel!
    var onboarding: OnboardingWindow!

    func applicationDidFinishLaunching(_ n: Notification) {
        Lang.setting = cfg.language
        LogExport.trimLog()
        log("=== ClaudeTouch gestartet, macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        store.start()
        controller = BarController(store: store, cfg: cfg)
        siri.standalone = { [unowned self] in self.controller.barShown || !self.controller.trayVisible }
        controller.siriInTray = cfg.siriButton && cfg.clawdInStrip
        siri.enabled = cfg.siriButton
        model = AppModel(cfg: cfg)
        settings = SettingsWindow(model: model)
        model.onChange = { [weak self] c in self?.apply(c) }
        model.onGreet = { [weak self] in self?.controller.greetIfDue(force: true) }
        model.onSettings = { [weak self] in self?.openSettings() }
        model.onOnboarding = { [weak self] in self?.showOnboarding() }
        model.onPin = { [weak self] id in self?.store.pin(id, intentional: true) }
        panel = MenuPanel(model: model)
        onboarding = OnboardingWindow(app: model)
        if !OnboardingModel.isDone {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.onboarding.show() }
        }
        // Sessions fürs Menü-Panel mitschreiben (der Controller hört weiter selbst zu)
        let barHandler = store.onChange
        store.onChange = { [weak self] old, new in
            barHandler?(old, new)
            self?.model.sessions = new.sorted { $0.priority != $1.priority ? $0.priority > $1.priority : $0.updated > $1.updated }
        }
        model.sessions = store.sessions
        applyAppSettings()

        watcher = ConfigWatcher { [weak self] in
            guard let self else { return }
            if Config.fileIsOwnWrite { return }   // eigene Speicherung, kein Echo
            let c = Config.load()
            if c != self.cfg { log("config.json von außen geändert: \(c.changedKeys(from: self.cfg).joined(separator: ", "))"); self.model.cfg = c }
        }

        #if DEBUG_CHANNEL   // nur im Dev-Build: Fernsteuerung für Tests
        // Fernsteuerung für Tests (claudetouch-ctl)
        DistributedNotificationCenter.default().addObserver(forName: .init("de.mjy.claudetouch.cmd"), object: nil, queue: .main) { [weak self] n in
            guard let self, let c = n.object as? String else { return }
            log("Fernbefehl: \(c)")
            switch c {
            case "greet": self.controller.greetIfDue(force: true)
            case "rp": self.controller.refresh(represent: true)
            case "tap": self.controller.bar.simulateClawdTap()
            case let s where s.hasPrefix("eat "): self.controller.bar.simulateEat(Int(s.dropFirst(4)) ?? 0)
            case "siri-hold": SiriButton.listen()
            case "siri-mic":
                if let app = AX.app("com.apple.campo"), let m = AX.find(app, { (AX.attr($0, kAXIdentifierAttribute) as? String) == "voiceModeButton" }) {
                    var names: CFArray?; AXUIElementCopyActionNames(m, &names)
                    log("Mikro-Schalter: Wert=\(String(describing: AX.attr(m, kAXValueAttribute))) aktiviert=\(String(describing: AX.attr(m, kAXEnabledAttribute))) Aktionen=\((names as? [String]) ?? [])")
                } else { log("Mikro-Schalter nicht gefunden") }
            case let s where s.hasPrefix("shortcut "):
                if let i = Int(s.dropFirst(9)), self.cfg.slashButtons.indices.contains(i) { self.controller.sendShortcut(self.cfg.slashButtons[i]) }
            case "onboarding": self.onboarding.show()
            case let s where s.hasPrefix("onboarding-step "): self.onboarding.model.go(Int(s.dropFirst(16)) ?? 0)
            case let s where s.hasPrefix("onboarding-snap "): self.onboarding.snapshot(to: String(s.dropFirst(16)))
            case "vol": self.controller.bar.simulateOpenSlider(volume: true)
            case "bri": self.controller.bar.simulateOpenSlider(volume: false)
            case let s where s.hasPrefix("flash "): self.controller.bar.flash(String(s.dropFirst(6)))
            case let s where s.hasPrefix("siri-keys "): Keys.siriShortcut(String(s.dropFirst(10)))
            case "trusted": log("Bedienungshilfen: \(Keys.trusted())")
            case "focus-info":
                // Nur Art und Länge, nie den Inhalt (könnte privat sein)
                AX.enableElectron(Keys.claudeApp)
                let t = AX.focusedText()
                if let app = AX.app(Keys.claudeApp), let f = AX.attr(app, kAXFocusedUIElementAttribute) {
                    let e = f as! AXUIElement
                    let v = AX.attr(e, kAXValueAttribute)
                    let n = AX.attr(e, kAXNumberOfCharactersAttribute) as? Int
                    var names: CFArray?; AXUIElementCopyAttributeNames(e, &names)
                    log("Fokus-Element: \(AX.attr(e, kAXRoleAttribute) as? String ?? "?") / \(AX.attr(e, kAXSubroleAttribute) as? String ?? "-") Wert-Typ=\(v.map { String(describing: type(of: $0)) } ?? "nil") Zeichen=\(n ?? -1) Kinder=\(AX.children(e).count) Attribute=\(((names as? [String]) ?? []).joined(separator: ","))")
                }
                log("Fokus-Feld: vorne=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?") lesbar=\(t != nil) Länge=\(t?.count ?? -1)")
            case "panel": if let b = self.status?.button { self.panel.toggle(from: b) } else { log("Panel: kein Menüleisten-Symbol") }
            case let s where s.hasPrefix("panel-snap "): self.panel.snapshot(to: String(s.dropFirst(11)))
            case "tray-off": self.controller.debugTray(false)
            case "tray-on": self.controller.debugTray(true)
            case "siri-off": self.siri.enabled = false
            case "siri-on": self.siri.enabled = true
            case "bar-off": self.controller.debugDismiss()
            case "bar-on": self.controller.refresh(forceBar: true)
            case let m where m.hasPrefix("mode-"):
                UserDefaults.standard.set(String(m.dropFirst(5)), forKey: "reshowMode")
            case "settings": self.settings.show()
            case "export-logs": _ = try? LogExport.export()
            case "quit": NSApp.terminate(nil)
            case "snapshot": self.settings.snapshot(to: Paths.support.appendingPathComponent("settings-snapshot.png"))
            default: break
            }
        }
        #endif

        if HookInstaller.status() != .installed {
            settings.show()   // erster Start: Einwilligung im Fenster
        } else {
            // Script + optionale Subagent-Hooks nachziehen, ohne den Dialog zu öffnen
            _ = try? HookInstaller.install()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.controller.greetIfDue() }
    }

    private func apply(_ c: Config) {
        let langChanged = c.language != cfg.language
        cfg = c
        Lang.setting = c.language
        controller.cfg = c
        controller.siriInTray = c.siriButton && c.clawdInStrip
        siri.enabled = c.siriButton
        applyAppSettings()
        if langChanged { buildMenu() }
    }

    private func applyAppSettings() {
        switch cfg.visibility {
        case "dock":
            NSApp.setActivationPolicy(.regular)
            removeStatusItem()
        case "hidden":
            NSApp.setActivationPolicy(.accessory)
            removeStatusItem()
        default:
            NSApp.setActivationPolicy(.accessory)
            if status == nil { status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength) }
            buildMenu()
        }
        LoginItem.apply(cfg.launchAtLogin && Bundle.main.bundlePath.hasPrefix("/Applications"))
    }

    private func removeStatusItem() {
        if let s = status { NSStatusBar.system.removeStatusItem(s); status = nil }
    }

    private func buildMenu() {
        guard let status else { return }
        if let b = status.button {
            b.image = menuIcon()
            b.toolTip = "ClaudeTouch"
            b.target = self
            b.action = #selector(statusClicked(_:))
            b.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        let m = NSMenu()
        let s = NSMenuItem(title: L("Einstellungen…", "Settings…"), action: #selector(openSettings), keyEquivalent: ",")
        s.target = self; m.addItem(s)
        let g = NSMenuItem(title: L("Begrüßung zeigen", "Show greeting"), action: #selector(greet), keyEquivalent: "")
        g.target = self; m.addItem(g)
        let o = NSMenuItem(title: L("Einrichtung erneut zeigen…", "Show setup again…"), action: #selector(showOnboarding), keyEquivalent: "")
        o.target = self; m.addItem(o)
        m.addItem(.separator())
        m.addItem(NSMenuItem(title: L("ClaudeTouch beenden", "Quit ClaudeTouch"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusMenu = m
    }

    private var statusMenu: NSMenu?

    /// Linksklick: Panel klappt von oben herunter. Rechtsklick (oder ctrl): klassisches Menü.
    @objc private func statusClicked(_ sender: NSStatusBarButton) {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true, let m = statusMenu, let status {
            panel.close()
            status.menu = m; sender.performClick(nil); status.menu = nil
        } else {
            panel.toggle(from: sender)
        }
    }

    /// Kleiner Clawd als Vorlage-Bild für die Menüleiste
    private func menuIcon() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 14), flipped: false) { _ in
            let u: CGFloat = 0.75
            NSColor.black.setFill()
            func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) { NSRect(x: x * u, y: (16 - y - h) * u + 1, width: w * u, height: h * u).fill() }
            r(4, 0, 16, 12); r(0, 4, 4, 4); r(20, 4, 4, 4)
            for lx in [4, 8, 14, 18] as [CGFloat] { r(lx, 12, 2, 4) }
            NSGraphicsContext.current?.compositingOperation = .clear
            r(6, 2, 2, 2); r(16, 2, 2, 2)
            return true
        }
        img.isTemplate = true
        return img
    }

    @objc func openSettings() { settings.show() }
    @objc func showOnboarding() { onboarding.show() }
    @objc func greet() { controller.greetIfDue(force: true) }

    // Klick auf die App (Programme-Ordner, Spotlight, Dock) öffnet immer das Fenster
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings.show(); return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ n: Notification) {
        Keys.releaseModifiers()
        watcher?.stop()
        store.stop()
        controller?.shutdown(); siri.shutdown(); log("=== beendet")
    }
}

// Prüfmodus für den Installer, ohne die echte settings.json anzufassen:
//   ClaudeTouch --test-installer <pfad>
let args = CommandLine.arguments
if args.count >= 3, args[1] == "--test-installer" {
    let url = URL(fileURLWithPath: args[2])
    do {
        print("vorher:", HookInstaller.status(url))
        print("install geändert:", try HookInstaller.install(url, copyScript: false))
        print("nachher:", HookInstaller.status(url))
        print("install nochmal geändert:", try HookInstaller.install(url, copyScript: false))
        let mid = try String(contentsOf: url, encoding: .utf8)
        print("uninstall geändert:", try HookInstaller.uninstall(url))
        print("am Ende:", HookInstaller.status(url))
        print("--- Zwischenstand ---\n" + mid)
    } catch { print("FEHLER:", error) }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
// SIGTERM/SIGINT/SIGHUP sauber beenden, sonst bleiben Leiste und Control-Strip-Eintrag stehen
var signalSources: [DispatchSourceSignal] = []
for sig in [SIGTERM, SIGINT, SIGHUP] {
    signal(sig, SIG_IGN)
    let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    src.setEventHandler { NSApp.terminate(nil) }
    src.resume()
    signalSources.append(src)
}
app.run()
