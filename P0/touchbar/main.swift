// ClaudeTouch P0: Touch-Bar-Machbarkeitstest.
// Prüft: Control-Strip-Eintrag mit animiertem Funken, systemweite modale Leiste
// (mit und ohne Control Strip), Halten-zum-Freigeben, Feder-Animation, Bildrate.
// Alle Beobachtungen landen in ~/Library/Application Support/ClaudeTouch/p0-touchbar.log

import AppKit

// MARK: - Log

let logURL: URL = {
    let dir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/ClaudeTouch")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir.appendingPathComponent("p0-touchbar.log")
}()

func log(_ s: String) {
    let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"
    let line = "\(f.string(from: Date()))  \(s)\n"
    print(line, terminator: "")
    if let h = try? FileHandle(forWritingTo: logURL) {
        h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close()
    } else {
        try? line.data(using: .utf8)!.write(to: logURL)
    }
}

// MARK: - Private DFR-Funktion per dlsym (nicht im SDK)

typealias SetPresenceFn = @convention(c) (NSString, Bool) -> Void
let dfr = dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_NOW)
func setControlStripPresence(_ id: NSTouchBarItem.Identifier, _ on: Bool) {
    guard let sym = dlsym(dfr, "DFRElementSetControlStripPresenceForIdentifier") else {
        log("FEHLER: DFRElementSetControlStripPresenceForIdentifier nicht gefunden"); return
    }
    unsafeBitCast(sym, to: SetPresenceFn.self)(id.rawValue as NSString, on)
}

// MARK: - App

func greetingText(_ cfg: Config) -> String {
    var name = cfg.greetingName.trimmingCharacters(in: .whitespaces)
    if name.isEmpty {
        name = NSFullUserName().split(separator: " ").first.map(String.init) ?? NSUserName()
    }
    let german = Locale.preferredLanguages.first?.hasPrefix("de") ?? false
    return german ? "Hallo, \(name)!" : "Welcome, \(name)!"
}

final class App: NSObject, NSApplicationDelegate {
    let trayID = NSTouchBarItem.Identifier("de.mjy.claudetouch.p0.tray")

    var cfg = Config.load()
    var watcher: ConfigWatcher?
    var status: NSStatusItem!
    var trayItem: NSCustomTouchBarItem!
    lazy var trayMascot = MascotView(label: "Control Strip", width: 52, variant: variantFromCfg)
    lazy var barMascot = MascotView(label: "Leiste", width: 64, variant: variantFromCfg)
    lazy var welcomeMascot = MascotView(label: "Begrüßung", width: 600, variant: variantFromCfg)
    var mascots: [MascotView] { [trayMascot, barMascot, welcomeMascot] }
    let hold = HoldButton()
    var modalBar: NSTouchBar?
    var requestOpen = false
    var welcoming = false
    /// Nutzer hat die Leiste mit dem System-✕ geschlossen -> Clawd wohnt im Control Strip, bis er angetippt wird
    var minimized = false
    var stateTimer: Timer?

    var variantFromCfg: MascotVariant { MascotVariant(rawValue: cfg.mascot) ?? .front }
    var left: Bool { cfg.mascotSide != "right" }

    func applicationDidFinishLaunching(_ n: Notification) {
        log("=== P0 gestartet, macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        log("Konfiguration: \(Config.url.path)")
        buildMenu()

        trayMascot.onTap = { [weak self] in
            guard let self else { return }
            if self.minimized { self.minimized = false; log("Leiste wiederhergestellt"); self.showIdleOrRequest() }
            else { self.simulateRequest() }
        }
        barMascot.onTap = { log("[Leiste] Clawd angetippt (später: wartende Sessions durchblättern)") }
        hold.onConfirm = { [weak self] in self?.resolveRequest(approved: true) }

        installTray()
        applyConfig()
        watcher = ConfigWatcher { [weak self] in
            guard let self else { return }
            let new = Config.load()
            if new != self.cfg { self.cfg = new; log("config.json neu geladen"); self.applyConfig() }
        }

        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            guard let self else { return }
            for v in self.mascots { v.step(dt: 1.0 / 60) }
            self.hold.step()
        }
        RunLoop.main.add(timer, forMode: .common)

        // Wachhund: Das System-✕ schließt die Leiste an der App vorbei. Erkennen über isVisible,
        // dann Clawd in den Control Strip setzen (sonst steht dort nur ein graues Ersatzsymbol).
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            if let b = self.modalBar, !b.isVisible, !self.welcoming {
                log("Leiste vom System geschlossen (✕)")
                self.modalBar = nil
                if !self.requestOpen { self.minimized = true }
            }
            if self.modalBar == nil { setControlStripPresence(self.trayID, true) }
        }

        DistributedNotificationCenter.default().addObserver(forName: .init("de.mjy.claudetouch.p0.cmd"), object: nil, queue: .main) { [weak self] n in
            guard let self, let c = n.object as? String else { return }
            log("Fernbefehl: \(c)")
            switch c {
            case "request": self.simulateRequest()
            case "approve": self.resolveRequest(approved: true)
            case "deny": self.resolveRequest(approved: false)
            case "welcome": self.welcome()
            case "add": self.addSession()
            case "cycle": self.toggleCycle()
            case "s0", "s1", "s2", "s3", "s4": self.setState(SparkState(rawValue: Int(c.dropFirst())!)!)
            case "minimize": if let b = self.modalBar { NSTouchBar.minimizeSystemModalTouchBar(b) }
            case "visible": log("isVisible = \(self.modalBar?.isVisible.description ?? "keine Leiste")")
            case "quit": self.quit()
            default: log("unbekannt: \(c)")
            }
        }

        if cfg.greeting {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.welcome() }
        }
    }

    // MARK: Konfiguration anwenden

    func applyConfig() {
        for m in mascots { m.variant = variantFromCfg }
        hold.duration = cfg.holdSeconds
        // Clawd links schaut nach innen (rechts), rechts schaut er nach links
        barMascot.restFacingRight = left
        barMascot.homeX = left ? 4 : barMascot.frame.width - 40
        buildMenu()
        if !welcoming { showIdleOrRequest() }
    }

    // MARK: Control Strip

    func installTray() {
        trayItem = NSCustomTouchBarItem(identifier: trayID)
        trayItem.view = trayMascot
        NSTouchBarItem.addSystemTrayItem(trayItem)
        setControlStripPresence(trayID, true)
    }

    // MARK: Leisten

    func present(_ bar: NSTouchBar, full: Bool) {
        if let old = modalBar, old !== bar { NSTouchBar.dismissSystemModalTouchBar(old) }
        modalBar = bar
        NSTouchBar.presentSystemModalTouchBar(bar, placement: full ? 1 : 0, systemTrayItemIdentifier: trayID)
    }

    func dismissBar() {
        guard let b = modalBar else { return }
        NSTouchBar.dismissSystemModalTouchBar(b); modalBar = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if self.cfg.idlePosition == "controlStrip" { setControlStripPresence(self.trayID, true) }
        }
    }

    /// Baut die Leiste: Clawd auf seiner Seite, Hauptknöpfe zentriert, Slash-Commands gegenüber.
    func makeBar(withRequest: Bool) -> NSTouchBar {
        let bar = NSTouchBar()
        var items: [NSTouchBarItem] = []
        var ids: [NSTouchBarItem.Identifier] = []

        let mascotItem = NSCustomTouchBarItem(identifier: .init("ct.mascot"))
        mascotItem.view = barMascot
        items.append(mascotItem)

        var slashIDs: [NSTouchBarItem.Identifier] = []
        let showSlash = !withRequest || cfg.slashDuringRequest
        for (i, s) in cfg.slashButtons.enumerated() where showSlash {
            let it = NSCustomTouchBarItem(identifier: .init("ct.slash.\(i)"))
            let b = NSButton(title: s.title, target: self, action: #selector(slashTapped(_:)))
            b.tag = i
            it.view = b
            items.append(it); slashIDs.append(it.identifier)
        }

        var center: NSTouchBarItem.Identifier?
        if withRequest {
            var groupItems: [NSTouchBarItem] = []
            for name in cfg.centerButtons {
                let it = NSCustomTouchBarItem(identifier: .init("ct.center.\(name)"))
                switch name {
                case "approve": it.view = hold
                case "deny":
                    let b = NSButton(title: "✕ Ablehnen", target: self, action: #selector(denyTapped))
                    b.bezelColor = NSColor(srgbRed: 0.62, green: 0.20, blue: 0.20, alpha: 1)
                    it.view = b
                case "esc": it.view = NSButton(title: "Esc", target: self, action: #selector(escTapped))
                case "focus": it.view = NSButton(title: "Fenster", target: self, action: #selector(focusTapped))
                default: continue
                }
                groupItems.append(it)
            }
            let group = NSGroupTouchBarItem(identifier: .init("ct.center"), items: groupItems)
            items.append(group)
            center = group.identifier
            bar.principalItemIdentifier = group.identifier
        }

        if left {
            ids = [mascotItem.identifier, .flexibleSpace]
            if let c = center { ids += [c, .flexibleSpace] }
            ids += slashIDs
        } else {
            ids = slashIDs + [.flexibleSpace]
            if let c = center { ids += [c, .flexibleSpace] }
            ids += [mascotItem.identifier]
        }
        bar.templateItems = Set(items)
        bar.defaultItemIdentifiers = ids
        return bar
    }

    func showIdleOrRequest() {
        if requestOpen {
            present(makeBar(withRequest: true), full: cfg.requestBar == "fullWidth")
        } else if cfg.idlePosition == "left" && !minimized {
            present(makeBar(withRequest: false), full: cfg.idleBar == "fullWidth")
        } else {
            dismissBar()
        }
    }

    // MARK: Anfrage (Simulation, später echte PermissionRequest-Hooks)

    @objc func simulateRequest() {
        requestOpen = true
        hold.command = "git push origin main"
        setState(.approval)
        log("Anfrage simuliert")
        showIdleOrRequest()
        barMascot.hop()
    }

    func resolveRequest(approved: Bool) {
        guard requestOpen else { return }
        requestOpen = false
        log(approved ? "Anfrage freigegeben" : "Anfrage abgelehnt")
        setState(approved ? .tool : .idle)
        for m in [trayMascot, barMascot] { approved ? m.flyBack() : m.hop(2) }
        showIdleOrRequest()
    }

    @objc func denyTapped() { log("[Knopf] Ablehnen"); resolveRequest(approved: false) }
    @objc func escTapped() { log("[Knopf] Esc (P3: Tastendruck ans Terminal)") }
    @objc func focusTapped() { log("[Knopf] Fenster nach vorne (P3)") }
    @objc func slashTapped(_ b: NSButton) {
        let s = cfg.slashButtons[b.tag]
        log("[Slash] \(s.title) -> \"\(s.text)\" (P3: an Terminal-Tab)")
        barMascot.squint(0.4)
    }

    // MARK: Begrüßung

    @objc func welcome() {
        welcoming = true
        let w = welcomeMascot
        w.state = .idle
        w.greeting = nil
        w.greetingOnLeft = !left
        w.restFacingRight = left
        w.homeX = left ? 4 : w.frame.width - 40
        w.x = left ? -70 : 70; w.vx = 0; w.tx = 0
        w.stiffness = 28; w.damping = 10.6            // ruhiges Hereinlaufen
        let item = NSCustomTouchBarItem(identifier: .init("ct.welcome"))
        item.view = w
        let bar = NSTouchBar()
        bar.templateItems = [item]
        bar.defaultItemIdentifiers = [item.identifier]
        present(bar, full: false)
        let text = greetingText(cfg)
        log("Begrüßung: \(text)")

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
            w.stiffness = 170; w.damping = 14
            w.hop(); w.squint(0.9); w.wave(1.6)
            w.greet(text)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.8) { [weak self] in
            guard let self, self.modalBar === bar else { return }
            self.welcoming = false
            self.showIdleOrRequest()
            self.barMascot.hop(); self.barMascot.squint(0.7)
            self.trayMascot.hop(); self.trayMascot.squint(0.7)
        }
    }

    // MARK: Menü

    func buildMenu() {
        if status == nil {
            status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            status.button?.title = "Clawd P0"
        }
        let m = NSMenu()
        func add(_ t: String, _ s: Selector, _ k: String = "", tag: Int = 0, on: Bool = false) {
            let i = NSMenuItem(title: t, action: s, keyEquivalent: k)
            i.target = self; i.tag = tag; i.state = on ? .on : .off; m.addItem(i)
        }
        add("Figur: Vorderansicht", #selector(menuSet(_:)), tag: 1, on: cfg.mascot == "front")
        add("Figur: Seitenansicht", #selector(menuSet(_:)), tag: 2, on: cfg.mascot == "side")
        m.addItem(.separator())
        add("Clawd links (Linkshänder)", #selector(menuSet(_:)), tag: 3, on: left)
        add("Clawd rechts", #selector(menuSet(_:)), tag: 4, on: !left)
        m.addItem(.separator())
        add("Ruhezustand: Leiste mit Clawd", #selector(menuSet(_:)), tag: 5, on: cfg.idlePosition == "left")
        add("Ruhezustand: nur Control Strip", #selector(menuSet(_:)), tag: 6, on: cfg.idlePosition == "controlStrip")
        add("Ruheleiste: ganze Breite", #selector(menuSet(_:)), tag: 9, on: cfg.idleBar == "fullWidth")
        add("Ruheleiste: Control Strip bleibt", #selector(menuSet(_:)), tag: 10, on: cfg.idleBar == "appRegion")
        add("Anfrage: ganze Breite", #selector(menuSet(_:)), tag: 7, on: cfg.requestBar == "fullWidth")
        add("Anfrage: Control Strip bleibt", #selector(menuSet(_:)), tag: 8, on: cfg.requestBar == "appRegion")
        m.addItem(.separator())
        add("Anfrage simulieren", #selector(simulateRequest))
        add("Begrüßung abspielen", #selector(welcome))
        for s in SparkState.allCases { add("Zustand: \(s.name)", #selector(pickState(_:)), tag: s.rawValue) }
        add("Zustände automatisch durchschalten", #selector(toggleCycle), on: stateTimer != nil)
        add("Zweite Session simulieren", #selector(addSession))
        m.addItem(.separator())
        add("config.json öffnen …", #selector(openConfig))
        add("Log im Finder zeigen", #selector(revealLog))
        add("Beenden", #selector(quit), "q")
        status.menu = m
    }

    @objc func menuSet(_ i: NSMenuItem) {
        switch i.tag {
        case 1: cfg.mascot = "front"
        case 2: cfg.mascot = "side"
        case 3: cfg.mascotSide = "left"
        case 4: cfg.mascotSide = "right"
        case 5: cfg.idlePosition = "left"
        case 6: cfg.idlePosition = "controlStrip"
        case 7: cfg.requestBar = "fullWidth"
        case 8: cfg.requestBar = "appRegion"
        case 9: cfg.idleBar = "fullWidth"
        case 10: cfg.idleBar = "appRegion"
        default: break
        }
        cfg.save()
        applyConfig()
    }

    @objc func pickState(_ s: NSMenuItem) { setState(SparkState(rawValue: s.tag)!) }
    func setState(_ s: SparkState) { trayMascot.state = s; barMascot.state = s; log("Zustand: \(s.name)") }
    @objc func addSession() {
        for s in [trayMascot, barMascot] { s.badge += 1; s.badgePop = 1; s.glow = 1; s.hop(3) }
        log("Sessions: \(trayMascot.badge)")
    }
    @objc func toggleCycle() {
        if let t = stateTimer { t.invalidate(); stateTimer = nil } else {
            stateTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.setState(SparkState(rawValue: (self.trayMascot.state.rawValue + 1) % SparkState.allCases.count)!)
            }
        }
        buildMenu()
    }
    @objc func openConfig() { NSWorkspace.shared.open(Config.url) }
    @objc func revealLog() { NSWorkspace.shared.activateFileViewerSelecting([logURL]) }
    @objc func quit() {
        if let b = modalBar { NSTouchBar.dismissSystemModalTouchBar(b) }
        if trayItem != nil { NSTouchBarItem.removeSystemTrayItem(trayItem); setControlStripPresence(trayID, false) }
        log("=== beendet")
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
