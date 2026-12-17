# Launch-Trailer: Neue Features (ClaudeTouch Dev)

Stand: 17.12.2026. **Produkt-Trailer**, kein Changelog-Screencast.  
Quellen: `Videos/NOTIZEN.md`, `Videos/index.html` (48 s / 18 s, Web-Audio, MP4), `Videos/export/`, `Developer/App/Sources/Clawd.swift` + `Playfield.swift`, `LICENSE` (ClaudeTouch Source License).

Erste Hypothese in dieser Datei ist **ersetzt**, nicht nur umformuliert: kürzerer Master, Hero nur mit Nahaufnahme-Sprache, Fenster-Inserts aus V1 raus, Hybrid nur als Optional-Schnitt.

---

## 0. Was die alte Hypothese falsch gewichtet hat

| Annahme (v1) | Gegenbeobachtung |
|---|---|
| Traumblase ist „klar lesbar auf 30 pt“ | Blase ist **28×14 pt**, Font **9 pt** mono, Schnipsel 2–3 Zeichen (`Clawd.drawSleepDream`). Auf Totale/MacBook-Frame: unsichtbar. Lesbar erst mit derselben Kamera wie Zustände (`SQ_CAM`: **z ≈ 14,7 px/pt** → Blase ~410 px breit auf 1080). |
| Outfit = guter Zweit-Beat, Traum gewinnt immer | **Ohne Zoom** gewinnt Outfit: farbiger Halo + Antenne/Brille/Krone auf dem **ganzen** 36×24-Körper (~0,3–0,8 s). Traum gewinnt **nur**, wenn die Kamera schon auf Clawd sitzt. |
| ~30 s + Hybrid (1 Fenster-Insert) | MediaRecorder-Pipeline (`?record=`, Echtzeit-Canvas) kennt **keine** Screenclip-Spur. Fenster-UI in HTML wirkt Fake. Hybrid = **externer Schnitt** → bricht „eine Datei aus der Pipeline“. |
| Sticky + Pin + Siri + Onboarding-Tour | Sticky ist Abwesenheit von Flackern (nicht erklärbar in 1 s). Pin/Siri/Clipboard brauchen Kontext → Changelog-Ton. |

---

## 1. Inventar: Canvas / Screenaufnahme / Trailer-ungeeignet

### (a) HTML-Canvas glaubwürdig (bestehende Video-Sprache)

Alles, was schon `macScene` + `clawdApp`/`clawdPose` + harte Nahaufnahme (`z` 5 → `22/1.5`) trägt — wie Hook, Zustände, /clear-Fressen, Sessions-Badge, Finale/Endkarte.

| Beat | Evidenz | Aufwand |
|---|---|---|
| Hook MacBook + Lichtstreifen + „Deine Touch Bar.“ | Clip 0/1 fertig | Wiederverwenden, kürzen |
| Clawd-Zustände (Idle→…→Fertig) als **Brücke**, nicht Tour | `SQ_CAM` / Schnellvideo 0,7–1 s je Cut | Wiederverwenden oder 1 Cut |
| **Nutzungslimit: Hinsetzen → Schlaf → Traumblase → Halten → Aufwachen** | Pixel in `Clawd.swift` (Sit ~1,15 s runter / 0,45 s hoch; Blase ab `limitSit>0,55`; Snippet-Takt 2,2–3,4 s; `dreamReserve` 40) — in HTML **noch nicht** gezeichnet | Neu zeichnen 1:1 aus App; Kamera wie `SQ_CAM` |
| Sticky (kein thinking↔limit) | Nur als **2–3 s ruhiger Schlaf** ohne State-Pill-Wechsel | Implizit im Hero |
| Modell-Outfit Haiku/Sonnet/Opus | Glow + Props (~2,35 s/`modelSwitchDuration`): Haiku Antenne+Speed, Sonnet Brille, Opus Goldkrone; Chip-Burst parallel in Playfield | Canvas: Outfit+Farbe; Chips optional bei mittlerem `z` |
| Endkarte Credit MJY + GitHub + Unabhängig | `endcard` / `qEnd` schon so; **kein „MIT“** — Lizenz heißt ClaudeTouch Source License | Texte prüfen, „Quellcode öffentlich“ ok, Lizenzname nicht „MIT“ |

### (b) Echte Dev-App-Screenaufnahme nötig

| Beat | Warum Canvas scheitert |
|---|---|
| Onboarding (Terminal, `claude` in Zwischenablage, Siri Skip) | Fenster + System-Chrome + Clipboard-Hinweis; Fake = Changelog |
| Settings fenstermittig | Echtes AppKit-Fenster; Regler-Tour ohnehin unerwünscht |
| Menüpanel öffnen/schließen | Fenster-UI |
| Session-Pin (Panel → Fokus bleibt) | Braucht Panel + Session-Liste; Aktion ohne Kontext unlesbar |
| Siri-Kugel / Control-Strip | System-UI; Reduce-Motion-Varianten; wirkt wie OS-Promo |

**Für V1 dieses Trailers: (b) weglassen.** Glaubwürdigkeit kommt aus Clawd-Pixeln + MacBook-Gehäuse (wie Launch), nicht aus Settings-Screenshots. Wenn später Hybrid: **ein** Insert (Settings mittig *oder* Onboarding-Skip), extern geschnitten — nicht in MediaRecorder.

### (c) Ungeeignet für Launch-Trailer

| Thema | Grund |
|---|---|
| Sticky als Text/Erklärung | Feature ist unsichtbar; Erklären = Changelog |
| Hook-Interna / `usage_limited` / Race-Fixes | Dev-Log, kein Gefühl |
| Lizenz-Rename-Klauseln | Endkarte: Credit + Unabhängig — keine Lizenzschulung |
| Siri-Kugel als Hero | Fremde Marke/UI, schwer filmbar, ablenkend |
| Pin + Panel + Onboarding in einem Clip | Feature-Parade |
| Zustands-Tour erneut ausführlich | Launch 48 s / Schnell 18 s haben das schon |

---

## 2. Lesbarkeit auf Touch-Bar-Höhe (Experiment → Entscheidung)

**Physik der Leiste (App):** Höhe **30 pt**. Clawd **36×24 pt**. Traumblase **28×14 pt**, seitlich (nicht oben — sonst Clip, siehe `Developer/BUGS.md`). Outfit-Props (Antenne/Krone) ragen **nach oben** aus dem Raster — auf Roh-Leiste riskanter als die Blase; bei Nahaufnahme egal.

**Video-Sprache (Pipeline):** Lesbare Clawd-Momente nutzen immer Zoom:

| Kamera | `z` (px/pt) | Blase 28 pt → Bildbreite | Glyph 9 pt |
|---|---|---|---|
| Totale / Ask (`ASK_CAM0`) | ~1,6 | ~45 px | unleserlich in 1–2 s |
| Hook-Ende (`SQ_CAM0`) | 5 | ~140 px | gerade so, wenn schon schlafend |
| Zustands-Nahaufnahme (`SQ_CAM`) | **22/1.5 ≈ 14,7** | **~410 px** | klar in &lt;1 s |

**Zeitbudget Traum (Code, nicht Geschmack):**

1. Hinsetzen bis Schlafpose (`limitSit` 0→0,55): ≈ **0,6 s**  
2. Blasen-Fade (0,55→≈0,9): ≈ **0,4 s**  
3. Ein Schnipsel halten (Swap erst nach 2,2–3,4 s): **≥1,5 s** Blickzeit  
4. Sticky-Beweis = ruhig bleiben: **≥2 s**  
5. Aufwachen: ≈ **0,45 s**  

→ Hero braucht **≥5–7 s** am Stück mit `SQ_CAM`-Sprache. In 1–2 s „nur Blase“: nur, wenn der Cut **mitten im Schlaf** startet (kein Sit-Aufbau).

**Outfit in 1–2 s:** Farb-Halo + Prop + Hop-Muster reicht; Chips „Haiku/Sonnet/Opus“ brauchen breitere Leistenansicht (`z` ≈ 4–6) oder Caption. Drei Modelle hintereinander = schnell Changelog — max. **ein** Wechsel oder **zwei** harte Cuts.

### Hero-Entscheidung

**Hero = Nutzungslimit-Traum** (Sit → Schlaf → Blase mit `{}`/`fn`/`λ` → Halten → Aufwachen), **nur** mit Zustands-Nahaufnahme (`SQ_CAM`-Familie).

Begründung: Einziger neuer Beat mit Emotion + Figur-Arc; Glyphs werden erst durch bestehende Zoom-Sprache trailerfähig; Sticky ohne Worte. Outfit ist der **schnellere** Lesbarkeitsgewinn auf der Roh-Leiste, aber schwächer als Geschichte — daher Zweit-Beat (≈2–2,5 s), nicht Hero.

---

## 3. Hybrid vs. HTML-only

| Pfad | Realismus für DIESE Features | Urteil |
|---|---|---|
| **HTML-only** (Hook + Traum + Outfit + Endkarte, Web-Audio, `● Als MP4`) | Traum/Outfit sind Leisten-Pixel → 1:1 nachbaubar wie Zustände. Export bleibt `MediaRecorder` 1080×1920. | **V1-Pfad** |
| Hybrid Canvas + Screeninsert | Settings/Onboarding echt — aber Pipeline speichert nur Canvas-Stream; Insert = DaVinci/FCP nach Export. | Optional V1.1, wenn MJY Fenster will |
| Screenaufnahme der Leiste allein | Echte Pixel, aber ohne `macScene`-Gehäuse/Zoom-Dramaturgie; 9:16 Safe-Zone (y 150–1500) und Ton-Engine fehlen. | Referenz-Footage fürs Nachzeichnen, kein Master |

**Empfehlung:** HTML-only Master. Optional 10–20 s Dev-App-Nahaufnahme der Traumblase **nur als Zeichenreferenz**, nicht als Schnittmaterial.

---

## 4. Beat-Sheets (Prototypen)

Ton: Figur trägt; max. eine Titelzeile pro Beat; keine Feature-Liste.

### Variante A — 15 s „Traum-Punch“

| Zeit | Bild | Text / Ton |
|---|---|---|
| 0,0–2,0 | Hook gekürzt: Lichtstreifen, Zoom auf Leiste | „Deine Touch Bar.“ |
| 2,0–9,0 | **Hero:** Match-Cut `SQ_CAM`. Sit → Schlaf → Blase (1 Schnipsel halten) → kurzes Sticky-Halten → Aufwachen | Weicher Drop; kein VO |
| 9,0–11,5 | Ein Outfit-Flash (z. B. Sonnet→Opus) | Blip |
| 11,5–15,0 | Endkarte | MJY · GitHub · Unabhängig, nicht von Anthropic |

**Stärke:** Viral. **Schwäche:** Sit-Arc gehetzt; Outfit nur Blitz; wenig Marken-Atem.

---

### Variante B — ~22 s „Schlaf hält“ ★ Empfehlung

| Zeit | Bild | Text / Ton |
|---|---|---|
| 0,0–2,5 | Hook wie Schnellvideo (gekürzt): Totale → Assemble → Leiste | „Deine Touch Bar.“ / optional „Triff Clawd.“ |
| 2,5–4,0 | **Eine** Zustands-Brücke (z. B. Denkt → Freigabe), dann weg | Keine Tour; max. eine Zeile oder stumm |
| 4,0–12,0 | **Hero Traum** bei `SQ_CAM`: Sit (~1 s) → Blase sichtbar → **2–3 s ruhig** (Sticky) → Aufwachen + kurzer Hop | Emotion-Peak; Traum-Glocken / dumpfer Kick |
| 12,0–15,0 | Outfit: **ein** klarer Wechsel (Haiku→Opus oder Sonnet mit Brille), Halo+Prop lesbar | Optional eine Zeile „Ein Tippen. Ein Modell.“ |
| 15,0–18,5 | Mini-Finale-Andeutung (Clawd / kurzer Applaus-Chord) **oder** direkt Endkarte anfahren | Kein ASCII-MJY-Block (spart Changelog-Gefühl; Credit auf Endkarte) |
| 18,5–22,0 | Endkarte | **Credit MJY** · `github.com/MJY0002/ClaudeTouch` · **Unabhängig, nicht von Anthropic.** Kein „MIT“. |

Länge bewusst **zwischen** Schnellvideo (18) und Launch (48): genug für Sit+Sticky, zu kurz für Fenster-Parade.

**Stärke:** Pipeline-treu, Hero hat Zeit, ein Zweit-Beat, Endkarte sauber.  
**Schwäche:** Kein Settings-/Onboarding-Beweis der Dev-App (bewusst).

---

### Variante C — ~48 s „Launch-Länge, neue Mitte“

| Zeit | Bild | Text / Ton |
|---|---|---|
| 0–5 | Hook Clip 0 | wie Launch |
| 5–12 | Zustands-Nahaufnahme (bestehend) | Bekannt |
| 12–22 | Neue Mitte: Limit-Traum + Sticky | Kern |
| 22–28 | Outfit + optional Chips | Kurz |
| 28–36 | Fenster-Beats (echt) | **Gefahr Changelog** |
| 36–48 | Finale ASCII + Endkarte | wie Launch |

**Stärke:** Max. Wiederverwendung. **Schwäche:** Driftet ab 28 s; Hybrid-Zwang; konkurriert mit bestehendem 48-s-Launch statt ihn zu ergänzen. **Nicht empfohlen** als Feature-Trailer.

---

## 5. Eine Länge + eine Hero-Story

| | Entscheidung |
|---|---|
| **Länge** | **~22 s** (Variante B) |
| **Hero** | **Nutzungslimit-Traum** mit `SQ_CAM`-Nahaufnahme |
| **Zweit-Beat** | **Ein** Modell-Outfit-Wechsel (~2–3 s) |
| **Export** | HTML-only → bestehende MP4-Kette |
| **Endkarte** | MJY · GitHub · Unabhängig / nicht Anthropic · **kein MIT** |
| **Weg** | Fenster, Siri, Pin, Sticky-Text, zweite Zustands-Tour |

Produktionsreihenfolge (drehbar):

1. Dev-App: Traumblase + Sit/Wake als **Referenz** filmen (dunkler Desktop, Leiste frei).  
2. Dieselbe Session: ein Outfit-Wechsel (Referenz Farbe/Prop).  
3. HTML: Pose/Blase/Outfit aus Pixelmaßen nachbauen; Hook aus Clip 1 kürzen; Ton-Events neu (~22 s).  
4. `● Als MP4` / `?record=` → `Videos/export/`.  
5. Caption: MacBook Pro 13" M2 · unabhängig · Credit MJY.

---

## 6. Offene Fragen an MJY (kein Experiment klärt das)

1. **Musikstil:** Weiter reine Web-Audio-Synthese (Markenkonsistenz Clip 0/1) oder kurzer lizenzfreier/custom Bed unter dem Traum?  
2. **Wann fällt „Claude“?** Nur in „ClaudeTouch“ / Endkarte-Disclaimer — oder früh „Claude Code“ wie im alten Launch-Hook?  
3. **Formate:** Master nur **9:16**, oder zusätzlich 16:9 / 1:1 für GitHub/X (Safe-Zone anders)?  
4. **Fenster später?** V1.1 Settings mittig **oder** Onboarding (Clipboard + Skip) — welches eine echte Insert-Chance kriegt?  
5. **Titelzeilen:** DE / EN / DE im Bild + EN-Caption?  
6. **Build-Label im Bild:** „ClaudeTouch“, „ClaudeTouch Dev“, oder keines?  
7. **Finale:** Komplett streichen zugunsten Endkarte (Empfehlung B) — oder 1 s Applaus-Chord behalten?

---

## 7. Drehnotiz (kurz)

- Genre: Trailer (Hook → Emotion Clawd → 1 Hero + 1 Zweit → Credit), nicht Feature-Walkthrough.  
- Hero-Shot: Blase seitlich, Schnipsel zentriert, Kamera nicht zurückzoomen während Sticky-Halt.  
- Beweis Sticky: keine State-Pill, kein thinking-Flash im Hero-Fenster.  
- Endkarte Pflicht: Credit MJY · GitHub-URL · Unabhängig, nicht von Anthropic.  
- Nicht: Video hier rendern; App-Code ändern; `Release/` anfassen; Rechtsberatung.

---

## Verweise

- Pipeline & Szenenplan: `Videos/NOTIZEN.md`  
- Arbeitsstand: `Videos/index.html` (Clip 0 = 48 s, Clip 1 = 18 s)  
- Exporte: `Videos/export/ClaudeTouch-Launch-48s.mp4`, `…-18s.mp4`  
- Pixel-Quelle Traum/Outfit: `Developer/App/Sources/Clawd.swift`, Layout `Playfield.swift`  
- Lizenz/Disclaimer: `LICENSE`, `PRODUCT.md`, `README.md`
