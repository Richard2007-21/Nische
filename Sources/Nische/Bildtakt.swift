import SwiftUI

/// Takt für alles, was sich in der Notch dauernd bewegt (Punkte, Atmen, Wellenform, Lauftext …).
///
/// Wie `TimelineView(.animation)`, aber mit Wächter: Am 05.12.2026 standen die Punkte der KI-Anzeige nach dem
/// Aufwachen des Macs still (Aufnahme von Richard, 01:32, der Mac war um 01:22 aufgewacht). Nach einem Neustart von
/// Nische liefen sie wieder. Der Wächter merkt sich, wann zuletzt ein Bild entstand. Kommt eine halbe Sekunde lang
/// keins, obwohl die Bewegung laufen soll, baut er den Takt neu auf. Hängt auch der neue, übernimmt ein Zeitgeber.
struct Bildtakt<Inhalt: View>: View {
    let intervall: Double
    let pausiert: Bool
    @ViewBuilder let inhalt: (BildtaktKontext) -> Inhalt

    init(intervall: Double, pausiert: Bool, @ViewBuilder inhalt: @escaping (BildtaktKontext) -> Inhalt) {
        self.intervall = intervall
        self.pausiert = pausiert
        self.inhalt = inhalt
    }

    @State private var uhr = Zeichenuhr()
    @State private var neu = 0
    @State private var ersatz = false
    @State private var jetzt = Date()

    var body: some View {
        Group {
            if ersatz {
                inhalt(BildtaktKontext(date: jetzt))
                    .onReceive(Timer.publish(every: intervall, tolerance: intervall / 10, on: .main, in: .common).autoconnect()) { d in
                        if !pausiert { jetzt = d }
                    }
            } else {
                TimelineView(.animation(minimumInterval: intervall, paused: pausiert)) { ctx in
                    let _ = uhr.bild()
                    inhalt(BildtaktKontext(date: ctx.date))
                }
                .id(neu)
            }
        }
        .task(id: pausiert) {
            guard !pausiert, !ersatz else { return }
            let grenze = max(0.5, intervall * 3)
            uhr.letzte = Date()
            var haenger = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(grenze * 1_000_000_000))
                if Task.isCancelled { break }
                if Date().timeIntervalSince(uhr.letzte) > grenze {
                    haenger += 1
                    Probe.log("Bildtakt stand still (\(haenger)), \(haenger >= 2 ? "Zeitgeber übernimmt" : "neu aufgebaut")")
                    if haenger >= 2 { jetzt = Date(); ersatz = true; break }
                    neu += 1
                    uhr.letzte = Date()
                } else {
                    haenger = 0
                }
            }
        }
    }
}

/// Gleiche Form wie der Kontext einer TimelineView, damit die Bewegungen nur `ctx.date` brauchen
struct BildtaktKontext { let date: Date }

/// Zeitpunkt des letzten Bilds. Eine Klasse, damit das Merken keine neue Darstellung auslöst.
final class Zeichenuhr {
    var letzte = Date()
    func bild() { letzte = Date() }
}
