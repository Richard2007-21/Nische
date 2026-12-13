# Plugins für Nische: genaue Referenz

## 1. Überblick

* Ein Plugin ist **eine Datei mit der Endung `.nische`**. Darin steckt ein ZIP-Archiv mit `manifest.json` und einem JavaScript-Skript.
* Ein Plugin zeigt etwas in der Notch, gedacht wie eine Live-Aktivität auf dem iPhone: Es liefert den **Inhalt** für feste Bereiche. **Form und Bewegung** der Notch (Größen, Federn, Übergänge, Rundungen) bestimmt allein Nische, daran kommt kein Plugin.
* Das Skript läuft in **JavaScriptCore**, solange das Plugin eingeschaltet ist. Es sieht nur das Objekt `nische`. Internet, Programme und Zwischenablage gibt es nur mit **Rechten**, die Nische beim Einschalten erfragt.
* Nische liefert drei Beispiele mit (Kurzzeitwecker, Systemlast, Downloader, im Projekt unter `Plugins/`). Sie sind anfangs aus.
* Ein Plugin kann zusätzlich eine **Aktion für die Ablage** haben (Abschnitt 11): Dateien, Links oder Text daraufziehen, das Skript bekommt sie in `nische.onDrop`. Solche Plugins heißen in den Einstellungen „Erweiterungen“.

| Bereich | Wo | Was |
| --- | --- | --- |
| `leading` | links neben der Kamera | ein Baustein |
| `trailing` | rechts neben der Kamera | ein Baustein |
| Zeile darunter (`nische.peek`) | unter der Notch, für ein paar Sekunden | Symbol und Text, wie beim Titelwechsel der Musik |
| `expanded` | geöffnete Notch (Zeiger darauf oder Klick) | Kopf, bis zu 3 Zeilen, bis zu 4 Knöpfe |
| `half` | geöffnete Notch, wenn sich das Plugin die Seite mit einer zweiten Funktion teilt | Baustein groß in der Ecke, Titel, bis zu 2 Zeilen, bis zu 2 runde Knöpfe. **Pflicht**, sobald es `expanded` gibt (6.3) |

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
| `actionTitle` | Text (3.2) | nein | Name der Aktion unten in der Ablage. Macht das Plugin zur Erweiterung der Ablage (Abschnitt 11). |
| `match` | Objekt | nein | Was die Aktion annimmt (Abschnitt 11). Fehlt es, nimmt sie Dateien und Links. |
| `automatic` | Objekt | nein | Links dieser Hosts bearbeitet die Erweiterung sofort beim Ablegen in die Ablage (Abschnitt 11). |

Andere Felder (etwa `triggers`) gibt es nicht: Ein Plugin läuft dauernd, solange es eingeschaltet ist. Stehen sie im Manifest, werden sie ignoriert.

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

Nische liefert keine Programme Dritter mit, ein Plugin kann welche nennen:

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

### 6.3 Kleine Ansicht `half` (Pflicht mit `expanded`)

Laufen zwei Funktionen gleichzeitig (etwa Musik und ein Plugin), zeigt die offene Notch beide nebeneinander: jede bekommt eine Hälfte, etwa 172 × 175 pt, getrennt durch einen Strich. Oben in der äußeren Ecke, neben der Kamera, steht ein Baustein groß (etwa 52 × 52 pt); darunter Text und unten höchstens zwei runde Knöpfe. Ein Klick auf die Hälfte zeigt die große Ansicht `expanded`. Die Hälfte kann links oder rechts stehen; Nische spiegelt die Ausrichtung selbst.

```js
half: {
  corner: { ring: 0.4, color: "#FF9F0A" },        // ein Baustein aus 6.1: ring, symbol, image, text (groß), countdown …
  title: "12:30",                                  // kurz, eine Zeile
  subtitle: "läuft",                               // freiwillig, grau
  items: [{ label: "Runde", value: "3 / 4", bar: 0.75, color: "#FF9F0A" }],   // höchstens 2 Zeilen
  buttons: [{ id: "pause", symbol: "pause.fill", title: "Pause" }]            // höchstens 2, nur Symbol (title wird Hilfetext)
}
```

* Jedes Plugin, das `expanded` zeigt, muss auch `half` liefern. `werkzeug/plugin_pruefen.py` lehnt es sonst ab. Fehlt `half` trotzdem (ältere Plugins), baut Nische eine einfache Hälfte aus `expanded`: beim Spielstand Wappen, Zahlen und Minute, sonst Symbol, Titel und die ersten zwei Zeilen.
* Knöpfe rufen wie in `expanded` `nische.onButton(id)` bzw. öffnen `url`.
* Weniger ist mehr: Die Hälfte zeigt nur, was man auf einen Blick braucht. Alles Weitere gehört in `expanded`.

### 6.4 Reihenfolge

Hud, Mitteilungen und Diktat gehen vor. Danach kommen Musik, KI-Status und dann Plugins; mehrere Plugins: das zuletzt gestartete zuerst. Mit „Vor Musik und KI-Status zeigen“ (Einstellungen → Plugins) rückt ein Plugin nach vorn. Die Zeile darunter (`nische.peek`) erscheint immer sofort.

## 7. Das Skript

### 7.1 Umgebung

* JavaScriptCore von macOS, also JavaScript mit `async`/`await`, `Promise`, `JSON`, `RegExp`, `Map`, `Set` usw.
* **Vorhanden** (weil das Skript dauernd läuft): `setTimeout`, `setInterval`, `clearTimeout`, `clearInterval` (nicht öfter als 20-mal je Sekunde) und ein globales `fetch(url, optionen)` mit `.text()` und `.json()`.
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
| `await nische.run(befehl, argumente, options)` | `run` | Startet ein Programm und wartet, bis es endet (höchstens 10 Minuten, mit `options.timeout` in Sekunden bis 3 Stunden). `befehl`: eine `id` aus `tools`, ein absoluter Pfad oder ein Name, gesucht in `/usr/bin`, `/bin`, `/usr/sbin`, `/sbin`, `/opt/homebrew/bin`, `/usr/local/bin`. Keine Shell (dafür `"/bin/sh", ["-c", "…"]`). `PATH` enthält die Ordner der geladenen Programme. `options.onOutput(zeile)` bekommt jede Zeile von stdout und stderr sofort, während das Programm läuft (auch Zeilen, die mit `\r` enden, etwa ein Fortschrittsbalken). Liefert `{code, stdout, stderr}`; ein Code ungleich 0 wird nicht abgelehnt. |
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

`python3 werkzeug/plugin_pruefen.py MeinPlugin/` wendet dieselben Regeln an wie Nische beim Laden und nennt jeden Fehler (dazu: `half` fehlt, obwohl es `expanded` gibt). Mit `--pack` entsteht die `.nische`-Datei. Danach die Datei einmal per Doppelklick installieren und einschalten.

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
    expanded: { symbol: "clock.fill", title: "Uhr", subtitle: jetzt.toDateString() },
    half: { corner: { symbol: "clock.fill", color: "#AF52DE" }, title: zeit, subtitle: jetzt.toDateString() }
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

## 11. Erweiterungen für die Ablage

In die Notch lassen sich Dateien, Links und Texte ziehen (Einstellungen → Ablage). Unten in der Ablage stehen bis zu fünf Aktionen. Ein Plugin mit `actionTitle` wird eine solche Aktion: Etwas daraufziehen (oder Objekte in der Ablage auswählen und die Aktion anklicken) gibt es an das Skript. Eingeschaltet steht die Erweiterung von selbst unten in der Ablage, wenn dort Platz ist.

```json
"actionTitle": { "de": "Download", "en": "Download" },
"match": { "links": { "hosts": ["youtube.com", "youtu.be"] }, "files": { "extensions": ["mp4", "mov"] }, "text": true }
```

| Schlüssel in `match` | Bedeutung |
| --- | --- |
| `links` | `true`: alle `http`/`https`-Links. `{"hosts": […]}`: nur diese Hosts (Unterdomains zählen mit). Fehlt: keine Links. |
| `files` | `true`: alle Dateien. `{"extensions": […]}`: nur diese Endungen (klein, ohne Punkt). Fehlt: keine Dateien. |
| `text` | `true`: auch reiner Text. Text geht außerdem an jede Erweiterung, die Links annimmt (darin können Links stehen). |

Fehlt `match`, nimmt die Aktion Dateien und Links. Was nicht passt, bekommt das Skript nicht; passt gar nichts, piept es.

**Sofort beim Ablegen** (wie beim Downloader): Mit `automatic` bearbeitet die Erweiterung Links dieser Hosts schon, wenn man sie irgendwo in die Ablage zieht, nicht erst auf der Aktion. Bis das Skript eine Datei mit `nische.shelf.add` liefert, steht an ihrer Stelle eine Kachel mit Ring und dem Text aus `nische.progress`; die Datei nimmt dann diesen Platz ein.

```json
"automatic": { "links": { "hosts": ["youtube.com", "youtu.be", "tiktok.com"] } }
```

`"links": true` nähme alle Links. Gibt es eine Einstellung mit `key` `start`, schaltet deren Wert `"aktion"` das sofortige Bearbeiten ab (dann wieder nur über die Aktion).

```js
nische.onDrop = async function (items) {
  // items: [{type: "file", path, name, extension}, {type: "link", url, host}, {type: "text", text}]
  nische.progress(0.4, "40 %");            // Ring auf der Aktion und klein in der Notch; -1 = unbestimmt
  var r = await nische.run("tool", [...], { timeout: 3600, onOutput: function (z) { … } });
  nische.shelf.add(nische.downloadsDir + "/Ergebnis.mp4");   // fertige Datei in die Ablage legen
  nische.notify("Fertig");
  // Ein Fehler (throw) erscheint als Mitteilung in der Notch und rot beim Plugin
};
```

| Aufruf | Bedeutung |
| --- | --- |
| `nische.onDrop = async function (items)` | Wird je Ablegen einmal gerufen. Solange das Versprechen läuft, zeigt die Aktion einen Ring. |
| `nische.progress(anteil, text)` | Fortschritt 0 bis 1 (oder `-1`) und ein kurzer Text (höchstens 40 Zeichen) unter der Aktion. |
| `nische.shelf.add(pfad)` | Legt eine vorhandene Datei (absoluter Pfad) in die Ablage. |
| `nische.downloadsDir` | Ordner Downloads des Benutzers. |
| `nische.tempDir` | Eigener Ordner des Plugins für Ergebnisse (`~/Library/Application Support/Nische/Ablage/<id>`). |

**Ausprobieren ohne Fenster:** `Nische --ablage-test <Plugin-Ordner> <Link|Pfad|Text> …` führt die Aktion aus und schreibt Fortschritt und Ergebnis ins Terminal. Mit `NISCHE_DOWNLOADS=<Ordner>` landet nichts im echten Ordner Downloads, mit `NISCHE_TOOLS=<Ordner>` werden die Programme woanders abgelegt, `NISCHE_TEST_EINSTELLUNGEN="key=wert,…"` ändert Einstellungen des Plugins.

Beispiel: `Plugins/Downloader` (Links von YouTube, Instagram, TikTok und vielen weiteren Seiten mit yt-dlp, einfache Dateien mit curl, Spotify und Apple Music über YouTube Music).
