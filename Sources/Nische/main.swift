import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?

    let media = NowPlayingService()
    let agents = AgentMonitor()
    lazy var model = NotchModel(media: media, agents: agents)
    let hud = HUDService()
    let battery = BatteryWatcher()
    let output = OutputWatcher()
    private var controller: NotchController?
    private var settingsWindow: NSWindow?
    private var settingsOrt: NSPoint?
    private var settingsZu: NSObjectProtocol?
    /// Sind die Einstellungen gerade offen? (Ein stilles Update wartet dann)
    var einstellungenOffen: Bool { settingsWindow != nil }

    func applicationDidFinishLaunching(_ n: Notification) {
        AppDelegate.shared = self
        Pref.registerDefaults()
        // Ältere Nische beenden und den Wächter aufstellen, der Nische nach einem Absturz neu öffnet (Waechter.swift)
        if !CommandLine.arguments.contains("--probe") { Waechter.start() }
        // Hatte Nische den Schlaf beim Zuklappen abgeschaltet (z. B. vor einem Absturz), jetzt wieder einschalten
        Zugeklappt.zuruecksetzen(warten: false)
        controller = NotchController(model: model)
        media.start()
        agents.start()
        PluginHost.shared.beiHinweis = { [weak self] symbol, text in
            self?.model.showNotice(Notice(symbol: symbol, label: text), duration: 3)
        }
        PluginHost.shared.start()
        hud.onChange = { [weak self] s, limit in self?.model.showHUD(s, atLimit: limit) }
        hud.onRelease = { [weak self] limit in self?.model.hudKeyReleased(atLimit: limit) }
        // Im Probelauf keine Tasten abfangen: Das würde bei jedem Neubau nach den Bedienungshilfen fragen
        if !CommandLine.arguments.contains("--probe") { hud.start() }
        // Diktat: Meldungen (kein Modell, kein Mikrofon) erscheinen als kurze Mitteilung in der Notch
        Diktat.shared.beiHinweis = { [weak self] symbol, text in
            self?.model.showNotice(Notice(symbol: symbol, label: text), duration: 3)
        }
        // Mit der KI sprechen: welche KI im Chat antwortet (T3-Chats haben keine Vorsilbe wie „codex:“)
        Diktat.shared.chatAnbieter = { [weak self] id in self?.agents.chats.first { $0.id == id }?.anbieter }
        Diktat.shared.letzterT3Anbieter = { [weak self] in
            self?.agents.chats.filter { !$0.id.contains(":") }.max { $0.seit < $1.seit }?.anbieter
        }
        // Mit der KI sprechen: links das Symbol der App, rechts ein Papierflieger, kein Text (Richard 08.12.2026)
        Diktat.shared.beiGesendet = { [weak self] bundle in
            self?.model.showNotice(Notice(symbol: "paperplane.fill", label: "", trailing: .symbol("paperplane.fill"), app: bundle), duration: 1.6)
        }
        // Die Notch stellt sofort auf das Diktat um (nicht erst im nächsten Durchlauf)
        Diktat.shared.beiStart = { [weak self] in self?.model.update() }
        Diktat.shared.beiKopiert = { [weak self] in
            self?.model.showNotice(Notice(symbol: "doc.on.clipboard", label: "", trailing: .haken), duration: 1.6)
        }
        // Etwas kopiert (überall im System): dieselbe kurze Anzeige (Einstellungen → Erweitert)
        ZwischenablageWaechter.shared.beiKopiert = { [weak self] in
            self?.model.showNotice(Notice(symbol: "doc.on.clipboard", label: "", trailing: .haken), duration: 1.6)
        }
        ZwischenablageWaechter.shared.start()
        if !CommandLine.arguments.contains("--probe") { DiktatTaste.shared.start() }
        DiktatVerlaufFenster.shared.start()
        // Aus der DMG installiert: von selbst nach neuen Versionen auf GitHub sehen (selbst gebaut: nichts)
        NischeUpdate.shared.start()
        // Tab, ⌘, und ⌘Q, solange der Zeiger über der Notch ist
        NotchTasten.shared.model = model
        NotchTasten.shared.zeigerDarueber = { [weak self] in self?.controller?.zeigerDarueber ?? false }
        if !CommandLine.arguments.contains("--probe") { NotchTasten.shared.start() }
        // Abgelaufen: Die Notch zeigt selbst „Timer“ mit Neustart und X (Activity .timerAlarm)
        NischeTimer.shared.wiedergabeStoppen = { [weak self] in self?.model.media.pause() }
        battery.onNotice = { [weak self] n in self?.model.showNotice(n, duration: 4) }
        battery.start()
        // Downloads aus dem Browser (Downloads.swift): Fortschritt der Dateien im Ordner Downloads abonnieren
        DownloadWaechter.shared.start()
        output.onNotice = { [weak self] n in self?.model.showNotice(n, duration: Pref.double(Pref.connectivityDuration)) }
        FokusWaechter.shared.onNotice = { [weak self] n in self?.model.showNotice(n, duration: Pref.double(Pref.focusDuration)) }
        FokusWaechter.shared.beobachten()
        Diagnose.start()
        output.start()
        Sperrbildschirm.shared.nachVorn = { [weak self] in self?.controller?.nachVorn() }
        Sperrbildschirm.shared.vollbildPruefen = { [weak self] in self?.controller?.vollbildPruefen() }
        Sperrbildschirm.shared.start(model)
        // Zeit zu gehen (Kalender): Verkehrsmittel links, Fahrzeit rechts, Ton auf Wunsch
        Losgehen.shared.melden = { [weak self] e, sekunden in
            let art = Pref.string(Pref.leaveTransport)
            self?.model.showNotice(Notice(symbol: Losgehen.symbol(art), label: art == "drive" ? L("Losfahren") : L("Losgehen"), tint: e.color,
                                          trailing: .text(L("%@ Min", max(1, Int((sekunden / 60).rounded()))))),
                                   duration: Pref.double(Pref.leaveDuration))
            if Pref.bool(Pref.leaveSound) { KalenderTon.losgehen() }
        }
        model.calendar.start()
        if CommandLine.arguments.contains("--probe") { Probe.listen(model, hud) }
    }

    /// Doppelklick auf eine Plugin-Datei (.nische): mit Nachfrage installieren
    func application(_ application: NSApplication, open urls: [URL]) {
        for u in urls where u.pathExtension.lowercased() == PluginPaket.endung { PluginImport.zeige(u) }
    }

    func applicationWillTerminate(_ n: Notification) {
        // Zuerst: Bewusst beendet, der Wächter soll Nische nicht wieder öffnen
        Waechter.abmelden()
        Diagnose.notiz("app", "Ende")
        media.stop()
        // Läuft gerade ein Diktat, den Ton nicht stumm zurücklassen
        Diktat.shared.abbrechen()
        DiktatEngine.shared.beenden()
        Zugeklappt.zuruecksetzen(warten: true)
        // Ohne die Aufräumer der C++-Bibliotheken enden: Die Diktier-Engine (ggml) brach dort beim Freigeben der
        // Grafikkarte hart ab, und macOS meldete „Nische wurde unerwartet beendet“ (Absturzberichte vom 04. bis
        // 06.12.2026). Seit `DiktatEngine.beenden()` kam das nicht mehr vor; so kann es gar nicht mehr passieren.
        // Alles Eigene ist oben erledigt, Einstellungen und Protokoll sind geschrieben.
        UserDefaults.standard.synchronize()
        Diagnose.warten()
        _exit(0)
    }

    /// Erneut öffnen (z. B. per Doppelklick im Finder) zeigt die Einstellungen, weil es kein Symbol in der Menüleiste gibt.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings(); return false
    }

    @objc func openSettings() {
        if settingsWindow == nil {
            let w = SettingsWindowFactory.make()
            if let ort = settingsOrt { w.setFrameOrigin(ort) }
            settingsWindow = w
            // Nach dem Schließen das Fenster samt Inhalt freigeben: Vorher lebten seine Ansichten weiter, mit
            // Zeitgebern und dem Kopfhörer-Video in Dauerschleife (Fehleranalyse 11.12.2026). Die offene Seite
            // merkt sich SettingsNavigation, den Ort des Fensters `settingsOrt`.
            settingsZu = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.settingsOrt = self.settingsWindow?.frame.origin
                    if let b = self.settingsZu { NotificationCenter.default.removeObserver(b); self.settingsZu = nil }
                    DispatchQueue.main.async { self.settingsWindow = nil }
                }
            }
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

let args = CommandLine.arguments
if args.contains("--hook") { TerminalSitzungen.hook() }
if let i = args.firstIndex(of: "--probe-send"), i + 1 < args.count {
    MainActor.assumeIsolated { Probe.send(args[i + 1]) }
    exit(0)
}
// Dateien der Ablage prüfen (Original, Kopie, Widerrufen): NISCHE_ABLAGE_ORDNER=<leer> Nische --ablage-dateitest <Ordner>
if let i = args.firstIndex(of: "--ablage-dateitest"), i + 1 < args.count, ProcessInfo.processInfo.environment["NISCHE_ABLAGE_ORDNER"] != nil {
    MainActor.assumeIsolated { AblageSelbsttest.laufen(args[i + 1]) }
}
// Erweiterung der Ablage ohne Fenster ausprobieren: Nische --ablage-test <Plugin-Ordner> <Link|Pfad|Text> …
if let i = args.firstIndex(of: "--ablage-test"), i + 2 < args.count {
    MainActor.assumeIsolated { AblageTest.starten(ordner: args[i + 1], eingaben: Array(args[(i + 2)...])) }
    RunLoop.main.run()
}
// Aktivität von außen an die laufende App schicken (siehe Plugins.md): Nische --aktivitaet '<JSON>'
if let i = args.firstIndex(of: "--aktivitaet"), i + 1 < args.count {
    PluginHost.sende(args[i + 1])
    exit(0)
}
if let i = args.firstIndex(of: "--render-ablage"), i + 1 < args.count {
    let rest = Array(args[(i + 2)...])
    MainActor.assumeIsolated { RenderCheck.ablage(outDir: args[i + 1], plugin: rest.first, dateien: Array(rest.dropFirst())) }
    exit(0)
}
// Herkunft von Downloads prüfen (nur lesen): Nische --download-quelle <Datei> …  → „Name: tiktok“ bzw. „–“
if let i = args.firstIndex(of: "--download-quelle") {
    for p in args[(i + 1)...] {
        let u = URL(fileURLWithPath: p)
        print("\(u.lastPathComponent): \(DownloadQuelle.von(u)?.rawValue ?? "–")")
    }
    exit(0)
}
// Restzeit nachrechnen (nur lesen): Nische --restzeit-datei <CSV mit t,geladen,gesamt> … → jede Änderung der Anzeige
// als „t <Sekunden der Anzeige> <Minuten der kleinen Notch>“ (zum Vergleich mit der Python-Vorlage)
if let i = args.firstIndex(of: "--restzeit-datei") {
    for p in args[(i + 1)...] {
        guard let inhalt = try? String(contentsOfFile: p, encoding: .utf8) else { print("nicht lesbar: \(p)"); continue }
        var r = Restzeit(), klein = RestKlein(), letzt = ""
        for zeile in inhalt.split(separator: "\n") {
            let f = zeile.split(separator: ",").compactMap { Double($0) }
            guard f.count == 3 else { continue }
            r.messen(t: f[0], geladen: f[1], gesamt: f[2])
            var w = "-", m = "-"
            if let s = r.sekunden {
                w = Restzeit.text(s).wert.map { String(Int($0)) } ?? "tag"
                if !klein.text(s).isEmpty, let x = Restzeit.text(s).wert { m = String(Int(x / 60 + 0.5)) }
            } else { _ = klein.text(nil) }
            let z = "\(w)\t\(m)"
            if z != letzt { print(String(format: "%.1f", f[0]) + "\t" + z); letzt = z }
        }
    }
    exit(0)
}
// Restzeit prüfen (nur rechnen): Nische --restzeit-test
if args.contains("--restzeit-test") {
    exit(MainActor.assumeIsolated { Pref.registerDefaults(); return RestzeitSelbsttest.pruefen() } ? 0 : 1)
}
// Einstellungen je KI prüfen: Nische --ki-test
if args.contains("--ki-test") {
    exit(MainActor.assumeIsolated { KIWahlSelbsttest.lauf() } ? 0 : 1)
}
// Pomodoro prüfen (stumm, mit Sekunden statt Minuten): Nische --timer-test
if args.contains("--timer-test") {
    exit(MainActor.assumeIsolated { TimerSelbsttest.lauf() } ? 0 : 1)
}
// Diktat-Modelle prüfen (nur lesen): Nische --diktat-liste → Katalog, Auswahl, die fünf in den Einstellungen
if args.contains("--diktat-liste") {
    MainActor.assumeIsolated {
        let m = DiktatModelle.shared
        print("Katalog: \(m.alle.count) Modelle, gewählt: \(m.gewaehlt?.id ?? "–")")
        for x in DiktatPane.besteListe(m) { print("  \(x.id)  da=\(m.istDa(x))") }
    }
    exit(0)
}
// Einstellungsseite als PNG (unsichtbares Fenster, nur lesen): Nische --render-diktat|--render-funktionen <Datei.png>
if let i = args.firstIndex(where: { $0 == "--render-diktat" || $0 == "--render-funktionen" || $0 == "--render-ki" }), i + 1 < args.count {
    MainActor.assumeIsolated {
        Pref.registerDefaults()
        let seite: AnyView = args[i] == "--render-diktat" ? AnyView(DiktatPane()) : args[i] == "--render-ki" ? AnyView(AIPane()) : AnyView(FunktionenPane())
        // KI-Status ist lang: Der neue Abschnitt „Einzelne KIs“ steht ganz unten
        let hoch: CGFloat = args[i] == "--render-ki" ? 2600 : 1400
        let h = NSHostingView(rootView: seite.frame(width: 620, height: hoch).environment(\.colorScheme, .dark))
        let w = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 620, height: hoch), styleMask: .borderless, backing: .buffered, defer: false)
        w.contentView = h
        h.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        h.layoutSubtreeIfNeeded()
        if let rep = h.bitmapImageRepForCachingDisplay(in: h.bounds) {
            h.cacheDisplay(in: h.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: args[i + 1]))
        }
    }
    exit(0)
}
if let i = args.firstIndex(of: "--render-downloads"), i + 1 < args.count {
    MainActor.assumeIsolated { RenderCheck.downloads(outDir: args[i + 1]) }
    exit(0)
}
if let i = args.firstIndex(of: "--render-timer"), i + 1 < args.count {
    MainActor.assumeIsolated { RenderCheck.timer(outDir: args[i + 1]) }
    exit(0)
}
if let i = args.firstIndex(of: "--render-geteilt"), i + 1 < args.count {
    MainActor.assumeIsolated { RenderCheck.geteilt(outDir: args[i + 1]) }
    exit(0)
}
if let i = args.firstIndex(of: "--render-kalender"), i + 1 < args.count {
    MainActor.assumeIsolated { RenderCheck.kalender(outDir: args[i + 1]) }
    exit(0)
}
if let i = args.firstIndex(of: "--render"), i + 1 < args.count {
    MainActor.assumeIsolated { RenderCheck.run(outDir: args[i + 1]) }
    exit(0)
}

// Schreiben an einen schon beendeten Hilfsprozess soll einen Fehler liefern, nicht Nische still beenden
signal(SIGPIPE, SIG_IGN)
// kill und pkill (SIGTERM) sollen ordentlich beenden. Sonst läuft applicationWillTerminate nie: Ein laufendes
// Diktat ließe den Ton stumm, der Schlaf beim Zuklappen bliebe abgeschaltet, Hilfsprozesse blieben übrig.
signal(SIGTERM, SIG_IGN)
let beendenSignal = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
beendenSignal.setEventHandler { NSApp.terminate(nil) }
beendenSignal.resume()

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
