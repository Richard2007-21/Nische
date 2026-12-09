# Plugins für Nische: genaue Referenz

Aufbau, Manifest, Rechte und Skript folgen den Plugins von BarDrop (dort `docs/PLUGINS.de.md`). Wer ein BarDrop-Plugin schreiben kann, kann auch eins für Nische schreiben. Die Unterschiede stehen in Abschnitt 11.

## 1. Überblick

* Ein Plugin ist **eine Datei mit der Endung `.nische`**. Darin steckt ein ZIP-Archiv mit `manifest.json` und einem JavaScript-Skript.
* Ein Plugin zeigt etwas in der Notch, gedacht wie eine Live-Aktivität in der Dynamic Island des iPhones: Es liefert den **Inhalt** für feste Bereiche. **Form und Bewegung** der Notch (Größen, Federn, Übergänge, Rundungen) bestimmt allein Nische, daran kommt kein Plugin.
* Das Skript läuft in **JavaScriptCore**, solange das Plugin eingeschaltet ist. Es sieht nur das Objekt `nische`. Internet, Programme und Zwischenablage gibt es nur mit **Rechten**, die Nische beim Einschalten erfragt.
* Nische liefert zwei Beispiele mit (Kurzzeitwecker, Systemlast, im Projekt unter `Plugins/`). Sie sind anfangs aus.

| Bereich | Wo | Was |
| --- | --- | --- |
| `leading` | links neben der Kamera | ein Baustein |
| `trailing` | rechts neben der Kamera | ein Baustein |
| Zeile darunter (`nische.peek`) | unter der Notch, für ein paar Sekunden | Symbol und Text, wie beim Titelwechsel der Musik |
| `expanded` | geöffnete Notch (Zeiger darauf oder Klick) | Kopf, bis zu 3 Zeilen, bis zu 4 Knöpfe |

Die Flügel werden so breit, wie der breitere Baustein braucht (höchstens 110 pt je Seite).

## 2. Die .nische-Datei

| Regel | Wert |
| --- | --- |
| Format | ZIP-Archiv, Endung `.nische` |
| Größe | höchstens 5 MB (5 242 880 Byte) |
| Aufbau | `manifest.json` direkt im Archiv **oder** in genau einem Ordner darin (versteckte Einträge und `__MACOSX` zählen nicht) |
| Skript | die Datei, die `script` im Manifest nennt; höchstens 1 MB; UTF-8 |
| Weitere Dateien | erlaubt (Bilder, Texte); Bilder als Baustein `image`, Texte mit `nische.readFile` |
| Symbolische Verweise | werden beim Entpacken gelöscht |

Entpackt wird mit `/usr/bin/ditto`. Installiert liegt ein Plugin in `~/Library/Application Support/Nische/Plugins/<id>/`.

**Erzeugen:** `python3 werkzeug/plugin_pruefen.py MeinPlugin/ --pack` prüft den Ordner und erzeugt `MeinPlugin.nische`. Von Hand: `ditto -c -k --norsrc --noextattr MeinPlugin MeinPlugin.nische`.

**Installieren:** Doppelklick auf die Datei oder Einstellungen → Plugins → „Importieren …“. Nische zeigt Name, Rechte, nachzuladende Programme und das Skript. Installiert wird erst nach „Installieren“; ist ein Plugin mit derselben `id` schon da, heißt der Knopf „Aktualisieren“. Nach dem Import ist das Plugin aus. Lässt sich ein Ordner nicht lesen (etwa nach dem Bearbeiten), steht er mit dem Grund in der Liste.

**Entwickeln:** Einen Ordner direkt in `~/Library/Application Support/Nische/Plugins/` legen (Knopf „Ordner“) und nach jeder Änderung „Neu laden“ drücken.

## 3. manifest.json

Unbekannte Schlüssel werden ignoriert.

### 3.1 Alle Schlüssel

| Schlüssel | Typ | Pflicht | Bedeutung |
| --- | --- | --- | --- |
| `schema` | Zahl | nein | Muss `1` sein. Fehlt er, gilt 1. |
| `id` | Text | ja | Eindeutige Kennung, z. B. `io.github.name.mein-plugin`: mindestens ein Punkt, nur Buchstaben, Ziffern, Bindestriche; höchstens 120 Zeichen. Bleibt bei Updates gleich. |
| `name` | Text (3.2) | ja | Name in Einstellungen und Dialogen. |
| `description` | Text (3.2) | nein | Eine Zeile unter dem Namen. |
| `version` | Text | ja | `1`, `1.2` oder `1.2.3`, als Text in Anführungszeichen. |
| `author` | Text | nein | Wird neben der Version angezeigt. |
| `homepage` | Text | nein | Wird gespeichert, aber derzeit nicht angezeigt. |
| `icon` | Objekt | nein | `{"symbol": "…", "color": "#RRGGBB"}`: Name eines SF-Symbols und Farbe der Kachel. |
| `minAppVersion` | Text | nein | Älteste Nische-Version, z. B. `"0.1"`. Ist Nische älter, wird das Plugin abgelehnt. |
| `script` | Text | nein | Dateiname des Skripts, Standard `"main.js"`. Muss auf `.js` enden, ohne `/`, nicht mit `.` beginnen. |
| `permissions` | Liste | nein | Teilmenge von `"network"`, `"run"`, `"clipboard"`, siehe 4. Ein unbekannter Wert lässt das Plugin ablehnen. |
| `tools` | Liste | nein | Programme, die Nische nachlädt, siehe 5. Verlangt das Recht `run`. |
| `settings` | Liste | nein | Einstellungen des Plugins, siehe 3.3. |
| `consent` | Text (3.2) | nein | Hinweis, dem man einmal zustimmt, bevor das Plugin eingeschaltet wird. |

`match`, `triggers`, `actionTitle`, `automaticByDefault` und `canReplaceOriginal` aus BarDrop gibt es nicht: Ein Notch-Plugin hängt an keinem Objekt und läuft dauernd. Stehen sie im Manifest, werden sie ignoriert.

### 3.2 Texte in zwei Sprachen

```json
"name": "Gilt für beide Sprachen"
"name": { "en": "English text", "de": "Deutscher Text" }
```

Nische ist deutsch: Es gilt `de`, fehlt es `en`, sonst der alphabetisch erste Eintrag.

### 3.3 settings

```json
"settings": [
  { "key": "minuten", "type": "choice", "title": { "de": "Dauer" }, "default": "25",
    "options": [ { "value": "15", "title": "15 min" }, { "value": "25", "title": "25 min" } ] },
  { "key": "warnen", "type": "toggle", "title": { "de": "Bescheid sagen" }, "default": true },
  { "key": "text", "type": "text", "title": { "de": "Text am Ende" }, "default": "" }
]
```

| Schlüssel | Pflicht | Bedeutung |
| --- | --- | --- |
| `key` | ja | Name des Werts in `nische.settings`. |
| `type` | ja | `toggle` (Schalter), `choice` (Auswahl), `text` (Textfeld), `favorites` (Auswahl mit Sternchen, siehe unten). |
| `title` | ja | Text (3.2). |
| `info` | nein | Text (3.2), erscheint als Hilfetext. |
| `default` | nein | `toggle`: `true`/`false`. `choice`: einer der `value` (sonst die erste Möglichkeit). `text`: Text. |
| `options` | bei `choice` | Liste aus `{"value": "Text", "title": Text (3.2)}`. `value` ist immer Text. |
| `groups` | bei `favorites` | Liste aus `{"id": "vereine", "title": Text (3.2), "options": […]}`. `options` ist hier optional, Einträge siehe unten. |

Jedes Plugin hat in den Einstellungen einen eigenen Bereich: unter „Plugins“ in der Seitenleiste oder per Klick in der Liste. Dort stehen die Einstellungen. Ändert man eine, startet das Plugin neu. Im Skript: `nische.settings.<key>` liefert `true`/`false` oder Text.

**`favorites`** wird ein eigener Abschnitt mit einem Plus oben rechts. Das Plus öffnet eine kleine Auswahl: oben die Gruppen (z. B. Vereine und Ligen), darunter eine Suche und die Liste mit Sternchen. Was ein Sternchen hat, steht danach im Abschnitt. Ein Eintrag ist `{"value": "Text", "title": Text (3.2), "subtitle": Text, "image": "…", "symbol": "SF-Symbol", "keywords": "weitere Suchwörter"}`; nur `value` ist Pflicht. `image` ist eine Datei im Plugin-Ordner oder, mit dem Recht `network`, eine `https`-Adresse. Feste Einträge stehen im Manifest; lange oder wechselnde Listen liefert das Skript mit `nische.setOptions(key, gruppe, liste)` (bleibt gespeichert, startet das Plugin nicht neu). Im Skript ist der Wert ein Objekt je Gruppe, z. B. `nische.settings.favoriten.vereine` → `["132", "124"]`.

## 4. Rechte

| Recht | erlaubt |
| --- | --- |
| `network` | `nische.fetch`, `fetch` |
| `run` | `nische.run`, also auch `tools` |
| `clipboard` | `nische.setClipboard` |

* Ein Aufruf ohne das Recht in `permissions` scheitert sofort mit `Permission “…” is missing in manifest.json`.
* Nische fragt **beim Einschalten** einmal nach allem, was das Plugin braucht (Rechte, `consent`, Programme aus `tools`). „Nicht erlauben“ lässt es aus.
* Die Zusage gilt für **genau diesen Code**: eine SHA-256-Prüfsumme über `manifest.json` und das Skript. Nach jeder Änderung startet das Plugin nicht mehr, bis man es aus- und wieder einschaltet.
* Die mitgelieferten Beispiele gehören zur App und werden nicht gefragt.
* Es gibt keine Sandbox von macOS um Plugins. Das Skript selbst kann nur die Aufrufe aus 7 nutzen. Ein mit `run` gestartetes Programm hat aber die vollen Rechte des Benutzers.

## 5. tools: nachgeladene Programme

Wie bei BarDrop. Nische liefert keine Programme Dritter mit, ein Plugin kann welche nennen:

```json
"tools": [
  { "id": "tool", "name": "Tool",
    "url": "https://example.com/downloads/tool-{arch}.zip",
    "checksums": "https://example.com/downloads/tool-{arch}.zip.sha256",
    "archive": "zip", "executable": "tool", "license": "MIT", "refreshDays": 30 }
]
```

| Schlüssel | Pflicht | Bedeutung |
| --- | --- | --- |
| `id` | ja | Name, unter dem das Skript es startet: `nische.run("tool", […])`. Nur Buchstaben, Ziffern, `.`, `-`, `_`. |
| `name` | ja | Anzeige im Dialog. |
| `url` | ja | `https://`, eine einzelne ausführbare Datei, oder mit `archive` ein ZIP-Archiv. `{arch}` wird zu `aarch64` oder `x86_64`. |
| `sha256` / `checksums` | eins von beiden | Prüfsumme der geladenen Datei, oder `https://`-Adresse einer Liste mit Zeilen `<64 Hex-Zeichen> <Dateiname>`. |
| `archive`, `executable` | zusammen | `"zip"` und der Pfad des Programms im Archiv. |
| `license`, `refreshDays` | nein | Lizenz für den Dialog; nach so vielen Tagen neu laden. |

Geladen wird nach dem Einschalten, vor dem Start des Skripts (in der Liste steht solange „Lädt …“). Stimmt die Prüfsumme nicht, startet das Plugin nicht. Ablage: `~/Library/Application Support/Nische/Tools/<id>/<id>` mit `meta.json` daneben.

## 6. Was ein Plugin zeigt

```js
nische.show({ leading: …, trailing: …, expanded: { … } });   // zeigen oder ändern
nische.hide();                                                 // nichts mehr zeigen
nische.peek({ symbol: "bell.fill", text: "Fertig" }, 4);       // Zeile darunter, 1,5 bis 8 Sekunden
                                                               // optional color: "#30D158" färbt das Symbol
nische.onButton = function (id) { … };                         // Knopf der geöffneten Ansicht gedrückt
```

### 6.1 Bausteine für `leading` und `trailing`

Ein Objekt mit genau einem dieser Schlüssel, dazu wahlweise `color` (`"#RRGGBB"`):

| Schlüssel | Bedeutung |
| --- | --- |
| `symbol` | Name eines SF-Symbols, z. B. `"timer"` |
| `text` | kurzer Text oder Zahl; mit `size: "large"` größer (z. B. ein Spielstand) |
| `image` | Bilddatei aus dem Ordner des Plugins, oder eine `https`-Adresse (nur mit Recht `network`, wird einmal geladen und behalten) |
| `ring` | Ring, Wert 0 bis 1 |
| `countdown` | Zeitpunkt in Millisekunden (`Date.now() + …`): zählt in der Notch von selbst herunter |
| `stopwatch` | Zeitpunkt in Millisekunden: zählt von dort hoch |
| `dots` | die drei Punkte des KI-Status: `"denkt"`, `"werkzeug"`, `"fertig"`, `"wartet"`, `"fehler"`, `"limit"`, `"ruhe"` |

Ein einfacher Text (`"12 %"`) ist die Kurzform für `{ text: "12 %" }`. Eine Liste mit bis zu drei Bausteinen stellt sie nebeneinander: `[{ ring: 0.4 }, "40 %"]`.

### 6.2 Geöffnete Ansicht `expanded`

```js
expanded: {
  symbol: "timer", color: "#FF9F0A",
  title: "Kurzzeitwecker", subtitle: "läuft",
  items: [
    { label: "Verbleibend", value: "12:30", bar: 0.5, color: "#FF9F0A" },   // bar ist freiwillig, 0 bis 1
    "nur ein Text"
  ],
  buttons: [
    { id: "pause", symbol: "pause.fill", title: "Pause" },      // ruft nische.onButton("pause")
    { id: "web", title: "Öffnen", url: "https://…" }            // öffnet nur die Adresse
  ]
}
```

Statt Kopf und Zeilen geht auch eine Spielstand-Ansicht wie die Live-Aktivität für Sport auf dem iPhone. Die Knöpfe bleiben darunter, `symbol`, `title` und `items` werden dann nicht gezeigt:

```js
expanded: {
  scoreboard: {
    home:   { image: "https://…/bayern.png", name: "Bayern", score: "2" },
    away:   { image: "logos/bvb.png", name: "Dortmund", score: "1", marks: 1 },   // marks: bis zu 3 kleine rote Marken (rote Karten)
    center: { image: "https://…/liga.png", text: "67'", dot: "#30D158" }          // statt image auch symbol; dot: farbiger Punkt vor dem Text
                                                                                 // countdown: Zeitpunkt in ms statt text (läuft herunter)
  },
  buttons: [ … ]
}
```

Geöffnet wird die Ansicht des Plugins, wenn seine Anzeige gerade in der Notch steht (oder sonst nichts zu zeigen ist).

### 6.3 Reihenfolge

Hud, Mitteilungen und Diktat gehen vor. Danach kommen Musik, KI-Status und dann Plugins; mehrere Plugins: das zuletzt gestartete zuerst. Mit „Vor Musik und KI-Status zeigen“ (Einstellungen → Plugins) rückt ein Plugin nach vorn. Die Zeile darunter (`nische.peek`) erscheint immer sofort.

## 7. Das Skript

### 7.1 Umgebung

* JavaScriptCore von macOS, also JavaScript mit `async`/`await`, `Promise`, `JSON`, `RegExp`, `Map`, `Set` usw.
* **Vorhanden** (anders als bei BarDrop, weil das Skript dauernd läuft): `setTimeout`, `setInterval`, `clearTimeout`, `clearInterval` (nicht öfter als 20-mal je Sekunde) und ein globales `fetch(url, optionen)` mit `.text()` und `.json()`.
* **Nicht vorhanden:** DOM, `window`, `URL`, `XMLHttpRequest`, `require`, `import`, Dateizugriff außer `nische.readFile`.
* `console.log`, `.info`, `.warn`, `.error` schreiben wie `nische.log` ins Protokoll.
* Das Skript wird einmal ganz ausgeführt und bleibt dann am Leben (Zeitgeber, `await`). Es gibt keine Funktion `run(item)`. Globale Variablen bleiben, bis das Plugin ausgeschaltet oder neu geladen wird.
* Jedes Plugin läuft in einer eigenen Warteschlange: Hängt ein Skript in einer Endlosschleife, läuft die Notch weiter. Ausschalten beendet es.
* Fehler des Skripts stehen rot beim Plugin in den Einstellungen.

### 7.2 nische

Aufrufe mit `await` liefern ein Versprechen.

| Aufruf | Recht | Ergebnis und Regeln |
| --- | --- | --- |
| `nische.show(…)`, `nische.hide()`, `nische.peek(…, sekunden)`, `nische.onButton` | | Siehe 6. |
| `nische.notify(text)` | | Kurze Mitteilung in der Notch (wie Akku oder Kopfhörer), höchstens 80 Zeichen, etwa 3 Sekunden. Geht auch ohne eigene Anzeige. |
| `await nische.sleep(ms)` | | Wartet `ms` Millisekunden. |
| `nische.log(text)` | | Zeile im Protokoll (nur im Probelauf `--probe`: `/tmp/nische-probe.log`). |
| `await nische.fetch(url, options)` | `network` | `options` optional: `method`, `headers` (Objekt), `body` (Text). Nur `http`/`https`, 60 s Zeitlimit, Kennung `Nische/<Version>`. Liefert `{status, url, headers, text}`; `headers` mit klein geschriebenen Namen. Abgelehnt wird nur bei Netzwerkfehlern, nicht bei Status 404 oder 500. |
| `await nische.run(befehl, argumente, options)` | `run` | Startet ein Programm und wartet, bis es endet (höchstens 10 Minuten). `befehl`: eine `id` aus `tools`, ein absoluter Pfad oder ein Name, gesucht in `/usr/bin`, `/bin`, `/usr/sbin`, `/sbin`, `/opt/homebrew/bin`, `/usr/local/bin`. Keine Shell (dafür `"/bin/sh", ["-c", "…"]`). `PATH` enthält die Ordner der geladenen Programme. `options.onOutput(zeile)` bekommt jede Zeile von stdout und stderr, bevor das Ergebnis kommt (anders als bei BarDrop erst nach dem Ende des Programms). Liefert `{code, stdout, stderr}`; ein Code ungleich 0 wird nicht abgelehnt. |
| `nische.setClipboard(text)` | `clipboard` | Legt Text in die Zwischenablage. |
| `nische.readFile(name)` | | Liest eine Textdatei aus dem eigenen Plugin-Ordner (höchstens 1 MB), sonst `undefined`. |
| `nische.setOptions(key, gruppe, liste)` | | Einträge für eine Gruppe einer `favorites`-Einstellung (3.3), höchstens 2000. |
| `nische.openURL(url)` | | Öffnet eine `http`/`https`-Adresse im Browser. |
| `nische.storage.get(key)`, `nische.storage.set(key, wert)` | | Kleiner Speicher je Plugin, bleibt über Neustarts. |
| `nische.settings` | | Werte der Einstellungen (3.3). |
| `nische.language` | | `"de"`. |
| `nische.appVersion` | | z. B. `"0.1"`. |
| `nische.plugin` | | `{id, name, version}`. |

## 8. Prüfen vor dem Weitergeben

`python3 werkzeug/plugin_pruefen.py MeinPlugin/` wendet dieselben Regeln an wie Nische beim Laden und nennt jeden Fehler. Mit `--pack` entsteht die `.nische`-Datei. Danach die Datei einmal per Doppelklick installieren und einschalten.

## 9. Beispiel: Uhr

`manifest.json`:

```json
{ "schema": 1, "id": "io.github.name.uhr", "name": { "de": "Uhr", "en": "Clock" }, "version": "1.0",
  "icon": { "symbol": "clock.fill", "color": "#AF52DE" }, "minAppVersion": "0.1" }
```

`main.js`:

```js
function zeige() {
  var jetzt = new Date();
  var zeit = ("0" + jetzt.getHours()).slice(-2) + ":" + ("0" + jetzt.getMinutes()).slice(-2);
  nische.show({
    leading: { symbol: "clock.fill", color: "#AF52DE" },
    trailing: zeit,
    expanded: { symbol: "clock.fill", title: "Uhr", subtitle: jetzt.toDateString() }
  });
}
zeige();
setInterval(zeige, 10000);
```

Größere Beispiele: `Plugins/Kurzzeitwecker` (alle Bereiche, Knöpfe, Einstellungen) und `Plugins/Systemlast` (`await nische.run`, Recht `run`).

## 10. Ohne Plugin: Aktivität von außen

Jedes Programm oder Skript kann eine Aktivität schicken, mit denselben Feldern und einer eigenen `id`:

```sh
N=~/Applications/Nische.app/Contents/MacOS/Nische
$N --aktivitaet '{"id":"backup","leading":{"symbol":"externaldrive.fill"},"trailing":{"ring":0.4},"expanded":{"title":"Backup","subtitle":"40 %"}}'
$N --aktivitaet '{"id":"backup","leading":{"symbol":"checkmark.circle.fill","color":"#34C759"},"trailing":"fertig","peek":{"symbol":"checkmark","text":"Backup fertig","seconds":4}}'
$N --aktivitaet '{"id":"backup","end":true}'
```

Knöpfe solcher Aktivitäten können nur Adressen öffnen (`url`).

## 11. Unterschiede zu BarDrop

| | BarDrop | Nische |
| --- | --- | --- |
| Datei | `.bdrop` | `.nische` (gleicher Aufbau) |
| Wann läuft das Skript | einmal je Objekt, Funktion `run(item)` | dauernd, solange eingeschaltet |
| Ergebnis | Dateien im Ausgabeordner | Anzeige in der Notch (`nische.show`) |
| Rechte | Frage beim ersten Gebrauch | Frage beim Einschalten |
| Zeitgeber | nur `bardrop.sleep` | `setTimeout`, `setInterval` und `nische.sleep` |
| Fehlt in Nische | | `match`, `triggers`, `item`, `writeFile`, `createLink`, `download`, `progress`, `isCancelled`, Katalog |
