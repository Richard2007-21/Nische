# Vorlage: gemessen an Alcove 1.7.9 (MacBook Air, Notch 178 × 32 pt)

Gemessen am 2026-12-01 aus Bildschirmfotos und Videos (60 fps). Alle Werte in pt.

## Formen
| Zustand | Körperbreite | Höhe | Ohren oben | Ecke unten |
|---|---|---|---|---|
| Zu (Hardware) | 178 | 32 | ~3,5 | ~8 |
| Kompakt (Musik) | 252 (Notch + 2 × 37) | 32 | 6 | ~9 (Rundung ab y 23) |
| HUD | 363 (Notch + 2 × 92,5) | 32 | 6 | ~9 |
| Geöffnet (Musik, Kalender) | 345 | 175 | 17,5 breit, 18 hoch | ~30, fließend (Rundung ab y 129) |

Schatten nur geöffnet: weich, groß, nach unten.

## Bewegung
Federn aus dem Programmcode von Alcove (`Spring(duration:bounce:)`, 2026-12-01 per otool ausgelesen) und per Video bestätigt:
- Öffnen: duration 0,5, bounce 0,375 (Spitze 351 × 185, gleich wie Original).
- Häufige weitere Werte im Code: (0,35 | 0,3), (0,3 | 0,25), (0,6 | 0,35–0,394), (0,35 | −0,198) für Schließen ohne Überschwingen.
- Haptik über NSHapticFeedbackManager.

- Zeiger auf der Notch: sofort leichtes Anschwellen (+22 Breite, +5 Höhe) in ~0,18 s.
- Nach ~0,3 s öffnet sie: Anstieg ~0,25 s, Überschwingen auf 351 × 185, Ruhe nach ~0,55 s (Feder, leicht unterdämpft).
- Schließen: ~0,5 s ohne Überschwingen.
- Wechsel der Aktivität (z. B. Musik → HUD): erst in die Notch zusammenziehen (~0,3 s), dann neu herauswachsen (~0,5 s, weich).
- Inhalt: starke Unschärfe und Ausblenden beim Wechsel, wächst mit der Form.
- HUD am Anschlag (max./min.): Balken und Notch dehnen sich kurz ein paar pt und federn zurück (Gummiband).

### Nachgemessen am 2026-12-03 (MacBook Pro, Notch 184,5 × 32 pt)
Bild für Bild aus einer Aufnahme von Alcove ausgemessen und Federn angepasst (kleinste Quadrate). Diese Werte stehen in `Motion` (NotchModel.swift) und ersetzen die Schätzungen oben:
- Öffnen: Feder 0,45 | 0,37 (Spitze 185 hoch). Schließen: 0,39 | −0,02.
- Herauswachsen: HUD und Mitteilung 0,41 | −0,04, Musik und KI 0,48 | −0,03. Zusammenziehen: 0,35 | −0,198.
- Wechsel der Aktivität: ~275 ms zusammenziehen (bis ~192 breit), dann herauswachsen. Wechsel Ton ↔ Helligkeit: nur ~125 ms einziehen (bis ~270 breit), dann wieder heraus.
- Zeiger auf der Notch: +22 × +5, Feder 0,3 | 0,25. Die Verzögerung bis zum Öffnen ist eine Einstellung (bei Richard 0,1 s).
- Inhalt wächst mit der Form (gleichmäßig skaliert, geöffnet oben verankert, kompakt mittig). Einblenden ~55 → 190 ms, Ausblenden ~0,1 s, jeweils mit Unschärfe.
- HUD am Anschlag: Nur die Kante auf der Seite des Anschlags wandert 5 pt nach außen (~290 ms), hält, und kommt in ~165 ms zurück. Der Balken rückt 4,5 pt mit und wird 2,5 pt länger. Kein Wackeln.
- Hof der geöffneten Form: Hintergrund direkt am Rand ~25 % dunkler, nach ~40 pt nichts mehr, unten ~5 pt weiter. Zusätzlich wird der Hintergrund weichgezeichnet, Menüleisten-Symbole neben der Notch verschwimmen bis ~45 pt. Umsetzung in Halo.swift.
- Heller Rand („Contrast outline“): Alcove zeigt ihn von selbst nur vor dunklem Hintergrund. Weiß mit ~10 % Deckkraft, 1,5 pt breit, läuft nach oben aus (unter ~37 pt nichts, ab ~145 pt volle Stärke). In Nische: Allgemein → „Heller Rand“ (Automatisch, Aus, Immer an). Die frühere Angabe „kein Rand“ stammte von hellen Testhintergründen.

Probelauf zum Nachmessen: `Nische --probe` starten, dann `Nische --probe-send "hover open"` (Befehle in Probe.swift). So lassen sich Zustände ohne Maus auslösen und mit `screencapture -v` aufnehmen.

### Zweite Messreihe am 2026-12-03 (Alcove selbst bedient, gleiche Tests bei beiden Apps)
Alcove und Nische mit denselben Abläufen aufgenommen (Zeiger, Lautstärke, Helligkeit, Musik an/aus, nächster Titel) vor grauem, gestreiftem und Foto-Hintergrund, dann Bild für Bild verglichen. Diese Werte gelten und ersetzen ältere Angaben oben, wo sie abweichen.

Körper (ohne Ohren), Ohr und Ecke je Zustand:
| Zustand | Körper | Ohr | Ecke |
|---|---|---|---|
| Zu | 184,5 × 32 | 5,63 | 14,1 |
| Zu, Zeiger darauf | +7,5 × +3 (bleibt der Zeiger: +13 × +4) | 7 | 14,6 |
| Musik kompakt | 259 × 32 (Flügel 37) | 9,1 | 16,1 |
| HUD | 369 × 32 (Flügel 92) | 9,1 | 16,1 |
| HUD, Zeiger darauf | 396,5 × 36,5 | 10,3 | 16,6 |
| Titelwechsel | 278 × 73,5 | 11,3 | 25,7 |
| Geöffnet, Musik läuft | 345 × 175 | 22 | 41,5 |
| Geöffnet, Ruhe | 345 × 175 | 18,5 | 39,7 |

Die Rundungen sind keine Kreisbögen. `NotchShape` hat dafür je Zustand eigene Kurvenwerte (zu/kompakt, Titelwechsel, geöffnet mit Musik, geöffnet in Ruhe), per Ausgleichsrechnung an Alcoves Umriss angepasst. Abweichung im Mittel unter 0,15 pt.

- Beim Öffnen wachsen Ohren und Ecken nicht mit der Feder der Fläche. Sie laufen weich und ohne Überschwingen hinterher (easeInOut, ~0,28 s). Beim Schließen laufen sie mit der Fläche.
- Titelwechsel: Die Musik-Anzeige wächst ~0,2 s lang mit leichtem Überschwingen nach unten (Feder 0,4 | 0,3), steht gut 2 s und zieht sich ohne Überschwingen zurück (wie Schließen). Schatten wie geöffnet, kein Weichzeichner. Cover 28 pt, 9,5 vom Rand, Mitte y 20,75. Wellenform 18,5 breit, 10,5 vom Rand. Zeile darunter (Mitte y 53): Note grau (0,4), Titel, Punkt 2,5 pt, Künstler in 13,4 pt mittelstark, Grau 0,68. Kurze Zeilen stehen mittig. Lange beginnen 22 pt vom Rand, laufen rechts aus und wandern nach ~1,1 s mit 29 pt/s nach links. Geöffnet gibt es beim Titelwechsel keine Extra-Anzeige. Alcove zeigt den Wechsel ~0,5 s später an als Nische (es bekommt die Titelmeldung später).
- Lauter/Leiser bei geöffneter Form: Ohne Musik schließt sie in ~0,4 s in die Notch, dann wächst das HUD heraus. Mit Musik schließt sie erst auf die Musik-Anzeige (~0,4 s), zieht in ~0,3 s in die Notch und zeigt dann das HUD. Das HUD bleibt in beiden Fällen länger stehen als sonst: bis ~2,7 s (ohne Musik) bzw. ~2,95 s (mit Musik) nach der Taste statt ~1,6 s.
- Beim Überschwingen nach dem Öffnen (185 statt 175 pt hoch) sind Ohren und Ecken im selben Verhältnis größer.
- Pause: Cover geöffnet auf 0,856 verkleinert und auf ~0,575 abgedunkelt, Feder 0,3 | 0,15.
- Fensterebene: Alcove liegt auf Ebene 2147483629 (über allem, `CGShieldingWindowLevel() + 1`). Darum bleiben fremde Hinweistexte aus der Menüleiste darunter verborgen. Nische macht das genauso.
- Schreibtisch-Wechsel: Alcoves Fenster liegen in keinem Schreibtisch (per `CGSCopySpacesForWindows` geprüft, Liste leer). Darum bleibt die Form beim Wischen stehen. Fenster in einem Schreibtisch gleiten immer mit, egal welche Ebene oder `collectionBehavior`. Nische legt sein Fenster deshalb in einen eigenen Raum über allen Schreibtischen (`FixedSpace` in NotchController.swift, private Fensterserver-Aufrufe `CGSSpaceCreate` mit Wert 1, `CGSSpaceSetAbsoluteLevel`, `CGSShowSpaces`, `CGSAddWindowsToSpaces`). Zum Abschalten beim Testen: Umgebungsvariable `NISCHE_NOSPACE`.
- Wellenform: 6 Striche mit eigenem Ausschlag je Strich (kompakt 1,67 breit, Abstand 1,1, Höhe 10). Pausiert schmale Punkte.

Messwerkzeuge liegen auf Richards Mac unter `Desktop/Ki/Nische-Animation` (Aufnahme, Umriss-Vergleich, Vergleichsvideos).

## Geöffnet: Now Playing (x ab linker Körperkante, y ab Oberkante)
- Cover: x 18, y 31, Breite 55,5 (Video 16:9 → 31 hoch), Ecken ~6.
- Titel: x 87,5, 15 pt Semibold weiß, läuft als Lauftext mit weichen Rändern. Künstler darunter 15 pt grau.
- Wellenform oben rechts: 6 dünne Striche (~2 pt), grau bzw. Coverfarbe; pausiert als Punkte.
- Zeitleiste: Mitte y 94. Zeiten 12 pt Medium grau, links x 21, rechts bis 21 vor Kante. Balken 4 pt hoch, Füllung grau (#8a8a8a), Spur dunkel (#2c2c2e).
- Steuerung: Mitte y 136. -15 s / Play-Pause / +15 s mit 65 pt Abstand mittig; rechts Ausgabegerät (Laptop-Symbol) bei Mitte + 130. Symbole ~20 pt, Play/Pause ~26 pt.
- Darüberfahren: Fläche 47 × 46, Ecken ~12, #1c1c1e.

## Kompakt: Now Playing
- Cover 20 breit, 6 vom linken Rand. Wellenform rechts, 8,5 vom Rand, Höhe ~12.

## HUD
- Links: Symbol (Sonne, Lautsprecher) 18 vom Rand, daneben Name „Display“/„Sound“ 15 pt Semibold weiß.
- Rechts: Balken 67,5 × 4,5, 11,5 vom Rand, weiß auf #3a3a3a.

## Einstellungen
- Fenster 620 × 687, grau durchscheinend, Ampel mit drei Knöpfen (Minimieren, Vergrößern ausgegraut).
- Seitenleiste mit Gruppen (Benachrichtigungen, Live-Aktivitäten, App), Zeilen 38 hoch, Kacheln 22.
- Jede Seite: Kopf mit Kachel und Titel, erste Karte = Hauptschalter mit kleinem blauen Zeichen.
- Auswahl als Kacheln mit kleiner Vorschau darunter beschriftet (White/Accent/Glow, Smooth/Fast/Instant), keine Segmentschalter.
- Schalter blau, Regler mit Wertfeld rechts (0,3 s).
