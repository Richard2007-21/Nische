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
    /// Dasselbe für die Seite „Pomodoro“: zuletzt gestartete Arbeitszeit (Standard 25 Minuten) und Entwurf
    var pomodoroArbeit: TimeInterval {
        get { let d = UserDefaults.standard.double(forKey: Pref.pomodoroArbeit); return d > 0 ? d : 25 * 60 }
        set { UserDefaults.standard.set(newValue, forKey: Pref.pomodoroArbeit) }
    }
    var pomodoroEntwurf: TimeInterval?

    /// Wert, auf dem das Lineal der Seite steht
    func gestellt(pomodoro: Bool) -> TimeInterval {
        pomodoro ? pomodoroEntwurf ?? pomodoroArbeit : entwurf ?? letzteDauer
    }
    /// „Wiedergabe stoppen“ statt Klingeln: hält an, was gerade läuft (setzt main.swift)
    var wiedergabeStoppen: () -> Void = {}
    /// Statt eines Tons: beim Ablauf die Wiedergabe stoppen (wie „Wiedergabe stoppen“ beim Timer des iPhones)
    static let tonStopp = "stopp"
    /// Eigener Klingelton: „datei:<Pfad>“ (die Datei liegt als Kopie in `tonOrdner`)
    static let eigenerPraefix = "datei:"
    static var tonOrdner: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Nische/Toene", isDirectory: true)
    }
    /// Eigener Ton, der gerade spielt (kann lang sein: wird nicht übereinander gestartet und beim Stoppen angehalten)
    private static var eigener: NSSound?
    /// Abgelaufen und klingelt: Notch zeigt „Timer“ mit Neustart und X
    @Published private(set) var klingelt = false

    /// Pomodoro (Richard 11.12.2026): Arbeitszeit, dann Pause, so viele Sitzungen wie eingestellt. Nach der letzten
    /// Sitzung klingelt es wie beim normalen Timer (ohne Pause danach).
    struct Pomodoro: Equatable, Codable {
        /// Laufende Sitzung, ab 1
        var sitzung: Int
        var von: Int
        /// Gerade Pause statt Arbeitszeit
        var pause: Bool
        var arbeit: TimeInterval
        var pauseDauer: TimeInterval
    }
    /// Läuft gerade ein Pomodoro (nil: normaler Timer)
    @Published private(set) var pomodoro: Pomodoro?
    /// Zuletzt gestarteter Pomodoro: Neustart in der Alarm-Anzeige beginnt ihn von vorn
    private(set) var letzterPomodoro: Pomodoro?
    /// Pomodoro (Richard 19.12.2026): Eine Phase ist vorbei, die nächste (`pomodoro`) steht bereit und beginnt erst,
    /// wenn man weiter drückt. Bis dahin klingelt es (`klingelt`), X stellt nur den Ton ab.
    @Published private(set) var pomodoroWartet = false
    /// So lange klingelt es beim Warten höchstens, falls niemand am Mac ist; die Phase wartet danach still weiter
    static let warteKlingeln: TimeInterval = 600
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
        if let daten = d.data(forKey: "timerPomodoro"), let p = try? JSONDecoder().decode(Pomodoro.self, from: daten) {
            pomodoro = p; letzterPomodoro = p
        }
        if ende > Date().timeIntervalSince1970 { zustand = .laeuft(ende: Date(timeIntervalSince1970: ende)); planen() }
        else if rest > 0 { zustand = .pausiert(rest: rest) }
        if zustand == .aus { pomodoro = nil }
    }

    /// `pomodoro`: mit Pause und Sitzungen aus den Einstellungen starten, die Sekunden sind dann die Arbeitszeit
    func starten(_ sekunden: TimeInterval, pomodoro an: Bool = false) {
        guard sekunden >= 1 else { return }
        if an {
            let n = UserDefaults.standard.integer(forKey: Pref.pomodoroSitzungen)
            pomodoroStarten(Pomodoro(sitzung: 1, von: min(12, max(1, n)), pause: false, arbeit: sekunden,
                                     pauseDauer: max(0, Pref.double(Pref.pomodoroPause))))
            return
        }
        klingelnBeenden(); pomodoroWartet = false
        letzteDauer = sekunden
        entwurf = nil
        pomodoro = nil; letzterPomodoro = nil
        laufen(sekunden)
    }

    private func pomodoroStarten(_ p: Pomodoro) {
        klingelnBeenden(); pomodoroWartet = false
        pomodoroArbeit = p.arbeit
        pomodoroEntwurf = nil
        var p = p; p.sitzung = 1; p.pause = false
        pomodoro = p; letzterPomodoro = p
        Probe.log("timer: Pomodoro \(Int(p.arbeit)) s, Pause \(Int(p.pauseDauer)) s, \(p.von) Sitzungen")
        laufen(p.arbeit)
    }

    /// Nur für RenderCheck: Pomodoro in die Pause (bzw. Sitzung) setzen
    func probePhase(pause: Bool, wartet: Bool = false) {
        guard var p = pomodoro else { return }
        p.pause = pause; p.sitzung = 2; pomodoro = p
        if wartet {
            dauer = pause ? p.pauseDauer : p.arbeit
            zustand = .pausiert(rest: dauer); planen()
            pomodoroWartet = true; klingelt = true
        } else {
            laufen(pause ? p.pauseDauer : p.arbeit)
        }
    }

    private func laufen(_ sekunden: TimeInterval) {
        dauer = sekunden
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
        // Wartete der Pomodoro auf „weiter“: Klingeln aus, die nächste Phase beginnt
        if pomodoroWartet { klingelnBeenden(); pomodoroWartet = false }
        zustand = .laeuft(ende: Date().addingTimeInterval(r))
        planen(); merken()
    }

    func abbrechen() {
        if pomodoroWartet { pomodoroWartet = false; klingelnBeenden() }
        zustand = .aus
        pomodoro = nil
        planen(); merken()
        stopKlang()
    }

    private func planen() {
        ablauf?.cancel(); ablauf = nil
        guard case .laeuft(let ende) = zustand else { return }
        let w = DispatchWorkItem { [weak self] in self?.fertig() }
        ablauf = w
        // Wanduhr: zählt auch im Ruhezustand weiter, der Timer klingelt dann gleich nach dem Aufwachen
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + max(0, ende.timeIntervalSinceNow), execute: w)
    }

    private func fertig() {
        // Pomodoro: Arbeitszeit vorbei → Pause, Pause vorbei → nächste Sitzung. Ein kurzer Ton, kein Alarm.
        if var p = pomodoro {
            if !p.pause, p.sitzung < p.von, p.pauseDauer >= 1 {
                p.pause = true
            } else if p.sitzung < p.von {
                p.pause = false; p.sitzung += 1
            } else {
                p.sitzung = 0
            }
            if p.sitzung > 0 {
                pomodoro = p
                Probe.log("timer: Pomodoro \(p.pause ? "Pause" : "Sitzung") \(p.sitzung)/\(p.von)")
                if Pref.bool(Pref.pomodoroAutomatisch) {
                    if !Diktat.shared.aktiv { Self.klingeln() }
                    laufen(p.pause ? p.pauseDauer : p.arbeit)
                } else {
                    warten(p.pause ? p.pauseDauer : p.arbeit)
                }
                return
            }
            pomodoro = nil
        }
        zustand = .aus
        merken()
        klingelt = true
        // Wie ein Wecker: der Ton kommt immer wieder, bis man Neustart oder X drückt,
        // nach der eingestellten Zeit hört er von selbst auf und die Anzeige verschwindet
        var n = 0
        let stoppen = Pref.string(Pref.timerTon) == Self.tonStopp
        // „Wiedergabe stoppen“: kein Ton, dafür hält an, was gerade läuft; die Anzeige bleibt kurz stehen
        if stoppen { Probe.log("timer: abgelaufen, Wiedergabe stoppen"); wiedergabeStoppen() }
        // Während diktiert wird, kein Ton: er käme sonst mit in die Aufnahme
        else if !Diktat.shared.aktiv { Self.klingeln() }
        let wiederholen = Pref.bool(Pref.timerWiederholen) && !stoppen
        let dauer = Pref.double(Pref.timerKlingelDauer)
        // Ohne Wiederholen klingt es einmal, die Anzeige bleibt trotzdem eine halbe Minute
        let mal = max(1, Int((stoppen ? 8 : wiederholen && dauer > 0 ? dauer : 30) / 1.4))
        klang = Timer.scheduledTimer(withTimeInterval: 1.4, repeats: true) { [weak self] t in
            n += 1
            MainActor.assumeIsolated {
                if n >= mal { self?.klingelnBeenden() }
                else if wiederholen, !Diktat.shared.aktiv { Self.klingeln(wiederholung: true) }
            }
        }
    }

    /// Pomodoro ohne „Automatisch weiter“ (Vorgabe, Richard 19.12.2026): Die nächste Phase steht mit voller Zeit
    /// bereit (angehalten) und es klingelt, bis man weiter drückt. X oder Wegwischen stellt nur den Ton ab.
    private func warten(_ sekunden: TimeInterval) {
        stopKlang()
        dauer = sekunden
        zustand = .pausiert(rest: sekunden)
        planen(); merken()
        pomodoroWartet = true
        klingelt = true
        let stoppen = Pref.string(Pref.timerTon) == Self.tonStopp
        if stoppen { wiedergabeStoppen() } else if !Diktat.shared.aktiv { Self.klingeln() }
        var n = 0
        let mal = Int(Self.warteKlingeln / 1.4)
        klang = Timer.scheduledTimer(withTimeInterval: 1.4, repeats: true) { [weak self] _ in
            n += 1
            MainActor.assumeIsolated {
                if n >= mal { self?.klingelnBeenden() }
                else if !stoppen, !Diktat.shared.aktiv { Self.klingeln(wiederholung: true) }
            }
        }
    }

    /// Eingestellten Ton in der eingestellten Lautstärke spielen (auch als Vorschau in den Einstellungen).
    /// `wiederholung`: das Klingeln läuft schon; ein eigener (womöglich langer) Ton beginnt dann erst neu,
    /// wenn er zu Ende ist, statt sich alle 1,4 s zu überlagern.
    static func klingeln(_ name: String = Pref.string(Pref.timerTon), wiederholung: Bool = false) {
        guard !name.isEmpty, name != tonStopp else { return }
        let l = 1.0 // so laut wie das System (eigene Lautstärke entfernt, 14.12.2026)
        if name.hasPrefix(eigenerPraefix) {
            if wiederholung, eigener?.isPlaying == true { return }
            eigener?.stop()
            eigener = NSSound(contentsOfFile: String(name.dropFirst(eigenerPraefix.count)), byReference: true)
            eigener?.volume = Float(min(1, max(0.05, l)))
            Probe.log("timer: eigener Ton \(eigener == nil ? "nicht lesbar" : "spielt") (\(String(format: "%.1f", eigener?.duration ?? 0)) s)")
            eigener?.play()
            return
        }
        guard let ton = NSSound(named: name)?.copy() as? NSSound else { return }
        ton.volume = Float(min(1, max(0.05, l)))
        ton.play()
    }

    /// Eigenen Ton übernehmen: Die Datei wird in den Ordner von Nische kopiert (bleibt da, auch wenn das Original
    /// verschwindet). Rückgabe: Wert für die Einstellung `timerTon`, nil bei einem Fehler.
    static func eigenenTonSetzen(_ quelle: URL) -> String? {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: tonOrdner, withIntermediateDirectories: true)
            let ziel = tonOrdner.appendingPathComponent(quelle.lastPathComponent)
            if ziel.standardizedFileURL != quelle.standardizedFileURL {
                if fm.fileExists(atPath: ziel.path) { try fm.removeItem(at: ziel) }
                try fm.copyItem(at: quelle, to: ziel)
            }
            guard NSSound(contentsOfFile: ziel.path, byReference: true) != nil else { try? fm.removeItem(at: ziel); return nil }
            // Frühere eigene Töne aufräumen: es gibt immer nur einen
            for alt in (try? fm.contentsOfDirectory(at: tonOrdner, includingPropertiesForKeys: nil)) ?? [] where alt.lastPathComponent != ziel.lastPathComponent {
                try? fm.removeItem(at: alt)
            }
            return eigenerPraefix + ziel.path
        } catch {
            Probe.log("timer: eigener Ton nicht übernommen: \(error.localizedDescription)")
            return nil
        }
    }

    private func stopKlang() { klang?.invalidate(); klang = nil; Self.eigener?.stop() }

    /// Ton-Vorschau der Einstellungen beenden (ein eigener Ton kann lang sein). Ein echtes Klingeln bleibt: Sonst
    /// stand die Alarm-Anzeige für immer, weil ihr Zeitgeber mit gestoppt wurde (Fehleranalyse 11.12.2026)
    func vorschauStoppen() { if !klingelt { Self.eigener?.stop() } }

    /// X in der Notch (oder Wegwischen): Ton aus, Anzeige weg
    func klingelnBeenden() {
        stopKlang()
        if klingelt { klingelt = false }
    }

    /// Neustart in der Notch: dieselbe Dauer noch einmal
    func neuStarten() {
        if pomodoroWartet { fortsetzen(); return }
        if let p = letzterPomodoro { pomodoroStarten(p); return }
        starten(dauer > 0 ? dauer : letzteDauer)
    }

    /// Wie viel noch übrig ist (1 = gerade gestartet, 0 = abgelaufen), für den Ring in der kleinen Anzeige
    func anteil(_ jetzt: Date = Date()) -> Double {
        guard dauer > 0 else { return 0 }
        return min(1, max(0, rest(jetzt) / dauer))
    }

    private func merken() {
        let d = UserDefaults.standard
        d.set(dauer, forKey: "timerDauer")
        if zustand != .aus, let p = pomodoro, let daten = try? JSONEncoder().encode(p) { d.set(daten, forKey: "timerPomodoro") }
        else { d.removeObject(forKey: "timerPomodoro") }
        switch zustand {
        case .aus: d.removeObject(forKey: "timerEnde"); d.removeObject(forKey: "timerRest")
        case .laeuft(let e): d.set(e.timeIntervalSince1970, forKey: "timerEnde"); d.removeObject(forKey: "timerRest")
        case .pausiert(let r): d.set(r, forKey: "timerRest"); d.removeObject(forKey: "timerEnde")
        }
    }

    /// Nur Minuten (Richard 14.12.2026, einstellbar für Timer, Pomodoro, Kalender und je Plugin): 15m, ab einer
    /// Stunde 1h 05m. Rückwärts aufgerundet (14:59 → 15m, die letzte Minute steht als 1m), vorwärts abgerundet.
    static func minutenText(_ s: TimeInterval, aufrunden: Bool = true) -> String {
        guard s.isFinite, s < 1e9 else { return "–" }
        let m = max(0, Int((s / 60).rounded(aufrunden ? .up : .down)))
        return m >= 60 ? "\(m / 60)h " + String(format: "%02dm", m % 60) : "\(m)m"
    }

    /// Restzeit, wie sie der Timer zeigt: je nach Einstellung von Timer bzw. Pomodoro mit oder ohne Sekunden
    /// Gilt für Timer und Pomodoro (eigene Einstellung für Pomodoro entfernt, 14.12.2026).
    /// Nur in der kleinen Notch (`klein`); geöffnet immer mit Sekunden (Richard 17.12.2026)
    var nurMinuten: Bool { Pref.bool(Pref.timerNurMinuten) }
    func restText(_ jetzt: Date = Date(), klein: Bool = false) -> String {
        klein && nurMinuten ? Self.minutenText(rest(jetzt)) : Self.text(rest(jetzt))
    }

    /// 15:00, 1:12:30
    static func text(_ s: TimeInterval) -> String {
        let t = Int(s.rounded(.up))
        let h = t / 3600, m = (t % 3600) / 60, sek = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sek) : String(format: "%02d:%02d", m, sek)
    }
}
