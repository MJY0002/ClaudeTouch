# Launchvideo (Clip 0): Stand

Stand: 16.12.2026, nach Überarbeitung 2 (Zustands-Nahaufnahme, ASCII-Finale, eigener Ton).

## Dateien

- `index.html`: Arbeitsstand, 48,0 s, mit Web-Audio-Ton.
- `index.before2.html`: Sicherung vor Überarbeitung 2 (43,5 s, ohne Ton).
- `index.checkpoint.html`: älterer Zwischenstand vor Überarbeitung 2. Er ist nicht mehr identisch mit `index.html`.
- `index.before.html`: Original vor allen Änderungen. Nicht löschen.

## Szenenplan (48,0 s)

| Sekunde | Szene |
|---|---|
| 0,0 | Hook: MacBook Pro schräg von oben, Lichtstreifen, „Deine Touch Bar.“, Clawd setzt sich zusammen, „Triff Clawd.“, Fahrt auf die Leiste |
| 5,2 | „Sieh, was Claude Code tut.“: eine Nahaufnahme, harte Schnitte auf der Stelle. Idle 5,2 · Denkt 6,8 · Tool läuft 8,3 · Freigabe nötig 9,8 · Fertig 11,4 (Brille sitzt bei 11,85) |
| 13,6 | ein einziger Zoom heraus bis 14,4 |
| 14,4 | „Nie wieder eine Freigabe verpassen.“ |
| 17,6 | Fehler (X-Augen, Rauch) |
| 18,9 | Sessions 1 bis 5 |
| 21,6 | Helligkeit, Lautstärke, Stumm |
| 27,6 | Kalenderblatt, dann Begrüßung |
| 32,2 | „Dein Befehl. Eine Berührung.“ (Clawd frisst die Taste /clear) |
| 35,7 | Finale: Terminal mit ASCII-Signatur „MJY“, Clawd aus Blockzeichen, „CLAUDE“; Applaus ab 38,9; „Schau rein. / Bau mit. / Nenn den Urheber.“ ab 39,2; Clawd dreht sich 40,0 bis 40,36 um; Jubel und Schlussakkord 40,45 |
| 44,0 | Endkarte bis 48,0 |

## Was wo im Code steht

- Zustände: `SQ`, `SQ_TR`, `SQ_CAM`, `sceneStates`, `statePill`. Eine durchgehende Clawd-Uhr (`clock 6,5`): Squash bei 0,7 s, Blinzeln bei 0,9 s, kurzer Spaziergang nach links und zurück.
- Fehler, Badge und Fressen sind nicht in der Nahaufnahme. Sie haben eigene Szenen, sonst gäbe es Doppelungen.
- Zoom heraus: `lerpCam(SQ_CAM, ASK_CAM0)` mit Korrektur von `ax`, damit Clawd beim Zoom nicht aus dem Bild driftet.
- Finale: `FIN`, `ART_MJY`, `ART_CLAUDE`, `ART_GLYPH`, `terminal`, `audienceFront`, `confetti`, `finClawd` (Drehung), `clawdBack`, `finLines`, `sceneFree`.
- `clawdApp` kennt jetzt `P.lookUp` (Augen nach oben). Nur das Finale setzt es. A, B und C nutzen `clawdApp` nicht.
- Ton: `NOTE`, `SND` (Ereignisliste), `AU`, `auInit`, `auEnv`, `auPlay`, `auStop`, `auSync`, `auPump`, `auClock`, `audioUI`. Zum Prüfen: `window.__snd`.

## Ton

- Alles wird mit Web Audio erzeugt (Oszillatoren, Rauschen mit festem Startwert). Es gibt keine Samples.
- Start nur nach Klick auf „▶ Mit Ton abspielen“ unter dem Launchvideo. „Stumm“ schaltet den Master auf 0.
- Kette: Master-Gain 0,35, danach DynamicsCompressor als Begrenzer (−12 dB, Ratio 12).
- Planung: Ereignisse der nächsten 0,6 s auf `AudioContext.currentTime` plus Versatz. Bei Sprung, Pause, Neustart und Schleife wird der Bus verworfen und neu geplant. Laufende lange Klänge setzen mitten in ihrer Hüllkurve ein. Solange Ton läuft, gibt die Audio-Uhr die Videozeit vor.
- Clips A, B und C bleiben stumm.
- Gehört wurde der Ton noch nicht. Er ist nur per Code und im Browser ohne Hören geprüft.
- Für TikTok und Reels muss der Ton beim Export mit aufgenommen werden (Bildschirmaufnahme mit Systemton) oder getrennt exportiert und angelegt werden.

## Prüfungen bestanden

- `node --check`: ok.
- A, B und C unverändert. Die Hashes der Zeichenbefehle sind gleich: A `68d3c35aab502b7f`, B `d2c9f53f753fd19b`, C `7b2ea89cdee66360`.
- Testlauf mit nachgebautem Canvas, 0 bis 48 s in 1/60-s-Schritten: keine Fehler, save/restore ausgeglichen, kein NaN.
- Reihenfolge per Code: Idle 5,2 · Denkt 6,81 · Tool läuft 8,31 · Freigabe nötig 9,8 · Fertig 11,4. Jeder Zustand genau einmal.
- Ton per Code: 731 Ereignisse, nach Zeit sortiert, alle Pegel ≤ 0,2. Die Summe der Spitzenpegel ist im ungünstigsten Fall 0,72; mal 0,35 sind das 0,25.
  - Seek: Der Bus wird verworfen, alte Quellen gestoppt, und kein Start liegt in der Vergangenheit.
  - Keine Rückwärtszeiten an den AudioParams.
- Im Browser: AudioContext läuft. Die Videozeit folgt der Audio-Uhr, Scrubben stoppt den Ton, Stumm wirkt. Keine Konsolenfehler außer favicon 404.
- Prüfskripte unter `/tmp/ct/`: `harness.js`, `audio_test.js`, `order_test.js`. Sie liegen außerhalb des Projekts und können nach einem Neustart fehlen.

## Bekannte Schwächen

- Ton ungehört: Lautheit, Mischung und Klangfarbe sind nicht mit Ohren abgenommen.
- Die Kopfzeilen der älteren Szenen (z. B. „Sieh, was Claude Code tut.“) sind bei x 540 zentriert und reichen bis etwa x 1010. Nur die Texte im Finale halten x < 888 ein.
- Clawd aus Blockzeichen im Terminal ist klein und eher Andeutung als Porträt.
- Die Clawd-Drehung ist ein 2D-Flip mit Pixel-Wipe, keine echte Seitenansicht.
- Unter y 1500 ist das Finale fast schwarz (TikTok-Zone).
- Kein MP4-Render, nur Vorschau im Browser.

## Export und Schnellvideo (16.12.2026)
- `index.before3.html`: Sicherung vor Export-Modus und Schnellvideo.
- Clip 1 „⚡ Schnellvideo“ (18,0 s, eigener Ton `SND_Q`, Szenenplan im Kommentar über `QT`). Launchvideo und Clips A bis C rendern unverändert (Zeichen- und Ton-Hashes geprüft).
- MP4-Aufnahme im Browser: Knopf „● Als MP4 aufnehmen“ unter Launch- und Schnellvideo, oder `index.html?record=0` bzw. `?record=1` (Knopf „Aufnahme starten“). `&auto=1` startet ohne Knopf (braucht erlaubtes Autoplay), `&post=1` schickt die Datei an `export/receiver.py` (Port 8772) statt sie herunterzuladen.
- Aufnahme: MediaRecorder, `video/mp4;codecs=avc1.640028,mp4a.40.2`, 12 Mbit/s Video, 192 kbit/s Audio, Echtzeit über die Audio-Uhr. Aufnahmepegel +9 dB mit Begrenzer (nur in der Datei, nicht beim Abhören).
- Exporte: `export/ClaudeTouch-Launch-48s.mp4`, `export/ClaudeTouch-Launch-18s.mp4`.
