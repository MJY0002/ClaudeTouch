# ClaudeTouch: Projektplan

Stand: 2026-12-15. Status: P0 (Machbarkeit) läuft. Eigentümer: MJY.

Kennzeichnung: **[FEST]** = von MJY entschieden. **[VORSCHLAG]** = mein Vorschlag, nicht bestätigt. **[UNGEPRÜFT]** = technische Annahme, muss getestet werden.

## 1. Ziel

Native Swift-App für das MacBook Pro 13" M2 mit Touch Bar. Zeigt den Status laufender Claude-Code-Sessions als animierten Pixel-Funken und bietet Buttons zum Steuern. **[FEST]**

Umfang:
- Nur Claude Code im Terminal. Chat der Desktop-App wird ignoriert. **[FEST]**
- Aktivität plus Buttons. **[FEST]**
- Zuerst privat, kein App Store. **[FEST]**
- Name: ClaudeTouch. In zwei Suchen kein Treffer gefunden, nicht erschöpfend. Bei Veröffentlichung wegen der Marke "Claude" vorher prüfen. **[FEST]** / Marke **[UNGEPRÜFT]**

## 2. Zustände und Quellen

| Zustand | Auslöser (Claude-Code-Hook) |
|---|---|
| Idle | Session gestartet, wartet auf Eingabe |
| Denkt | UserPromptSubmit |
| Tool läuft | PreToolUse bis PostToolUse |
| Freigabe nötig | PermissionRequest bzw. Notification |
| Fertig | Stop |

**[FEST]** für die fünf Zustände. Die genaue Ereigniszuordnung ist **[UNGEPRÜFT]**, die Hook-Dokumentation nennt diese Ereignisse, die Feinheiten werden in P0 am echten JSON geprüft.

Jede Hook-Meldung enthält eine `session_id`, daran werden mehrere Sessions getrennt. **[UNGEPRÜFT]** im Detail.

## 3. Architektur

1. **Hook-Skript**: liest JSON von stdin, schreibt pro Session eine Statusdatei nach `~/Library/Application Support/ClaudeTouch/sessions/<session_id>.json` (Zustand, Zeit, Tool, Befehlstext, Terminal/TTY, PID). **[VORSCHLAG]**
2. **App** (Swift, AppKit, Menüleisten-Agent ohne Dock-Icon): beobachtet den Ordner, hält pro Session eine Zustandsmaschine. **[VORSCHLAG]**
3. **Touch-Bar-Darstellung**: systemweit nur über private macOS-Schnittstellen, wie bei Pock und MTMR. Nicht App-Store-fähig, bei macOS-Updates brüchig. **[UNGEPRÜFT]** auf deinem M2 und deiner macOS-Version.
4. **Aufräumen**: tote Sessions (Prozess weg, Terminal geschlossen) werden anhand der PID erkannt und entfernt. **[FEST]** (Funke verschwindet bei Session-Ende)
5. **Konfiguration**: `~/.config/claudetouch/config.json` für eigene Slash-Commands, Töne, Terminal-Adapter. **[FEST]** (frei konfigurierbare Slash-Commands), Dateipfad **[VORSCHLAG]**

## 4. Design

- Figur: **Clawd**, das Claude-Code-Maskottchen, als Pixel-Figur statt des Funkens. Wählbar: Vorderansicht oder Seitenansicht. **[FEST]** (2026-12-15)
- Zustand zeigt sich über Haltung und Animation, Clawd bleibt orange: Idle = blinzeln und einfedern, Denkt = Augen wandern plus Denkpunkte, Tool läuft = Laufschritt, Freigabe nötig = winkt plus gelbes „!“, Fertig = Sonnenbrille fällt herunter. Zufrieden-Gesicht „> <“ beim Rückflug. **[VORSCHLAG]** (ersetzt „Farbe zeigt den Zustand“)
- Beim Start läuft Clawd in die Leiste und begrüßt den Nutzer mit dem Vornamen aus dem macOS-Konto. Die Sprache folgt der Systemsprache. **[FEST]**
- Neue Session: weitere Figur fliegt per Animation in die erste, hochgestellte Zahl (2 für 2 Sessions). **[FEST]**
- Session will etwas: ihre Figur fliegt heraus. Nach Erledigung fliegt sie mit anderer, befriedigender Animation wieder ein. **[FEST]**
- Mehrere Anfragen: Ausrufezeichen neben der Figur blinkt oder wird dauerhaft neu gezeichnet. Antippen reiht die wartenden Sessions nacheinander auf, kurz wird gezeigt, was gebraucht wird, die gewählte wird groß. **[FEST]**
- Rückflug: Feder mit kleinem Überschwung, kurzes Glühen, Zahl-Pop beim Verschmelzen. **[FEST]**
- Linkshänder-Layout: Clawd links, Hauptknöpfe (Freigeben, Ablehnen, Esc) in der Mitte, Slash-Commands gegenüber. Seite umschaltbar. **[FEST]**
- Alles einstellbar („highly customizable“) über `~/.config/claudetouch/config.json`, Änderungen wirken sofort ohne Neustart. **[FEST]**

Animationsprinzipien (aus Recherche, nicht von mir erfunden):
- Spannung, gefolgt von scharfer Entlastung, wirkt befriedigend (Berlynes "arousal jag").
- Federn mit Überschwung wirken lebendiger als Easing-Kurven, Überschwung klein halten, etwa 0,1 bis 0,3.
- Federn sind unterbrechbar, wichtig bei hinzukommenden Sessions.
- Nie linear, außer bei Endlosanzeigen und Farbübergängen.

Platz (nach P0-Messung, alles per Konfiguration wählbar):
- Ruhezustand Standard: ClaudeTouch belegt die Leiste links vom Control Strip, Clawd links, Slash-Commands rechts. Alternative: Clawd nur klein im Control Strip, dann bleibt die Leiste der aktiven App. **[VORSCHLAG]**
- Anfrage Standard: ganze Breite, damit die Hauptknöpfe in der echten Mitte sitzen und das System-✕ verschwindet. Control Strip ist während der Anfrage ausgeblendet. **[VORSCHLAG]**
- Grund: Links vom Control Strip passen Freigeben, Ablehnen, Esc und Slash-Commands nicht gleichzeitig; das System lässt überzählige Knöpfe ohne Meldung weg.
- Das System-✕ links lässt sich in dieser Variante nicht abschalten. Wer es drückt, schickt Clawd in den Control Strip; Antippen holt die Leiste zurück.

Animationsdetails: weiter verfeinern in P1/P2. **[OFFEN]**

### 4b. Wünsche aus dem Interview (2026-12-15)

Alle Punkte **[FEST]**, von MJY im Interview gewählt.

**Leiste als Spielfeld**
- Die ganze Leiste wird eine einzige, selbst gezeichnete Fläche statt einzelner Systemknöpfe. Nur so können Dinge quer über die Leiste fliegen. (Umsetzungsentscheidung von mir, folgt aus den Wünschen unten.)
- Clawd spaziert im Ruhezustand etwas hin und her, bei Aktivität kehrt er sofort an seinen Platz zurück.
- **Shortcut-Tasten werden aufgefressen**, als volle Show (ca. 1 s): Die Taste schrumpft zu einem Pixel-Happen, fliegt im Bogen zu Clawd, er öffnet das Maul, kaut 2- bis 3-mal, kleiner Glitzer, dann wird der Befehl ausgeführt.

**Antippen und mehrere Sessions**
- Clawd antippen öffnet die **Session-Liste**: alle Sessions nebeneinander, eine antippen wählt sie.
- Mehrere Sessions erscheinen als **Clawd-Familie** (verschieden große Clawds wie auf MJYs viertem Bild), jede mit eigenem **Farbakzent** (z. B. Hut oder Schal), Clawd selbst bleibt orange.
- Neben Clawd im Ruhezustand: **aktuelles Tool** (z. B. „Bash: npm test“) und **Laufzeit** der Aufgabe.

**Wann Clawd die Leiste belegt**
- Abhängig von der App im Vordergrund: In **Terminals** (Terminal.app, iTerm2, Ghostty, Warp), **Code-Editoren** (VS Code, Cursor, Xcode, Zed) und der **Claude-App** behält er die Leiste. In allen anderen Apps zieht er in den Control Strip, damit die Leiste der App frei ist. Eine Freigabe-Anfrage holt ihn immer heraus.

**Freigabe**
- Zusätzlicher Knopf **„Immer erlauben“** (entspricht „Ja, nicht mehr fragen“ in Claude Code), braucht längeres Halten (Vorschlag 1,5 s).
- Lange Befehle laufen als **Laufschrift** durch den Freigeben-Knopf.
- Aufmerksamkeit **steigernd**: sofort die Leiste, nach 30 s ohne Reaktion ein Ton, nach 2 Min. eine macOS-Mitteilung. Zeiten einstellbar.
- „Fertig“ nur optisch (Sonnenbrille), ohne Ton.

**Charakter**
- Fehler (Befehl scheitert, Tests rot): sichtbar traurig, z. B. Augen werden zu X, kleine Rauchwolke.
- Einschlafen nach längerem Nichtstun (Zzz), Aufwachen bei Aktivität.
- Tageszeit: abends gedimmt oder mit Schlafmütze, morgens munter.
- Eigene Animation bei /compact (Clawd wird zusammengedrückt).
- Zufallsmomente im Ruhezustand: strecken, umschauen, Sonnenbrille.

**Begrüßung**
- Einmal am Tag beim ersten Aufwachen, mit Tageszeit („Guten Morgen, Maximilian!“).

## 5. Buttons

| Button | Umsetzung | Status |
|---|---|---|
| Freigeben | Halten, dabei Befehlstext sichtbar | **[FEST]** |
| Ablehnen | wie Freigeben, ohne Halten nötig | **[VORSCHLAG]** |
| Abbrechen (Esc) | Tastendruck ans Terminal | **[FEST]** |
| Claude-Fenster nach vorne | Fensterfokus | **[FEST]** |
| Immer erlauben | länger halten (ca. 1,5 s), gibt Claude Code „nicht mehr fragen“ zurück | **[FEST]** |
| Slash-Commands (/clear, /compact, /model, frei konfigurierbar) | Text plus Enter ans Terminal, vorher von Clawd aufgefressen | **[FEST]** |

Mein Umsetzungsvorschlag für Freigeben/Ablehnen: ein PermissionRequest-Hook, der auf deine Entscheidung wartet und sie an Claude Code zurückgibt. Funktioniert dann in jedem Terminal ohne Tastendruck-Simulation. Rückgabeformat **[UNGEPRÜFT]**. Fallback: Tastendrücke ans Terminal.

Alle Tastendrücke und Fokuswechsel brauchen Bedienungshilfen-Rechte für ClaudeTouch.

Terminal.app zuerst, andere Terminals (iTerm2, VS Code, Ghostty, Warp) als Adapter, andere Touch-Bar-Macs später. **[FEST]**

## 6. Sicherheit

- **Maskierung**: Befehlstext wird nach Schlüssel-/Token-Mustern durchsucht, Treffer erscheinen als `[REDACTED_SECRET]`, lange Befehle werden gekürzt. **[FEST]** Die Muster sind nicht vollständig, Erkennung bleibt unvollkommen.
- **Freigabe per Halten**: verhindert versehentliches Freigeben durch einen Tipper. **[FEST]**
- **Hook-Installation automatisch** beim ersten Start. **[FEST]** Dazu meine Absicherung **[VORSCHLAG]**: einmalige Einwilligung, Backup der `settings.json`, nur eigene markierte Einträge ergänzen, nie ersetzen, Uninstall entfernt sie wieder.
- Statusdateien liegen nur lokal und enthalten den (maskierten) Befehlstext.

## 7. Ton und Haptik

- 8-Bit-Geräusche für Spiel-Effekte (Mampfen, Hüpfen, Pling), leise und abschaltbar, plus Ton bei Freigabe nach dem Steigerungsschema aus 4b. **[FEST]** (ersetzt „Ton nur bei Freigabe nötig“)
- Haptik nur über die öffentliche Apple-API. **[FEST]** Folge: spürbar nur, wenn ein Finger auf dem Trackpad liegt. Als Alarm taugt das daher kaum, eher als Bestätigungstick. Eine stärkere, undokumentierte API wurde bewusst abgelehnt.

## 8. Sprache

Deutsch und Englisch, in den Einstellungen wählbar, Standard ist die Systemsprache. **[FEST]**

## 8a. App und Einstellungen

- Richtige **ClaudeTouch.app im Programme-Ordner**, über Spotlight startbar. **[FEST]**
- **Startet mit dem Mac** (Anmeldeobjekt, abschaltbar). **[FEST]**
- Sichtbarkeit wählbar: **im Dock**, **in der Menüleiste** oder **unsichtbar**. In jedem Fall öffnet ein Klick auf die App (Programme-Ordner, Spotlight, Dock) das Einstellungsfenster. **[FEST]**
- **Einstellungsfenster** mit Schaltern und Vorschau der Touch Bar. Es schreibt die `config.json`, die Datei bleibt für Profis erhalten. **[FEST]**

## 9. Phasen

| Phase | Inhalt | Abbruchkriterium |
|---|---|---|
| **P0 Machbarkeit** | Touch Bar systemweit auf deinem M2 ansteuern; echtes Hook-JSON mitschneiden; PermissionRequest-Rückgabe prüfen; Terminal.app-Tastendruck testen | Wenn die Touch-Bar-Ansteuerung scheitert, Plan überdenken |
| **P1 Kern** | ClaudeTouch.app mit Einstellungsfenster, Dock/Menüleiste/unsichtbar, Start mit dem Mac; Leiste als Spielfeld; Hook-Skript und Installer; echte Zustände einer Session live auf Clawd; Aufräumen | |
| **P2 Steuerung** | Freigabe, Immer erlauben, Ablehnen per Hook; Esc und Fokus; Slash-Commands mit Auffressen; Laufschrift; Ton-Steigerung; Maskierung | |
| **P3 Multi-Session** | Clawd-Familie mit Farbakzenten, Session-Liste beim Antippen, Rausfliegen und Rückflug, Ausrufezeichen; Verhalten je App im Vordergrund | |
| **P4 Charakter und Universal** | Spazieren, Einschlafen, Tageszeit, Fehler- und /compact-Animation, Zufallsmomente, 8-Bit-Geräusche, Begrüßung einmal am Tag; Terminal-Adapter; andere Touch-Bar-Macs | |

Reihenfolge von mir festgelegt (MJY: „entscheid du, es muss aber alles drin sein“): Zuerst muss ClaudeTouch im Alltag echte Daten zeigen, denn jede Animation hängt an echten Zuständen und lässt sich erst damit sinnvoll beurteilen. Steuerung kommt vor Multi-Session, weil Freigeben schon mit einer Session täglich nützt. Der Charakter kommt zuletzt, wird aber auf dem Spielfeld aus P1 gebaut, sodass nichts neu gemacht werden muss. Alles aus 4b ist eingeplant. **[FEST]**

## 10. Risiken

1. Private Touch-Bar-Schnittstelle unter deiner macOS-Version. **[UNGEPRÜFT]**
2. Bruch durch macOS-Updates.
3. Rückgabeformat des PermissionRequest-Hooks. **[UNGEPRÜFT]**
4. Claude-Code-Updates können Hook-Ereignisse oder -Formate ändern.
5. Marke "Claude" bei späterer Veröffentlichung. Gilt ebenso für Clawd: Die Figur gehört Anthropic. Privat unproblematisch, vor einer Veröffentlichung Nutzungsrechte klären oder eine eigene Figur verwenden.

## 11. Projektablage und Umgebung

- Privates GitHub-Repo unter MJY0002 plus lokaler Ordner auf dem Mac. **[FEST]**
- Xcode wird installiert. Command-Line-Tools-Stand prüfen mit `xcode-select -p`. **[FEST]**
- Swift/AppKit lässt sich nicht in der Cloud-Umgebung kompilieren, gebaut wird auf deinem Mac. Ich schreibe den Code, du baust ihn. **[UNGEPRÜFT]** ob ein Fernzugriff auf deinen Mac das später vereinfacht.

## 12. Stand und nächster Schritt

**P0** abgeschlossen bis auf U1, Ergebnisse in `P0/P0-Protokoll.md`.

**P1 Kern** gebaut (2026-12-15), Code in `App/`, gebaut mit `App/build.sh` (`./build.sh install` kopiert nach /Applications und startet):
- ClaudeTouch.app in /Applications, startet mit dem Mac (Anmeldeobjekt registriert), sichtbar in Menüleiste, Dock oder unsichtbar; Klick auf die App öffnet immer das Einstellungsfenster. **[BESTÄTIGT]**
- Einstellungsfenster mit Live-Vorschau der Leiste, schreibt `config.json`, Datei-Änderungen wirken sofort. **[BESTÄTIGT]**
- Leiste als Spielfeld, Clawd links, Info-Zeile (Projekt, Tool, Laufzeit), Shortcut-Tasten rechts, Anfrage in der Mitte über die ganze Breite. **[BESTÄTIGT]** für die Anfrage per Foto; Ruhe-Leiste noch nicht fotografiert, weil die Touch Bar bei Untätigkeit ausgeht
- Hook-Skript mit Maskierung, getestet mit allen Ereignissen; Installer getestet an Kopien (nur eigene Einträge, Backup, sauberes Entfernen). **[BESTÄTIGT]**
- Session-Zustände live, tote Sessions werden über die PID entfernt, Fehler zeigt X-Augen. **[BESTÄTIGT]** mit nachgebautem Claude-Prozess
- Begrüßung einmal am Tag mit Tageszeit, Sprache wählbar. **[BESTÄTIGT]**
- Leiste je nach App im Vordergrund. **[UNGEPRÜFT]** am Gerät

Neue Befunde:
- Die Touch Bar geht bei Untätigkeit aus, und Programme können sie nicht wecken. Eine neu gezeigte Leiste weckte sie im Test kurz. Für P2 heißt das: Bei Freigaben in Abwesenheit hilft nur die Ton-Steigerung.
- Die Command Line Tools enthalten kein SwiftUI-Makro-Plugin (`@State`). Umgangen, ohne `@State`. Xcode ist installiert, die Lizenz aber noch nicht akzeptiert (`sudo xcodebuild -license`).

**Nächster Schritt:** MJY klickt im Einstellungsfenster auf „Einrichten“ und startet danach eine Claude-Code-Session in Terminal.app. Das ist zugleich Test U1 und der erste echte Lauf. Danach P2 (Steuerung).

### Stand 15.12.2026 abends
- Ruhe-Leiste: ganze Breite ohne ✕, eigener Mini-Strip (Siri, Helligkeit, Lautstärke, Stumm).
- Shortcuts: Clawd antippen klappt Dreiergruppen nacheinander auf; nach der letzten Gruppe oder 8 s zu. Das Auffressen kommt in P2 dazu.
- Menüleiste: Klick öffnet ein Panel von oben (Sessions, Schnellschalter, Mini-Vorschau, Einstellungen).
- Offen: Freigabe/Ablehnen über PermissionRequest (P2), Shortcuts wirklich ans Terminal schicken (P2), P3, P4.
