import AppKit
import IOKit.pwr_mgt

/// Meldung, die kurz aus der Notch herauskommt.
struct AgentAlert: Equatable, Identifiable {
    let id: String          // Chat und Zeitpunkt
    let chatID: String
    let state: Zustand
    let app: String?
}

/// Sammelt den Zustand aller KI-Chats (T3 Code, Claude Code im Terminal, Kommandozeilen-Agenten,
/// Chat-Apps) und entscheidet, wann die Notch etwas meldet.
@MainActor
final class AgentMonitor: ObservableObject {
    @Published fileprivate(set) var chats: [Chat] = []
    /// Nur für die Bildprüfung: Chats setzen
    func fuerRender(_ l: [Chat], limits: KILimits? = nil) { chats = l; if let limits { self.limits = limits } }
    /// Nur für den Selbsttest: gelesene Chats so verarbeiten wie nach dem Lesen (mit Ausblenden je KI)
    func fuerTest(_ l: [Chat]) { process(l) }
    /// Fertig, Fehler oder Frage, die du noch nicht gesehen hast
    @Published fileprivate(set) var unseen: Set<String> = []
    @Published var alert: AgentAlert?
    /// Limits des Abos und Modell des wichtigsten Chats (aus T3 Codes Protokollen)
    @Published fileprivate(set) var limits: KILimits?
    /// Die drei Punkte: ein Lauf für die Notch, damit jede Figur weich in die nächste übergeht
    let punkte = PunkteLauf()
    /// ClaudeCode hält seinen Stand in statischen Variablen: Lesen (Hintergrund) und Dateimeldungen nicht gleichzeitig
    nonisolated static let claudeLock = NSLock()
    /// Dateimeldungen der Claude-Protokolle der Reihe nach, abseits des Hauptthreads
    nonisolated private static let claudeSchlange = DispatchQueue(label: "Nische.ClaudeCode", qos: .utility)

    private let daten = T3Daten()
    private let chatApps = ChatApps()
    private var watchers: [Beobachter] = []
    private var poll: Timer?
    private var seen: Set<String> = []
    private var previous: [String: Zustand] = [:]
    private var firstRead = true
    private var alertHide: DispatchWorkItem?
    private var awake: IOPMAssertionID?

    static let t3 = "com.t3tools.t3code"
    /// Zeiten stammen aus fremden Dateien (Hooks, Protokolle): Ein Unsinnswert darf Int(…) nicht abbrechen lassen
    static func key(_ c: Chat) -> String { "\(c.id)|\(Int(exactly: c.seit.timeIntervalSince1970.rounded(.towardZero)) ?? 0)" }

    /// App, in der ein Chat läuft (für das Symbol)
    static func app(of c: Chat) -> String? {
        if let a = c.app { return a }
        if c.id.hasPrefix(ChatApps.praefix) { return String(c.id.dropFirst(ChatApps.praefix.count)) }
        if DateiSitzungen.quelle(c.id) != nil || c.id.hasPrefix(TerminalSitzungen.praefix) {
            // Ohne bekannte App: Läuft T3 Code, stammt die Sitzung meist von dort, sonst aus dem Terminal
            return NSRunningApplication.runningApplications(withBundleIdentifier: t3).isEmpty ? "com.apple.Terminal" : t3
        }
        return t3
    }

    /// App des wichtigsten Chats
    var leadApp: String? { (relevant.first.map(Self.app(of:)) ?? nil) ?? (vorschau ? Self.t3 : nil) }

    /// Vorschau aus den Einstellungen: Die Notch zeigt die KI-Anzeige, auch wenn gerade nichts läuft.
    /// Fehlen echte Werte, stehen Beispiele da (Claude, drehende Punkte, 42 % und 67 %, laufende Zeit).
    @Published var vorschau = false {
        didSet {
            guard vorschau != oldValue else { return }
            if vorschau { vorschauSeit = Date().addingTimeInterval(-83) } else { vorschauAnbieter = nil }
            punkte.setze(stand)
        }
    }
    private var vorschauSeit = Date()
    /// In der Vorschau: die KI, deren Zeile man in den Einstellungen gerade verstellt (zeigt ihre eigene Anzeige)
    @Published private(set) var vorschauAnbieter: Anbieter?
    var leadAnbieter: Anbieter? {
        if vorschau, let v = vorschauAnbieter { return v }
        return lead?.anbieter ?? (vorschau ? .claude : nil)
    }

    /// Einstellungen je KI geändert (KIWahl): neu lesen und in der Vorschau diese KI zeigen (nil: wieder die
    /// allgemeine Vorschau). Wieder eingeblendete Chats melden sich nicht nachträglich, siehe `verborgen`.
    func einstellungGeaendert(zeigen: Anbieter?) {
        vorschauAnbieter = zeigen
        objectWillChange.send()
        refresh()
    }
    /// Chats, die beim letzten Lesen ausgeblendet waren (ihre KI stand auf „Aus“)
    private var verborgen: Set<String> = []
    /// Vorschau einer einzelnen KI, die nicht die echte vorn ist: Modell und Limits dürfen dann nicht von der
    /// echten stammen (sonst stünde neben Geminis Zeichen Claudes Modell und Auslastung)
    private var fremdeVorschau: Anbieter? {
        guard vorschau, let v = vorschauAnbieter, v != (lead?.anbieter ?? .claude) else { return nil }
        return v
    }
    /// Limits für die Flügel: die echten, in der Vorschau ohne echte Werte ein Beispiel
    var anzeigeLimits: KILimits? {
        // Nur Claude und Codex kennen Limits; bei den anderen steht wie im echten Betrieb ein Strich
        if let v = fremdeVorschau { return v == .claude || v == .codex ? KILimits(sitzung: 0.42, woche: 0.67) : nil }
        if let l = limits, l.sitzung != nil || l.woche != nil { return l }
        return vorschau ? KILimits(sitzung: 0.42, woche: 0.67) : limits
    }

    var working: [Chat] { chats.filter { $0.zustand == .arbeitet } }
    var waiting: [Chat] { chats.filter { $0.zustand == .frage } }

    /// Chats, die in der Notch auftauchen: laufend, wartend, ungesehen fertig. Wichtigstes zuerst.
    var relevant: [Chat] {
        chats.filter { $0.zustand == .arbeitet || $0.zustand == .frage || unseen.contains(Self.key($0)) }
            .sorted { (rank($0), $0.seit) > (rank($1), $1.seit) }
    }

    /// Reihenfolge: wartet vor arbeitet vor Fehler/Limit vor fertig. Nur kurz nach dem Fertigwerden
    /// (`blitzAktiv`, etwa 2 s) steht der gerade fertige Chat vorn, danach wieder der laufende (Richard 08.12.2026).
    private func rank(_ c: Chat) -> Int {
        let blitz = blitzAktiv && blitzChats.contains(Self.key(c))
        switch c.zustand {
        case .frage: return 5
        case .fehler, .limit: return blitz ? 4 : 2
        case .fertig: return blitz ? 4 : 1
        case .arbeitet: return 3
        case .ruhe: return 0
        }
    }

    /// Gerade fertig geworden: so lange zeigt die kleine Anzeige „fertig“, auch wenn noch ein anderer Chat arbeitet
    private var blitzBis = Date.distantPast
    private var blitzChats: Set<String> = []
    private var blitzEnde: DispatchWorkItem?
    private var blitzAktiv: Bool { Date() < blitzBis }
    static let blitzDauer: TimeInterval = 2.2

    private func blitzen(_ chats: [Chat]) {
        blitzChats = Set(chats.map(Self.key))
        blitzBis = Date().addingTimeInterval(Self.blitzDauer)
        blitzEnde?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.objectWillChange.send()
            self.punkte.setze(self.stand)
        }
        blitzEnde = w
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.blitzDauer + 0.05, execute: w)
    }

    /// Der Chat, der dich gerade braucht: wartet vor Fehler vor Limit vor neu fertig, bei Gleichstand der jüngste
    var aktion: Chat? {
        chats.filter { c in
            c.zustand == .frage || ([.fertig, .fehler, .limit].contains(c.zustand) && unseen.contains(Self.key(c)))
        }.max { (Self.stand($0), $0.seit) < (Self.stand($1), $1.seit) }
    }

    /// Schimmer beim Denken und Schreiben, Karussell nur bei Werkzeugen
    static func stand(_ c: Chat) -> Stand {
        switch c.zustand {
        case .ruhe: .ruhe
        case .fertig: .fertig
        case .arbeitet: c.werkzeug ? .werkzeug : .denkt
        case .limit: .limit
        case .fehler: .fehler
        case .frage: .wartet
        }
    }

    /// Stand der Punkte in der Notch
    var stand: Stand {
        guard Pref.bool(Pref.aiEnabled) else { return .ruhe }
        // Wartet ein Chat auf dich, geht das vor. Sonst zeigt ein laufender Chat immer, dass er arbeitet; ein
        // anderer, der fertig ist, blinkt nur kurz auf (Richard 08.12.2026)
        let laufend = working.map(Self.stand).max()
        let echt: Stand
        if !waiting.isEmpty { echt = .wartet }
        else if let laufend, !blitzAktiv { echt = laufend }
        else { echt = aktion.map(Self.stand) ?? laufend ?? .ruhe }
        return echt == .ruhe && vorschau ? .werkzeug : echt
    }

    /// Chat, um den es in der Anzeige geht
    var lead: Chat? { relevant.first }
    /// Seit wann der wichtigste laufende Chat arbeitet (für „Arbeitszeit“)
    var arbeitetSeit: Date? {
        (lead?.zustand == .arbeitet ? lead : working.max { $0.seit < $1.seit })?.seit ?? (vorschau ? vorschauSeit : nil)
    }
    /// Kurzer Name des Modells, sonst der Anbieter
    var modellKurz: String {
        if let v = fremdeVorschau { return String(v.name.prefix(8)) }
        if let m = limits?.modell, !m.isEmpty { return LimitLeser.kurz(m) }
        return String((leadAnbieter?.name ?? "KI").prefix(8))
    }

    /// Wie die Notch-Flügel aussehen sollen
    var indicator: AgentIndicator? {
        guard Pref.bool(Pref.aiEnabled) else { return nil }
        if !waiting.isEmpty { return .waiting(count: waiting.count) }
        if !working.isEmpty { return .working(count: working.count, tool: working.contains { $0.werkzeug }) }
        if chats.contains(where: { unseen.contains(Self.key($0)) && [.fehler, .limit].contains($0.zustand) }) { return .error }
        if chats.contains(where: { unseen.contains(Self.key($0)) }) { return .done }
        return nil
    }

    func start() {
        guard watchers.isEmpty else { return }
        chatApps.beiAenderung = { [weak self] in Task { @MainActor in self?.refresh() } }
        refresh()
        watchers.append(Beobachter { [weak self] in Task { @MainActor in self?.refresh() } })
        try? FileManager.default.createDirectory(at: TerminalSitzungen.ordner, withIntermediateDirectories: true)
        watchers.append(Beobachter(pfad: TerminalSitzungen.ordner.path, nur: nil) { [weak self] in
            Task { @MainActor in self?.refresh() }
        })
        // Claude Code außerhalb von T3: nur neu lesen, wenn sich ein fremdes Protokoll ändert (T3s eigene ändern sich ständig)
        let projekte = ClaudeCode.konfigOrdner.map(\.path)
        if !projekte.isEmpty {
            watchers.append(Beobachter(pfade: projekte, nur: ".jsonl") { [weak self] p in
                // Nicht auf dem Hauptthread warten: Die Sperre hält der Hintergrund während des ganzen Lesens
                Self.claudeSchlange.async { [weak self] in
                    let wichtig = Self.claudeLock.withLock { ClaudeCode.geaendert(p) }
                    if wichtig { Task { @MainActor in self?.refresh() } }
                }
            })
        }
        let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in Task { @MainActor in self?.refresh() } }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        poll = t
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    // Läuft im Hintergrund (refresh), braucht nichts vom Hauptthread
    nonisolated private static func duplicate(_ c: Chat, _ t3: [Chat]) -> Bool {
        guard DateiSitzungen.quelle(c.id) != nil else { return false }
        return t3.contains { $0.anbieter == c.anbieter
            && (($0.zustand == .arbeitet && c.zustand == .arbeitet) || abs($0.seit.timeIntervalSince(c.seit)) < 90) }
    }

    func refresh() {
        guard Pref.bool(Pref.aiEnabled) else {
            if !chats.isEmpty { chats = [] }
            // Nur bei echter Änderung: Auch ein gleicher Wert meldet sich und ließe die Notch alle 3 s neu auswerten
            if alert != nil { alert = nil }
            punkte.setze(.ruhe)
            updateAwake()
            return
        }
        // Datenbank und Dateien im Hintergrund lesen; auf dem Hauptthread ruckelte sonst die Notch
        guard !reading else { return }
        reading = true
        nonisolated(unsafe) let daten = self.daten
        nonisolated(unsafe) let chatApps = self.chatApps
        let withApps = true // alle Quellen immer an (Einstellung „Quellen“ entfernt, 14.12.2026)
        // T3-Chats haben keine Kennung mit Doppelpunkt: Ihr Protokoll nennt Limits und Modell
        let lead = self.lead
        let leadThread = lead.flatMap { $0.id.contains(":") ? nil : $0.id }
        // Noch kein Chat (Vorschau, oder er beginnt gerade): Dann darf das Modell vom jüngsten Protokoll kommen.
        // Neben einem Chat außerhalb von T3 stünde sonst das Modell eines fremden T3-Chats
        let ohneChat = lead == nil
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let t3 = daten.lesen()
            let apps = withApps ? chatApps.lesen() : []
            // Claude Code: das Protokoll ist maßgeblich, die Hook-Datei nur für Sitzungen ohne lesbares Protokoll
            let (claude, bekannt) = Self.claudeLock.withLock { (ClaudeCode.lesen(), ClaudeCode.bekannt) }
            let hooks = TerminalSitzungen.lesen().filter { !bekannt.contains($0.id) }
            nonisolated(unsafe) let all = t3 + (claude + hooks + DateiSitzungen.lesen() + apps).filter { !Self.duplicate($0, t3) }
            // Codex hat ein eigenes Abo: seine Limits statt der von Claude (Richard 15.12.2026)
            // Andere KIs (ChatGPT-App, Gemini …): keine Limits, statt fremder von Claude
            let lim: KILimits? = switch lead?.anbieter {
            case nil, .claude?: LimitLeser.lesen(thread: leadThread, ohneChat: ohneChat)
            case .codex?: CodexLimits.lesen(thread: leadThread)
            default: nil
            }
            // Modell je laufendem oder wartendem T3-Chat, für die geöffnete Notch
            var modelle: [String: String] = [:]
            for c in t3 where c.zustand == .arbeitet || c.zustand == .frage || c.ungelesen {
                if modelle.count >= 4 { break }
                if let m = LimitLeser.modell(thread: c.id) { modelle[c.id] = m }
            }
            nonisolated(unsafe) let gefundeneModelle = modelle
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.reading = false
                    if self?.limits != lim { self?.limits = lim }
                    if self?.modelle != gefundeneModelle { self?.modelle = gefundeneModelle }
                    self?.process(all)
                }
            }
        }
    }

    private var reading = false
    /// Modell je Chat (Kennung → z. B. „claude-fable-5-2“), soweit bekannt
    @Published private(set) var modelle: [String: String] = [:]

    private func process(_ alle: [Chat]) {
        // Ausgeblendete KIs (Einstellungen → KI-Status → Einzelne KIs) gibt es für Nische nicht: keine Anzeige,
        // keine Meldung, kein Ton, kein Wachhalten
        let all = alle.filter { !KIWahl.aus($0.anbieter) }
        // Gerade wieder eingeblendet (war beim letzten Lesen aus): zeigen, aber nicht nachträglich melden
        let wiederDa = verborgen.intersection(all.map(\.id))
        verborgen = Set(alle.filter { KIWahl.aus($0.anbieter) }.map(\.id))
        let keys = Set(all.map(Self.key))
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let t3Front = front == Self.t3
        var newUnseen = unseen
        var fresh: [Chat] = []

        for c in all {
            let k = Self.key(c)
            let ended = [.fertig, .fehler, .limit].contains(c.zustand)
            let external = c.id.contains(":")
            let changed = !firstRead && previous[c.id] != nil && previous[c.id] != c.zustand && !t3Front
            if ended, !seen.contains(k), c.ungelesen || changed {
                if !newUnseen.contains(k), !firstRead, !wiederDa.contains(c.id) { fresh.append(c) }
                newUnseen.insert(k)
            }
            if c.zustand == .frage, !firstRead, !wiederDa.contains(c.id), previous[c.id] != .frage { fresh.append(c) }
            if t3Front, !external, !c.ungelesen { newUnseen.remove(k) }
            if ended, external, (c.app != nil && c.app == front) || DateiSitzungen.istVorn(c.id, front) {
                newUnseen.remove(k); seen.insert(k)
                if c.id.hasPrefix(ChatApps.praefix), let b = c.app { chatApps.gesehen(b) }
            }
        }
        newUnseen.formIntersection(keys)
        // Was schon angesehen war, bleibt es auch, solange seine KI ausgeblendet ist (sonst stünde es nach dem
        // Wiedereinblenden wieder als ungesehen da)
        seen.formIntersection(Set(alle.map(Self.key)))
        previous = Dictionary(all.map { ($0.id, $0.zustand) }, uniquingKeysWith: { a, _ in a })
        firstRead = false

        if chats.map(Self.key) != all.map(Self.key) || chats.map(\.zustand) != all.map(\.zustand)
            || chats.map(\.werkzeug) != all.map(\.werkzeug) {
            chats = all
        } else if chats.map(\.taetigkeit) != all.map(\.taetigkeit) || chats.map(\.titel) != all.map(\.titel) {
            // Tätigkeit und Titel stehen in der Zeile der geöffneten Notch und wechseln auch ohne neuen Zustand
            chats = all
        }
        if newUnseen != unseen { unseen = newUnseen }
        // Inzwischen angesehen oder beantwortet: Meldung weg
        if let a = alert, !unseen.contains(a.id), !waiting.contains(where: { $0.id == a.chatID }) {
            alert = nil
        }

        // Ein Ton je Meldung: wartet vor Fehler vor fertig
        if Pref.bool(Pref.aiSound) {
            let neu = fresh.map(\.zustand)
            if neu.contains(.frage) { KITon.wartet.spielen() }
            else if neu.contains(.fehler) || neu.contains(.limit) { KITon.fehler.spielen() }
            else if neu.contains(.fertig) { KITon.fertig.spielen() }
        }
        let fertig = fresh.filter { [.fertig, .fehler, .limit].contains($0.zustand) }
        if !fertig.isEmpty { blitzen(fertig) }
        if let c = fresh.max(by: { rank($0) < rank($1) }) { announce(c, frontApp: front) }
        punkte.setze(stand)
        updateAwake()
    }

    private func announce(_ c: Chat, frontApp: String?) {
        let wanted: Bool
        switch c.zustand {
        case .fertig: wanted = Pref.bool(Pref.aiNotifyDone)
        case .frage: wanted = Pref.bool(Pref.aiNotifyWaiting)
        case .fehler, .limit: wanted = Pref.bool(Pref.aiNotifyError)
        default: wanted = false
        }
        guard wanted else { return }
        // Nicht melden, wenn man ohnehin gerade in der App des Chats ist
        let app = c.app ?? (c.id.contains(":") ? nil : Self.t3)
        if let app, app == frontApp { return }

        alert = AgentAlert(id: Self.key(c), chatID: c.id, state: c.zustand, app: Self.app(of: c))
        alertHide?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.alert = nil }
        alertHide = w
        DispatchQueue.main.asyncAfter(deadline: .now() + max(2, Pref.double(Pref.aiAlertDuration)), execute: w)
    }

    func dismissAlert() { alertHide?.cancel(); alert = nil }

    func markSeen(_ c: Chat) {
        let k = Self.key(c)
        seen.insert(k); unseen.remove(k)
        punkte.setze(stand)
    }

    func open(_ id: String) {
        let ws = NSWorkspace.shared
        if let c = chats.first(where: { $0.id == id }) { markSeen(c) }
        if alert?.chatID == id { dismissAlert() }
        if id.hasPrefix(TerminalSitzungen.praefix) { TerminalSitzungen.oeffnen(id); return }
        if DateiSitzungen.quelle(id) != nil { DateiSitzungen.oeffnen(id); return }
        if id.hasPrefix(ChatApps.praefix) {
            let b = String(id.dropFirst(ChatApps.praefix.count))
            if let a = NSRunningApplication.runningApplications(withBundleIdentifier: b).first { a.activate() }
            else if let u = ws.urlForApplication(withBundleIdentifier: b) { ws.openApplication(at: u, configuration: .init()) }
            return
        }
        // Den Chat in T3 Code öffnen. Ist sein Fenster schon offen, wechselt T3 Code zwar den Chat, kommt aber nicht
        // selbst nach vorn (Richard 12.12.2026): darum danach ausdrücklich aktivieren
        let app = ws.urlForApplication(withBundleIdentifier: Self.t3)
        let vorn = NSWorkspace.OpenConfiguration()
        vorn.activates = true
        if let env = daten.umgebung, let link = URL(string: "t3code://threads/\(env)/\(id)") {
            Diagnose.notiz("ki", "Chat öffnen: \(id)")
            if let app { ws.open([link], withApplicationAt: app, configuration: vorn) } else { ws.open(link) }
        }
        if let app {
            ws.openApplication(at: app, configuration: vorn)
            NSRunningApplication.runningApplications(withBundleIdentifier: Self.t3).first?.activate()
        }
    }

    func updateAwake() {
        let want = Pref.bool(Pref.aiKeepAwake) && !working.isEmpty
        // Auch zugeklappt wach bleiben (eigene Einstellung, braucht einmal das Einrichten)
        Zugeklappt.setze(want && Pref.bool(Pref.aiWachZugeklappt) && !Zugeklappt.akkuZuKnapp)
        if want, awake == nil {
            var id = IOPMAssertionID(0)
            if IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                           IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                           L("Nische: ein KI-Chat arbeitet") as CFString, &id) == kIOReturnSuccess { awake = id }
        } else if !want, let id = awake {
            IOPMAssertionRelease(id); awake = nil
        }
    }
}

enum AgentIndicator: Equatable {
    case working(count: Int, tool: Bool)
    case waiting(count: Int)
    case done
    case error
}

extension AgentMonitor {
    /// Nur für die Bildprüfung (--render)
    func setForRender(chats: [Chat], unseen: Set<String>, alert: AgentAlert?) {
        self.chats = chats; self.unseen = unseen; self.alert = alert
        punkte.setzeSofort(stand)
    }
}
