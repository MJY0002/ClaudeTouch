# ClaudeTouch: offene Fehler und Verbesserungen

Stand: 17. Dezember 2026. Arbeit nur in `Developer/`. Reihenfolge: wichtigste zuerst. `[ ]` = offen, `[x]` = erledigt.
Code-/Runtime-Blocker aus A/B sind umgesetzt; Abschnitt C = Prozess/Recht/Plattform (kein Code-Bug).

### Onboarding / Settings / Panel (17.12., Agent 4)
- [x] Onboarding-Timer nicht mehr in `init`; `RunLoop.common`; Terminal-Clipboard erst nach URL-Check; Siri-Orb respektiert Reduce Motion.
- [x] MenuPanel: Monitore bei erneutem `open()` aufräumen; Esc nur bei `isKeyWindow`.
- [x] Session-Fokus: `activate()` mit macOS-13-Fallback (`Settings.focus`).

### Clawd / Playfield (17.12., Agent 2)
- [x] **Traumblase über 30-pt-Leiste abgeschnitten** (`Clawd.drawSleepDream`): Blase/zzz seitlich neben dem Rumpf, Höhe ≤14 pt.
- [x] **Chrome übermalte Traum beim Aufstehen** (`Playfield`): `dreamReserve` statt `usageLimited ? 34` (Pad auch während Sit-Fade).
- [x] **Tap-Ziel verfehlte Blase bei Mascot rechts**; Bang/Badge/Brille/Funken über Schlafpose.
- [x] **`visuallyActive` false negative**: Brillenfalle (0…0,45 s) fror Frames ein.

### Lifecycle / Config (17.12., Agent 5)
- [x] **Quit/SIGTERM: ausstehende asyncAfter bauen Leiste wieder auf** (`BarController.shutdown`): `shuttingDown`, Begrüßung/Strip-Restart/Dismiss-Tray abbrechen, Watchdog+Observer stoppen; `main` stoppt `SessionStore` + `ConfigWatcher`.
- [x] **`flashNeedAccessibility` auf unsichtbarer Leiste** → Geister-Flash: vorher `forceBar`.
- [x] **Limit-Pose von Neben-Sessions** flackert auf Bar/Tray: nur noch Primary.
- [x] **`trimLog` vs. `log`-Warteschlange**: Kürzen auf derselben Queue.
- [x] **`ConfigWatcher` ohne `stop`/`deinit`**: Source/Debounce/Retry aufräumen.

## A. Gemeldet (von MJY)

- [x] **DMG-Fenster: Hintergrundbild / Label-Kontrast.** DPI 72/144 bestätigt (`sips`). Heller Label-Streifen unter den Symbolbeschriftungen in `make-dmg-background.swift` ergänzt (dunkler Finder-Text war unlesbar). Finale Sichtprüfung im Finder beim nächsten DMG-Bau.

## B. Aus den Prüfungen (belegt im Code, nicht umgesetzt)

### Stabilität
- [x] **Hook-Skript ohne Sperre** (`Support/claudetouch-hook`): `mkdir`-Lock mit Übernahme verwaister Locks (>5 s).
- [x] **Return geht eventuell an die falsche App** (`Keys.swift`, `submit`): Frontmost-Check vor Return + Generationen-Sperre gegen überlappende Aufrufe.
- [x] **Hängende Cmd-Taste beim Beenden** (`Keys.swift`): `releaseModifiers()` beim Beenden.
- [x] **Keine Prüfung der Bedienungshilfen vor dem Tippen** (`Keys.swift`): Trusted-Check + Flags leer setzen (keine physischen Umschalttasten).
- [x] **Hardware-Fehler werden verschluckt** (`Hardware.swift` / `Playfield.swift`): Verfügbarkeit prüfen, Regler ausblenden wenn fehlend.
- [x] **`AXManualAccessibility` wird bei jedem Wechsel zur Claude-App gesetzt** (`BarController.swift`): Nur noch in `Keys.submit`.
- [x] **Session-Dateien: PID-Wiederverwendung** (`Sessions.swift`): Claude-Prozess mit anderer `--session-id` → Session verwerfen/neu zuordnen.
- [x] **Log ohne Synchronisierung** (`Base.swift`, `log`): eigene Warteschlange.
- [x] **`ConfigWatcher` ohne Entprellung** (`Config.swift`): 350 ms Debounce.
- [x] **Leere Session-Namen** (`Sessions.swift`): `displayName` / `ttyLabel` statt „Neue Session:  (??)“.
- [x] **Kurzlebige Overlay-Apps räumen die Leiste ab** (`BarController.swift`): UserNotificationCenter, uiagent, SecurityAgent, universalcontrol, universalAccessAuthWarn als Overlay.
- [x] **Beobachter und Timer ohne Aufräumen** (`BarController.swift`, `Sessions.swift`): `deinit` entfernt Observer/Wachhund; `SessionStore.stop()` stoppt Timer + Dir-Source.

### Energie und Leistung
- [x] **Dauer-Neuzeichnen mit 60 Hz auch im Leerlauf** (`Playfield.swift`, `tick`): `needsDisplay` nur noch bei `clawd.visuallyActive` / UI-Aktivität / HW-Änderung. Takt läuft weiter (Wander/Timeouts), Idle zeichnet nicht blind.
- [x] **Zeichnen allokiert pro Frame** (`Playfield.swift`, `drawText`, `drawSymbol`): Font- und Symbol-Cache.
- [x] **Hardware-Abfrage alle 0,3 s** (`Playfield.swift`): Nur bei `showStrip && window != nil`; Dirty-Check vor `needsDisplay`.
- [x] **Control-Strip-Prüfung** (`SiriButton.swift`): Poll 0,3 s → 1 s. BarController-Wachhund bleibt 0,5 s (✕-Erkennung).
- [x] **Sessions-Timer liest alle 0,4 s alle Dateien**: Ordner-`DispatchSource` + Debounce; Sicherheits-Timer 2 s.
- [x] **Onboarding: drei dauerhafte Animationen, keine Prüfung auf „Bewegung reduzieren“** (`Onboarding.swift`): `accessibilityReduceMotion` für Backdrop + FloatingIcon.
- [x] **Onboarding-Timer (0,5 s) läuft nach „Fertig“ weiter** und prüft Berechtigungen und `settings.json`: `finish()` / `stopPolling()` / `close()` invalidieren den Timer.
- [x] **Onboarding-Timer startete schon in `init`** (`Onboarding.swift`): lief ewig, wenn Onboarding bereits erledigt war — Polling nur noch über `show()`/`startPolling()`, Timer auf `RunLoop.common`.
- [x] **`openTerminal` leerte die Zwischenablage vor dem Terminal-Check** (`Onboarding.swift`): erst Bundle-URL, dann `claude` kopieren; Fehlschlag von `setString` loggen.
- [x] **Siri-Schritt ignorierte „Bewegung reduzieren“** (`Onboarding.swift`): Orb ohne `TimelineView`-Puls bei Reduce Motion.
- [x] **Menüpanel: Event-Monitore bei erneutem `open()`** (`MenuPanel.swift`): Monitore vor Neuaufbau entfernen; Esc nur wenn Panel `isKeyWindow`.
- [x] **Session-Fokus `activate()` ohne macOS-13-Pfad** (`Settings.swift`): 14+ `activate()`, 13 `activate(options: [.activateIgnoringOtherApps])`.

### Bedienung und Gestaltung
- [x] **Menüpanel schließt per Esc** (`MenuPanel.swift`): `KeyableMenuPanel` mit `canBecomeKey` + Local-Monitor.
- [x] **Panel: Picker und Schalter mit VoiceOver-Beschriftung** (`MenuPanel.swift`).
- [x] **Einstellungen: Regler mit Wertansage**; Onboarding-Status-Pillen mit Label (`Settings.swift`, `Onboarding.swift`).
- [x] **Onboarding: `.id` auf der Wurzel** entfernt; Sprache über `@ObservedObject`.
- [x] **Leerer Zustand der Sessionliste** erklärt, warum nichts läuft, und verweist auf die Einrichtung (`MenuPanel.swift`).
- [x] **Fehlermeldung „Bedienungshilfen erlauben“** steht mehrfach in `BarController.swift` (Flash); zentralisieren wäre sauberer → `flashNeedAccessibility()`.
- [x] **Sprachwahl im Onboarding**: kürzere Labels („System“) und schmalerer Regler.
- [x] **Beschriftungen „Ansicht“ einheitlich** Panel/Einstellungen/Onboarding: Vorne/Seitlich.
- [x] **Panel-Vorschau oben:** bewusst nur Clawd (Text in der Liste); Zustand/Subagenten/needsYou/Fehler werden mitgezogen.
- [x] **`activate(ignoringOtherApps:)`** → `NSApp.activate()` ab macOS 14, Fallback für 13 (`Settings`, `Onboarding`, `MenuPanel`).
- [ ] **Liquid Glass für das Panel auf macOS 26** (`MenuPanel.swift`): Enhancement, kein Bug — erst mit Test auf macOS 26.

## C. Vor weiteren Veröffentlichungen klären

- [ ] **macOS 13 und Intel-Macs sind nicht getestet.** Die Pakete sind gebaut, aber nie dort gestartet worden. Mindestens einen Intel-Touch-Bar-Mac und macOS 13/14 ausprobieren.
- [ ] **Schnittstellen-Absicherung nur durch Bauweise belegt:** Den Fall „Selektor fehlt“ konnte ich auf macOS 27.3 nicht auslösen.
- [ ] **Namensfrage „Claude“** ist rechtlich nicht geprüft.
- [x] **Lizenz:** Repo-`LICENSE` = ClaudeTouch Source License (Credit + Rename, Anthropic-Disclaimer). Keine OSI-Lizenz, keine Rechtsprüfung. Untested-Kanal ehrlich gekennzeichnet (`publish-untested.sh`).
- [ ] **Code-Signatur:** ad-hoc. Die Bedienungshilfen-Erlaubnis hängt an der Bundle-ID. Eine Fremd-App mit gleicher ID könnte sie theoretisch erben.
- [x] **Credit-Zeile in den Einstellungen** — Fußzeile `ClaudeTouch Version (Build · MJY)` in Settings.
- [ ] **Dev-Modus im öffentlichen Quellcode:** `./build.sh` ohne Argument und `App/Support/ctl.swift` sind sichtbar. Entfernen oder lassen entscheiden.
- [ ] **Updates:** Es gibt keinen Weg, Nutzern Fehlerkorrekturen zu liefern (Sparkle wäre möglich, braucht Schlüssel und Server für `appcast.xml`).

## D. Bereits behoben (zur Übersicht)

- [x] Hook: Session-Lock nicht über PermissionRequest-Wartezeit halten (sonst statusline blockiert; EXIT löscht übernommene Locks)
- [x] statusline bumpte `updated` → Daemon-/PID-Geister blieben „frisch“, Approval-Ghosts liefen nicht ab
- [x] `demoteForUsageLimit` schrieb Session-JSON ohne Hook-Lock → Race; jetzt nur In-Memory-Sticky (`appUsageLimited`)
- [x] Emoji wird in `Keys.type` zerschnitten
- [x] Config-Fallback: ein falsches Feld setzte alle zurück
- [x] Absturz bei `shortcut -1`, in der Fressen-Animation, im Hook-Installer bei fremdem Format
- [x] Eingefrorene App bei hängender Ziel-App (AX-Timeout)
- [x] Touch-Bar bleibt nach `SIGTERM` stehen
- [x] Session-Datei wird bei frischem `claude --resume` nicht mehr gelöscht
- [x] Siri-Knopf kommt nach Control-Strip-Neustart nicht mehr zurück, wenn abgeschaltet
- [x] Absturzschutz, falls die privaten Touch-Bar-Schnittstellen fehlen
- [x] Sessionzeile: Pfade gekürzt, Zustandssymbol, Button für VoiceOver
- [x] Log-Datei wächst nicht mehr endlos (Kürzen beim Start)
- [x] `Keys.type` serialisiert (Warteschlange, kein Überlagern paralleler Tippen)
- [x] Modus-/Modell-Optimistic: `resolvedMode` / `resolvedModelId` (nicht mehr Statusline vor Optimistic)
- [x] `universalcontrol` / AX-Warn als Overlay (kein Leisten-Freigeben)
- [x] `wasContinuedAway`-Tree-Scan max. alle 5 s pro Session (Main-Thread)
- [x] Idle-`needsDisplay`: thinking/blinken nicht mehr eingefroren
- [x] Nutzungslimit: sticky `usage_limited` im Hook — PostToolUse darf State nicht wieder auf thinking setzen (Log 16.12. 19:52 Limit↔thinking-Flackern)
- [x] Nutzungslimit-Pose: Hinsetzen → Schlafen + Traumblase mit Code-Schnipseln (`Clawd.swift`); Platz für Blase auf der Leiste (`Playfield.swift`)
- [x] Traumblase: Clipping über 30-pt-Leiste (Blase/zzz seitlich tiefer); `dreamReserve` statt hartem `usageLimited`-Pad (auch Aufsteh-Fade); Tap zur Inhaltsseite; keine Brille/Bang/Badge/Funken über Schlaf; `visuallyActive` deckt Brillenfalle ab
- [x] Freigabe trifft primary-wartende Session (nicht ID-Reihenfolge)
- [x] statusline nutzt dasselbe Session-Datei-Lock wie der Hook
- [x] Modus-Shift+Tab mit Generation (schnelle Folge verwirft alte Taps)
- [x] `Keys.submit` Return erst nach Typ-Queue-Eintrag
- [x] Onboarding: ✕ stoppt Polling; `show()` startet Timer neu
- [x] Panel-Session-Fokus pinnt die Touch-Bar-Session
- [x] holdCmdSpace Generation gegen klemmendes ⌘
- [x] Modell-Chrome nutzt `resolvedModelId` (Optimistic-Timeout)
- [x] `slashDuringRequest` verdrahtet (Clawd tippen → Shortcuts während Freigabe)
- [x] Überlappendes `Keys.submit`: `typeGen` bricht altes Tippen ab + Queue leeren (kein Mischtext A+B); Frontmost-Check vor dem Tippen
- [x] `tapTwice` teilt `siriHoldGen` + `releaseModifiers` (überlappende Siri-Kürzel → kein klemmendes ⌘)
- [x] Siri-Control-Strip: Presence sofort bei `add` und nach Strip-Neustart (nicht erst nach 1 s Poll)
