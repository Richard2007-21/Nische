# Inventar: Funktionen und Einstellungen von Alcove 1.7.9

Quelle: Einstellungsschlüssel und Texte aus dem Programm (otool, Localizable.strings), Einstellungsfenster. Stand 2026-12-01.
Zeichen: [x] in Nische, [ ] fehlt, [-] bewusst weggelassen (Johann: Lizenz, Feedback).

## Allgemein
- [x] Beim Anmelden öffnen
- [x] Im Vollbild ausblenden
- [ ] In Mission Control ausblenden (hideWhileInMissionControl)
- [ ] Beim Spielen ausblenden (hideWhileGaming)
- [x] In Aufnahmen ausblenden (hideFromScreenCapture)
- [x] Notch simulieren
- [x] Anzeigen auf (Hauptdisplay / integriert; Alcove zusätzlich: bestimmtes Display, alle Displays)
- [ ] Ruhe-Aktivität: zuletzt / Musik / Kalender / Duo / keine (idleActivity, mostRecentActivity, forceEnableActivity)
- [x] Kontur (Contrast outline)
- [ ] Fortlaufende Unschärfe (progressiveBlur)
- [x] Haptik
- [x] Beim Darüberfahren öffnen, Verzögerung
- [x] Wischen zum Öffnen
- [x] Wischen zum Überspringen
- [ ] Wischen zum Wegwischen der Aktivität (swipeToDismiss)
- [ ] Wischen zum Wechseln der Aktivität (swipeToCycleActivity)
- [ ] Natürliche Bewegung (naturalMovement)
- [ ] Akzentfarbe für Gesten
- [x] Feinabstimmung Breite/Höhe

## Mitteilungen
### Akku
- [ ] Akku-Aktivität (enableBattery): Laden, schwacher Akku, Stromsparmodus
- [ ] Prozent ausblenden, Name ausblenden (hideBatteryPercentage, hideBatteryLabel)
- [ ] Warnen bei schwachem Akku, Schwelle, Ton (warnOnLowBattery, lowBatteryThreshold, playSoundOnLowBattery)
- [ ] Bei Stromsparmodus melden (notifyOnLowPowerMode)
### Verbindungen (Kopfhörer)
- [ ] Verbunden/getrennt mit Akku (enableConnectivity, connectivityDuration)
- [ ] Warnen bei schwachem Akku der Kopfhörer, Schwelle, Ton
- [ ] Darstellung: 3D-Modelle / Symbole (connectivityModel) – 3D-Videos stammen von Alcove, nur Symbole möglich
### Fokus
- [ ] Fokus-Aktivität (Nicht stören, Schlafen, Arbeit …), Dauer
- [ ] Ton beim Schlaf-Fokus, Wellenform im Fokus ersetzen, Name ausblenden
- [ ] Erlaubte Mitteilungen im Fokus (allow…WhenFocused)
### Display (Helligkeit)
- [x] Ersetzen, Dauer, Balken (Weiß/Akzent/Leuchten), Prozent, Name ausblenden, Übergang
- [ ] Eigene Dauer und eigener Balkenstil getrennt von Ton (brightnessDuration, brightnessProgressStyle)
### Ton (Lautstärke)
- [x] Ersetzen, Dauer, Prozent, Name ausblenden, Symbol/Gerät
- [ ] Balken „Dezibel“ statt Leuchten (volumeProgressStyle)
- [ ] Eigene Dauer (volumeDuration)

## Live-Aktivitäten
### Now Playing
- [x] Anzeige, Ruhedauer (hideIdleDuration), Wellenform-Farbe, Wellenform, Cover drehen
- [x] Bei offener App ausblenden, Titelzusätze ausblenden, Extra-Knopf
- [ ] Titel-Abzeichen: Keins / Explicit / Format (Lossless, Dolby)
- [ ] Verlauf als Farbe (Gradient wie Alcove)
- [ ] Live-Wellenform aus dem Ton (braucht Audioaufnahme-Freigabe)
- [ ] Quelle: Automatisch / Musik / Spotify / System
- [ ] Verbleibende Zeit anzeigen (showRemainingTime)
- [ ] Rechtsklickmenü der Medien (Zurück, Weiter, Quelle, Geschwindigkeit, Link kopieren)
### Kalender
- [ ] Kalender-Aktivität und Ruhe-Ansicht (Tag, nächste Termine, „Keine weiteren Termine“)
- [ ] Zeit vor Termin, Ton bei Termin, stündlicher Gong, Kalenderfarbe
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
