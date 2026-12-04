# Plugins für Nische

Ein Plugin zeigt etwas in der Notch, gedacht wie eine Live-Aktivität in der Dynamic Island des iPhones: Es liefert den **Inhalt** für feste Bereiche. **Form und Bewegung** der Notch (Größen, Federn, Übergänge, Rundungen) bestimmt allein Nische, daran kommt kein Plugin.

| Bereich | Wo | Was |
|---|---|---|
| `leading` | links neben der Kamera | ein Baustein |
| `trailing` | rechts neben der Kamera | ein Baustein |
| Zeile darunter (`nische.peek`) | unter der Notch, für ein paar Sekunden | Symbol und Text, wie beim Titelwechsel der Musik |
| `expanded` | geöffnete Notch (Zeiger darauf oder Klick) | Kopf, bis zu 3 Zeilen, bis zu 4 Knöpfe |

Die Flügel werden so breit, wie der breitere Baustein braucht (höchstens 110 pt je Seite).

## Aufbau

Ein Ordner in `~/Library/Application Support/Nische/Plugins/` mit zwei Dateien. Der Knopf „Ordner“ unter Einstellungen → Plugins öffnet ihn, „Neu laden“ liest alle Plugins neu ein. Beispiele liegen im Projekt unter `Plugins/` (Kurzzeitwecker, Systemlast) und sind in der App mitgeliefert, anfangs ausgeschaltet.

`manifest.json` (Aufbau wie bei BarDrop-Plugins):

```json
{
  "schema": 1,
  "id": "de.beispiel.meinplugin",
  "name": { "de": "Mein Plugin" },
  "description": { "de": "Was es tut." },
  "version": "1.0",
  "author": "Name",
  "icon": { "symbol": "star.fill", "color": "#FF9F0A" },
  "script": "main.js",
  "permissions": ["network", "run"]
}
```

`id` darf Buchstaben, Ziffern, Punkt, Bindestrich und Unterstrich enthalten. `name` und `description` gehen auch als einfacher Text. `permissions` nur, wenn nötig: `network` für Abrufe aus dem Netz, `run` zum Starten von Programmen.

`main.js` ist JavaScript. Es läuft, solange das Plugin eingeschaltet ist, in einer eigenen Umgebung ohne Zugriff auf Dateien. Hängt ein Skript, läuft die Notch trotzdem weiter.

## Schnittstelle `nische`

```js
nische.show({ leading: …, trailing: …, expanded: { … } });   // zeigen oder ändern
nische.hide();                                                 // nichts mehr zeigen
nische.peek({ symbol: "bell.fill", text: "Fertig" }, 4);       // Zeile darunter, 1,5 bis 8 Sekunden
nische.onButton = function (id) { … };                         // Knopf der geöffneten Ansicht gedrückt
nische.storage.get("schluessel");  nische.storage.set("schluessel", wert);   // bleibt über Neustarts
nische.openURL("https://…");
nische.http(url, { method, headers, body }, function (fehler, antwort) { … });   // antwort.status, antwort.text
nische.run("/bin/ps", ["-A"], function (fehler, r) { … });     // r.code, r.stdout, r.stderr; höchstens 15 s
nische.plugin   // { id, name, version }
```

Dazu gibt es `setTimeout`, `setInterval`, `clearTimeout`, `clearInterval` (nicht öfter als 20-mal je Sekunde), `console.log` und `fetch(url, optionen)` mit `.text()` und `.json()` (braucht `network`).

### Bausteine für `leading` und `trailing`

Ein Objekt mit genau einem dieser Schlüssel, dazu wahlweise `color` (`"#RRGGBB"`):

| Schlüssel | Bedeutung |
|---|---|
| `symbol` | Name eines SF-Symbols, z. B. `"timer"` |
| `text` | kurzer Text oder Zahl |
| `image` | Bilddatei aus dem Ordner des Plugins |
| `ring` | Ring, Wert 0 bis 1 |
| `countdown` | Zeitpunkt in Millisekunden (`Date.now() + …`): zählt in der Notch von selbst herunter |
| `stopwatch` | Zeitpunkt in Millisekunden: zählt von dort hoch |
| `dots` | die drei Punkte des KI-Status: `"denkt"`, `"werkzeug"`, `"fertig"`, `"wartet"`, `"fehler"`, `"limit"`, `"ruhe"` |

Ein einfacher Text (`"12 %"`) ist die Kurzform für `{ text: "12 %" }`. Eine Liste mit bis zu drei Bausteinen stellt sie nebeneinander: `[{ ring: 0.4 }, "40 %"]`.

### Geöffnete Ansicht `expanded`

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

Geöffnet wird die Ansicht des Plugins, wenn seine Anzeige gerade in der Notch steht (oder sonst nichts zu zeigen ist).

## Reihenfolge

Hud, Mitteilungen und Diktat gehen vor. Danach kommen Musik, KI-Status und dann Plugins; mehrere Plugins: das zuletzt gestartete zuerst. Mit „Vor Musik und KI-Status zeigen“ (Einstellungen → Plugins) rückt ein Plugin nach vorn. Die Zeile darunter (`nische.peek`) erscheint immer sofort.

## Ohne Plugin: Aktivität von außen

Jedes Programm oder Skript kann eine Aktivität schicken, mit denselben Feldern und einer eigenen `id`:

```sh
N=~/Applications/Nische.app/Contents/MacOS/Nische
$N --aktivitaet '{"id":"backup","leading":{"symbol":"externaldrive.fill"},"trailing":{"ring":0.4},"expanded":{"title":"Backup","subtitle":"40 %"}}'
$N --aktivitaet '{"id":"backup","leading":{"symbol":"checkmark.circle.fill","color":"#34C759"},"trailing":"fertig","peek":{"symbol":"checkmark","text":"Backup fertig","seconds":4}}'
$N --aktivitaet '{"id":"backup","end":true}'
```

Knöpfe solcher Aktivitäten können nur Adressen öffnen (`url`).
