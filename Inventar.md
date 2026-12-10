# Inventar: Funktionen und Einstellungen von Alcove 1.7.9

Quelle: Einstellungsschlüssel und Texte aus dem Programm (otool, Localizable.strings), Einstellungsfenster. Stand 2026-12-01. Werkzeuge: REA (Ghidra-Dekompilierung, Asset-Katalog), otool, dyld_info, Bildschirmvideos.
Zeichen: [x] in Nische, [ ] fehlt, [-] bewusst weggelassen (Johann: Lizenz, Feedback).

## Allgemein
- [x] Beim Anmelden öffnen
- [x] Im Vollbild ausblenden
- [x] In Mission Control ausblenden
- [x] Beim Spielen ausblenden (App-Kategorie Spiele)
- [x] In Aufnahmen ausblenden (hideFromScreenCapture)
- [x] Notch simulieren
- [x] Anzeigen auf (Hauptdisplay / integriert; Alcove zusätzlich: bestimmtes Display, alle Displays)
- [x] Ruhe-Aktivität Kalender/Keine (zuletzt, Musik, Duo fehlen)
- [x] Heller Rand (Contrast outline): Automatisch (nur vor dunklem Hintergrund), Aus, Immer an
- [ ] Fortlaufende Unschärfe (progressiveBlur)
- [x] Haptik
- [x] Beim Darüberfahren öffnen, Verzögerung
- [x] Wischen zum Öffnen
- [x] Wischen zum Überspringen
- [x] Nach oben wischen zum Ausblenden der Aktivität
- [ ] Wischen zum Wechseln der Aktivität (swipeToCycleActivity)
- [ ] Natürliche Bewegung (naturalMovement)
- [ ] Akzentfarbe für Gesten
- [-] Feinabstimmung Breite/Höhe: am 2026-12-04 vorerst entfernt, die Größe ist immer automatisch

## Mitteilungen
### Akku
- [x] Akku-Aktivität (enableBattery): Laden, schwacher Akku, Stromsparmodus
- [x] Prozent ausblenden, Name ausblenden
- [x] Warnen bei schwachem Akku, Schwelle, Ton
- [x] Bei Stromsparmodus melden
### Verbindungen (Kopfhörer)
- [x] Verbunden (über Wechsel der Tonausgabe), Dauer; Akkustand der Kopfhörer fehlt noch. Standardmäßig aus (sah nicht gut aus, 2026-12-03); die eingebauten Mac-Lautsprecher werden nie gemeldet
- [ ] Warnen bei schwachem Akku der Kopfhörer, Schwelle, Ton
- [ ] Darstellung: 3D-Modelle / Symbole (connectivityModel) – 3D-Videos stammen von Alcove, nur Symbole möglich
### Fokus
- [ ] Fokus-Aktivität (Nicht stören, Schlafen, Arbeit …), Dauer
- [ ] Ton beim Schlaf-Fokus, Wellenform im Fokus ersetzen, Name ausblenden
- [ ] Erlaubte Mitteilungen im Fokus (allow…WhenFocused)
### Display (Helligkeit)
- [x] Ersetzen, Dauer, Balken (Weiß/Akzent/Leuchten), Prozent, Name ausblenden, Übergang
- [x] Eigene Dauer und eigener Balkenstil
### Ton (Lautstärke)
- [x] Ersetzen, Dauer, Prozent, Name ausblenden, Symbol/Gerät
- [x] Balken „Dezibel“ (eigener Stil für Ton)
- [x] Eigene Dauer

## Live-Aktivitäten
### Now Playing
- [x] Anzeige, Ruhedauer (hideIdleDuration), Wellenform-Farbe, Wellenform, Cover drehen
- [x] Bei offener App ausblenden, Titelzusätze ausblenden, Extra-Knopf
- [x] Neuen Titel beim Titelwechsel kurz unter der Notch zeigen (abschaltbar)
- [x] Stern (Favorit) links im Player, immer wenn Apple Music läuft; setzt `favorited` des Titels in Musik (bei Alcove die Wahl `controlChoice = like`)
- [-] Titel-Abzeichen: MediaRemote liefert über den Adapter keine Explicit-/Format-Angabe
- [ ] Verlauf als Farbe (Gradient wie Alcove)
- [ ] Live-Wellenform aus dem Ton (braucht Audioaufnahme-Freigabe)
- [x] Quelle: Jetzt läuft (System) / Apple Music / Spotify. Bei Musik und Spotify fragt Nische die App direkt (Mitteilungen der App und AppleScript, siehe MediaApps.swift), braucht einmal die Freigabe unter Automation. Spotify ist ungetestet (auf Richards Mac nicht installiert). „Automatisch“ fehlt noch.
- [-] Menü zur Wahl der Tonausgabe im Player: vorerst abgeschaltet (erschien verschwommen hinter dem Hof), das Symbol ist nur Anzeige
- [x] Restzeit oder Länge (auch per Klick auf die Zeit)
- [ ] Rechtsklickmenü der Medien (Zurück, Weiter, Quelle, Geschwindigkeit, Link kopieren)
### Kalender
- [x] Kalender-Ruhe-Ansicht (Tag, nächste Termine, „Keine weiteren Termine“)
- [x] Zeit vor Termin (Hinweis, Ton), Kalenderfarbe, stündlicher Gong
- [x] Während Terminen Aktivität aus, Wetter an leeren Tagen (Open-Meteo), Terminmarkierungen, Monatsansicht
- [x] „Zeit zu gehen“ mit Verkehrsmittel, Puffer, Dauer und Ton (Apple Karten)
- [x] Kalender auswählen (Beide / Live-Aktivität / Große Ansicht), Live-Aktivität vor und während Terminen, Schnellvorschau vor/zu Beginn mit Dauer und farbiger Markierung
### Timer
- [-] bei Alcove noch „Soon“
### Sperrbildschirm
- [ ] Widgets (Akku, Kopfhörer, Fokus, Kalender, Now Playing, Wetter), Reihenfolge
- [ ] Ton beim Sperren/Entsperren, Wach halten, auf Bildschirmschoner zeigen, Now-Playing-Stil

## Eigene Ergänzung
- [x] Downloads aus dem Browser (Nische, `Downloads.swift`): wie AirDrop in der Dynamic Island. Klein links das Download-Symbol, rechts ein blauer Ring, der sich füllt, am Ende ein Haken. Offen eine eigene Funktion „Downloads“: ein Download groß (Vorschau oder Dateisymbol mit Abzeichen, Name, Größe und Tempo, Ring mit Stopp), mehrere als Liste. Klick zeigt die fertige Datei im Finder, Doppelklick öffnet sie. Erkennung über `NSProgress` im Ordner Downloads (Safari, Chromium-Browser). Einstellungen → Downloads.
- [x] Timer: mit zwei Fingern zur Seite wischen verstellt das Lineal (horizontaler Seitenwechsel: nur mit dem Zeiger auf dem Lineal)
- [x] KI-Status (Nische)
  - [x] Punkte-Animationen 1:1 aus Threepoint 0.2.0 (github.com/zzuuuiii/Threepoint): `KI/Punkte.swift` enthält Threepoints `Morph` unverändert (Schimmer beim Denken, Karussell bei Werkzeugen, Verschmelzen bei Fertig, Figuren für Wartet, Fehler, Limit, Anstupsen alle 5 Minuten), gezeichnet in Weiß in der Notch, in der Liste und in der Meldung
  - [x] Claude Code außerhalb von T3 über seine Sitzungsprotokolle (`KI/ClaudeCode.swift`, aus Threepoint)
  - [x] Töne wie Threepoint: je einer für Wartet, Fertig, Fehler oder Limit, wählbar oder aus (Hauptschalter „Töne“, Voreinstellung aus)
  - [x] Linke und rechte Seite der Anzeige einzeln einstellbar: App-Symbol, KI-Symbol (Symbol des Anbieters: Claude, ChatGPT bei Codex …), KI-Modell, Ladeanimation, Sitzungslimit, Wochenlimit, beide Limits, Arbeitszeit, nichts; je Seite die Farbe (Standard, Farbe der KI, Weiß). Die Flügel werden so breit wie nötig.
  - [x] KI-Symbol ohne Kachel: Aus dem Symbol der App des Anbieters wird der Hintergrund herausgerechnet, übrig bleibt das Zeichen (Claude-Stern, ChatGPT-Knoten). Ohne die App der Anfangsbuchstabe in der Farbe des Anbieters.
  - [x] Das KI-Symbol „atmet“, solange die KI arbeitet: einmal in 2,4 s größer und heller, dann kleiner und dunkler (Größe 85 bis 100 %, Deckkraft 70 bis 100 %, 13,5 pt), an einer Aufnahme einer anderen Notch-App gemessen, die Richard als Vorbild geschickt hat
  - [x] Vorschau: Solange Einstellungen → KI-Status offen ist, zeigt die Notch die KI-Anzeige, auch wenn nichts läuft (dann mit Beispielwerten) oder Musik läuft
  - [x] Geöffnet oben links neben der Kamera: Töne an/aus (Lautsprecher im Kreis, gleicher Stil wie „Wach“ rechts)
  - [x] Limits (Sitzung 5 h, Woche) und Modell aus T3 Codes Protokollen `~/.t3/userdata/logs/provider` (nur Claude über T3 Code), geöffnet als zwei Balken mit Zeit bis zum Zurücksetzen unter den Chats
  - [ ] Limits anderer Anbieter (Codex, Gemini) und von Claude Code außerhalb von T3
  - [ ] Limits in der geöffneten Notch auch, während Musik läuft (dann zeigt sie nur den Player)
  - [-] Aus Threepoint nicht übernommen, weil es zur Menüleiste gehört: Symbol in der Menüleiste, Menü mit zuletzt benutzten Chats, Updater, Autostart

### Diktat (nach der App Handy, github.com/cjpais/Handy)
Sprechen statt tippen: Kürzel drücken, sprechen, der Text landet am Cursor. Die Erkennung läuft ganz auf dem Mac, mit derselben Engine wie Handy (transcribe.cpp, siehe `Vendor/transcribe`) und Handys Modellen. Code in `Sources/Nische/Diktat`.
- [x] Anzeige in der Notch: links Mikrofon, rechts neun Striche mit dem Pegel; beim Umsetzen eine ruhige Welle. Größe wie die Musik-Anzeige, geht allem anderen vor.
- [x] Tastenkürzel frei wählbar, Voreinstellung Fn allein (auch nur Sondertasten wie ⌃⌥ oder Taste mit Sondertasten)
- [x] Auslösen: „Halten oder tippen“ (Voreinstellung, wie Handys hold_or_toggle: ab 0,4 s Halten beendet das Loslassen, ein kurzer Druck rastet ein), „Gedrückt halten“, „Einmal drücken“
- [x] Während der Aufnahme: Enter beendet und setzt um, Esc verwirft (beide Tasten erreichen die App davor nicht)
- [x] Ausgabe: am Cursor einfügen (über die Zwischenablage und ⌘V, alter Inhalt kommt danach zurück) oder nur kopieren; Leerzeichen anhängen
- [x] Sprache: automatisch oder fest. Modelle, die die Sprache nicht selbst erkennen (Canary, Cohere, Granite), bekommen bei „Automatisch“ die Sprache des Macs.
- [x] Sprachmodelle aus Handys Katalog laden, wählen, löschen (72 Modelle, gezeigt werden zuerst die empfohlenen mit Deutsch). Download von Hugging Face („handy-computer“) mit Prüfsumme und Platzprüfung, Ablage in `~/Library/Application Support/Nische/Diktat/Modelle`.
- [x] Modelle, die Handy schon geladen hat (`~/.cache/huggingface/hub`), werden mitbenutzt (nur gelesen)
- [x] Verlauf der Texte in den Einstellungen (kopieren, löschen, leeren, Anzahl begrenzen)
- [x] Modell bleibt 5 Minuten geladen, danach wird der Speicher frei
- [ ] Live-Text schon während des Sprechens (Handys Anzeige „live“, Modelle mit Marke „live“)
- [ ] Nachbearbeitung durch ein Sprachmodell, eigene Wörter, Füllwörter entfernen, ins Englische übersetzen
- [x] Ton des Macs während der Aufnahme stumm (abschaltbar, ohne Anzeige in der Notch; war er schon stumm, bleibt er es)
- [ ] Töne beim Start und Ende
- [ ] Mikrofon wählen, Mikrofon dauerhaft offen (schnellerer Start)
- [ ] Aufnahmen als Tondatei behalten, nach dem Einfügen automatisch Enter senden
- [ ] Anderes Symbol links statt des Mikrofons (Richard überlegt noch)
- [x] Mit der KI sprechen (Einstellungen → KI-Status): eigenes Kürzel (Voreinstellung ⌃⌥), gleiche Auslöse-Art wie das Diktat. Der Text geht in den offenen Chat von T3 Code, Claude oder ChatGPT (App kommt kurz nach vorn, Text ins Eingabefeld, Enter, dann wieder die vorige App). Zeigt die App keinen Chat, entsteht ein neuer. Dabei leuchtet der Rand der Notch farbig und links steht ein farbiger Stern (`KIEingabe.swift`, `KILeuchten`).
- [ ] T3 Code ohne Vordergrund über eine Schnittstelle (das npm-Werkzeug `t3` ist älter als die App und öffnet ihre Datenbank selbst, darum nicht benutzt)

### Plugins (Schnittstelle wie die Live-Aktivitäten der Dynamic Island)
Beschreibung für Plugin-Schreiber: `Plugins.md`. Code in `Sources/Nische/Plugins`, Beispiele in `Plugins/` (werden in die App kopiert).
- [x] Plugin = Ordner mit `manifest.json` (Aufbau wie BarDrop-Plugins) und JavaScript, in `~/Library/Application Support/Nische/Plugins`
- [x] Feste Bereiche: links, rechts, Zeile darunter (wie beim Titelwechsel), geöffnete Ansicht mit Kopf, Zeilen, Balken und Knöpfen
- [x] Form und Bewegung der Notch sind für Plugins nicht erreichbar (eigene Zustände `plugin` und `pluginPeek` mit den Maßen und Federn der Musik-Anzeige)
- [x] Bausteine: Symbol, Text, Bild, Ring, Countdown und Stoppuhr (zählen von selbst), die drei Punkte, bis zu drei nebeneinander
- [x] Skript läuft je Plugin in eigener Warteschlange (hängt es, läuft die Notch weiter); Netz und Programme nur mit Recht im Manifest; kleiner Speicher je Plugin
- [x] Einstellungen → Plugins: alle Plugins als Liste (Schalter, Kurzbeschreibung oder Fehler), Ordner öffnen, neu laden
- [x] Eigene Seite je Plugin im Einstellungsfenster (kein eigenes Fenster, nicht einzeln in der Seitenleiste): Plugins → Klick auf das Plugin, Pfeil oben links führt zurück. Ein/Aus, „Vor Musik und KI-Status zeigen“, Einstellungen aus dem Manifest, Rechte, Im Finder zeigen, Entfernen
- [x] Einstellungsart `favorites`: Abschnitt mit Plus, kleine Auswahl mit Gruppen, Suche und Sternchen; lange Listen liefert das Skript mit `nische.setOptions`
- [x] Zeile unter der Notch (`nische.peek`) mit Symbolfarbe (`color`)
- [x] Aktivität von außen ohne Plugin: `Nische --aktivitaet '<JSON>'`
- [x] Beispiele: Kurzzeitwecker (alle Bereiche, Knöpfe), Systemlast (Recht „run“)
- [x] Geöffnete Notch zeigt, was kompakt zu sehen war: KI-Anzeige → Chats mit Limits, Musik → Player, Plugin → seine Ansicht
- [ ] Mehrere Aktivitäten zugleich sichtbar (das iPhone zeigt eine zweite klein daneben), Wechsel zwischen ihnen in der geöffneten Ansicht
- [x] Format wie bei BarDrop: Plugin als Datei `.nische` (ZIP mit Manifest und Skript, Regeln wie `.bdrop`), Installieren per Doppelklick oder „Importieren …“ mit Anzeige von Rechten und Skript, Entfernen
- [x] Manifest mit BarDrops Schlüsseln und Regeln: `settings` (Schalter, Auswahl, Text), `permissions` (network, run, clipboard), `tools` (nachgeladene Programme mit Prüfsumme), `consent`, `minAppVersion`, Texte in zwei Sprachen
- [x] Rechte gelten für genau den Code (Prüfsumme über Manifest und Skript), Nachfrage beim Einschalten
- [x] Skript-Aufrufe in BarDrops Form: `await nische.fetch`, `await nische.run` (Name, Pfad oder Programm aus `tools`), `nische.sleep`, `nische.settings`, `nische.notify`, `nische.setClipboard`, `nische.readFile`
- [x] Prüfen und Packen: `werkzeug/plugin_pruefen.py MeinPlugin/ --pack`
- [ ] Katalog zum Laden von Plugins (bei BarDrop `Plugins/index.json`)
- [x] Spielstand-Ansicht (`expanded.scoreboard`) wie die Live-Aktivität für Sport auf dem iPhone, große Zahlen in den Flügeln (`size: "large"`), Bilder auch von `https`-Adressen (mit Recht `network`, `PluginBilder`)
