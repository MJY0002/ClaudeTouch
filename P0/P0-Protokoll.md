# ClaudeTouch P0: Messprotokoll

Stand: 2026-12-15. Gemessen auf MJYs MacBook Pro 13" M2 (Mac14,7), macOS 27.3 (26C62), Claude Code 2.1.347, Swift 6.4.4 (Command Line Tools, ohne Xcode).

Kennzeichnung: **[BESTÄTIGT]** = gemessen. **[OFFEN]** = braucht deinen Test (Finger, Login), siehe Abschnitt 6.

## 1. Ergebnis in Kürze

Das Abbruchkriterium aus dem Plan ist **nicht** erreicht: Die systemweite Touch-Bar-Ansteuerung funktioniert auf macOS 27.3. P1 kann starten, sobald die offenen Punkte in Abschnitt 6 erledigt sind.

| Test | Ergebnis |
|---|---|
| Touch Bar systemweit | **[BESTÄTIGT]** Control-Strip-Eintrag und modale Leiste funktionieren |
| Hook-JSON | **[BESTÄTIGT]** teilweise: SessionStart, UserPromptSubmit, SessionEnd. Tool- und Freigabe-Ereignisse **[OFFEN]** |
| PermissionRequest-Rückgabe | **[OFFEN]**, Skript steht bereit |
| Tastendruck Terminal.app | **[BESTÄTIGT]** Text+Enter ohne Bedienungshilfen; Esc braucht Bedienungshilfen |
| Bauen ohne Xcode | **[BESTÄTIGT]** `swiftc` reicht, Xcode ist für P0 nicht nötig |

## 2. Touch Bar (`P0/touchbar/`)

Testprogramm: `ClaudeTouchP0.app`, Menüleisten-Symbol „✦P0“, Fernsteuerung über `build/ctl <befehl>`. Log: `~/Library/Application Support/ClaudeTouch/p0-touchbar.log`. Fotos der echten Touch Bar über `screencapture -b`.

- Private APIs vorhanden: `NSTouchBar presentSystemModalTouchBar:placement:systemTrayItemIdentifier:`, `dismiss…`, `minimize…`, `NSTouchBarItem addSystemTrayItem:` sowie `DFRElementSetControlStripPresenceForIdentifier` in DFRFoundation (per `dlsym`). **[BESTÄTIGT]**
- **Schmaler Slot = Control-Strip-Eintrag.** Ein eigener Eintrag mit animierter Ansicht erscheint im *eingeklappten* Control Strip neben Helligkeit/Lautstärke/Siri, Siri bleibt unangetastet. Animation läuft mit **60 Bildern/s**. **[BESTÄTIGT]**
- **placement 0**: Die Leiste belegt den App-Bereich links vom Control Strip, der Control Strip bleibt. Das System setzt links ein eigenes ✕ davor. Elemente, die nicht passen, werden **stillschweigend weggelassen** (im Test fielen „Ablehnen“ und „Esc“ weg, weil der Halten-Knopf 330 pt breit war). **[BESTÄTIGT]**
- **placement 1**: Die Leiste nutzt die ganze Breite, der Control Strip ist ausgeblendet, alle Knöpfe passen. **[BESTÄTIGT]**
- **Fehlerquelle**: Nach `dismissSystemModalTouchBar` verschwindet der eigene Control-Strip-Eintrag. Lösung: Präsenz 0,3 s danach erneut setzen. Danach kehrt auch die Leiste der aktiven App zurück. **[BESTÄTIGT]**
- Feder-Animation (Rausfliegen und Rückflug mit Überschwung, Glühen, Zahl-Pop) läuft. **Wie sie sich anfühlt, muss am Gerät beurteilt werden.** **[OFFEN]**
- Halten-zum-Freigeben (1 s, Fortschrittsbalken) ist eingebaut, braucht aber einen Finger. **[OFFEN]**

Folgen für das Design:
1. Plan Abschnitt 4 „Platz“ passt: Normalbetrieb im Control Strip, bei Anfrage `placement 0` (Control Strip bleibt) oder `placement 1` (ganze Leiste). Weil der Plan „ganze Leiste links der Control Strip“ sagt, ist **placement 0** das richtige. Dann muss der Inhalt so schmal bleiben, dass Freigeben, Ablehnen und Esc nebeneinander passen; Befehlstext also stärker kürzen.
2. Die App muss ihren Control-Strip-Eintrag nach jedem Schließen neu anmelden.

## 3. Hooks (`P0/hook-capture/`, `P0/testproject/`)

Das Testprojekt hat eine projektlokale `.claude/settings.json`. Deine globale `~/.claude/settings.json` wurde **nicht** verändert. Mitschnitte: `~/Library/Application Support/ClaudeTouch/p0-capture/`.

Gemessen mit `claude -p` (kurzer Lauf, danach Abbruch wegen fehlendem Login):
- Jede Meldung enthält `session_id`, `transcript_path`, `cwd`, `hook_event_name`. **[BESTÄTIGT]**
- `UserPromptSubmit` enthält zusätzlich `prompt`, `prompt_id`, `permission_mode`. **[BESTÄTIGT]**
- `SessionStart` hat `source` (z. B. `startup`), `SessionEnd` hat `reason`. **[BESTÄTIGT]**
- **Der Elternprozess des Hook-Skripts ist direkt der `claude`-Prozess.** `$PPID` im Hook ist also die PID für das Aufräumen toter Sessions, und über `ps -o tty= -p $PPID` kommt man an das TTY. **[BESTÄTIGT]**
- `SessionEnd` existiert. Damit kann der Funke sofort verschwinden; die PID-Prüfung bleibt nur als Absicherung für Abstürze. **[BESTÄTIGT]**

Noch nicht gesehen: `PreToolUse`, `PostToolUse`, `PermissionRequest`, `Notification`, `Stop`. **[OFFEN]**, siehe Test U1.

## 4. PermissionRequest-Rückgabe (`P0/hook-capture/permission.sh`)

Das Skript legt jede Anfrage unter `~/Library/Application Support/ClaudeTouch/p0-permission/pending/` ab und wartet bis 45 s auf `./decide.sh allow` oder `./decide.sh deny`. Ohne Entscheidung gibt es nichts aus, dann zeigt Claude Code den normalen Dialog. Getestetes Rückgabeformat:

```json
{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}
```

Ob Claude Code das annimmt: **[OFFEN]**, Test U1.

## 5. Tastendruck an Terminal.app (`P0/keystroke/`)

Ein Testfenster mit einem Byte-Leser im Raw-Modus (wie Claude Code) protokolliert, was wirklich ankommt.

| Weg | Rechte | Ergebnis |
|---|---|---|
| A: AppleScript `do script "…" in <Tab>` | nur Automation (bereits erteilt) | `/clear` kommt als `b'/clear\r'` an. **Kein Fokuswechsel nötig.** **[BESTÄTIGT]** |
| A: `do script (character id 27)` | Automation | kommt als `b'\x1b\r'` an, also Esc **plus Enter**. Für Esc ungeeignet. **[BESTÄTIGT]** |
| B: System Events `keystroke` / `key code 53` | Bedienungshilfen | ohne Bedienungshilfen abgelehnt (Fehler 1002). **[BESTÄTIGT]** Mit Rechten **[OFFEN]** |
| TIOCSTI direkt ins TTY | – | von macOS gesperrt (`Permission denied`). **[BESTÄTIGT]** |
| Fokus: Tab über TTY finden, auswählen, Fenster nach vorne | Automation | funktioniert. **[BESTÄTIGT]** |

Folgen:
1. **Slash-Commands** über Weg A: ohne Bedienungshilfen, ohne Fokusklau, gezielt in den richtigen Tab.
2. **Esc (Abbrechen)** braucht echte Tastendrücke (CGEvent aus ClaudeTouch mit Bedienungshilfen) und dafür kurz den Fokus auf den Tab.
3. **Zuordnung Session → Tab** über das TTY: Hook liefert `ps -o tty= -p $PPID` (z. B. `ttys001`), Terminal.app liefert `tty of tab` (`/dev/ttys001`).
4. **Fehlerquelle**: TTY-Nummern werden wiederverwendet, und ein Fenster mit beendeter Shell behält sein altes TTY. Beim Suchen also nur Tabs nehmen, die `busy` sind und deren `processes` `claude` enthalten.

## 5a. Runde 2: dein Test (Log und Handyfotos) und Umbau

Befunde aus deinem Test um 19:08 bis 19:15:
1. **Freigeben nie erreicht**: 0,2 s, 0,7 s und 0,8 s gehalten, verlangt war 1 s. → Haltezeit jetzt 0,6 s (`holdSeconds`), Fortschritt sichtbar, Haptik-Tick bei Erfolg. **[BESTÄTIGT]** im Code, Gefühl **[OFFEN]**
2. **Ablehnen und Esc nie gedrückt**: Bei „Control Strip bleibt“ waren sie aus Platzgründen weggelassen. → Anfragen standardmäßig über die ganze Breite, Slash-Commands während der Anfrage ausgeblendet (`slashDuringRequest`). **[BESTÄTIGT]** (Foto 6)
3. **Graues Ersatzsymbol im Control Strip** (dein Foto 1): Das System-✕ schließt die Leiste, ohne dass die App es erfährt. Abschalten lässt sich das ✕ nicht (`DFRSystemModalShowsCloseBoxWhenFrontMost` wirkt nicht, die App ist nie im Vordergrund). → Erkennung über `NSTouchBar.isVisible` alle 0,5 s; dann zieht Clawd in den Control Strip, Antippen holt die Leiste zurück. **[BESTÄTIGT]** (Foto 8, nachgestellt über `minimizeSystemModalTouchBar`)
4. **Zahl „2“ kaum lesbar** (Fotos 5 bis 8). → Schrift 12 pt statt 9 pt. **[OFFEN]** am Gerät
5. **Funke verloren links von der Mitte** (Foto 2). → Neues Layout: Clawd ganz links, Hauptknöpfe als zentrierte Gruppe (`principalItemIdentifier`), Slash-Commands rechts. **[BESTÄTIGT]** (Foto 6)

Neu:
- Clawd als Pixel-Figur, Vorder- und Seitenansicht, Animationen je Zustand (Fotos 5, 6, 9). **[BESTÄTIGT]** dass es läuft, Aussehen **[OFFEN]** für dich
- Begrüßung beim Start mit Vornamen aus dem macOS-Konto (Foto 5). Weil deine Systemsprache Englisch ist (`en-US` vor `de-DE`), steht dort „Welcome, Maximilian!“. **[BESTÄTIGT]**
- Konfiguration `~/.config/claudetouch/config.json`, wird bei jeder Änderung sofort neu geladen. **[BESTÄTIGT]**
- Fehler gefunden und behoben: Wird der Control-Strip-Eintrag direkt nach dem Anzeigen abgemeldet, klappt das System die Leiste sofort wieder ein.
- Build-Ordner liegt jetzt unter `~/Library/Caches/ClaudeTouch/build`, weil iCloud Dateiattribute anhängt, an denen `codesign` scheitert.

Einstellungen (`config.json`):

| Schlüssel | Werte | Standard |
|---|---|---|
| `mascot` | `front`, `side` | `front` |
| `mascotSide` | `left`, `right` | `left` |
| `idlePosition` | `left` (Leiste mit Clawd), `controlStrip` | `left` |
| `idleBar` | `appRegion`, `fullWidth` | `appRegion` |
| `requestBar` | `fullWidth`, `appRegion` | `fullWidth` |
| `centerButtons` | Liste aus `approve`, `deny`, `esc`, `focus` | `approve, deny, esc` |
| `slashButtons` | Liste aus `{title, text}` | `/clear`, `/compact` |
| `slashDuringRequest` | `true`, `false` | `false` |
| `holdSeconds` | Zahl | `0.6` |
| `greeting` | `true`, `false` | `true` |
| `greetingName` | Text, leer = Vorname aus macOS | leer |

## 6. Offene Tests (brauchen dich)

**U1: Hooks und Freigabe in Terminal.app** (ca. 5 Min.)
1. Terminal.app öffnen:
   ```
   cd ~/Library/Mobile\ Documents/com~apple~CloudDocs/Projects/ClaudeTouch/P0/testproject && claude
   ```
   Beim ersten Start den Ordner als vertrauenswürdig bestätigen (wegen der Projekt-Hooks).
2. Eingeben: `Lies notiz.txt und führe dann den Befehl date aus.`
3. Wenn die Freigabe für `date` erscheint, in einem **zweiten** Terminal-Tab innerhalb von 45 s:
   ```
   ~/Library/Mobile\ Documents/com~apple~CloudDocs/Projects/ClaudeTouch/P0/hook-capture/decide.sh allow
   ```
4. Dasselbe noch einmal mit `decide.sh deny`, und ein drittes Mal gar nichts tun (45 s warten, dann muss der normale Dialog kommen).
5. Claude mit `/exit` beenden und mir Bescheid geben, ich werte die Mitschnitte aus.

**U2: Touch Bar mit dem Finger** (ca. 3 Min., die Test-App läuft, Menüleisten-Symbol „Clawd P0“)
1. Menü „Anfrage simulieren“: Leiste über die ganze Breite, Clawd winkt links. „Halten zum Freigeben“ 0,6 s halten. Passt die Zeit, spürst du den Haptik-Tick?
2. Noch einmal simulieren und „✕ Ablehnen“ tippen.
3. Im Ruhezustand das ✕ ganz links drücken: Clawd muss in den Control Strip wandern. Ihn dort antippen: Die Leiste kommt zurück.
4. Menü „Figur: Seitenansicht“ und die Zustände durchprobieren. Gefällt dir Clawd so, und sind die Animationen nah genug an deinen Bildern?
5. „config.json öffnen …“, z. B. `"mascotSide": "right"` setzen und speichern: Die Leiste dreht sich sofort um.

**U3: Esc per Tastendruck** wird in P3 mit der echten App getestet, wenn sie Bedienungshilfen-Rechte bekommt. Für P0 nicht nötig, da der Weg (CGEvent) bekannt ist.

## 7. Erster echter Lauf mit P1 (2026-12-15, 19:45)

MJY hat die Hooks über das Einstellungsfenster eingetragen (Backup `~/.claude/settings.json.claudetouch-backup-20261215-194542`).
- Claude Code nimmt alle neun Einträge an, auch `PermissionRequest`. Keine Fehlermeldung. **[BESTÄTIGT]**
- Auch Sessions im Code-Tab der Claude-App melden sich (SessionStart, PreToolUse, PostToolUse), mit tty `??`, weil sie in keinem Terminal laufen. Für P2 heißt das: Diese Sessions lassen sich nicht über Terminal.app steuern. **[BESTÄTIGT]**
- `PermissionRequest` ist noch nicht live gesehen, weil die Session im Auto-Modus lief. U1 bleibt dafür offen.

Fehler aus dem Lauf:
- Clawd sprang beim App-Wechsel (z. B. zum Finder) nach rechts in den Control Strip. Ursache: Standard „nur in Terminals, Editoren und Claude“. Neu: Standard „Immer, Clawd bleibt links“; das ✕ blendet ihn nur für die aktuelle App aus. Am Gerät mit Finder, Terminal und Claude-App geprüft. **[BEHOBEN]**
- Mehrzeilige Befehle brachen die Info-Zeile um. Jetzt einzeilig. **[BEHOBEN]**
- Mit Safari vorne bleibt die Aufnahme der Leiste leer, auch Safaris eigene Tasten fehlen. Vermutlich sperrt Safari die Aufnahme. **[UNGEPRÜFT]**, MJY schaut mit eigenen Augen nach.

Nachtrag App-Wechsel (19:5x):
- MJY sah mit Safari vorne: erst leer, dann ploppt Clawd auf und die ganze Leiste rutscht nach rechts und zurück. Das Rutschen kam von meiner Korrektur, die die Leiste schloss und neu zeigte.
- Gemessen im Finder (10 Bilder je Weg, linker Rand des Inhalts): Schließen und neu Zeigen springt 42 → 852 → 468 px. Dieselbe Leiste nochmal zeigen, ohne sie vorher zu schließen, bleibt bei 42 px, also keine Animation. **[BESTÄTIGT]**
- Neu: nach jedem App-Wechsel dreimal still neu zeigen (0,1 / 0,4 / 1,0 s). Ob das Safaris Leerlauf behebt, kann nur MJY sehen, weil Safari die Aufnahme sperrt. **[UNGEPRÜFT]**
- Zum Vergleichen: `claudetouch-ctl mode-hard` / `mode-none` / `mode-soft` (Standard).

## 8. Siri-AI-Knopf (2026-12-15)
- Den Siri-Knopf im Control Strip zeichnet der ControlStrip-Prozess von macOS. Umgestalten geht nicht (Systemschutz).
- macOS 27 hat `/System/Applications/Siri AI.app` (`com.apple.campo`, URL-Schema `siri:`) mit dem neuen Kugel-Logo.
- ClaudeTouch legt einen eigenen Knopf in den Control Strip: Kugel aus dem App-Symbol, kreisrund ausgeschnitten, Tippen öffnet `siri://`. Er sitzt links neben der Helligkeit, die Position im Control Strip kann eine App nicht wählen. Am Gerät fotografiert. **[BESTÄTIGT]** Ob Tippen Siri AI öffnet: **[UNGEPRÜFT]**
- Der alte System-Knopf bleibt, bis er in den Control-Strip-Einstellungen entfernt wird (`com.apple.controlstrip`, aktuell Standardbelegung).

Alten Siri-Knopf entfernen (20:00):
- Sicherung: `~/Library/Application Support/ClaudeTouch/backup/com.apple.controlstrip-20261215-195502.plist`. Die Belegung war die Standardbelegung, es gab keinen eigenen Eintrag.
- `defaults write com.apple.controlstrip MiniCustomizationIdentifiers …` plus Neustart des Control Strip wirkt unter macOS 27 **nicht**: Gegentest ohne „Stumm“, „Stumm“ blieb trotzdem. Eintrag wieder gelöscht, der Stand entspricht jetzt der Sicherung.
- `defaults find` findet keinen anderen Ort. Der neue Speicherort entsteht vermutlich erst, wenn man die Leiste einmal über die Systemeinstellungen anpasst. **[OFFEN]**
- Nach einem Neustart des Control Strip waren Clawd und der Siri-AI-Knopf weg. Jetzt erkennt ClaudeTouch den Neustart an der PID und trägt beide nach 2 s neu ein. Im Log bestätigt, das Foto steht aus, weil die Touch Bar schlief. **[UNGEPRÜFT]**

Control Strip nach MJYs Anpassung (20:15):
- Der neue Schlüssel in macOS 27 heißt `MiniCustomized` (Domain `com.apple.controlstrip`), aktuell Helligkeit, Lautstärke, Stumm. **[BESTÄTIGT]**
- MJY meldete: ClaudeTouch „spinnt“, normale Touch-Bar-Nutzung geht nicht. Ursachen:
  1. Der Modus „Immer“ verdeckte in jeder App deren eigene Tasten. Standard ist wieder „Nur in Terminals, Editoren und Claude“. Im Finder sind die Tasten wieder da. **[BEHOBEN]**
  2. Der Control Strip fehlte ganz, auch ohne ClaudeTouch, nachdem ich ihn mehrfach neu gestartet hatte. Ein Neustart bei ausgeschaltetem ClaudeTouch brachte ihn zurück. **[BEHOBEN]**
  3. Mit laufendem ClaudeTouch verschwand der Control Strip danach wieder, das Spielfeld lief bis an den rechten Rand. Vor der Anpassung der Belegung trat das nicht auf. Ursache unklar, ein Test geht nur, wenn MJY am Mac ist, weil die Touch Bar nach rund 60 s ohne Berührung ausgeht. **[OFFEN]**
- ClaudeTouch ist bis zum gemeinsamen Test beendet.

Gemeinsamer Test mit MJY am Mac (20:2x, Touch Bar wach):
- Der Control Strip ist mit ClaudeTouch in allen Zuständen da. Das Verschwinden vorher kam von der einschlafenden Touch Bar und von meinen Neustarts des Control Strip. **[BESTÄTIGT]**
- Neuer Befund: Eigene Apps bekommen im Control Strip nur **einen** Platz mit fester Breite von rund 64 pt. Clawds Eintrag hat die Siri-Kugel verdrängt. **[BESTÄTIGT]**
- Lösung: Ist die Clawd-Leiste sichtbar, steht die Kugel allein im Control Strip. Ist sie aus (andere Apps), teilen sich Clawd (40 pt) und Kugel (24 pt) einen Eintrag. Fotografiert in Finder, Terminal und der Claude-App. **[BESTÄTIGT]**
- Testschalter für spätere Fehlersuche: `claudetouch-ctl tray-off|tray-on|siri-off|siri-on|bar-off|bar-on`.

Kugel ganz rechts (20:20):
- Versuch: eigenen Bezeichner `de.mjy.claudetouch.siri` ans Ende von `MiniCustomized` gesetzt und den Control Strip neu gestartet. macOS ignoriert ihn, und der Platz der Kugel blieb leer. Belegung zurückgesetzt (Sicherung `com.apple.controlstrip-20261215-202013.plist`), danach Clawd und Kugel wieder da. **[GEHT NICHT]**
- Eigene Knöpfe stehen immer links neben den Systemknöpfen. In die Auswahl der Systemeinstellungen kann eine App keine Knöpfe legen.

Fotos von MJY (20:2x), drei Fehler:
1. Nur die Kugel im Control Strip, Clawd fehlt, die Leiste ist weg. Ursache: Der Control-Strip-Eintrag gehört zur gezeigten Leiste. Wird er neu angelegt (beim Start wegen der Breite, nach einem Neustart), verschwindet die Leiste stumm. Jetzt wird die Leiste danach frisch gezeigt. **[BEHOBEN]**
2. Kugel neben Clawd angeschnitten. Ursache: macOS merkt sich die Breite des Eintrags beim Eintragen (52 pt), die spätere Verbreiterung auf 64 pt kam nicht an. Jetzt wird der Eintrag bei jeder Breitenänderung neu angelegt. **[BEHOBEN]**
3. `esc` statt ✕, Clawd an den Rand gequetscht. Ursache: Nach einem Neustart des Control Strip hängt die alte Leiste halb drin. Jetzt wird sie 2 s nach dem Neustart verworfen und neu gezeigt. **[BEHOBEN]**
Am Gerät nachgestellt mit Start, Finder, Claude-App, `killall ControlStrip` und Kugel aus/an. Alle Bilder korrekt. **[BESTÄTIGT]**
Nachtrag: Den Eintrag lege ich jetzt erst neu an, wenn die Leiste nicht sichtbar ist. Dadurch entfällt das Neuaufbauen, und beim Umschalten der Kugel rutscht nichts mehr (6 Bilder, Clawd bleibt an derselben Stelle). Start, Finder, Claude-App und der Neustart des Control Strip sind erneut fotografiert, während MJY aktiv war. **[BESTÄTIGT]**
Hinweis: Bilder nach mehr als ca. 60 s ohne Berührung taugen nicht, weil die Touch Bar abdunkelt und der Control Strip dann zuerst fehlt.

## Nachtrag 15.12.2026 (abends): ganze Leiste, Aufklappen, Menü-Panel

- **Kein ✕ mehr:** In erlaubten Apps nutzt ClaudeTouch die ganze Breite (placement 1). Den Control Strip ersetzt ein selbst gezeichneter Mini-Strip rechts: Siri-Kugel, Helligkeit, Lautstärke, Stumm.
  - Helligkeit über `DisplayServicesGet/SetBrightness` (privat, dlsym), Ton über CoreAudio (`VirtualMainVolume`, `Mute`). Beides geht ohne Berechtigung; am Gerät gelesen: 0,45 und 0,37.
  - Helligkeit/Lautstärke: wischen ändert direkt; antippen öffnet 3 s lang einen Regler neben Clawd.
  - Die Begrüßung nutzt ebenfalls die ganze Breite.
- **Shortcuts stufenweise:** Ohne Antippen sind keine Shortcuts zu sehen. Jedes Antippen von Clawd lässt die nächste Dreiergruppe aus ihm herausfliegen (easeOutBack, 0,35 s). Nach der letzten Gruppe klappt alles zurück, sonst nach 8 s von selbst. Standard: /clear /compact /model · /resume /context /cost.
- **Andere Apps:** Clawd steht nicht mehr im Control Strip, dort ist nur die Siri-Kugel (`clawdInStrip`, Standard aus).
- **Sprung nach rechts – Ursache gefunden:** Siri AI (`com.apple.campo`), die Sprach-Siri (`com.apple.Siri`) und das Anmeldefenster kamen als „App vorne“ an. ClaudeTouch hat deshalb die Leiste weggenommen, auch direkt nach jedem Antippen der Kugel. Diese Fenster zählen jetzt als Überlagerung, und die Leiste bleibt. Am Gerät geprüft: Siri AI öffnen lässt Clawd links.
- **Siri-Kugel:** gedrückt wird sie hell hinterlegt wie die Systemknöpfe; Halten ab 0,45 s startet die Sprach-Siri (im Log: `com.apple.Siri` kam nach vorn).
- **Menü-Panel:** Klick auf Clawd in der Menüleiste lässt ein Glas-Panel von oben herunterklappen (0,28 s). Darin: Mini-Vorschau, Sessions mit Zustand, Tool und Laufzeit (Klick holt das Fenster der Session nach vorn), Schnellschalter, Einstellungen, Beenden. Rechtsklick zeigt das alte Menü.
- Bildschirmaufnahmen des Hauptbildschirms sind für die Shell gesperrt; nur die Touch Bar (`screencapture -b`). Das Panel wird darum über `claudetouch-ctl "panel-snap <pfad>"` von der App selbst gespeichert.

## Nachtrag 15.12.2026 (spät): Regler, Icons, Shortcuts, Siri halten

- **Regler wie macOS:** Wenn man Lautstärke oder Helligkeit antippt, klappt der Mini-Strip in 0,2 s auf etwa 520 pt auf: [⊗] [leise] [Schieber] [laut]. Er schließt mit ⊗ oder nach 6 s ohne Berührung. Halten und Wischen auf dem Knopf ändert den Wert direkt und öffnet dabei den Regler. Am Gerät aufgenommen.
- **Icons:** Systemgröße (Knöpfe 64 pt breit, SF Symbols 20 pt, Siri-Kugel 26 pt).
- **Shortcuts gingen nirgends hin:** Bisher wurden sie nur protokolliert. Jetzt tippt ClaudeTouch den Text per CGEvent in die vordere App und drückt nach 0,18 s Return. Das klappt für die Claude-App, Terminal und iTerm gleich. Es braucht die Erlaubnis **Bedienungshilfen**; ohne sie zeigt die Leiste einen gelben Hinweis.
- **Siri halten zeigte das alte UI:** Halten öffnete die klassische `com.apple.Siri`. Siri AI (`com.apple.campo`) hat keinen öffentlichen Sprachaufruf. Gesucht wurde in allen Systembibliotheken; es gibt nur `siri://open`, URL-Varianten lassen das Mikro aus, und die Aktivierung läuft über die privaten Dienste `com.apple.campo.activation`. Darum drückt ClaudeTouch beim Halten jetzt das Siri-Tastenkürzel nach. Die Variante ist einstellbar (`siriHoldKeys`, Standard: Command zweimal); ohne Erlaubnis öffnet es Siri AI normal.
  - Test nach der Erlaubnis: `claudetouch-ctl "siri-keys cmdTwice"` und prüfen, ob das Mikro läuft (`kAudioDevicePropertyDeviceIsRunningSomewhere`).
- **Signatur:** feste Anforderung `designated => identifier "de.mjy.claudetouch"` statt Datei-Hash. So bleibt die Bedienungshilfen-Erlaubnis über Neu-Builds erhalten.

## Nachtrag 15.12.2026 (Rückbau auf Wunsch)

- MJY will das ✕ von macOS und den echten Control Strip zurück, statt des selbstgebauten Strips. Standard ist wieder `idleBar = "appRegion"` (placement 0). Rechts stehen der Control Strip von macOS und die Siri-Kugel. Die Play-Taste wird nicht selbst gebaut, macOS liefert sie.
- Der eigene Strip (Regler, große Icons) bleibt als Einstellung „Ganze Breite, eigener Strip, ohne ✕“ erhalten.
- Am Gerät geprüft: Claude-App → ✕, Clawd, Text, Control Strip mit Kugel; Finder → Finder-Tasten und Control Strip. Drei Wechsel hintereinander waren stabil. Einmal war die Leiste direkt nach dem Neustart der App kurz leer.

## Nachtrag 15.12.2026: Onboarding

- Animiertes Onboarding (`Onboarding.swift`) beim ersten Start; Merker `onboardingDone` in den UserDefaults. Es lässt sich erneut öffnen über das Menü („Einrichtung erneut zeigen …“), das Menü-Panel („Einrichtung …“) oder `claudetouch-ctl onboarding`.
- Schritte:
  1. Willkommen: lebende Touch-Bar-Vorschau mit Begrüßung, Sprachwahl.
  2. Claude Code verbinden (Hook, mit Sicherungskopie; der Klick ist die Zustimmung).
  3. Bedienungshilfen: Status wird alle 0,5 s live abgefragt, das Häkchen springt auf.
  4. Siri-Kugel und Siri-Tastenkürzel.
  5. Touch Bar: Seite, Ansicht, Sichtbarkeit, Login, Begrüßung.
  6. Fertig, mit Übersicht.
- Animationen: Fenster blendet ein, Inhalt federt herein. Schritte gleiten seitlich mit Feder. Die Fortschrittspunkte dehnen sich. Der Farbhintergrund wandert und wechselt je Schritt. Die Symbole schweben, der Abschluss hat kreisende Punkte.
- Per `onboarding-snap` sind alle 6 Schritte geprüft (der Weichzeichner fehlt in diesen Bildern technisch bedingt). Die Sprachwahl auf Schritt 1 ist gebaut, aber noch nicht im Bild geprüft. MJY ging das Onboarding danach selbst durch.

## Nachtrag 15.12.2026: Test mit Bedienungshilfen

- Die Erlaubnis übersteht Neu-Builds (feste Signatur-Anforderung wirkt).
- **Shortcuts:** Alle 6 (/clear /compact /model /resume /context /cost) kamen in einem Terminal-Testfenster an, jeweils mit Enter (`claudetouch-ctl "shortcut <i>"`). Getestet wurde nicht in der Claude-App, sonst wären die Befehle an die laufende Session gegangen. Dort läuft derselbe Weg (Tippen in die vordere App).
- **Siri halten:** Nachgemachte Doppeldrücke (Command, rechte Command, 🌐) erkennt macOS nicht; nicht einmal das Diktieren springt an. Command-Leertaste öffnet nur die Suche. Neuer Weg: Siri AI öffnen und per Bedienungshilfen den Schalter `voiceModeButton` („Microphone“) drücken. **MJY bestätigt: Siri hört zu.**
  - Die Mikro-Messung über `DeviceIsRunningSomewhere` zeigt Siris Zuhören nicht an.
- Escape nie per Testbefehl senden: Es geht an die vordere App, in der Claude-App bricht das die laufende Antwort ab.
- AX-Ausgaben von Siri AI enthalten Chatverläufe. Der Dump-Befehl ist entfernt, das Log bereinigt.

## Nachtrag 15.12.2026: Farbe der Siri-Taste, Springen

- **Farbunterschied:** Die Systemtasten im Control Strip sind `#454545`/`#464646`. Die Siri-Kugel hatte keine eigene Fläche, darunter schien die dunklere Lückenfarbe `#393939` durch. Die Kugel hat jetzt eine eigene Tastenfläche, 68 pt breit mit 1 pt Rand. Die Touch Bar rechnet gezeichnete Farben um: 0x46/255 kam als `#585858` an. Darum wurde der Wert durchgemessen (0,20 → `#424242`, 0,22 → `#484848`); 0,213 ergibt genau `#454545`. Am Gerät gemessen: Kugel `#454545`, System `#454545`.
- **Springen, Ursache 1:** Bei jeder Freigabe-Anfrage (auch bei Rückfragen in der Claude-App) schaltete die Leiste auf „ganze Breite“ um und danach zurück. Das bedeutet zweimal Schließen und Zeigen, also zweimal Rutschen. `requestBar` steht jetzt standardmäßig auf `appRegion`. Mit einer simulierten Freigabe geprüft: kein Rutschen, die Anfrage erscheint in der Mitte.
- **Springen, Ursache 2:** Der Einstellungswächter reagierte auf die eigenen Speicherungen der App. In Schüben kam „config.json geändert“ bis zu 260-mal pro Minute, jedes Mal mit `refresh()`. Jetzt ignoriert er eigene Schreibvorgänge (`Config.lastWritten`) und protokolliert geänderte Felder. Geprüft: 2 Änderungen von außen ergeben 2 Meldungen, bei offenem Einstellungsfenster bleibt es still.
- Neues Log `Leiste neu aufgebaut (rutscht): …` mit Grund. Im Test baut ein Wechsel Claude ↔ Terminal nichts neu auf; nach Finder → Claude fährt die Leiste wieder herein (normale macOS-Animation).
- Neu-Builds starten die App neu; dabei fährt die Leiste jedes Mal herein. Das ist kein Fehler im Betrieb.

## Nachtrag 15.12.2026 – Schnellbefehle werden sofort abgeschickt

- Wunsch: Die Schnellbefehle (/clear, /compact …) sollen gleich abgeschickt werden, ohne dass man selbst noch Enter drückt.
- Ursache: In der Claude-App öffnet „/…“ das Slash-Menü. Das erste Return übernimmt dort nur den Vorschlag, und der Befehl bleibt im Feld stehen.
- Lösung (`Keys.submit`): Der Befehl wird getippt, nach 0,22 s kommt ein Return. Bei der Claude-App schaut ClaudeTouch danach alle 0,28 s über die Bedienungshilfen ins fokussierte Eingabefeld. Steht der Befehl noch drin, kommt ein weiteres Return, höchstens 3 insgesamt. Ist das Feld leer, z. B. weil schon ein Auswahlmenü wie bei /model offen ist, kommt kein Return mehr. So wird dort nichts versehentlich ausgewählt.
- Electron gibt das Feld erst frei, wenn man `AXManualAccessibility` setzt. Das passiert beim Start und jedes Mal, wenn die Claude-App nach vorne kommt.
- Andere Apps (Terminal …) bekommen wie bisher genau ein Return.
- Geprüft: Das Feld der Claude-App ist lesbar (`focus-info` loggt nur Länge und Art, nie den Inhalt). Der Ablauf in der Claude-App selbst ist nicht getestet, weil der Befehl sonst in der laufenden Sitzung gelandet wäre. Das Log zeigt nach jedem Befehl „Shortcut … abgeschickt (n× Return)“.

## Nachtrag 15.12.2026 – Clawd frisst die Schnellbefehle

- Antippen eines Schnellbefehls: Die Taste wird in 0,2 s stufenweise verpixelt (scharf, dann Blöcke von 3, 4 und 6 Gerätepixeln). Dann zerfällt sie in einzelne Pixel. Die fliegen im Bogen in Clawds Mund und färben sich dabei orange. Pixel nahe bei Clawd fliegen zuerst los, ein Fluganteil dauert 0,42 s.
- Clawd lehnt sich 5 pt zur Taste, macht „mampf mampf“ (Mund auf/zu mit 10 Hz), hüpft danach zufrieden und kneift die Augen zu. Sind Töne an, kommt ein leises „Pop“.
- Der Befehl wird nach 0,45 s abgeschickt, also während Clawd frisst. Die Taste fliegt nach etwa 1,2 s neu aus Clawd heraus.
- Testbefehl `eat <i>` lässt Taste i fressen, ohne etwas abzuschicken.
- Geprüft: 24 Touch-Bar-Aufnahmen im Abstand von 35 ms zeigen den ganzen Ablauf. Die Pixel kommen bei Clawd an, die Taste ist danach wieder da.
- Ideen für weitere interaktive Sachen stehen in `Plan/Ideen-Interaktiv.md`.

## Nachtrag 15.12.2026 – Absenden, zweiter Anlauf; Safari

- Rückmeldung: In der Claude-App wurde trotzdem nicht abgeschickt. Im Log stand „/context abgeschickt (1× Return)“. Der Blick ins Feld hat den Befehl also nicht mehr gefunden, obwohl er noch drinstand. Vermutung: Die Claude-App macht aus dem gewählten Befehl ein Kästchen (Chip), das nicht als Text gelesen wird.
- Neue Regel: Vor dem Tippen merkt sich ClaudeTouch, wie das leere Feld aussieht (Text und Zahl der Unterelemente). Nach jedem Return wird verglichen. Solange Text drinsteht oder das Feld anders aussieht als vorher, kommt ein weiteres Return, höchstens 3. Gelesen wird das fokussierte Element der Claude-App selbst, nur wenn es keins gibt, das systemweite.
- Jeder Blick ins Feld wird geloggt: Art, Länge, Unterelemente, nie der Inhalt. So lässt sich der nächste Versuch nachvollziehen.
- Safari/Nachrichten: Auch ohne laufendes ClaudeTouch ist der App-Bereich in Nachrichten leer (Aufnahme mit, ohne und nach Neustart von ClaudeTouch gleich). Was in Safari genau anders aussieht, ist noch offen, ich brauche ein Foto.
- Nachtrag Safari-Prüfung (MJY hat erlaubt, Safari nach vorne zu holen): `screencapture -b` zeigt die Tasten fremder Apps grundsätzlich nicht. TextEdit sieht in der Aufnahme leer aus, laut MJY zeigt es auf der echten Leiste seine Tasten. Aufnahmen taugen also nur für Clawds Leiste und den Control Strip.
- Wechsel Claude-App → Safari laut Log und Aufnahme sauber: Clawd-Leiste sofort freigegeben, danach kein Neuaufbau mehr, Siri-Kugel bleibt gezeichnet. Was in Safari anders aussieht als normal, muss MJY beschreiben.
- Der hängende Lautstärke-Regler in einer Aufnahme kam von MJY (lauter gestellt), kein Fehler. Den Control Strip habe ich beim Prüfen einmal neu gestartet (`killall ControlStrip`, startet von selbst neu).
- MJYs Foto (Safari-Startseite): Der App-Bereich ist leer, nur der Control Strip ist zu sehen. Normal wären Safaris Lesezeichen-Tasten.
- Verdacht und Änderung: Der Wachhund meldete Clawds Control-Strip-Eintrag alle 0,5 s neu (`setControlStripPresence`), egal welche App vorne war. Jetzt meldet er nur noch, wenn sich der Wert ändert, und nach dem Freigeben der Leiste nur einmal. Der Siri-Knopf meldete schon vorher nur bei Änderungen. Ob Safaris Tasten damit zurück sind, muss MJY ansehen. Die Aufnahme zeigt fremde App-Tasten nicht. **[UNGEPRÜFT]**
- Gegentest: ClaudeTouch ganz beendet, Safari neu vorne → laut MJY ebenfalls leer. Die leere Safari-Leiste kommt also nicht vom laufenden ClaudeTouch. Mögliche Gründe: Safari unter macOS 27.3 zeigt keine Touch-Bar-Tasten mehr, oder Safaris Leiste hängt seit früher, dann würde ein Neustart von Safari helfen. Die 0,5-s-Änderung bleibt drin, sie ist so oder so sauberer.
- Ergebnis: MJY hat Safari neu gestartet, danach sind Safaris Tasten wieder da. Safaris Leiste hing also fest. Möglicherweise kam das vom alten 0,5-s-Melden oder von den vielen Neuaufbauten beim Testen; der Auslöser ist nicht bewiesen. Beobachten: Geht die Leiste mit dem neuen ClaudeTouch wieder verloren, fällt der Verdacht auf ClaudeTouch.
