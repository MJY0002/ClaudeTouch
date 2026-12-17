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
    var cfg: Config {
        didSet {
            bar.cfg = cfg; tray.cfg = cfg
            bar.modelChoices = Self.modelChoices(from: cfg)
            bar.showStrip = modalBar != nil && shownFull && cfg.ownStrip
            refresh()
        }
    }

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
    /// Wie oft die Leiste hintereinander unsichtbar war (Wachhund); Overlay/Reshow setzen zurück
    private var invisibleTicks = 0
    private var appObserver: NSObjectProtocol?
    private var watchdog: Timer?
    /// Verwirft überholte Shift+Tab-Folgen beim schnellen Modus-Wechsel
    private var modeGen = 0
    private var modeWork: [DispatchWorkItem] = []
    /// Beenden: ausstehende asyncAfter/Timer sollen Leiste nicht wieder aufbauen
    private var shuttingDown = false
    private var greetWork: DispatchWorkItem?
    private var stripRestartWork: DispatchWorkItem?
    private var dismissTrayWork: DispatchWorkItem?

    init(store: SessionStore, cfg: Config) {
        self.store = store
        self.cfg = cfg
        bar.cfg = cfg; tray.cfg = cfg

        bar.onClawdTap = { [weak self] in
            guard let self else { return }
            if self.bar.pickingSessions {
                log("Clawd: Session-Liste offen (\(self.store.sessions.count))")
            } else {
                log("Clawd angetippt")
            }
        }
        bar.onSlash = { [weak self] b in self?.sendShortcut(b) }
        bar.onCenter = { [weak self] action in self?.handleCenter(action) }
        bar.onSelectMode = { [weak self] id in self?.setPermissionMode(id) }
        bar.onContextTap = { [weak self] in self?.sendCompact() }
        bar.onModelSwipe = { [weak self] dir in self?.cycleModel(dir) }
        bar.onSelectModel = { [weak self] id in self?.setModel(id) }
        bar.modelChoices = Self.modelChoices(from: cfg)
        bar.onSelectSession = { [weak self] s in
            guard let self else { return }
            self.store.pin(s.id, intentional: true)
            self.bar.closeSessionPicker()
            log("Session gewählt: \(s.displayName)")
            self.sessionsChanged(old: self.store.sessions, new: self.store.sessions)
        }
        SiriButton.onNeedsPermission = { [weak self] in
            self?.flashNeedAccessibility()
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
        appObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] n in
            let app = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier ?? "?"
            // Siri, Siri AI, Spotlight, Benachrichtigungen & Co. schieben sich nur kurz davor: Leiste bleibt
            if Self.overlayApps.contains(app) {
                // Soft-Reshow von vorherigem Wechsel nicht während Overlay nachschieben
                self?.reshowItems.forEach { $0.cancel() }
                self?.reshowItems = []
                self?.invisibleTicks = 0
                log("Überlagerung vorne: \(app) -> Leiste bleibt")
                return
            }
            self?.lastRealApp = app
            if let self { log("App vorne: \(app) -> \(self.frontmostAllowed || self.cfg.idlePosition == "always" ? "Clawd-Leiste" : "Tasten der App")") }
            self?.minimized = false
            self?.invisibleTicks = 0
            // Anfrage oder Tray-Tap: soft nach vorn, falls macOS die Leiste nur versteckt hat
            let request = self?.store.primary?.needsYou == true
            self?.refresh(represent: request == true)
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
        watchdog = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            if let b = self.modalBar, !b.isVisible, !self.welcoming {
                // Overlay oder laufendes Soft-Reshow: kein ✕ — sonst Rutsch-Rebuild nach Siri/Spotlight
                let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
                let overlay = front.map { Self.overlayApps.contains($0) } ?? false
                let reshowPending = self.reshowItems.contains { !$0.isCancelled }
                if overlay || reshowPending {
                    self.invisibleTicks = 0
                } else {
                    self.invisibleTicks += 1
                    // ~1,5 s unsichtbar ohne Overlay/Reshow → echter System-✕
                    if self.invisibleTicks >= 3 {
                        log("Leiste vom System geschlossen (✕)")
                        self.modalBar = nil
                        self.invisibleTicks = 0
                        if self.store.primary?.needsYou != true { self.minimized = true }
                    }
                }
            } else {
                self.invisibleTicks = 0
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
                    self.stripRestartWork?.cancel()
                    let w = DispatchWorkItem { [weak self] in
                        guard let self, !self.shuttingDown else { return }
                        self.pendingReinstall = false
                        self.reinstallTray()
                        self.rebuildBar()
                    }
                    self.stripRestartWork = w
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: w)
                }
                self.stripPID = pid
            }
        }
        sessionsChanged(old: [], new: store.sessions)
    }

    deinit {
        greetWork?.cancel()
        stripRestartWork?.cancel()
        dismissTrayWork?.cancel()
        if let appObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appObserver)
        }
        watchdog?.invalidate()
        reshowItems.forEach { $0.cancel() }
        modeWork.forEach { $0.cancel() }
    }

    // MARK: Sessions

    /// Kurzer Limit-Hinweis in Notification/Detail (UI-Pose, parallel zu Sessions.demote)
    private static func looksLikeLimitNote(_ text: String?) -> Bool {
        guard let text, !text.isEmpty else { return false }
        return text.range(of: #"limit|quota|kontingent|ausgelastet|erschöpft"#,
                          options: [.regularExpression, .caseInsensitive]) != nil
    }

    private func sessionsChanged(old: [Session], new: [Session]) {
        let primary = store.primary
        bar.sessions = store.sorted
        bar.needsYouCount = new.filter(\.needsYou).count
        for p in [bar, tray] {
            p.session = primary
            p.sessionCount = new.count
            p.clawd.state = primary?.state ?? .idle
            p.clawd.subagentCount = primary?.subagentCount ?? 0
            p.clawd.needsYou = primary?.needsYou == true || new.contains(where: \.needsYou)
            p.clawd.hasError = primary?.error == true && primary?.usageLimited != true
            p.clawd.usageLimited = primary?.usageLimited == true
                || (primary?.error == true && Self.looksLikeLimitNote(primary?.notification ?? primary?.detail))
        }
        // Optimistic Mode/Model erst ersetzen, wenn Session nachzieht (oder Timeout)
        bar.syncOptimistic(mode: primary?.permissionMode, model: primary?.model)
        if new.count <= 1 { bar.closeSessionPicker() }
        // Übergänge für Animationen
        for s in new {
            let before = old.first { $0.id == s.id }
            let limitedNow = s.usageLimited || (s.error && Self.looksLikeLimitNote(s.notification ?? s.detail))
            let limitedBefore = before.map { $0.usageLimited || ($0.error && Self.looksLikeLimitNote($0.notification ?? $0.detail)) } ?? false
            // Nur Primary: Neben-Session-Limit sonst kurz Schlaf-Pose auf der Leiste
            if limitedNow && !limitedBefore, s.id == primary?.id {
                bar.clawd.usageLimited = true
                tray.clawd.usageLimited = true
                log("Limit-Pose: \(s.displayName)")
            } else if s.error && !(before?.error ?? false) && !limitedNow, s.id == primary?.id {
                bar.clawd.sad(); tray.clawd.sad(); log("Fehler in \(s.displayName)")
            }
            if let b = before, b.state == .approval, s.state != .approval { bar.clawd.flyBack(); tray.clawd.flyBack() }
            if s.needsYou, before?.needsYou != true, cfg.sounds, s.id == store.primary?.id { NSSound(named: "Tink")?.play() }
            if before == nil { log("Neue Session: \(s.displayName) (\(s.ttyLabel))"); bar.clawd.hop(3) }
            if let b = before, b.state != s.state { log("\(s.displayName): \(b.state.rawValue) -> \(s.state.rawValue)") }
        }
        if primary?.needsYou == true { minimized = false }
        lastPrimaryID = primary?.id
        refresh()
    }

    /// Freigabe-Schilder: ✓ halten / ✗ tippen / Immer halten (entscheidet den wartenden Hook)
    private func handleCenter(_ action: String) {
        // Dieselbe Session wie die UI (primary), falls sie wartet — sonst höchste Priorität unter Wartenden
        let s: Session? = {
            if let p = store.primary, PermissionGate.isWaiting(p.id) { return p }
            return store.sorted.first { PermissionGate.isWaiting($0.id) } ?? store.primary
        }()
        guard let s else { return }
        switch action {
        case "approve":
            if PermissionGate.decide("allow", sessionID: s.id) {
                bar.flash(s.planExit ? L("Plan gestartet", "Plan started") : L("Erlaubt", "Allowed"))
                bar.clawd.hop(3)
            } else {
                sendKeyFallback(allow: true)
            }
        case "always":
            // M: Hook liefert allow + updatedPermissions (addRules), sonst allow
            if PermissionGate.decide("always", sessionID: s.id) {
                bar.flash(L("Immer erlaubt", "Always allowed"))
                bar.clawd.hop(3)
            } else {
                // Fallback: einmal erlauben (Regel speichern kann die Tastatur nicht)
                sendKeyFallback(allow: true)
                bar.flash(L("Erlaubt (kein Immer-Fallback)", "Allowed (no always fallback)"))
            }
        case "deny":
            if PermissionGate.decide("deny", sessionID: s.id) {
                bar.flash(L("Abgelehnt", "Denied"))
                bar.clawd.sad()
            } else {
                sendKeyFallback(allow: false)
            }
        default:
            break
        }
    }

    private func flashNeedAccessibility() {
        // Sonst Flash auf unsichtbarer Leiste (controlStrip / Tray-Tap) → später als Geister-Hinweis
        if modalBar == nil {
            minimized = false
            refresh(forceBar: true)
        }
        bar.flash(L("Erlaube ClaudeTouch unter Bedienungshilfen", "Allow ClaudeTouch under Accessibility"))
    }

    private func sendKeyFallback(allow: Bool) {
        guard Keys.trusted(prompt: true) else {
            flashNeedAccessibility()
            return
        }
        // Claude Code Dialog: oft nicht per Buchstabe steuerbar — Esc schließt / ablehnen-Nähe
        if allow { Keys.type("y", enter: true) } else { Keys.key(53) }  // Esc
        log("Freigabe-Fallback per Tastatur (\(allow ? "allow" : "deny"))")
    }

    // MARK: I – Modus · G – Compact · N – Modell

    private static func modelChoices(from cfg: Config) -> [(id: String, label: String)] {
        let ids = cfg.models.isEmpty ? Playfield.defaultModels.map(\.id) : cfg.models
        return ids.map { id in
            let known = Playfield.defaultModels.first { $0.id == id.lowercased() }
            return (id.lowercased(), known?.label ?? id.capitalized)
        }
    }

    /// Ist-Mode: frische Optimistic-UI zuerst (sonst reagiert jeder Chip erneut von der alten Statusline)
    private func resolvedPermissionMode() -> String {
        bar.resolvedMode()
    }

    /// Vordergrund-App für Tippen; bei Overlay (Siri …) die letzte echte App
    private func typingTargetApp() -> String {
        let now = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "?"
        if Self.overlayApps.contains(now) { return lastRealApp ?? now }
        return now
    }

    /// Ziel-Mode per N× Shift+Tab ab bekanntem Ist-Mode (Claude-Zyklus)
    private func setPermissionMode(_ targetRaw: String) {
        guard Keys.trusted(prompt: true) else {
            flashNeedAccessibility()
            return
        }
        let cycle = Playfield.modeCycle.map(\.id)
        guard let target = Playfield.normalizeMode(targetRaw),
              let targetIdx = cycle.firstIndex(where: { $0.lowercased() == target.lowercased() }) else { return }
        let cur = resolvedPermissionMode()
        let curIdx = cycle.firstIndex(where: { $0.lowercased() == cur.lowercased() }) ?? 0
        let steps = (targetIdx - curIdx + cycle.count) % cycle.count
        let label = Playfield.modeLabel(for: target) ?? target
        if steps == 0 {
            bar.optimisticMode = target
            bar.flash(L("Modus schon \(label)", "Already \(label)"))
            log("Modus-Schalter: schon \(target)")
            return
        }
        bar.optimisticMode = target
        modeWork.forEach { $0.cancel() }
        modeWork = []
        modeGen += 1
        let gen = modeGen
        let app = typingTargetApp()
        // Mehrere Shift+Tab mit Abstand; schnelle Folge verwirft alte Taps
        for i in 0..<steps {
            let delay = 0.09 * Double(i)
            let w = DispatchWorkItem { [weak self] in
                guard let self, gen == self.modeGen else { return }
                let now = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
                if let now, Self.overlayApps.contains(now) { return }
                if now != app, now != nil { return }
                Keys.key(48, flags: .maskShift)
            }
            modeWork.append(w)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
        }
        bar.flash(L("Modus → \(label)", "Mode → \(label)"))
        log("Modus-Schalter: \(cur) → \(target) (\(steps)× Shift+Tab)")
    }

    /// /compact über bestehende Shortcut-Pipeline
    private func sendCompact() {
        let b = cfg.slashButtons.first { $0.text.hasPrefix("/compact") }
            ?? SlashButton(title: "/compact", text: "/compact")
        sendShortcut(b)
        bar.flash(L("Komprimieren…", "Compacting…"))
    }

    /// Wisch auf /model: Haiku ↔ Sonnet ↔ Opus
    private func cycleModel(_ dir: Int) {
        let ids = bar.modelChoices.map(\.id)
        guard !ids.isEmpty else { return }
        let curRaw = (bar.resolvedModelId(fallback: ids[0]) ?? ids[0]).lowercased()
        let cur = ids.first { curRaw.contains($0) } ?? ids[0]
        let idx = ids.firstIndex(of: cur) ?? 0
        let next = ids[(idx + (dir >= 0 ? 1 : ids.count - 1)) % ids.count]
        setModel(next)
        log("Modell-Wischer: \(cur) → \(next)")
    }

    /// Chip oder Wisch: `/model <name>` tippen + CLI-„Switch model?“ automatisch mit Enter bestätigen
    private func setModel(_ id: String) {
        guard Keys.trusted(prompt: true) else {
            flashNeedAccessibility()
            return
        }
        let name = id.lowercased()
        let label = Playfield.modelLabel(for: name, choices: bar.modelChoices) ?? name.capitalized
        bar.optimisticModel = name
        bar.playModelSwitch(to: name)
        let app = typingTargetApp()
        Keys.submit("/model \(name)", app: app) { n in
            // Nur nach echtem Absenden bestätigen (n==0 = Abbruch/App-Wechsel; überholt → kein done)
            guard n > 0 else { return }
            Keys.confirmModelSwitch(app: app)
        }
        // Residual-Flash: flash() wartet auf Modell-FX (sonst verdeckt gelber Text Burst/Chips)
        bar.flash(L("Modell → \(label)", "Model → \(label)"))
        log("Modell gewählt: \(label) (\(name))")
    }

    /// Shortcut in die vordere App tippen (Claude-App, Terminal …)
    func sendShortcut(_ b: SlashButton) {
        let app = typingTargetApp()
        guard Keys.trusted(prompt: true) else {
            log("Shortcut \(b.title): Bedienungshilfen fehlen")
            flashNeedAccessibility()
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
                                           "com.apple.SecurityAgent", "com.apple.loginwindow", "com.apple.dock",
                                           // Universal Control / Continuity stehlen kurz Fokus → sonst Leiste freigeben + Rutsch
                                           "com.apple.universalcontrol",
                                           "com.apple.accessibility.universalAccessAuthWarn"]
    private var lastRealApp: String?

    private var frontmostAllowed: Bool {
        let now = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        guard let id = (now.map { Self.overlayApps.contains($0) } ?? true) ? (lastRealApp ?? now) : now else { return false }
        return id == Bundle.main.bundleIdentifier || cfg.barApps.contains(id)
    }

    func refresh(forceBar: Bool = false, represent: Bool = false) {
        guard !shuttingDown, !welcoming else { return }
        let request = store.primary?.needsYou == true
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
        // Soft nur wenn macOS die gehaltene Leiste versteckt hat — nicht bei jedem Session-Poll
        let heldInvisible = modalBar != nil && modalBar?.isVisible != true
        let softRecover = represent || forceBar || (request && heldInvisible)
        // Overlay (Siri …): weder dismiss noch hard-rebuild — Session-Polls sollen die Leiste nicht reißen
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        if let front, Self.overlayApps.contains(front) {
            if wantBar { present(full: full, again: softRecover || heldInvisible) }
            return
        }
        if wantBar { present(full: full, again: softRecover) } else { dismiss() }
    }

    private func present(full: Bool, again: Bool = false) {
        guard !shuttingDown else { return }
        let soft = (UserDefaults.standard.string(forKey: "reshowMode") ?? "soft") == "soft"
        // Gleiche Form schon gehalten: soft nach vorn statt dismiss+present (vermeidet Rutschen)
        if let b = modalBar, shownFull == full {
            if b.isVisible {
                if again, soft {
                    TouchBarSPI.present(b, placement: full ? 1 : 0, id: trayID)
                }
                return
            }
            // Unsichtbar (App-Wechsel, Overlay, kurz versteckt): nur soft, nie hard-rebuild
            if again, soft {
                TouchBarSPI.present(b, placement: full ? 1 : 0, id: trayID)
                return
            }
            // again=false: nicht neu bauen — Wachhund/Soft-Reshow entscheiden (sonst ✕ rückgängig + Rutschen)
            if soft { return }
        }
        log("Leiste neu aufgebaut (rutscht): \(full ? "ganze Breite" : "mit Control Strip")\(modalBar == nil ? "" : shownFull != full ? ", Form gewechselt" : ", war unsichtbar")")
        if let old = modalBar { TouchBarSPI.dismiss(old) }
        let item = NSCustomTouchBarItem(identifier: .init("de.mjy.claudetouch.field"))
        item.view = bar
        let tb = NSTouchBar()
        tb.templateItems = [item]
        tb.defaultItemIdentifiers = [item.identifier]
        modalBar = tb; shownFull = full
        invisibleTicks = 0
        bar.showStrip = full && cfg.ownStrip
        TouchBarSPI.present(tb, placement: full ? 1 : 0, id: trayID)
    }

    private func dismiss() {
        guard let b = modalBar else { return }
        log("Leiste freigegeben")
        TouchBarSPI.dismiss(b)
        modalBar = nil
        invisibleTicks = 0
        reshowItems.forEach { $0.cancel() }
        reshowItems = []
        dismissTrayWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self, !self.shuttingDown, self.modalBar == nil else { return }
            setControlStripPresence(self.trayID, self.trayVisible); self.trayPresenceSent = self.trayVisible
            if self.pendingReinstall { self.pendingReinstall = false; self.reinstallTray() }
        }
        dismissTrayWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w)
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
        invisibleTicks = 0
        bar.showStrip = full && cfg.ownStrip
        TouchBarSPI.present(tb, placement: full ? 1 : 0, id: trayID)
        greetWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self, !self.shuttingDown else { return }
            self.welcoming = false
            self.bar.mode = .idle
            self.tray.clawd.hop(); self.tray.clawd.squint(0.7)
            self.refresh()
        }
        greetWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.8, execute: w)
    }

    // Testschalter
    var trayEnabled = true
    func debugTray(_ on: Bool) {
        trayEnabled = on
        if on {
            TouchBarSPI.add(trayItem)
            setControlStripPresence(trayID, trayVisible)
            trayPresenceSent = trayVisible
        } else {
            TouchBarSPI.remove(trayItem)
            setControlStripPresence(trayID, false)
            trayPresenceSent = false
        }
    }
    func debugDismiss() { dismiss(); minimized = true }

    func shutdown() {
        shuttingDown = true
        welcoming = false
        greetWork?.cancel(); greetWork = nil
        stripRestartWork?.cancel(); stripRestartWork = nil
        dismissTrayWork?.cancel(); dismissTrayWork = nil
        reshowItems.forEach { $0.cancel() }
        reshowItems = []
        modeWork.forEach { $0.cancel() }
        modeWork = []
        watchdog?.invalidate(); watchdog = nil
        if let appObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appObserver)
            self.appObserver = nil
        }
        Keys.releaseModifiers()
        if let b = modalBar { TouchBarSPI.dismiss(b) }
        modalBar = nil
        TouchBarSPI.remove(trayItem)
        setControlStripPresence(trayID, false)
        trayPresenceSent = false
    }
}
