import AppKit
import IOKit.pwr_mgt

/// Meldung, die kurz aus der Notch herauskommt.
struct AgentAlert: Equatable, Identifiable {
    let id: String          // Chat und Zeitpunkt
    let chatID: String
    let title: String
    let provider: String
    let state: Zustand
    let app: String?
}

/// Sammelt den Zustand aller KI-Chats (T3 Code, Claude Code im Terminal, Kommandozeilen-Agenten,
/// Chat-Apps) und entscheidet, wann die Notch etwas meldet. Erkennung aus Threepoint übernommen.
@MainActor
final class AgentMonitor: ObservableObject {
    @Published fileprivate(set) var chats: [Chat] = []
    /// Fertig, Fehler oder Frage, die du noch nicht gesehen hast
    @Published fileprivate(set) var unseen: Set<String> = []
    @Published var alert: AgentAlert?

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
    static func key(_ c: Chat) -> String { "\(c.id)|\(Int(c.seit.timeIntervalSince1970))" }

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
    var leadApp: String? { relevant.first.map(Self.app(of:)) ?? nil }

    var working: [Chat] { chats.filter { $0.zustand == .arbeitet } }
    var waiting: [Chat] { chats.filter { $0.zustand == .frage } }

    /// Chats, die in der Notch auftauchen: laufend, wartend, ungesehen fertig. Wichtigstes zuerst.
    var relevant: [Chat] {
        chats.filter { $0.zustand == .arbeitet || $0.zustand == .frage || unseen.contains(Self.key($0)) }
            .sorted { (rank($0), $0.seit) > (rank($1), $1.seit) }
    }

    private func rank(_ c: Chat) -> Int {
        switch c.zustand {
        case .frage: 4
        case .fehler, .limit: 3
        case .fertig: 2
        case .arbeitet: 1
        case .ruhe: 0
        }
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
        let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in Task { @MainActor in self?.refresh() } }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        poll = t
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    private static func duplicate(_ c: Chat, _ t3: [Chat]) -> Bool {
        guard DateiSitzungen.quelle(c.id) != nil else { return false }
        return t3.contains { $0.anbieter == c.anbieter
            && (($0.zustand == .arbeitet && c.zustand == .arbeitet) || abs($0.seit.timeIntervalSince(c.seit)) < 90) }
    }

    func refresh() {
        guard Pref.bool(Pref.aiEnabled) else {
            if !chats.isEmpty { chats = [] }
            alert = nil
            updateAwake()
            return
        }
        // Datenbank und Dateien im Hintergrund lesen; auf dem Hauptthread ruckelte sonst die Notch
        guard !reading else { return }
        reading = true
        nonisolated(unsafe) let daten = self.daten
        nonisolated(unsafe) let chatApps = self.chatApps
        let withApps = Pref.bool(Pref.aiChatApps)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let t3 = daten.lesen()
            let apps = withApps ? chatApps.lesen() : []
            nonisolated(unsafe) let all = t3 + (TerminalSitzungen.lesen() + DateiSitzungen.lesen() + apps).filter { !Self.duplicate($0, t3) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.reading = false
                    self?.process(all)
                }
            }
        }
    }

    private var reading = false

    private func process(_ all: [Chat]) {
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
                if !newUnseen.contains(k), !firstRead { fresh.append(c) }
                newUnseen.insert(k)
            }
            if c.zustand == .frage, !firstRead, previous[c.id] != .frage { fresh.append(c) }
            if t3Front, !external, !c.ungelesen { newUnseen.remove(k) }
            if ended, external, (c.app != nil && c.app == front) || DateiSitzungen.istVorn(c.id, front) {
                newUnseen.remove(k); seen.insert(k)
                if c.id.hasPrefix(ChatApps.praefix), let b = c.app { chatApps.gesehen(b) }
            }
        }
        newUnseen.formIntersection(keys)
        seen.formIntersection(keys)
        previous = Dictionary(all.map { ($0.id, $0.zustand) }, uniquingKeysWith: { a, _ in a })
        firstRead = false

        if chats.map(Self.key) != all.map(Self.key) || chats.map(\.zustand) != all.map(\.zustand)
            || chats.map(\.werkzeug) != all.map(\.werkzeug) {
            chats = all
        }
        if newUnseen != unseen { unseen = newUnseen }
        // Inzwischen angesehen oder beantwortet: Meldung weg
        if let a = alert, !unseen.contains(a.id), !waiting.contains(where: { $0.id == a.chatID }) {
            alert = nil
        }

        if let c = fresh.max(by: { rank($0) < rank($1) }) { announce(c, frontApp: front) }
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
        if !Pref.bool(Pref.aiNotifyWhenFront), let app, app == frontApp { return }

        alert = AgentAlert(id: Self.key(c), chatID: c.id, title: c.titel, provider: c.anbieter.name, state: c.zustand, app: Self.app(of: c))
        if Pref.bool(Pref.aiSound) {
            let name = c.zustand == .frage ? "Pop" : (c.zustand == .fertig ? "Glass" : "Basso")
            NSSound(named: name)?.play()
        }
        alertHide?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.alert = nil }
        alertHide = w
        DispatchQueue.main.asyncAfter(deadline: .now() + max(2, Pref.double(Pref.aiAlertDuration)), execute: w)
    }

    func dismissAlert() { alertHide?.cancel(); alert = nil }

    func markSeen(_ c: Chat) {
        let k = Self.key(c)
        seen.insert(k); unseen.remove(k)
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
        if let env = daten.umgebung, let url = URL(string: "t3code://threads/\(env)/\(id)") { ws.open(url) }
        else if let u = ws.urlForApplication(withBundleIdentifier: Self.t3) { ws.openApplication(at: u, configuration: .init()) }
    }

    private func updateAwake() {
        let want = Pref.bool(Pref.aiKeepAwake) && !working.isEmpty
        if want, awake == nil {
            var id = IOPMAssertionID(0)
            if IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                           IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                           "Nische: ein KI-Chat arbeitet" as CFString, &id) == kIOReturnSuccess { awake = id }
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
    }
}
