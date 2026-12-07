import AppKit
import SwiftUI

/// Eigener Timer in der Notch (Richard 07.12.2026). Den Timer der Uhr-App kann Nische nicht lesen: Ihr Dienst
/// `mobiletimerd` lehnt fremde Apps ab („not entitled“). Gestellt wird er in der geöffneten Notch mit einem Lineal
/// wie beim Timer im Kontrollzentrum des iPhones, danach läuft er als Live-Aktivität.
/// Der Zustand überlebt einen Neustart von Nische (Ende bzw. Rest in den Einstellungen).
@MainActor
final class NischeTimer: ObservableObject {
    static let shared = NischeTimer()

    enum Zustand: Equatable {
        case aus
        case laeuft(ende: Date)
        case pausiert(rest: TimeInterval)
    }

    @Published private(set) var zustand = Zustand.aus
    /// Gestellte Dauer des laufenden Timers (für den Ring)
    @Published private(set) var dauer: TimeInterval = 0
    /// Zuletzt gestellte Dauer: so steht das Lineal beim nächsten Mal
    var letzteDauer: TimeInterval {
        get { let d = UserDefaults.standard.double(forKey: Pref.timerLetzteDauer); return d > 0 ? d : 15 * 60 }
        set { UserDefaults.standard.set(newValue, forKey: Pref.timerLetzteDauer) }
    }
    /// Eingestellter, noch nicht gestarteter Wert: bleibt beim Wechsel zu einer anderen Funktion erhalten
    var entwurf: TimeInterval?
    /// Abgelaufen: Mitteilung zeigen (setzt main.swift)
    var beiFertig: () -> Void = {}
    private var ablauf: DispatchWorkItem?
    private var klang: Timer?

    var aktiv: Bool { zustand != .aus }
    var pausiert: Bool { if case .pausiert = zustand { return true } else { return false } }

    func rest(_ jetzt: Date = Date()) -> TimeInterval {
        switch zustand {
        case .aus: return 0
        case .laeuft(let ende): return max(0, ende.timeIntervalSince(jetzt))
        case .pausiert(let r): return r
        }
    }

    private init() {
        // Nach einem Neustart weiterlaufen lassen
        let d = UserDefaults.standard
        let ende = d.double(forKey: "timerEnde"), rest = d.double(forKey: "timerRest")
        dauer = d.double(forKey: "timerDauer")
        if ende > Date().timeIntervalSince1970 { zustand = .laeuft(ende: Date(timeIntervalSince1970: ende)); planen() }
        else if rest > 0 { zustand = .pausiert(rest: rest) }
    }

    func starten(_ sekunden: TimeInterval) {
        guard sekunden >= 1 else { return }
        stopKlang()
        dauer = sekunden
        letzteDauer = sekunden
        entwurf = nil
        zustand = .laeuft(ende: Date().addingTimeInterval(sekunden))
        planen(); merken()
    }

    func pause() {
        guard case .laeuft = zustand else { return }
        zustand = .pausiert(rest: rest())
        planen(); merken()
    }

    func fortsetzen() {
        guard case .pausiert(let r) = zustand else { return }
        zustand = .laeuft(ende: Date().addingTimeInterval(r))
        planen(); merken()
    }

    func abbrechen() {
        zustand = .aus
        planen(); merken()
        stopKlang()
    }

    private func planen() {
        ablauf?.cancel(); ablauf = nil
        guard case .laeuft(let ende) = zustand else { return }
        let w = DispatchWorkItem { [weak self] in self?.fertig() }
        ablauf = w
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, ende.timeIntervalSinceNow), execute: w)
    }

    private func fertig() {
        zustand = .aus
        merken()
        beiFertig()
        // Wie ein Wecker: der Ton kommt ein paar Mal, bis man etwas tut oder er von selbst aufhört
        var n = 0
        NSSound(named: "Glass")?.play()
        klang = Timer.scheduledTimer(withTimeInterval: 1.4, repeats: true) { t in
            n += 1
            if n >= 4 { t.invalidate() } else { NSSound(named: "Glass")?.play() }
        }
    }

    func stopKlang() { klang?.invalidate(); klang = nil }

    private func merken() {
        let d = UserDefaults.standard
        d.set(dauer, forKey: "timerDauer")
        switch zustand {
        case .aus: d.removeObject(forKey: "timerEnde"); d.removeObject(forKey: "timerRest")
        case .laeuft(let e): d.set(e.timeIntervalSince1970, forKey: "timerEnde"); d.removeObject(forKey: "timerRest")
        case .pausiert(let r): d.set(r, forKey: "timerRest"); d.removeObject(forKey: "timerEnde")
        }
    }

    /// 15:00, 1:12:30
    static func text(_ s: TimeInterval) -> String {
        let t = Int(s.rounded(.up))
        let h = t / 3600, m = (t % 3600) / 60, sek = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sek) : String(format: "%02d:%02d", m, sek)
    }
}
