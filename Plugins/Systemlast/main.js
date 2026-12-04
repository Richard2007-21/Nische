// Systemlast: fragt alle 5 Sekunden „ps“ nach der Prozessorlast aller Prozesse (braucht das Recht „run“).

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
    }
  });
}

function messen() {
  nische.run("/bin/ps", ["-A", "-o", "%cpu=,comm="], function (fehler, r) {
    if (fehler || r.code !== 0) { console.log("ps: " + (fehler || r.stderr)); return; }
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
    if (verlauf.length === 3 && verlauf[2] >= 85 && verlauf[0] < 85) {
      nische.peek({ symbol: "flame.fill", text: name + " lastet den Mac aus" }, 4);
    }
    zeige(prozent, name + " (" + Math.round(hoechste) + " %)");
  });
}

nische.run("/usr/sbin/sysctl", ["-n", "hw.ncpu"], function (fehler, r) {
  if (!fehler && r.code === 0) { kerne = parseInt(r.stdout, 10) || kerne; }
  messen();
  setInterval(messen, 5000);
});
