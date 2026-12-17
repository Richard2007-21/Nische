import AppKit
import SwiftUI

/// Takt für alles, was sich in der Notch dauernd bewegt (Punkte, Atmen, Wellenform, Lauftext …).
///
/// Wie `TimelineView(.animation)`, aber mit Wächter: Am 05.12.2026 standen die Punkte der KI-Anzeige nach dem
/// Aufwachen des Macs still (Aufnahme von Richard, 01:32, der Mac war um 01:22 aufgewacht). Nach einem Neustart von
/// Nische liefen sie wieder. Der Wächter merkt sich, wann zuletzt ein Bild entstand. Kommt eine halbe Sekunde lang
/// keins, obwohl die Bewegung laufen soll und der Bildschirm an ist, baut er den Takt neu auf. Hängt auch der neue,
/// übernimmt ein Zeitgeber, bis der Bildschirm das nächste Mal aufwacht (dann wird es wieder mit dem Takt versucht).
struct Bildtakt<Inhalt: View>: View {
    let intervall: Double
    let pausiert: Bool
    @ViewBuilder let inhalt: (BildtaktKontext) -> Inhalt

    init(intervall: Double, pausiert: Bool, @ViewBuilder inhalt: @escaping (BildtaktKontext) -> Inhalt) {
        self.intervall = intervall
        self.pausiert = pausiert
        self.inhalt = inhalt
    }

    @ObservedObject private var wache = BildtaktWache.shared
    @StateObject private var ersatzUhr = ErsatzUhr()
    @State private var uhr = Zeichenuhr()
    @State private var neu = 0
    @State private var ersatz = false

    var body: some View {
        Group {
            if ersatz {
                inhalt(BildtaktKontext(date: ersatzUhr.jetzt))
            } else {
                TimelineView(.animation(minimumInterval: intervall, paused: pausiert)) { ctx in
                    let _ = uhr.bild()
                    inhalt(BildtaktKontext(date: ctx.date))
                }
                .id(neu)
            }
        }
        .onAppear { ersatzUhr.lauf(ersatz && !pausiert, intervall) }
        .onDisappear { ersatzUhr.lauf(false, intervall) }
        .onChange(of: ersatz) { _, e in ersatzUhr.lauf(e && !pausiert, intervall) }
        .onChange(of: pausiert) { _, p in ersatzUhr.lauf(ersatz && !p, intervall) }
        // Bildschirm wieder an: zuerst wieder mit dem eigentlichen Takt versuchen
        .onChange(of: wache.weckungen) { _, _ in
            if ersatz { ersatz = false } else { neu += 1 }
        }
        .task(id: "\(pausiert)|\(ersatz)|\(wache.weckungen)") {
            guard !pausiert, !ersatz else { return }
            let grenze = max(0.5, intervall * 3)
            uhr.letzte = Date()
            var haenger = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(grenze * 1_000_000_000))
                if Task.isCancelled { break }
                // Schläft der Bildschirm, entstehen zu Recht keine Bilder
                if wache.schlaeft { uhr.letzte = Date(); haenger = 0; continue }
                if Date().timeIntervalSince(uhr.letzte) > grenze {
                    haenger += 1
                    // In den ersten Sekunden nach dem Start hakt der Takt oft einmal und fängt sich durch den Neuaufbau:
                    // das nicht ins Protokoll schreiben (Fehleranalyse 17.12.2026: viele Fehlalarme direkt nach dem Start)
                    let frisch = Date().timeIntervalSince(NSRunningApplication.current.launchDate ?? .distantPast) < 10
                    if haenger >= 2 || !frisch {
                        Probe.log("Bildtakt stand still (\(haenger)), \(haenger >= 2 ? "Zeitgeber übernimmt" : "neu aufgebaut")")
                    }
                    if haenger >= 2 { ersatz = true; break }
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

/// Ersatz, wenn der Takt hängt: ein Zeitgeber, der nur läuft, solange er gebraucht wird
@MainActor
final class ErsatzUhr: ObservableObject {
    @Published private(set) var jetzt = Date()
    private var timer: Timer?

    func lauf(_ an: Bool, _ intervall: Double) {
        guard an != (timer != nil) else { return }
        timer?.invalidate(); timer = nil
        guard an else { return }
        jetzt = Date()
        let t = Timer(timeInterval: intervall, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.jetzt = Date() }
        }
        t.tolerance = intervall / 10
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    deinit { timer?.invalidate() }
}

/// Merkt sich, ob der Bildschirm schläft, und zählt das Aufwachen mit
@MainActor
final class BildtaktWache: ObservableObject {
    static let shared = BildtaktWache()
    @Published private(set) var weckungen = 0
    private(set) var schlaeft = false

    private init() {
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.schlaeft = true }
            }
        }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.schlaeft = false
                    self?.weckungen += 1
                }
            }
        }
    }
}
