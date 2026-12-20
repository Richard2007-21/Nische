import AppKit
import SwiftUI

/// Selbsttest für den Pomodoro (Nische --timer-test): läuft mit Sekunden statt Minuten und ohne Ton.
/// Nur außerhalb der App (eigene Einstellungen „Nische“, nicht die echten).
/// Die gemeinsame Seite so, wie die geöffnete Notch sie zeigt
private struct WechselProbe: View {
    @ObservedObject var model: NotchModel
    var body: some View {
        UhrSeite(model: model, pomodoro: model.pomodoroModus && !model.stoppuhrModus)
            .frame(width: 345, height: 175)
            .background(Color.black)
            .environment(\.colorScheme, .dark)
    }
}

@MainActor
enum TimerSelbsttest {
    static func lauf() -> Bool {
        guard Bundle.main.bundleIdentifier == nil else { print("Nur außerhalb der App"); return false }
        Pref.registerDefaults()
        let d = UserDefaults.standard
        let schluessel = [Pref.timerTon, Pref.pomodoroPause, Pref.pomodoroSitzungen, Pref.pomodoroAutomatisch,
                          Pref.timerLetzteDauer, Pref.pomodoroAn, Pref.stoppuhrAn]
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

        // Timer und Pomodoro teilen sich die gestellte Zeit (Richard 20.12.2026)
        t.entwurf = nil
        t.starten(1, pomodoro: true); t.abbrechen(); t.klingelnBeenden()
        pruefe(t.gestellt == 1, "gestartete Pomodoro-Zeit steht danach auch beim Timer")
        t.entwurf = 36 * 60
        pruefe(t.gestellt == 36 * 60, "gestellte Zeit gilt für beide")

        // Wechsel Timer ↔ Pomodoro (Richards Aufnahme 20.12.2026): Die Ansicht bleibt stehen, nichts wird neu
        // aufgebaut, also blendet auch nichts um. Geprüft in einem Fenster, das nie auf den Bildschirm kommt.
        d.set(true, forKey: Pref.pomodoroAn); d.set(true, forKey: Pref.stoppuhrAn)
        let media = NowPlayingService()
        let model = NotchModel(media: media, agents: AgentMonitor())
        if model.timerUndPomodoro, model.stoppuhrMoeglich {
            if model.stoppuhrModus { model.stoppuhrWechseln() }
            if model.pomodoroModus { model.timerModusWechseln() }
            let fenster = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 345, height: 175), styleMask: .borderless, backing: .buffered, defer: false)
            let v = NSHostingView(rootView: WechselProbe(model: model))
            fenster.contentView = v
            v.layoutSubtreeIfNeeded(); warte(0.4)
            let bilder = ProcessInfo.processInfo.environment["NISCHE_WECHSEL_BILDER"]
            func bild(_ name: String) {
                guard let bilder, let v = fenster.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: bilder).appendingPathComponent(name + ".png"))
            }
            var n = TimerStellenView.erschienen
            pruefe(n >= 1 && LinealWisch.bewegen[false] != nil && LinealWisch.bewegen[true] == nil, "Timer steht da, Lineal unter „Timer“ angemeldet")
            bild("w0-timer")
            model.timerModusWechseln()
            for i in 1...6 { warte(0.06); bild("w\(i)-zum-pomodoro") }
            warte(0.4); bild("w7-pomodoro")
            pruefe(model.pomodoroModus && TimerStellenView.erschienen == n, "zum Pomodoro: dieselbe Ansicht bleibt stehen")
            pruefe(LinealWisch.bewegen[true] != nil && LinealWisch.bewegen[false] == nil, "Lineal jetzt unter „Pomodoro“ angemeldet")
            pruefe(t.gestellt == 36 * 60, "die gestellte Zeit bleibt beim Wechsel")
            model.timerModusWechseln(); warte(0.6)
            pruefe(!model.pomodoroModus && TimerStellenView.erschienen == n, "zurück zum Timer: dieselbe Ansicht bleibt stehen")
            pruefe(LinealWisch.bewegen[false] != nil && LinealWisch.bewegen[true] == nil, "Lineal wieder unter „Timer“ angemeldet")
            // Gegenprobe: Zur Stoppuhr und zurück baut die Ansicht wirklich neu auf, der Zähler merkt das
            model.stoppuhrWechseln(); warte(0.6)
            pruefe(LinealWisch.bewegen[false] == nil && LinealWisch.bewegen[true] == nil, "Stoppuhr: Lineal abgemeldet")
            model.stoppuhrWechseln(); warte(0.6)
            pruefe(TimerStellenView.erschienen == n + 1 && LinealWisch.bewegen[false] != nil, "Gegenprobe: von der Stoppuhr zurück erscheint die Ansicht neu")
            n = TimerStellenView.erschienen
            // Von der Stoppuhr direkt zum Pomodoro
            model.stoppuhrWechseln(); warte(0.6)
            model.timerModusWechseln(); warte(0.6)
            pruefe(model.pomodoroModus && !model.stoppuhrModus && LinealWisch.bewegen[true] != nil && LinealWisch.bewegen[false] == nil, "Stoppuhr → Pomodoro: Lineal unter „Pomodoro“ angemeldet")
            model.timerModusWechseln(); warte(0.6)
            fenster.contentView = nil; warte(0.3)
            pruefe(LinealWisch.bewegen.isEmpty && LinealWisch.rahmen.isEmpty, "Ansicht weg: Lineal abgemeldet")

            // Dasselbe in der ganzen geöffneten Seite (ExpandedView), so wie sie in der Notch steht: Dort hing der
            // Seitenwechsel mit Unschärfe am Inhalt und griff, weil Timer und Pomodoro zwei Zweige waren.
            model.forceShown(.expanded); model.zeigeFunktion("timer"); warte(0.6)
            let ganz = NSHostingView(rootView: ExpandedView(model: model, media: media, agents: model.agents)
                .frame(width: 345, height: 175).background(Color.black).environment(\.colorScheme, .dark))
            fenster.contentView = ganz
            ganz.layoutSubtreeIfNeeded(); warte(0.4)
            n = TimerStellenView.erschienen
            pruefe(model.aktuelleSeite == .timer && LinealWisch.bewegen[false] != nil, "geöffnete Notch zeigt den Timer")
            bild("g0-timer")
            model.timerModusWechseln()
            for i in 1...6 { warte(0.06); bild("g\(i)-zum-pomodoro") }
            warte(0.4); bild("g7-pomodoro")
            pruefe(model.aktuelleSeite == .pomodoro && TimerStellenView.erschienen == n && LinealWisch.bewegen[true] != nil && LinealWisch.bewegen[false] == nil,
                   "geöffnete Notch, zum Pomodoro: dieselbe Ansicht bleibt stehen")
            model.timerModusWechseln()
            for i in 1...6 { warte(0.06); bild("h\(i)-zum-timer") }
            warte(0.4)
            pruefe(model.aktuelleSeite == .timer && TimerStellenView.erschienen == n && LinealWisch.bewegen[false] != nil && LinealWisch.bewegen[true] == nil,
                   "geöffnete Notch, zurück zum Timer: dieselbe Ansicht bleibt stehen")
            fenster.contentView = nil; warte(0.3)
        } else {
            pruefe(false, "Timer, Pomodoro und Stoppuhr sind im Test möglich")
        }
        t.entwurf = nil

        print("\(anzahl) Prüfungen, " + (fehler == 0 ? "ALLES OK" : "\(fehler) FEHLER"))
        return fehler == 0
    }
}
