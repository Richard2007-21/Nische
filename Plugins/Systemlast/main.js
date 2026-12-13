// Systemlast: fragt regelmäßig „ps“ nach der Prozessorlast aller Prozesse (braucht das Recht „run“).
// Zeigt die Aufrufe mit await und Einstellungen aus dem Manifest.

var kerne = 8;
var verlauf = [];

function farbe(p) { return p >= 85 ? "#FF5C52" : p >= 60 ? "#FFCC4D" : "#5E9BFF"; }

function zeige(prozent, top) {
  var f = farbe(prozent);
  nische.show({
    leading: { symbol: "cpu", color: f },
    trailing: [{ ring: prozent / 100, color: f }, { text: Math.round(prozent) + " %" }],
    expanded: {
      symbol: "cpu", color: f,
      title: "Systemlast",
      subtitle: kerne + " Kerne",
      items: [
        { label: "Prozessor", value: Math.round(prozent) + " %", bar: prozent / 100, color: f },
        { label: "Am meisten", value: top }
      ]
    },
    // Kleine Ansicht für die geteilte Seite (zwei Funktionen nebeneinander)
    half: {
      corner: { ring: prozent / 100, color: f },
      title: Math.round(prozent) + " %",
      subtitle: "Prozessor",
      items: [{ label: "Am meisten", value: top }]
    }
  });
}

async function messen() {
  var r = await nische.run("ps", ["-A", "-o", "%cpu=,comm="]);
  if (r.code !== 0) { console.log("ps: " + r.stderr); return; }
  var summe = 0, hoechste = 0, name = "";
  r.stdout.split("\n").forEach(function (zeile) {
    var m = zeile.trim().match(/^([0-9.,]+)\s+(.*)$/);
    if (!m) { return; }
    var v = parseFloat(m[1].replace(",", "."));
    summe += v;
    if (v > hoechste) { hoechste = v; name = m[2].split("/").pop(); }
  });
  var prozent = Math.min(100, summe / kerne);
  // Wird es plötzlich eng, einmal Bescheid sagen
  verlauf.push(prozent);
  if (verlauf.length > 3) { verlauf.shift(); }
  if (nische.settings.warnen && verlauf.length === 3 && verlauf[2] >= 85 && verlauf[0] < 85) {
    nische.peek({ symbol: "flame.fill", text: name + " lastet den Mac aus" }, 4);
  }
  zeige(prozent, name + " (" + Math.round(hoechste) + " %)");
}

async function start() {
  var r = await nische.run("sysctl", ["-n", "hw.ncpu"]);
  if (r.code === 0) { kerne = parseInt(r.stdout, 10) || kerne; }
  var abstand = (parseInt(nische.settings.abstand, 10) || 5) * 1000;
  while (true) {
    try { await messen(); } catch (e) { console.log("Fehler: " + e.message); }
    await nische.sleep(abstand);
  }
}

start();
