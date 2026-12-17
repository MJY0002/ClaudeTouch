# ClaudeTouch: offene Fehler und Verbesserungen

Stand: 16. Dezember 2026. Dateien liegen im Repository `~/Developer/ClaudeTouch/App/`. Reihenfolge: wichtigste zuerst. `[ ]` = offen, `[x]` = erledigt.

## A. Gemeldet (von MJY)

- [ ] **DMG-Fenster: Hintergrundbild falsch skaliert und Text abgeschnitten.** Gesehen auf dem Screenshot vom 16.12. Der Hintergrund erscheint etwa doppelt so groß wie das Fenster. Die Schrift „Zum Installieren ClaudeTouch …“ und „Drag ClaudeTouch onto …“ ist riesig und rechts abgeschnitten, Pfeil und Titel fehlen. Der Name „Applications“ unter dem Ordner ist dunkel auf dunklem Grund fast unlesbar. App-Icon und Programme-Ordner sitzen dagegen richtig.
  - Vermutete Ursache (nicht bestätigt): `make-dmg.sh` kombiniert `dmg-background.png` (660x400) und `dmg-background@2x.png` (1320x800) zu einer TIFF. Die Auflösungsangabe (DPI) der Bilder stimmt vermutlich nicht, oder Finder nimmt nur das 2x-Bild und zeigt es in voller Pixelgröße.
  - Prüfen: `sips -g dpiWidth -g pixelWidth` für beide PNGs und die TIFF. Das 1x-Bild muss 72 DPI haben, das 2x-Bild 144 DPI.
  - Zusätzlich: Beschriftungsfarbe der Symbole im DMG auf hell setzen (Finder-Anzeigeoption `text color`/hellen Hintergrund) oder das Bild unter dem Label hell genug gestalten.
  - Die Lösung muss auf dem echten Finder gesehen werden. Ein Skripttest reicht nicht.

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
- [x] **Kurzlebige Overlay-Apps räumen die Leiste ab** (`BarController.swift`): UserNotificationCenter, uiagent, SecurityAgent als Overlay.
- [ ] **Beobachter und Timer ohne Aufräumen** (`BarController.swift`, `Sessions.swift`): Nur ein Schönheitsfehler, solange die Objekte App-lang leben.

### Energie und Leistung
- [ ] **Dauer-Neuzeichnen mit 60 Hz auch im Leerlauf** (`Playfield.swift`, `tick`): Größter Hebel für den Akku. Nur zeichnen, wenn sich etwas ändert, und den Takt im Leerlauf stoppen. Riskant: Vergisst man einen Zustand, bleibt die Animation hängen. Mit Instruments messen, vorher und nachher.
- [ ] **Zeichnen allokiert pro Frame** (`Playfield.swift`, `drawText`, `drawSymbol`, `drawShortcuts`): Schriftobjekte, Symbole und Textmaße zwischenspeichern.
- [ ] **Hardware-Abfrage alle 0,3 s** (`Playfield.swift`, `Hardware.swift`): Nur lesen, wenn die Leiste sichtbar ist, oder auf Änderungsmeldungen hören.
- [ ] **Control-Strip-Prüfung alle 0,5 s und 0,3 s** (`BarController.swift`, `SiriButton.swift`): Teure Abfrage an LaunchServices. Zusammenlegen oder per App-Start/Ende-Meldung lösen.
- [ ] **Sessions-Timer liest alle 0,4 s alle Dateien**: Stattdessen Ordnerüberwachung plus langsamer Sicherheits-Timer. Der Hook müsste dafür atomar schreiben (tut er mit `mv`).
- [ ] **Onboarding: drei dauerhafte Animationen, keine Prüfung auf „Bewegung reduzieren“** (`Onboarding.swift`).
- [ ] **Onboarding-Timer (0,5 s) läuft nach „Fertig“ weiter** und prüft Berechtigungen und `settings.json`.

### Bedienung und Gestaltung
- [ ] **Menüpanel schließt per Esc vermutlich nicht** (`MenuPanel.swift`): Das Panel wird nie Tastaturfenster. Eigene `NSPanel`-Unterklasse mit `canBecomeKey` prüfen.
- [ ] **Panel: Picker und Schalter ohne Beschriftung für VoiceOver** (`MenuPanel.swift`).
- [ ] **Einstellungen: Regler ohne Wertansage, Statusanzeige nur per Farbe, Onboarding-Status-Pillen nicht per Tastatur bedienbar** (`Settings.swift`, `Onboarding.swift`).
- [ ] **Onboarding: `.id` auf der Wurzel baut bei Sprachwechsel alles neu auf** (`Onboarding.swift`): Zustand und Animation gehen verloren.
- [ ] **Leerer Zustand der Sessionliste** erklärt nicht, warum nichts läuft, und verweist nicht auf die Einrichtung (`MenuPanel.swift`).
- [ ] **Fehlermeldung „Bedienungshilfen erlauben“ ist nicht tippbar** und steht doppelt im Code (`BarController.swift`).
- [ ] **Sprachwahl im Onboarding: Auswahl „Wie macOS“ sitzt eng am Rand** (Systemverhalten, nur mit eigenem Regler lösbar).
- [ ] **Beschriftungen „Ansicht“ uneinheitlich** zwischen Panel (Vorne/Seitlich) und Einstellungen (Vorderansicht/Seitenansicht).
- [ ] **Panel-Vorschau oben:** zeigt nur Clawd, nicht den Zustand. Entscheiden, ob das reicht.
- [ ] **`activate(ignoringOtherApps:)` ist seit macOS 14 veraltet** (`Settings.swift`, `Onboarding.swift`). Durch `NSApp.activate()` ersetzen.
- [ ] **Liquid Glass für das Panel auf macOS 26** (`MenuPanel.swift`): Nur mit Test auf macOS 26.

## C. Vor weiteren Veröffentlichungen klären

- [ ] **macOS 13 und Intel-Macs sind nicht getestet.** Die Pakete sind gebaut, aber nie dort gestartet worden. Mindestens einen Intel-Touch-Bar-Mac und macOS 13/14 ausprobieren.
- [ ] **Schnittstellen-Absicherung nur durch Bauweise belegt:** Den Fall „Selektor fehlt“ konnte ich auf macOS 27.3 nicht auslösen.
- [ ] **Namensfrage „Claude“** ist rechtlich nicht geprüft.
- [x] **Lizenz:** Repo-Root `LICENSE` = ClaudeTouch Source License (Credit + Rename + Anthropic-Disclaimer).
- [ ] **Code-Signatur:** ad-hoc. Die Bedienungshilfen-Erlaubnis hängt an der Bundle-ID. Eine Fremd-App mit gleicher ID könnte sie theoretisch erben.
- [ ] **Credit-Zeile in den Einstellungen** ist gebaut, aber nicht angesehen (Aussehen, Link).
- [ ] **Dev-Modus im öffentlichen Quellcode:** `./build.sh` ohne Argument und `App/Support/ctl.swift` sind sichtbar. Entfernen oder lassen entscheiden.
- [ ] **Updates:** Es gibt keinen Weg, Nutzern Fehlerkorrekturen zu liefern (Sparkle wäre möglich, braucht Schlüssel und Server für `appcast.xml`).

## D. Bereits behoben (zur Übersicht)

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
