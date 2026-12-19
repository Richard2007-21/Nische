import AppKit

/// Selbsttest für den Pomodoro (Nische --timer-test): läuft mit Sekunden statt Minuten und ohne Ton.
/// Nur außerhalb der App (eigene Einstellungen „Nische“, nicht die echten).
@MainActor
enum TimerSelbsttest {
    static func lauf() -> Bool {
        guard Bundle.main.bundleIdentifier == nil else { print("Nur außerhalb der App"); return false }
        Pref.registerDefaults()
        let d = UserDefaults.standard
        let schluessel = [Pref.timerTon, Pref.pomodoroPause, Pref.pomodoroSitzungen, Pref.pomodoroAutomatisch,
                          Pref.pomodoroArbeit, Pref.timerLetzteDauer]
        let alt = schluessel.map { d.object(forKey: $0) }
        defer { for (k, a) in zip(schluessel, alt) { if let a { d.set(a, forKey: k) } else { d.removeObject(forKey: k) } } }
        d.set("", forKey: Pref.timerTon)          // stumm
        d.set(1.0, forKey: Pref.pomodoroPause)
        d.set(2, forKey: Pref.pomodoroSitzungen)
        d.set(false, forKey: Pref.pomodoroAutomatisch)

        var fehler = 0, anzahl = 0
        func pruefe(_ ok: Bool, _ was: String) {
            anzahl += 1
            if !ok { fehler += 1 }
            print((ok ? "OK     " : "FEHLER ") + was)
        }
        func warte(_ s: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        let t = NischeTimer.shared
        t.abbrechen(); t.klingelnBeenden()

        // Vorgabe: nach jeder Phase warten und klingeln, bis man weiter drückt
        t.starten(1, pomodoro: true)
        pruefe(t.aktiv && !t.pausiert && t.pomodoro?.pause == false && !t.pomodoroWartet, "Pomodoro läuft (Sitzung 1)")
        warte(1.4)
        pruefe(t.pomodoroWartet && t.klingelt && t.pausiert && t.pomodoro?.pause == true, "Sitzung vorbei: wartet, klingelt, Pause steht bereit")
        pruefe(abs(t.rest() - 1) < 0.01 && t.dauer == 1, "Pause steht mit voller Zeit da")
        warte(1.6)
        pruefe(t.pomodoroWartet && t.pausiert, "wartet weiter, startet nicht von selbst")
        t.klingelnBeenden()
        pruefe(!t.klingelt && t.pomodoroWartet && t.pausiert, "X: Ton aus, Pause wartet weiter")
        t.fortsetzen()
        pruefe(!t.pomodoroWartet && !t.klingelt && t.aktiv && !t.pausiert, "weiter: Pause läuft")
        warte(1.4)
        pruefe(t.pomodoroWartet && t.klingelt && t.pomodoro?.pause == false && t.pomodoro?.sitzung == 2, "Pause vorbei: wartet, Sitzung 2 steht bereit")
        t.neuStarten()
        pruefe(!t.pomodoroWartet && !t.klingelt && t.aktiv && !t.pausiert && t.pomodoro?.sitzung == 2, "▶ in der kleinen Anzeige: Sitzung 2 läuft (kein Neustart)")
        warte(1.4)
        pruefe(!t.aktiv && t.klingelt && !t.pomodoroWartet && t.pomodoro == nil, "letzte Sitzung vorbei: klingelt wie der Timer")
        t.klingelnBeenden()
        pruefe(!t.klingelt, "X beendet das Klingeln")

        // Abbrechen beim Warten
        t.starten(1, pomodoro: true)
        warte(1.4)
        pruefe(t.pomodoroWartet && t.klingelt, "wartet wieder")
        t.abbrechen()
        pruefe(!t.aktiv && !t.klingelt && !t.pomodoroWartet && t.pomodoro == nil, "Abbrechen beim Warten: alles aus")

        // Neuer Timer beim Warten
        t.starten(1, pomodoro: true)
        warte(1.4)
        t.starten(5)
        pruefe(!t.pomodoroWartet && !t.klingelt && t.pomodoro == nil && t.aktiv && !t.pausiert, "neuer Timer beim Warten: läuft, kein Klingeln")
        t.abbrechen()

        // Automatisch weiter
        d.set(true, forKey: Pref.pomodoroAutomatisch)
        t.starten(1, pomodoro: true)
        warte(1.4)
        pruefe(!t.pomodoroWartet && !t.klingelt && t.aktiv && !t.pausiert && t.pomodoro?.pause == true, "Automatisch weiter: Pause läuft von selbst")
        warte(1.2)
        pruefe(!t.pomodoroWartet && t.aktiv && !t.pausiert && t.pomodoro?.pause == false && t.pomodoro?.sitzung == 2, "Automatisch weiter: Sitzung 2 läuft von selbst")
        t.abbrechen(); t.klingelnBeenden()

        print("\(anzahl) Prüfungen, " + (fehler == 0 ? "ALLES OK" : "\(fehler) FEHLER"))
        return fehler == 0
    }
}
