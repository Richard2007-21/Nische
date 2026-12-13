// Kurzzeitwecker: Beispiel für alle Bereiche eines Plugins.
// Links ein Symbol, rechts die Restzeit, geöffnet ein Balken mit Knöpfen, die kleine Ansicht für die geteilte Seite,
// am Ende eine Zeile unter der Notch.

var FARBE = "#FF9F0A";
var dauer = (parseInt(nische.settings.minuten, 10) || 25) * 60000;   // Millisekunden, aus den Einstellungen
var ende = null;       // Zeitpunkt, an dem der Wecker klingelt; null = steht
var rest = dauer;      // Restzeit, solange er steht
var takt = null;

function text(ms) {
  var s = Math.ceil(ms / 1000);
  return Math.floor(s / 60) + ":" + ("0" + (s % 60)).slice(-2);
}

function zeige() {
  var laeuft = ende !== null;
  var uebrig = laeuft ? Math.max(0, ende - Date.now()) : rest;
  nische.show({
    leading: { symbol: "timer", color: FARBE },
    // „countdown“ zählt in der Notch von selbst, ohne dass das Plugin jede Sekunde meldet
    trailing: laeuft ? { countdown: ende, color: FARBE } : { text: text(uebrig) },
    expanded: {
      symbol: "timer", color: FARBE,
      title: "Kurzzeitwecker",
      subtitle: laeuft ? "läuft" : (rest < dauer ? "angehalten" : "bereit"),
      items: [{ label: "Verbleibend", value: text(uebrig), bar: 1 - uebrig / dauer, color: FARBE }],
      buttons: [
        laeuft ? { id: "pause", symbol: "pause.fill", title: "Pause" } : { id: "start", symbol: "play.fill", title: "Start" },
        { id: "zurueck", symbol: "arrow.counterclockwise", title: "Zurück" },
        { id: "mehr", symbol: "plus", title: "5 min" }
      ]
    },
    // Kleine Ansicht, wenn sich der Wecker die offene Notch mit einer zweiten Funktion teilt
    half: {
      corner: { ring: 1 - uebrig / dauer, color: FARBE },
      title: text(uebrig),
      subtitle: laeuft ? "läuft" : (rest < dauer ? "angehalten" : "bereit"),
      buttons: [
        laeuft ? { id: "pause", symbol: "pause.fill", title: "Pause" } : { id: "start", symbol: "play.fill", title: "Start" },
        { id: "zurueck", symbol: "arrow.counterclockwise", title: "Zurück" }
      ]
    }
  });
}

function halt() {
  if (takt !== null) { clearInterval(takt); takt = null; }
}

function tick() {
  if (ende !== null && Date.now() >= ende) {
    halt();
    ende = null;
    rest = dauer;
    zeige();
    nische.peek({ symbol: "bell.fill", text: nische.settings.hinweis || "Die Zeit ist um" }, 6);
    return;
  }
  zeige();   // hält den Balken in der geöffneten Ansicht aktuell
}

nische.onButton = function (id) {
  if (id === "start") {
    ende = Date.now() + rest;
    halt();
    takt = setInterval(tick, 1000);
  } else if (id === "pause" && ende !== null) {
    rest = Math.max(0, ende - Date.now());
    ende = null;
    halt();
  } else if (id === "zurueck") {
    ende = null;
    rest = dauer;
    halt();
  } else if (id === "mehr") {
    if (ende !== null) { ende += 300000; } else { rest += 300000; }
    dauer = Math.max(dauer, ende !== null ? ende - Date.now() : rest);
  }
  zeige();
};

zeige();
