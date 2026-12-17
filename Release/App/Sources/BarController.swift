// Entscheidet, wann ClaudeTouch die Leiste belegt, und verbindet Sessions mit dem Spielfeld.
//
// Regeln:
// - Anfrage offen -> Leiste immer (Standard ganze Breite, Knöpfe in der echten Mitte)
// - sonst je nach idlePosition: "always" (Standard, Clawd bleibt links), "apps" = nur wenn eine App
//   aus barApps vorne ist, "controlStrip" = nur bei Anfragen
// - System-✕ blendet Clawd nur für die App aus, die gerade vorne ist; beim App-Wechsel kommt er zurück
// - Begrüßung einmal am Tag
// - System-✕ gedrückt -> Clawd wohnt im Control Strip, bis man ihn antippt oder eine Anfrage kommt

import AppKit

final class BarController {
    let trayID = NSTouchBarItem.Identifier("de.mjy.claudetouch.tray")
    let store: SessionStore
    var cfg: Config { didSet { bar.cfg = cfg; tray.cfg = cfg; bar.showStrip = modalBar != nil && shownFull && cfg.ownStrip; refresh() } }

    let bar = Playfield(kind: .bar, width: 1100)
    let tray = Playfield(kind: .compact, width: 52)
    private var trayItem: NSCustomTouchBarItem!
    private(set) lazy var trayBox = TrayBox(clawd: tray)
    /// Siri-Kugel neben Clawd im Control Strip zeigen
    var siriInTray = false {
        didSet {
            guard siriInTray != oldValue else { return }
            trayBox.showOrb = siriInTray
            // macOS merkt sich die Breite beim Eintragen, darum neu eintragen. Der Eintrag gehört aber
            // zur gezeigten Leiste und reißt sie beim Neuanlegen mit: darum erst, wenn sie weg ist.
            if modalBar == nil { reinstallTray() } else { pendingReinstall = true }
        }
    }

    /// Was zuletzt an den Control Strip gemeldet wurde (nil = neu melden)
    private var trayPresenceSent: Bool?

    /// Control-Strip-Eintrag neu anlegen (nach Breitenänderung oder Control-Strip-Neustart)
    private func reinstallTray() {
        guard trayItem != nil, trayEnabled else { return }
        TouchBarSPI.remove(trayItem)
        TouchBarSPI.add(trayItem)
        setControlStripPresence(trayID, trayVisible); trayPresenceSent = trayVisible
    }

    /// Nach einem Control-Strip-Neustart ist die gezeigte Leiste tot (oder hängt ohne ✕ halb drin):
    /// alte verwerfen und frisch zeigen
    private func rebuildBar() {
        if let old = modalBar { TouchBarSPI.dismiss(old); modalBar = nil }
        refresh()
    }
    /// Clawd-Leiste gerade sichtbar (dann ist Clawds Control-Strip-Eintrag ausgeblendet)
    var barShown: Bool { modalBar != nil }
    /// Clawd im Control Strip zeigen, wenn seine Leiste nicht da ist (andere Apps). Aus: dort nur die Siri-Kugel.
    var trayVisible: Bool { trayEnabled && cfg.clawdInStrip }
    private var modalBar: NSTouchBar?
    private var reshowItems: [DispatchWorkItem] = []
    private var shownFull = false
    private var minimized = false
    private var welcoming = false
    private var lastPrimaryID: String?
    private var stripPID: pid_t = 0
    private var pendingReinstall = false

    init(store: SessionStore, cfg: Config) {
        self.store = store
        self.cfg = cfg
        bar.cfg = cfg; tray.cfg = cfg

        bar.onClawdTap = { log("Clawd angetippt (P3: Session-Liste)") }
        bar.onSlash = { [weak self] b in self?.sendShortcut(b) }
        SiriButton.onNeedsPermission = { [weak self] in
            self?.bar.flash(L("Erlaube ClaudeTouch unter Bedienungshilfen", "Allow ClaudeTouch under Accessibility"))
        }
        tray.onClawdTap = { [weak self] in
            guard let self else { return }
            self.minimized = false
            log("Clawd im Control Strip angetippt -> Leiste")
            self.refresh(forceBar: true)
        }

        trayItem = NSCustomTouchBarItem(identifier: trayID)
        trayItem.view = trayBox
        TouchBarSPI.add(trayItem)
        setControlStripPresence(trayID, trayVisible); trayPresenceSent = trayVisible

        store.onChange = { [weak self] old, new in self?.sessionsChanged(old: old, new: new) }
        // AXManualAccessibility nur direkt vor dem Absenden (Keys.submit), nicht bei jedem App-Wechsel
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] n in
            let app = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier ?? "?"
            // Siri, Siri AI, Spotlight, Benachrichtigungen & Co. schieben sich nur kurz davor: Leiste bleibt
            if Self.overlayApps.contains(app) { log("Überlagerung vorne: \(app) -> Leiste bleibt"); return }
            self?.lastRealApp = app
            if let self { log("App vorne: \(app) -> \(self.frontmostAllowed || self.cfg.idlePosition == "always" ? "Clawd-Leiste" : "Tasten der App")") }
            self?.minimized = false
            self?.refresh()
            // Beim App-Wechsel versteckt macOS die Leiste manchmal, ohne isVisible zu ändern
            // (z. B. Claude-App -> Safari). Darum kurz danach neu zeigen — nur soft, wenn sie schon da ist.
            // Modus zum Testen: soft = dieselbe Leiste nochmal zeigen (ohne Schließen), hard = schließen+zeigen, none
            let mode = UserDefaults.standard.string(forKey: "reshowMode") ?? "soft"
            guard mode != "none" else { return }
            self?.reshowItems.forEach { $0.cancel() }   // schneller Wechsel: alte Aufrufe verwerfen
            self?.reshowItems = [0.1, 0.4, 1.0].map { t in   // still, darum ohne Schaden mehrfach
                let w = DispatchWorkItem { self?.refresh(represent: true) }
                DispatchQueue.main.asyncAfter(deadline: .now() + t, execute: w)
                return w
            }
        }

        // Wachhund: System-✕ erkennen, Control-Strip-Eintrag am Leben halten
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            if let b = self.modalBar, !b.isVisible, !self.welcoming {
                log("Leiste vom System geschlossen (✕)")
                self.modalBar = nil
                if self.store.primary?.state != .approval { self.minimized = true }
            }
            if self.modalBar == nil, self.pendingReinstall { self.pendingReinstall = false; self.reinstallTray() }
            // Nur melden, wenn sich etwas ändert: Ständiges Melden alle 0,5 s verdrängte die Tasten
            // anderer Apps (z. B. Safaris Lesezeichen auf der Startseite)
            if self.modalBar == nil, self.trayEnabled, self.trayPresenceSent != self.trayVisible {
                setControlStripPresence(self.trayID, self.trayVisible); self.trayPresenceSent = self.trayVisible
            }
            let pid = controlStripPID()
            if pid != 0, pid != self.stripPID {
                if self.stripPID != 0 {
                    log("Control Strip neu gestartet, Clawd in 2 s wieder eintragen")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {   // erst wenn er fertig hochgefahren ist
                        self.pendingReinstall = false
                        self.reinstallTray()
                        self.rebuildBar()
                    }
                }
                self.stripPID = pid
            }
        }
        sessionsChanged(old: [], new: store.sessions)
    }

    // MARK: Sessions

    private func sessionsChanged(old: [Session], new: [Session]) {
        let primary = store.primary
        for p in [bar, tray] {
            p.session = primary
            p.sessionCount = new.count
            p.clawd.state = primary?.state ?? .idle
        }
        // Übergänge für Animationen
        for s in new {
            let before = old.first { $0.id == s.id }
            if s.error && !(before?.error ?? false) { bar.clawd.sad(); tray.clawd.sad(); log("Fehler in \(s.displayName)") }
            if let b = before, b.state == .approval, s.state != .approval { bar.clawd.flyBack(); tray.clawd.flyBack() }
            if s.state == .approval, before?.state != .approval, cfg.sounds, s.id == store.primary?.id { NSSound(named: "Tink")?.play() }
            if before == nil { log("Neue Session: \(s.displayName) (\(s.ttyLabel))"); bar.clawd.hop(3) }
            if let b = before, b.state != s.state { log("\(s.displayName): \(b.state.rawValue) -> \(s.state.rawValue)") }
        }
        if primary?.state == .approval { minimized = false }
        lastPrimaryID = primary?.id
        refresh()
    }

    /// Shortcut in die vordere App tippen (Claude-App, Terminal …)
    func sendShortcut(_ b: SlashButton) {
        let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?"
        guard Keys.trusted(prompt: true) else {
            log("Shortcut \(b.title): Bedienungshilfen fehlen")
            bar.flash(L("Erlaube ClaudeTouch unter Bedienungshilfen", "Allow ClaudeTouch under Accessibility"))
            return
        }
        log("Shortcut \(b.title) -> \(app)")
        Keys.submit(b.text, app: app) { n in
            if app == Keys.claudeApp { log("Shortcut \(b.title) abgeschickt (\(n)× Return)") }
        }
    }

    // MARK: Leiste zeigen oder freigeben

    static let overlayApps: Set<String> = ["com.apple.campo", "com.apple.Siri", "com.apple.siri.launcher",
                                           "com.apple.Spotlight", "com.apple.controlcenter", "com.apple.notificationcenterui",
                                           "com.apple.UserNotificationCenter", "com.apple.coreservices.uiagent",
                                           "com.apple.SecurityAgent", "com.apple.loginwindow", "com.apple.dock"]
    private var lastRealApp: String?

    private var frontmostAllowed: Bool {
        let now = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        guard let id = (now.map { Self.overlayApps.contains($0) } ?? true) ? (lastRealApp ?? now) : now else { return false }
        return id == Bundle.main.bundleIdentifier || cfg.barApps.contains(id)
    }

    func refresh(forceBar: Bool = false, represent: Bool = false) {
        guard !welcoming else { return }
        let request = store.primary?.state == .approval
        bar.mode = request ? .request : .idle

        let wantBar: Bool
        if request { wantBar = true }
        else if minimized { wantBar = false }
        else if forceBar { wantBar = true }
        else {
            switch cfg.idlePosition {
            case "always": wantBar = true
            case "controlStrip": wantBar = false
            default: wantBar = frontmostAllowed
            }
        }
        let full = request ? cfg.requestBar == "fullWidth" : cfg.idleBar == "fullWidth"
        if wantBar { present(full: full, again: represent) } else { dismiss() }
    }

    private func present(full: Bool, again: Bool = false) {
        // Schon sichtbar und gleiche Form: nichts tun (auch soft-Reshow nur bei need)
        if let b = modalBar, b.isVisible, shownFull == full {
            if again, (UserDefaults.standard.string(forKey: "reshowMode") ?? "soft") == "soft" {
                // Ohne Schließen: nur nach vorn holen, ohne Rutsch-Animation
                TouchBarSPI.present(b, placement: full ? 1 : 0, id: trayID)
            }
            return
        }
        if again, let b = modalBar, shownFull == full, (UserDefaults.standard.string(forKey: "reshowMode") ?? "soft") == "soft" {
            // Unsichtbar aber noch gehalten: soft nach vorn, ohne neu zu bauen
            TouchBarSPI.present(b, placement: full ? 1 : 0, id: trayID)
            return
        }
        log("Leiste neu aufgebaut (rutscht): \(full ? "ganze Breite" : "mit Control Strip")\(modalBar == nil ? "" : shownFull != full ? ", Form gewechselt" : ", war unsichtbar")")
        if let old = modalBar { TouchBarSPI.dismiss(old) }
        let item = NSCustomTouchBarItem(identifier: .init("de.mjy.claudetouch.field"))
        item.view = bar
        let tb = NSTouchBar()
        tb.templateItems = [item]
        tb.defaultItemIdentifiers = [item.identifier]
        modalBar = tb; shownFull = full
        bar.showStrip = full && cfg.ownStrip
        TouchBarSPI.present(tb, placement: full ? 1 : 0, id: trayID)
    }

    private func dismiss() {
        guard let b = modalBar else { return }
        log("Leiste freigegeben")
        TouchBarSPI.dismiss(b)
        modalBar = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.modalBar == nil else { return }
            setControlStripPresence(self.trayID, self.trayVisible); self.trayPresenceSent = self.trayVisible
        }
    }

    // MARK: Begrüßung

    func greetIfDue(force: Bool = false) {
        guard cfg.greeting || force else { return }
        let key = "lastGreeting"
        let today = Calendar.current.startOfDay(for: Date())
        if !force, let last = UserDefaults.standard.object(forKey: key) as? Date, last >= today { return }
        UserDefaults.standard.set(Date(), forKey: key)

        var name = cfg.greetingName.trimmingCharacters(in: .whitespaces)
        if name.isEmpty { name = NSFullUserName().split(separator: " ").first.map(String.init) ?? NSUserName() }
        let h = Calendar.current.component(.hour, from: Date())
        let hello = h < 11 ? L("Guten Morgen", "Good morning") : h < 18 ? L("Hallo", "Hello") : L("Guten Abend", "Good evening")
        let text = "\(hello), \(name)!"
        log("Begrüßung: \(text)")

        welcoming = true
        bar.mode = .welcome(text)
        if let old = modalBar { TouchBarSPI.dismiss(old); modalBar = nil }
        let item = NSCustomTouchBarItem(identifier: .init("de.mjy.claudetouch.field"))
        item.view = bar
        let tb = NSTouchBar()
        tb.templateItems = [item]
        tb.defaultItemIdentifiers = [item.identifier]
        let full = cfg.idleBar == "fullWidth"     // Begrüßung wie die Ruhe-Leiste, also ohne ✕
        modalBar = tb; shownFull = full
        bar.showStrip = full && cfg.ownStrip
        TouchBarSPI.present(tb, placement: full ? 1 : 0, id: trayID)
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.8) { [weak self] in
            guard let self else { return }
            self.welcoming = false
            self.bar.mode = .idle
            self.tray.clawd.hop(); self.tray.clawd.squint(0.7)
            self.refresh()
        }
    }

    // Testschalter
    var trayEnabled = true
    func debugTray(_ on: Bool) {
        trayEnabled = on
        if on { TouchBarSPI.add(trayItem); setControlStripPresence(trayID, true) }
        else { TouchBarSPI.remove(trayItem); setControlStripPresence(trayID, false) }
    }
    func debugDismiss() { dismiss(); minimized = true }

    func shutdown() {
        Keys.releaseModifiers()
        if let b = modalBar { TouchBarSPI.dismiss(b) }
        TouchBarSPI.remove(trayItem)
        setControlStripPresence(trayID, false)
    }
}
