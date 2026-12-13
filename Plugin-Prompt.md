# Anleitung für eine KI: ein Plugin für Nische bauen

So benutzt du diese Anleitung: Kopiere alles ab der Linie unten in einen Chat mit einer KI (Claude, ChatGPT …) und hänge die Referenz `Plugins.md` an. In Nische geht beides mit einem Klick: Einstellungen → Plugins → „Anleitung für eine KI kopieren“. Dann beschreibst du im Abschnitt „Was ich will“ dein Plugin.

---

Du baust ein Plugin für **Nische**, eine macOS-App, die die Notch des MacBooks zu einer Live-Anzeige macht (wie die Live-Aktivitäten auf dem iPhone). Unter dieser Anleitung steht die vollständige Referenz `Plugins.md`. Halte dich genau daran: Was dort nicht steht, gibt es nicht (kein DOM, kein `require`, keine eigenen Fenster, keine eigene Form oder Animation der Notch).

## Was ich will

> Beschreibe hier dein Plugin: Was soll es zeigen oder tun? Woher kommen die Daten (Webseite, Programm, eigene Berechnung)? Wann soll es zu sehen sein, wann nicht? Welche Einstellungen soll man wählen können?

Wenn etwas Wichtiges unklar ist (Datenquelle, Zugangsschlüssel, wann es sich zeigen soll), frag mich zuerst, bevor du baust.

## Zwei Arten von Plugins

1. **Anzeige-Plugin:** zeigt etwas in der Notch, etwa einen Spielstand, einen Timer oder die Systemlast.
2. **Erweiterung für die Ablage:** Man zieht Dateien, Links oder Text in die Ablage der Notch, das Plugin bearbeitet sie (umwandeln, herunterladen, hochladen …) und legt das Ergebnis zurück. Erkennbar an `actionTitle` und `match` im Manifest und `nische.onDrop` im Skript.

Ein Plugin darf beides sein. Baue nur, was zum Wunsch passt.

## Pflicht für jedes Plugin

* Ein Ordner mit `manifest.json` und `main.js` (dazu, falls nötig, Bilder oder Textdateien). Am Ende wird daraus eine `.nische`-Datei.
* `manifest.json` mit `schema: 1`, einer eindeutigen `id` (z. B. `io.github.<name>.<plugin>`), `name`, `description`, `version` (als Text, z. B. `"1.0"`), `author`, `icon` (SF-Symbol und Farbe) und `minAppVersion: "0.2"`.
* Alle sichtbaren Texte auf **Deutsch und Englisch**: im Manifest als `{ "de": "…", "en": "…" }`, im Skript über `nische.language`.
* **Nur die Rechte, die wirklich gebraucht werden** (`network`, `run`, `clipboard`). Begründe jedes Recht in einem Satz.
* Fremde Programme nur über `tools`, immer mit `https`-Adresse und Prüfsumme (`sha256` oder `checksums`) und Lizenz.
* Zugangsschlüssel oder Konten nie in den Code schreiben: als Einstellung vom Typ `text`. Ist der Wert leer, zeigt das Plugin einen kurzen Hinweis statt eines Fehlers.
* Netzwerk und Programme sparsam: nicht öfter abfragen als nötig (meist alle 30 bis 60 Sekunden). Für laufende Zeiten `countdown` oder `stopwatch` nehmen, statt jede Sekunde neu zu melden.
* Jeden Aufruf von `nische.fetch` und `nische.run` mit `try`/`catch` absichern. Bei einem Fehler zeigt das Plugin einen kurzen, verständlichen Text auf Deutsch (z. B. „Seite nicht erreichbar“), es stürzt nicht ab und hört nicht auf.
* Wer mit Inhalten anderer arbeitet (Videos, Musik, Webseiten), braucht einen `consent`-Hinweis zu Rechten und Bedingungen.

## Pflicht für Anzeige-Plugins: alle Ansichten

Nische zeigt ein Plugin an mehreren Stellen. Ein Anzeige-Plugin liefert in `nische.show({ … })` **alle** davon:

| Ansicht | Schlüssel | Was hinein gehört |
| --- | --- | --- |
| Klein links neben der Kamera | `leading` | ein Baustein: meist das Symbol oder Bild (Wappen, Logo) |
| Klein rechts neben der Kamera | `trailing` | ein Baustein: der wichtigste Wert (Stand, Restzeit, Prozent) |
| Groß, wenn die Notch offen ist | `expanded` | Kopf, bis zu 3 Zeilen, bis zu 4 Knöpfe, oder ein Spielstand (`scoreboard`) |
| **Kleine Ansicht für die geteilte Seite** | `half` | ein Baustein groß in der Ecke, Titel, bis zu 2 Zeilen, bis zu 2 runde Knöpfe |
| Zeile unter der Notch (bei Ereignissen) | `nische.peek(…)` | Symbol und kurzer Text, etwa bei einem Tor oder wenn etwas fertig ist |

**`half` ist Pflicht.** Laufen zwei Funktionen gleichzeitig (etwa Musik und dein Plugin), teilen sie sich die offene Notch: jede bekommt eine Hälfte von etwa 172 × 175 pt. Oben in der äußeren Ecke neben der Kamera steht der Baustein aus `corner` groß (etwa 52 × 52 pt), darunter Titel und Zeilen, unten die Knöpfe. Ein Klick darauf zeigt `expanded`. Ohne `half` lehnt die Prüfung das Plugin ab.

Regeln für das Aussehen:

* Die Notch ist schwarz. Text weiß, Nebensachen grau (macht Nische selbst), **eine** Akzentfarbe über `color` (`"#RRGGBB"`).
* Kurz: `leading` und `trailing` höchstens ein paar Zeichen; `half` zeigt nur das, was man auf einen Blick braucht. Alles andere gehört in `expanded`.
* Nur echte SF-Symbol-Namen (z. B. `timer`, `cpu`, `soccerball`, `arrow.down.circle.fill`).
* Gibt es nichts zu zeigen, `nische.hide()` aufrufen. Dann belegt das Plugin keinen Platz und keine Hälfte.
* Knöpfe rufen `nische.onButton(id)`; ein Knopf mit `url` öffnet nur die Adresse.

## Pflicht für Erweiterungen der Ablage

* Im Manifest `actionTitle` (Name der Aktion) und `match` (welche Links, Dateien oder Texte sie annimmt).
* Im Skript `nische.onDrop = async function (items) { … }`. Während der Arbeit `nische.progress(anteil, text)` melden (0 bis 1, `-1` = unbestimmt, Text höchstens 40 Zeichen).
* Ergebnisse in `nische.tempDir` (oder auf Wunsch `nische.downloadsDir`) schreiben und mit `nische.shelf.add(pfad)` zurück in die Ablage legen.
* Nie Dateien des Benutzers überschreiben oder löschen: neue Namen wählen, Originale lassen.
* Fehler mit `throw new Error("kurzer Text auf Deutsch")` melden; Nische zeigt ihn in der Notch.
* Soll ein Link sofort beim Hineinziehen bearbeitet werden (wie beim Downloader), `automatic` mit den passenden Hosts setzen und eine Einstellung `start` mit `"automatisch"` und `"aktion"` anbieten.

## So lieferst du

1. Den vollständigen Inhalt jeder Datei (`manifest.json`, `main.js`, weitere Dateien), jeweils mit Dateinamen.
2. Den Befehl zum Prüfen und Packen: `python3 werkzeug/plugin_pruefen.py MeinPlugin/ --pack` (im Nische-Projekt). Das erzeugt `MeinPlugin.nische`. Ohne das Projekt: `ditto -c -k --norsrc --noextattr MeinPlugin MeinPlugin.nische`.
3. Installieren: Doppelklick auf die `.nische`-Datei, dann in Einstellungen → Plugins einschalten.
4. Eine kurze Liste: was das Plugin zeigt (in jeder Ansicht), welche Rechte es braucht und warum, welche Einstellungen es gibt.

## Prüfe vor der Abgabe

- [ ] `manifest.json` ist gültiges JSON, `id` und `version` stimmen, Texte gibt es auf Deutsch und Englisch.
- [ ] Nur nötige Rechte; `tools` mit Prüfsumme.
- [ ] Anzeige-Plugin: `leading`, `trailing`, `expanded` **und `half`** sind da; `nische.hide()`, wenn nichts zu zeigen ist.
- [ ] Ablage-Erweiterung: `actionTitle`, `match`, `onDrop` mit `progress` und `shelf.add`; keine Datei wird überschrieben.
- [ ] Jeder Netzwerk- und Programmaufruf ist abgesichert; Fehler erscheinen als kurzer deutscher Text.
- [ ] Kein Schlüssel im Code, nichts fragt öfter als nötig ab.
- [ ] Nur Aufrufe, die in der Referenz stehen.

---

# Referenz

Hier folgt `Plugins.md`, die vollständige Beschreibung aller Schlüssel und Aufrufe.
