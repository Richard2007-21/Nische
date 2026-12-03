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
- [x] Feinabstimmung Breite/Höhe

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
- [ ] Extra-Knopf „Gefällt mir“ (Stern), bei Alcove `controlChoice = like`
- [-] Titel-Abzeichen: MediaRemote liefert über den Adapter keine Explicit-/Format-Angabe
- [ ] Verlauf als Farbe (Gradient wie Alcove)
- [ ] Live-Wellenform aus dem Ton (braucht Audioaufnahme-Freigabe)
- [ ] Quelle: Automatisch / Musik / Spotify / System
- [x] Restzeit oder Länge (auch per Klick auf die Zeit)
- [ ] Rechtsklickmenü der Medien (Zurück, Weiter, Quelle, Geschwindigkeit, Link kopieren)
### Kalender
- [x] Kalender-Ruhe-Ansicht (Tag, nächste Termine, „Keine weiteren Termine“)
- [x] Zeit vor Termin (Hinweis, Ton), Kalenderfarbe, stündlicher Gong
- [ ] Während Terminen Aktivität aus, Wetter an leeren Tagen, Terminmarkierungen, Monatsansicht
- [ ] „Zeit zu gehen“ mit Verkehrsmittel und Puffer
- [ ] Kalender auswählen, Schnellvorschau vor/zu Beginn
### Timer
- [-] bei Alcove noch „Soon“
### Sperrbildschirm
- [ ] Widgets (Akku, Kopfhörer, Fokus, Kalender, Now Playing, Wetter), Reihenfolge
- [ ] Ton beim Sperren/Entsperren, Wach halten, auf Bildschirmschoner zeigen, Now-Playing-Stil

## Eigene Ergänzung
- [x] KI-Status (Nische)
