import AppKit
import SwiftUI
import Combine

/// Was die Notch gerade zeigt.
enum Activity: Equatable {
    /// `track`: Titelwechsel, die Musik-Anzeige wächst kurz nach unten und nennt den neuen Titel
    /// `dictation`: Diktat läuft (links Mikrofon, rechts Pegel), so groß wie die Musik-Anzeige
    /// `plugin`: Aktivität eines Plugins (links und rechts je ein Baustein), `pluginPeek`: dazu eine Zeile darunter,
    /// in derselben Form wie der Titelwechsel. Plugins liefern nur Inhalt, Form und Bewegung stehen hier fest.
    /// `timer`: eigener Timer läuft (links Symbol, rechts Restzeit)
    /// `timerAlarm`: Timer abgelaufen, klingelt (links „Timer“, rechts Neustart und X)
    /// `download`: Browser lädt etwas herunter (links Symbol, rechts Ring, am Ende Haken; Downloads.swift)
    /// `termin`: Termin bald oder gerade (was links und rechts steht, ist einstellbar)
    /// `aiDemo`: KI-Anzeige als Vorschau, solange Einstellungen → KI-Status offen ist, mit der Zeile „Demo“ darunter
    /// `ablage`: etwas wurde abgelegt (links Vorschau, rechts Anzahl) oder eine Erweiterung läuft (Symbol und Ring)
    case closed, media, ai, hud, notice, peek, track, expanded, dictation, plugin, pluginPeek, timer, timerAlarm, download, termin, aiDemo, ablage

    var isCompact: Bool { self == .media || self == .ai || self == .hud || self == .notice || self == .dictation || self == .plugin || self == .timer || self == .timerAlarm || self == .download || self == .termin || self == .ablage }
    /// Kompakte Anzeige mit einer Zeile darunter (Titelwechsel, Zeile eines Plugins): gleiche Form und Rundungen
    var isPeek: Bool { self == .track || self == .pluginPeek || self == .aiDemo }
}

enum Motion {
    /// Tempo aus Allgemein → Animationen. Richard 10.12.2026: Die Stufe bestimmt nur das Tempo, die Bewegung bleibt
    /// in allen Stufen gleich weich. Weich = langsamer, Schnell = gemessenes Tempo. Richard 11.12.2026: „Sofort“
    /// gibt es nicht mehr; wer es noch gespeichert hat, bekommt Schnell.
    static var faktor: Double {
        !hudTempo && Pref.string(Pref.animationTempo) == "smooth" ? 1.4 : 1
    }

    /// Lautstärke und Helligkeit laufen immer im gemessenen Tempo, auch bei „Weich“ (Richard 12.12.2026: Das
    /// Aufgehen soll genau wie beim Vorbild aussehen). Gesetzt beim Wechsel zum HUD oder vom HUD weg.
    static var hudTempo = false

    /// Für `.transaction` an der Wurzel der Notch: gilt so für jede Animation darunter (nicht für die Einstellungen)
    static func tempo(_ t: inout Transaction) {
        let f = faktor
        guard f != 1 else { return }
        t.animation = t.animation?.speed(1 / f)
    }

    // Federn: am 03.12.2026 Bild für Bild an einer Aufnahme gemessen
    // (Breite und Höhe der Form in jedem Bild) und die Federwerte rechnerisch angepasst.
    /// Öffnen: Spitze nach ~0,27 s, überschwingt ~7 % (185 statt 175 hoch), ruhig nach ~0,65 s.
    static let open = Animation.spring(duration: 0.45, bounce: 0.37)
    /// Schließen aus der geöffneten Form (~0,5 s, ohne Überschwingen).
    static let close = Animation.spring(duration: 0.39, bounce: -0.02)
    /// HUD und Mitteilungen wachsen seitlich heraus (ohne Überschwingen, ~0,45 s).
    /// 10.12.2026 an Richards Aufnahmen nachgemessen: nach ~0,24 s bei 92 %,
    /// nach ~0,5 s bei 99 % (vorher 0,41: ~0,04 s zu schnell).
    static let grow = Animation.spring(duration: 0.46, bounce: -0.04)
    /// Musik und KI wachsen etwas ruhiger heraus (~0,5 s).
    static let growMedia = Animation.spring(duration: 0.48, bounce: -0.03)
    /// Diktat: Antwort auf einen Tastendruck, darum zügig und ohne Nachlauf (~0,3 s; Richard 11.12.2026: „direkter“)
    static let diktat = Animation.spring(duration: 0.3, bounce: 0)
    /// In die Notch zurückziehen: am Ende einer Anzeige und bevor eine andere kommt.
    static let shrink = Animation.spring(duration: 0.35, bounce: -0.198)
    static var shrinkDuration: Double { 0.3 * faktor }
    /// Titelwechsel (gemessen): wächst in ~0,2 s mit leichtem Überschwingen heraus, steht gut 2 s
    static let trackGrow = Animation.spring(duration: 0.4, bounce: 0.3)
    static let trackStay = 2.03
    /// Ohren und Ecken wachsen beim Öffnen nicht mit der Feder der Fläche, sondern weich und ohne Überschwingen
    /// hinterher (gemessen, Bild für Bild: 24 % nach 0,085 s, 62 % nach 0,15 s, fertig nach ~0,27 s)
    static let rounding = Animation.easeInOut(duration: 0.28).delay(0.01)
    /// Geöffnet, und eine Lautstärke- oder Helligkeitstaste kommt: Die Form zieht sich so lange zusammen,
    /// dann wächst das HUD heraus (gemessen: 355 → 201 pt in 0,42 s).
    static var closeForHUD: Double { 0.42 * faktor }
    /// Aus der geöffneten Form heraus bleibt das HUD länger stehen: Es blendet erst ~2,1 s nach dem
    /// Herauswachsen aus (ohne Musik 2,73 s nach der Taste, mit Musik 2,95 s; sonst 1,63 s).
    static let hudFromOpenExtra = 1.1
    /// Leichtes Anschwellen unter dem Zeiger.
    static let bloom = Animation.spring(duration: 0.3, bounce: 0.25)
    static let bloomIn = Animation.spring(duration: 0.16, bounce: 0)
    /// Am Anschlag, solange die Taste gehalten wird: 5 pt herausschieben (~0,3 s), beim Loslassen zurück (~0,17 s).
    static let stretchOut = Animation.spring(duration: 0.41, bounce: 0)
    static let stretchBack = Animation.spring(duration: 0.24, bounce: 0)
    static let stretchAmount: CGFloat = 5
    /// Nach dem Loslassen am Anschlag bleibt das HUD kürzer stehen (~1,05 s statt ~1,5 s).
    static let limitHideShare = 0.7
    /// Das Loslassen kommt etwas verzögert an: Auch ein kurzer Druck dehnt so sichtbar (~3 pt).
    static let stretchReleaseLag = 0.04
    /// Hof: Die Unschärfe blendet beim Öffnen weich ein und beim Schließen zügig aus.
    static let haloIn = Animation.timingCurve(0.25, 1, 0.5, 1, duration: 0.5)
    static let haloOut = Animation.linear(duration: 0.22)

    // Inhalt: wird mit Unschärfe ein- und ausgeblendet, während er mit der Form mitwächst. Unschärfe und Deckkraft
    // laufen getrennt. Öffnen und Schließen mit Musik am 10.12.2026 an Richards Aufnahme
    // (60 Bilder/s) Bild für Bild mit genauen Zeitstempeln abgelesen:
    // Öffnen: Die kleine Anzeige verschwimmt sofort, bleibt aber ~0,06 s sichtbar und wandert mit der Form nach unten
    // und wächst mit; dann ist sie in ~0,03 s weg. Die große Ansicht kommt nach ~0,07 s unscharf dazu und ist nach
    // ~0,13 s scharf. (Vorher: kleines Cover scharf in einer leeren schwarzen Fläche, das sah komisch aus.)
    // Schließen: Die große Ansicht wird in ~0,1 s allmählich unscharf und schrumpft mit, bleibt dabei fast ganz
    // deckend und ist nach ~0,115 s weg. Die kleine Anzeige kommt nach ~0,11 s unscharf und ist nach ~0,25 s scharf.
    // Hier verwischt es schwächer als beim Herauswachsen (Inhalt bleibt als Schemen erkennbar); mit Radius 10
    // wurde er so dunkel, dass kurz eine leere schwarze Fläche zu sehen war.
    static let fadeInOpen = Fade(blur: .linear(duration: 0.07).delay(0.065), opacity: .easeOut(duration: 0.04).delay(0.06), radius: 7)
    static let fadeOutOpen = Fade(blur: .linear(duration: 0.1), opacity: .easeIn(duration: 0.12), radius: 7)
    /// Kompakte Anzeige, während die Notch aufklappt: verschwimmen, kurz sichtbar bleiben, dann weg
    static let fadeOutForOpen = Fade(blur: .linear(duration: 0.08), opacity: .linear(duration: 0.03).delay(0.055), radius: 6)
    /// Kompakte Anzeige nach dem Zuklappen: kommt gegen Ende der Bewegung, erst unscharf
    static let fadeInAfterClose = Fade(blur: .linear(duration: 0.14).delay(0.11), opacity: .easeOut(duration: 0.04).delay(0.11), radius: 6)
    static let fadeIn = Fade(.easeOut(duration: 0.2).delay(0.06))
    /// Lautstärke/Helligkeit: Der Inhalt bleibt länger unscharf und wird erst ~0,35 s nach dem
    /// Herauswachsen scharf (Nische war mit `fadeIn` nach ~0,25 s fertig). Gemessen am 10.12.2026.
    static let fadeInHUD = Fade(.easeOut(duration: 0.45).delay(0.12))
    static let fadeOut = Fade(.easeIn(duration: 0.12))
}

/// Ein- oder Ausblenden mit Unschärfe (BlurFade): eigene Animation für Unschärfe und für Deckkraft.
struct Fade {
    let blur: Animation
    let opacity: Animation
    /// Unschärfe im ausgeblendeten Zustand (pt)
    var radius: CGFloat = 10
    init(blur: Animation, opacity: Animation, radius: CGFloat = 10) { self.blur = blur; self.opacity = opacity; self.radius = radius }
    init(_ both: Animation) { blur = both; opacity = both }
    /// Im Tempo aus Allgemein → Animationen (die Stufe ändert nur die Geschwindigkeit)
    var imTempo: Fade {
        let f = Motion.faktor
        guard f != 1 else { return self }
        return Fade(blur: blur.speed(1 / f), opacity: opacity.speed(1 / f), radius: radius)
    }
}

@MainActor
final class NotchModel: ObservableObject {
    @Published private(set) var shown: Activity = .closed {
        didSet {
            if shown == .media || shown == .ai { compactKind = shown } else if shown == .aiDemo { compactKind = .ai }
            // Titelwechsel direkt nach der KI-Anzeige: Die Zeile gehört zur Musik (sonst fehlten Cover und Wellenform)
            else if shown == .track { compactKind = .media }
        }
    }
    @Published var hovering = false
    /// Wann zuletzt zugeklappt wurde: Die kompakte Anzeige blendet danach später ein (Motion.fadeInAfterClose)
    private(set) var zugeklapptUm = Date.distantPast
    /// Der Zeiger steht auf der Notch, sie öffnet aber nicht (nach dem Schließen, bis er sie einmal verlässt).
    /// Dann schwillt sie stärker an als kurz vor dem Öffnen.
    @Published var hoverStays = false
    @Published var hud: HUDState? {
        didSet { if let hud, !hudSwap { hudContent = hud } }
    }
    @Published var notice: Notice? {
        didSet { if let notice { noticeContent = notice } }
    }
    // Zuletzt gezeigter Inhalt je Anzeige. Er bleibt stehen, damit er beim Zurückziehen
    // mit der Form schrumpfen und ausblenden kann, statt sofort zu verschwinden.
    private(set) var hudContent: HUDState?
    private(set) var noticeContent: Notice?
    private(set) var alertContent: AgentAlert?
    private(set) var compactKind: Activity = .media
    private var hudSwap = false
    /// Zustand, dessen Rundungen (Ohren, Ecken) die Form trägt. Folgt `shown`; nur beim Öffnen läuft er mit
    /// eigenem Verlauf hinterher (siehe Motion.rounding).
    @Published private(set) var rounded: Activity = .closed
    /// Die Kurve der Titelwechsel-Anzeige gilt, bis wieder ganz geöffnet wird (so springt sie beim Zurückziehen nicht)
    @Published private(set) var peekCurve = false
    private var trackPeek = false
    private var trackPeekHide: DispatchWorkItem?
    private var noticeHide: DispatchWorkItem?
    /// Dehnen am Anschlag (pt): > 0 schiebt die rechte Kante heraus (Maximum), < 0 die linke (Minimum)
    @Published var stretch: CGFloat = 0
    private var limitHeld = false
    private var limitPresses = 0
    private var hudExpired = false
    private var releaseLater: DispatchWorkItem?
    /// Wie weit der Finger beim Wischen schon gezogen hat (0…1): Die Notch folgt ihm
    @Published var pull: CGFloat = 0
    /// Offen, beim Wischen nach unten/oben zur nächsten/vorigen Seite (−1…1): Die Notch dehnt sich
    /// etwas mit (nach unten länger, nach oben kürzer); gewechselt wird erst beim Loslassen.
    @Published var seitenZug: CGFloat = 0
    /// Offen nach oben wischen (0…1): Form und Inhalt werden mit dem Finger flacher (nur in der Höhe), der Inhalt
    /// unscharf und blasser;
    /// an der Schwelle schließt die Notch beim Loslassen, sonst federt er zurück (Richard 14.12.2026, nach dem
    /// Vorbild-Video `Desktop/Ki/Nische-Animation/video0312`)
    @Published var schliessZug: CGFloat = 0
    /// Ganz hochgewischt: so unscharf (pt) und so viel blasser wird der Inhalt
    static let schliessUnschaerfe: CGFloat = 10
    static let schliessBlass: Double = 0.55
    /// Erst gemessen (3,5 pt länger, 6,5 pt kürzer); Richard wollte es weiter dehnbar (09.12.2026):
    /// ganz gezogen bis 12 pt länger, nach oben bis 9 pt kürzer, Breite bleibt
    /// Nach oben wischen (`schliessZug`) drückt die Form dazu bis 22 pt flacher, Breite bleibt (gemessen am
    /// Vorbild: 344 → 300 px, also knapp 13 % der Höhe; Richard 14.12.2026)
    var seitenDelta: CGFloat {
        guard shown == .expanded else { return 0 }
        return (seitenZug == 0 ? 0 : seitenZug * (seitenZug > 0 ? 12 : 9)) - schliessZug * 22
    }
    /// Der Inhalt zieht sich mit (von oben aus gestreckt, gemessen am Video vom 09.12.2026)
    var seitenFaktor: CGFloat {
        let h = bodySize.height
        return h / max(1, h - seitenDelta)
    }
    @Published var notchSize = CGSize(width: 179, height: 32)
    @Published var hidden = false
    /// Bildschirm gesperrt (Sperrbildschirm.swift)
    /// Beim Sperren klappt eine offene Notch zu: Sonst bliebe sie die ganze Sperrzeit offen stehen (der Zeiger
    /// bewegt sich nicht mehr, also schließt sie nichts), mit Terminen, Chats und Steuerung auf dem Sperrbildschirm
    @Published var gesperrt = false { didSet { if gesperrt, wantsExpanded { setExpanded(false) } } }
    /// Mission Control ist offen
    @Published var inMissionControl = false
    /// Wirklich nichts zeigen: im Vollbild und beim Spielen auch keine KI-Anzeige, keinen Timer, keine Musik.
    /// Nur das Diktat bleibt sichtbar, damit man sieht, dass aufgenommen wird (Richard 08.12.2026).
    /// Dazu gehört die kurze Bestätigung „an die KI gesendet“ (App-Symbol und Papierflieger).
    /// Lautstärke und Helligkeit erscheinen auch im Vollbild und beim Spielen (Richard 09.12.2026), nur nicht
    /// auf dem Sperrbildschirm, wenn die Notch dort aus ist.
    var unsichtbar: Bool {
        inMissionControl || (hidden && shown != .dictation && !(shown == .notice && noticeContent?.app != nil)
                             && !(shown == .hud && !gesperrt))
    }

    let media: NowPlayingService
    let agents: AgentMonitor
    let calendar = CalendarService()
    private var wantsExpanded = false
    private var hudHide: DispatchWorkItem?
    private var pending: DispatchWorkItem?
    private var bag = Set<AnyCancellable>()

    init(media: NowPlayingService, agents: AgentMonitor) {
        self.media = media
        self.agents = agents
        media.objectWillChange.sink { [weak self] in self?.scheduleUpdate() }.store(in: &bag)
        agents.objectWillChange.sink { [weak self] in self?.scheduleUpdate() }.store(in: &bag)
        calendar.objectWillChange.sink { [weak self] in self?.scheduleUpdate() }.store(in: &bag)
        // Nur der Zustand zählt: Der Pegel ändert sich viele Male je Sekunde und geht die Form nichts an
        Diktat.shared.$zustand.removeDuplicates().sink { [weak self] _ in self?.scheduleUpdate() }.store(in: &bag)
        PluginHost.shared.objectWillChange.sink { [weak self] in self?.scheduleUpdate() }.store(in: &bag)
        NischeTimer.shared.objectWillChange.sink { [weak self] in self?.scheduleUpdate() }.store(in: &bag)
        Stoppuhr.shared.objectWillChange.sink { [weak self] in self?.scheduleUpdate() }.store(in: &bag)
        // Startet ein Timer (auch per Kurzbefehl oder Plugin), zeigt die gemeinsame Seite ihn statt der Stoppuhr
        NischeTimer.shared.$zustand.map { $0 != .aus }.removeDuplicates().dropFirst().filter { $0 }.sink { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.stoppuhrModus = false
                self.pomodoroModus = NischeTimer.shared.pomodoro != nil
            }
        }.store(in: &bag)
        // Nur, wenn sich ändert, was zu zeigen ist (nicht bei jedem Fortschritt)
        DownloadWaechter.shared.$kennung.removeDuplicates().sink { [weak self] _ in self?.scheduleUpdate() }.store(in: &bag)
        Ablage.shared.objectWillChange.sink { [weak self] in self?.scheduleUpdate() }.store(in: &bag)
        media.$trackChange.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.trackChanged() }
        }.store(in: &bag)
    }

    var expanded: Bool { shown == .expanded }

    var showsCompactMedia: Bool {
        guard Pref.bool(Pref.enableNowPlaying), let t = media.track else { return false }
        if Pref.bool(Pref.hideWhenSourceFront),
           NSWorkspace.shared.frontmostApplication?.bundleIdentifier == t.bundleID { return false }
        // Nach dem Pausieren bleibt die Anzeige noch die Ruhedauer lang stehen
        return t.playing || Date().timeIntervalSince(media.lastPlaying) < NotchModel.ruheDauer
    }
    var agentIndicator: AgentIndicator? { agents.indicator }


    /// Weggewischte Aktivitäten mit Kennung; jede kommt erst bei einer Änderung (neuer Titel, neuer Timer) wieder.
    /// Je Aktivität ein Eintrag: Mit nur einem Merker holte das Wegwischen der zweiten die erste zurück.
    private var dismissed: [Activity: String] = [:]

    private func identity(of a: Activity) -> String {
        switch a {
        case .media: return media.track?.identity ?? ""
        case .ai: return agents.working.map(\.id).joined()
        case .plugin: return PluginHost.shared.gezeigt?.id ?? ""
        case .peek: return agents.alert?.id ?? ""
        case .notice: return notice?.id.uuidString ?? ""
        // Ohne laufenden Timer leer: Sonst bliebe ein neuer Timer mit derselben Dauer weggewischt
        // Pomodoro: jede neue Phase (Pause, nächste Sitzung) zeigt sich wieder, auch wenn die vorige weggewischt war
        case .timer:
            let t = NischeTimer.shared
            guard t.aktiv else { return Stoppuhr.shared.laeuft ? "stoppuhr|\(Stoppuhr.shared.kennung)" : "" }
            if let p = t.pomodoro { return "\(t.dauer)|\(p.sitzung)|\(p.pause)" }
            return "\(t.dauer)"
        case .download: return DownloadWaechter.shared.eintraege.map(\.id.uuidString).joined()
        // Weggewischt bleibt die Anzeige weg, bis wieder etwas abgelegt wird oder eine Erweiterung startet
        case .ablage: return "\(Ablage.shared.objekte.last?.id.uuidString ?? "")|\(Ablage.shared.fortschritt.keys.sorted())"
        case .termin: return calendar.aktiv?.id ?? ""
        default: return ""
        }
    }

    func dismissCurrent() {
        dismissed[shown] = identity(of: shown)
        if shown == .peek { agents.dismissAlert() }
        if shown == .notice { notice = nil }
        if shown == .timerAlarm { NischeTimer.shared.klingelnBeenden() }
        if shown == .hud { hud = nil; releaseStretch() }
        Haptics.tap()
        update()
    }

    // MARK: Ausblenden per Rechtsklick (Richard 09.12.2026)

    /// Per Rechtsklick ausgeblendete Funktionen („media“, „timer“, „ai“, „plugin:<id>“): erscheinen nicht mehr klein
    /// in der Notch, bis man sie im selben Menü wieder einblendet (offen auf ihrer Seite). Gilt bis zum Beenden.
    @Published private(set) var ausgeblendet = Set<String>()

    /// Funktion, die das Rechtsklick-Menü gerade ein- oder ausblenden kann: offen die Seite, zu die kleine Anzeige
    var menuFunktion: String? {
        if expanded {
            switch aktuelleSeite {
            case .media: return "media"
            case .timer: return "timer"
            case .pomodoro: return "pomodoro"
            case .ai: return "ai"
            case .download: return "download"
            case .ablage: return "ablage"
            case .plugin(let id): return "plugin:" + id
            case .kalender: return "kalender"
            case .rest, .paar: return nil
            }
        }
        switch shown {
        case .media, .track: return "media"
        case .timer: return NischeTimer.shared.pomodoro != nil ? "pomodoro" : "timer"
        case .ai, .aiDemo: return "ai"
        case .download: return "download"
        case .ablage: return "ablage"
        case .termin: return "kalender"
        case .plugin, .pluginPeek: return PluginHost.shared.gezeigt.map { "plugin:" + $0.id }
        default: return nil
        }
    }

    func ausblendenUmschalten(_ id: String) {
        if ausgeblendet.contains(id) { ausgeblendet.remove(id) } else { ausgeblendet.insert(id) }
        Diagnose.notiz("notch", "\(id) \(ausgeblendet.contains(id) ? "ausgeblendet" : "eingeblendet")")
        Haptics.tap()
        update()
    }

    private func aus(_ id: String) -> Bool { ausgeblendet.contains(id) }
    private var pluginAus: Bool { PluginHost.shared.gezeigt.map { aus("plugin:" + $0.id) } ?? false }

    private func isDismissed(_ a: Activity) -> Bool {
        guard let d = dismissed[a] else { return false }
        return d == identity(of: a)
    }

    private var desired: Activity {
        // Diktat geht vor: Wer spricht, soll sehen, dass aufgenommen wird
        if Diktat.shared.aktiv { return .dictation }
        if wantsExpanded { return .expanded }
        if hud != nil { return .hud }
        // Abgelaufener Timer klingt wie ein Wecker: geht allem anderen vor, bis man ihn wegdrückt
        if Pref.bool(Pref.timerAn), NischeTimer.shared.klingelt { return .timerAlarm }
        if notice != nil { return .notice }
        // Einstellungen → KI-Status ist offen: die Anzeige als Vorschau zeigen, egal was sonst läuft; am Anfang
        // steht kurz „Demo“ darunter, wie die Zeile beim Titelwechsel (Richard 11.12.2026)
        if agents.vorschau, Pref.bool(Pref.aiEnabled) { return demoZeile ? .aiDemo : .ai }
        if agents.alert != nil && Pref.bool(Pref.aiEnabled) { return .peek }
        // Wird irgendwo eine Datei gezogen, zeigt die Notch sofort, dass man sie hier ablegen kann (Richard 12.12.2026)
        if Pref.bool(Pref.ablageAn), Ablage.shared.ziehen, !aus("ablage") { return .ablage }
        // Plugins: die Zeile darunter kommt sofort; die Anzeige selbst nach Musik und KI, außer sie hat Vorrang
        let plugins = PluginHost.shared
        if plugins.peek != nil, plugins.gezeigt != nil, !pluginAus { return .pluginPeek }
        if let g = plugins.gezeigt, plugins.vorrang(g.id), !isDismissed(.plugin), !pluginAus { return .plugin }
        // Downloads wie AirDrop beim iPhone: sofort zu sehen, auch vor Timer und Musik (Richard 10.12.2026)
        if Pref.bool(Pref.downloadsAn), DownloadWaechter.shared.zeigen, !isDismissed(.download), !aus("download") { return .download }
        // Ablage: eben abgelegt (kurz) oder eine Erweiterung arbeitet (z. B. ein Download aus einem Link)
        let ablage = Ablage.shared
        if Pref.bool(Pref.ablageAn), ablage.hinweis || ablage.laufend != nil, !isDismissed(.ablage), !aus("ablage") { return .ablage }
        // Ein laufender Timer geht der Musik vor: Er ist kurz und man will die Restzeit sehen
        if Pref.bool(Pref.timerAn), NischeTimer.shared.aktiv, !isDismissed(.timer),
           !aus(NischeTimer.shared.pomodoro != nil ? "pomodoro" : "timer") { return .timer }
        // Nur die Stoppuhr läuft: klein wie der Timer
        if Stoppuhr.an, Stoppuhr.shared.laeuft, !NischeTimer.shared.aktiv, !isDismissed(.timer), !aus("timer") { return .timer }
        // Termin bald oder gerade
        if Pref.bool(Pref.enableCalendar), calendar.aktiv != nil, !isDismissed(.termin), !aus("kalender") {
            if !showsCompactMedia || calendar.aktiv.map({ $0.start > Date() }) == true { return .termin }
        }
        if trackPeek, showsCompactMedia, !isDismissed(.media), !aus("media") { return .track }
        if showsCompactMedia, !isDismissed(.media), !aus("media") { return .media }
        // Nur solange eine KI arbeitet (Richard 07.12.2026). Fertig, Fehler und Fragen meldet einmal die kurze Meldung (.peek).
        if !agents.working.isEmpty, Pref.bool(Pref.aiEnabled), !isDismissed(.ai), !aus("ai") { return .ai }
        if plugins.gezeigt != nil, !isDismissed(.plugin), !pluginAus { return .plugin }
        // Auf Wunsch bleibt die Ablage klein stehen, solange etwas drin liegt und sonst nichts läuft
        if Pref.bool(Pref.ablageAn), Pref.bool(Pref.ablageDauerhaft), ablage.anzahl > 0, !isDismissed(.ablage), !aus("ablage") { return .ablage }
        return .closed
    }

    private var updateQueued = false
    private func scheduleUpdate() {
        guard !updateQueued else { return }
        updateQueued = true
        DispatchQueue.main.async { [weak self] in
            self?.updateQueued = false
            self?.update()
        }
    }

    /// Übergang: Zwischen zwei seitlichen Aktivitäten zieht sich die Notch erst zusammen.
    private var idleTimer: DispatchWorkItem?

    /// Eine Einstellung hat sich geändert: Schalter wie „Jetzt läuft“ oder „Timer“ sollen sofort wirken, nicht erst,
    /// wenn zufällig ein Dienst etwas meldet. Ein Regler, der nichts an der Anzeige ändert, kostet kein Neuzeichnen.
    func einstellungGeaendert() { if desired != shown { scheduleUpdate() } }

    func update() {
        objectWillChange.send()
        // Merker verwerfen, deren Aktivität geendet oder gewechselt hat (Timer abgelaufen, KI fertig, neuer Titel)
        if !dismissed.isEmpty { dismissed = dismissed.filter { identity(of: $0.key) == $0.value } }
        if let a = agents.alert { alertContent = a }
        if let t = media.track, !t.playing {
            idleTimer?.cancel()
            let left = NotchModel.ruheDauer - Date().timeIntervalSince(media.lastPlaying)
            if left > 0 {
                let w = DispatchWorkItem { [weak self] in self?.update() }
                idleTimer = w
                DispatchQueue.main.asyncAfter(deadline: .now() + left + 0.05, execute: w)
            }
        }
        let partner: KleinPartner = timerMitKI ? .ki : timerMitMusik ? .musik : .keiner
        if partner != kleinPartner {
            // Steht Timer oder Plugin, wächst oder schrumpft die Anzeige weich und der Inhalt blendet über
            if [.timer, .plugin, .termin, .download].contains(shown) { withAnimation(Motion.growMedia) { kleinPartner = partner } } else { kleinPartner = partner }
        }
        let target = desired
        // Das Diktat wartet nicht, bis sich die Notch für etwas anderes zusammengezogen hat
        if target == .dictation, shown != .dictation, let p = pending {
            p.cancel()
            pending = nil
            hudSwap = false
            if let hud { hudContent = hud }
        }
        guard target != shown, pending == nil else { return }
        let from = shown
        if from == .dictation || target == .dictation, from != .expanded, target != .expanded {
            // Das Diktat kommt und geht direkt: Die Form geht in einem Zug von der einen Anzeige in die andere über,
            // ohne sich dazwischen erst zusammenzuziehen (das kostete 0,3 s, bevor überhaupt etwas zu sehen war)
            move(to: target, target == .closed ? Motion.shrink : Motion.diktat)
            return
        }
        if target == .hud, from.isCompact {
            // Lautstärke oder Helligkeit kommt, während eine kleine Anzeige steht (Musik, KI …): Die Form geht
            // in einem Zug ins HUD über, statt sich erst zusammenzuziehen (Richard 12.12.2026, nach dem Vorbild:
            // Das Zusammenziehen kostete gut 0,3 s, bevor sich überhaupt etwas tat).
            move(to: target, Motion.grow)
            return
        }
        if from.isCompact || from == .peek, target.isCompact || target == .peek {
            contract(for: Motion.shrinkDuration)
            return
        }
        let anim: Animation
        switch target {
        case .expanded: anim = Motion.open
        case .closed: anim = from == .expanded ? Motion.close : Motion.shrink
        default: anim = from == .expanded ? Motion.close : from.isPeek ? Motion.close : growth(target)
        }
        move(to: target, anim)
    }

    /// Zustand wechseln und sich die Bewegung merken: Kommt gleich darauf der Zeiger dazu (Anschwellen), läuft
    /// das mit derselben Feder weiter, statt die Bewegung mit einer anderen zu überschreiben.
    private var motion: (animation: Animation, at: Date)?
    /// Höhe vor dem letzten Wechsel. Die Ruhehöhe für das Mitwachsen der Rundungen beim Überschwingen ist die
    /// größere von alter und neuer Höhe: Beim Schließen (hoch → flach) darf nichts mitwachsen.
    private var fromHeight: CGFloat = 0
    var restHeight: CGFloat { max(bodySize.height, fromHeight) }
    private func move(to a: Activity, _ animation: Animation) {
        motion = (animation, Date())
        Motion.hudTempo = a == .hud || shown == .hud
        fromHeight = bodySize.height
        let opening = a == .expanded && shown != .expanded
        if a.isPeek { peekCurve = true } else if a == .expanded { peekCurve = false }
        withAnimation(animation) {
            shown = a
            if !opening { rounded = a }
        }
        if opening {
            // Eigener Durchlauf: So führt SwiftUI die Rundungen mit ihrem Verlauf, die Fläche mit der Feder
            DispatchQueue.main.async { [weak self] in
                guard let self, self.shown == .expanded else { return }
                withAnimation(Motion.rounding) { self.rounded = .expanded }
            }
        }
    }

    /// Zeile „Demo“ unter der KI-Vorschau: nur kurz, wenn die Vorschau beginnt
    private var demoZeile = false
    private var demoWeg: DispatchWorkItem?

    /// Einstellungen → KI-Status geht auf oder zu: die KI-Anzeige als Vorschau zeigen. Beim Einschalten steht
    /// so lange wie beim Titelwechsel „Demo“ darunter, danach bleibt nur die Anzeige.
    ///
    /// Nie direkt im Seitenwechsel der Einstellungen umschalten (Richard 14.12.2026, Video in
    /// `Desktop/Ki/Nische-Animation/video0320`): Dort ruft SwiftUI `onDisappear` mitten im Aufbau des Fensters, und
    /// die Notch sprang ohne Bewegung von „Demo“ zurück. Darum erst danach. Eingeschaltet wird mit kurzer
    /// Verzögerung: Wer mit den Pfeiltasten nur über KI-Status hinweggeht, sieht kein kurzes Aufpoppen.
    func kiVorschau(_ an: Bool) {
        vorschauWechsel?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.vorschauSetzen(an) }
        vorschauWechsel = w
        DispatchQueue.main.asyncAfter(deadline: .now() + (an ? 0.25 : 0), execute: w)
    }
    private var vorschauWechsel: DispatchWorkItem?

    private func vorschauSetzen(_ an: Bool) {
        let war = agents.vorschau
        guard an != war else { return }
        agents.vorschau = an
        demoWeg?.cancel()
        if an {
            demoZeile = true
            let w = DispatchWorkItem { [weak self] in self?.demoZeile = false; self?.update() }
            demoWeg = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: w)
        } else {
            demoZeile = false
        }
        update()
    }

    /// Neuer Titel: die Musik-Anzeige nennt ihn kurz, wenn das eingeschaltet ist.
    func trackChanged() {
        guard Pref.bool(Pref.trackPeek), !wantsExpanded else { return }
        trackPeekHide?.cancel()
        trackPeek = true
        let w = DispatchWorkItem { [weak self] in self?.trackPeek = false; self?.update() }
        trackPeekHide = w
        let dauer = Pref.double(Pref.trackPeekDauer)
        DispatchQueue.main.asyncAfter(deadline: .now() + (dauer >= 1 ? dauer + 0.03 : Motion.trackStay), execute: w)
        update()
    }

    private func growth(_ a: Activity) -> Animation {
        switch a {
        case .expanded: Motion.open
        case .media, .ai, .dictation, .plugin: Motion.growMedia
        case .track, .pluginPeek, .aiDemo: Motion.trackGrow
        case .termin: Motion.growMedia
        default: Motion.grow
        }
    }

    /// In die Notch zurückziehen und danach mit dem dann gewünschten Inhalt wieder herauswachsen.
    private func contract(for delay: Double, with animation: Animation = Motion.shrink) {
        move(to: .closed, animation)
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pending = nil
            self.hudSwap = false
            if let hud = self.hud { self.hudContent = hud }
            let now = self.desired
            guard now != self.shown else { return }
            self.move(to: now, now == .closed ? Motion.shrink : self.growth(now))
        }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
    }

    /// Nur für die Bildprüfung: Zustand ohne Animation setzen
    func forceShown(_ a: Activity) {
        wantsExpanded = a == .expanded
        if a == .expanded { openSource = sourceForOpening() }
        if let al = agents.alert { alertContent = al }
        shown = a
        rounded = a
        peekCurve = a.isPeek
    }

    // MARK: Maße (Körper ohne Ohren)

    // Der Körper ist mit HUD 369 pt breit, mit Musik 259 pt (Umriss am 03.12.2026 angepasst)
    var hudWing: CGFloat { 92 }
    var mediaWing: CGFloat { 37 }
    /// So lange nach dem Pausieren bleibt die Musik zu sehen (fest, die Einstellung „Ruhedauer“ ist weg, 14.12.2026)
    static let ruheDauer: TimeInterval = 3
    /// Steht die KI als zweite Anzeige daneben: so breit, dass ihre eingestellte Anzeige passt (KISlotArt.partner)
    var kiPartnerWing: CGFloat { max(mediaWing, KISlot.breite(agents.partnerArt, agents) + 13) }
    /// Doppelanzeige: mit KI so breit wie ihre Anzeige braucht, mit Musik wie die Musik-Anzeige
    var partnerWing: CGFloat { kleinPartner == .ki ? kiPartnerWing : mediaWing }
    /// Musik klein: arbeitet zugleich eine KI, steht rechts ihre Anzeige
    var musikWing: CGFloat { kiDaneben ? kiPartnerWing : mediaWing }
    /// Plugin-Anzeige: so breit, wie der breitere Baustein braucht, zwischen der Musik-Anzeige und 110 pt
    var pluginWing: CGFloat {
        let g = PluginHost.shared.gezeigt, nm = PluginHost.nurMinuten(g?.id)
        let links = g?.aktivitaet.leading?.breite(nurMinuten: nm) ?? 0
        // Steht rechts KI oder Musik, zählt nur der linke Baustein
        let rechts = kleinPartner == .keiner ? g?.aktivitaet.trailing?.breite(nurMinuten: nm) ?? 0 : 0
        return max(partnerWing, min(110, max(links, rechts) + 13))
    }
    /// Timer: so breit, dass die Restzeit passt (mit Stunden etwas breiter)
    var timerWing: CGFloat {
        if kleinPartner != .keiner { return partnerWing }
        if !NischeTimer.shared.aktiv, Stoppuhr.shared.laeuft { return Stoppuhr.shared.zeit() >= 3600 ? 66 : 52 }
        // Nach dem angezeigten Text, nicht nach der Restzeit: beide runden auf, bei 59:59,5 steht schon
        // „1:00:00“ bzw. „1h 00m“, und im schmalen Flügel war die 1 abgeschnitten (Richard 17.12.2026)
        let t = NischeTimer.shared, anzeige = t.restText(klein: true)
        let lang = anzeige.contains("h") || anzeige.filter { $0 == ":" }.count > 1
        // Nur Minuten: „59m“ bzw. „1h 12m“ brauchen weniger Platz als „59:59“ bzw. „1:12:30“
        if t.nurMinuten { return lang ? 60 : 44 }
        return lang ? 66 : 52
    }
    enum KleinPartner { case keiner, ki, musik }
    /// Was klein rechts neben Timer-Uhr oder Plugin steht (KI-Punkte, Cover oder nichts). Gespeichert statt jedes
    /// Mal neu berechnet: So ändert es sich nur in `update()` und dort mit Bewegung. Vorher sprang die Notch in einem
    /// Bild von „nur Timer“ auf „Timer und Musik“ (Richard 14.12.2026, Video in `Desktop/Ki/Nische-Animation/video1234`).
    @Published private(set) var kleinPartner: KleinPartner = .keiner
    /// Timer und Musik zugleich (ohne arbeitende KI): klein links die Uhr, rechts das Cover (Richard 14.12.2026)
    var timerMitMusik: Bool { !timerMitKI && showsCompactMedia && !aus("media") }
    /// Timer und KI zugleich: klein links die Uhr des Timers, rechts die Punkte der KI (wie Musik und KI)
    var timerMitKI: Bool { kiDaneben }
    /// Eine KI arbeitet oder fragt und ist nicht ausgeblendet: Sie steht klein rechts neben Musik oder Timer
    var kiDaneben: Bool {
        guard let ai = agentIndicator, ai != .done else { return false }
        return !aus("ai")
    }
    /// Download: links Symbol, rechts Ring (so breit wie die Musik-Anzeige)
    /// Mit Restzeit (Einstellung, ab 2 Minuten): links der Ring, rechts „36m“ bzw. „1h 05m“, so breit wie beim Timer
    var downloadWing: CGFloat {
        if kleinPartner == .keiner, let t = DownloadWaechter.shared.kleinRest { return max(partnerWing, t.count > 3 ? 60 : 44) }
        return partnerWing
    }
    /// Ablage: links Vorschau, rechts Anzahl oder Ring (so breit wie die Musik-Anzeige)
    var ablageWing: CGFloat { mediaWing }
    /// Abgelaufener Timer: links „Timer“, rechts zwei runde Knöpfe
    static let timerAlarmWing: CGFloat = 84
    /// KI-Anzeige: so breit, dass der breitere der beiden gewählten Inhalte passt (mindestens wie die Musik-Anzeige)
    var aiWing: CGFloat {
        max(mediaWing, max(KISlot.breite(agents.links, agents), KISlot.breite(agents.rechts, agents)) + 13)
    }
    /// Termin: so breit, dass der breitere der beiden gewählten Inhalte passt (mindestens wie die Musik-Anzeige)
    var terminWing: CGFloat {
        guard let e = calendar.aktiv else { return mediaWing }
        // Doppelanzeige: nur die linke Seite zählt, rechts stehen Punkte oder Cover
        let inhalt = kleinPartner == .keiner ? max(TerminSlot.breite(.links, e), TerminSlot.breite(.rechts, e)) : TerminSlot.breite(.mitPartner, e)
        return max(partnerWing, min(118, inhalt + TerminSlot.rand + 7))
    }

    /// Größe einer Anzeige in Ruhe (ohne Zeiger, Dehnen, Ziehen). Für diese Breite ist ihr Inhalt gebaut.
    func restSize(_ a: Activity) -> CGSize {
        let n = notchSize
        switch a {
        case .closed: return n
        case .media: return CGSize(width: n.width + musikWing * 2, height: n.height)
        case .dictation: return CGSize(width: n.width + mediaWing * 2, height: n.height)
        case .ai: return CGSize(width: n.width + aiWing * 2, height: n.height)
        case .timer: return CGSize(width: n.width + timerWing * 2, height: n.height)
        case .timerAlarm: return CGSize(width: n.width + Self.timerAlarmWing * 2, height: n.height)
        case .download: return CGSize(width: n.width + downloadWing * 2, height: n.height)
        case .ablage: return CGSize(width: n.width + ablageWing * 2, height: n.height)
        case .termin: return CGSize(width: n.width + terminWing * 2, height: n.height)
        case .aiDemo: return CGSize(width: n.width + aiWing * 2 + 19, height: 73.5)
        // Gemessen: 278 × 73,5 pt
        case .track: return CGSize(width: n.width + mediaWing * 2 + 19, height: 73.5)
        case .plugin: return CGSize(width: n.width + pluginWing * 2, height: n.height)
        case .pluginPeek: return CGSize(width: n.width + pluginWing * 2 + 19, height: 73.5)
        // HUD 1 pt je Seite schmaler (12.12.2026 auf jeder Höhe 2 pt breiter als das Vorbild gemessen); der Inhalt
        // rückt dafür mit (HUDCompactView), steht also wie vorher
        case .hud: return CGSize(width: n.width + (hudWing - 1) * 2, height: n.height)
        case .peek: return CGSize(width: n.width + hudWing * 2, height: n.height)
        case .notice: return CGSize(width: n.width + (noticeContent?.wing ?? hudWing) * 2, height: n.height)
        case .expanded: return CGSize(width: 345, height: n.height + 143)
        }
    }

    var bodySize: CGSize {
        var s = restSize(shown)
        if shown == .hud { s.width += abs(stretch) }
        if hovering, shown != .expanded, shown != .peek, shown != .notice {
            // Gemessen: zu schwillt sie nur wenig an, mit Anzeige deutlich
            switch shown {
            case .closed: s.width += hoverStays ? 13 : 7.5; s.height += hoverStays ? 4 : 3
            case .hud: s.width += 27.5; s.height += 4.5
            default: s.width += 12.75; s.height += 4
            }
        }
        s.height += seitenDelta
        if pull != 0 {
            // Zu: nach unten ziehen macht sie größer. Offen: nach oben ziehen staucht sie etwas.
            s.width += 16 * pull; s.height += 14 * pull
        }
        return s
    }

    /// Breite, mit der der Inhalt mitwächst: die der Form, aber ohne das Dehnen am Anschlag (dort rückt
    /// nur ein Teil des Inhalts, siehe HUDCompactView).
    var contentWidth: CGFloat { bodySize.width - (shown == .hud ? abs(stretch) : 0) }

    /// Breite der Ohren oben
    var ear: CGFloat {
        switch rounded {
        case .closed: hovering ? 7 : 5.63
        case .expanded: openIdle ? 18.5 : 22
        case .track, .pluginPeek, .aiDemo: 11.3
        default: hovering ? 10.3 : 9.1
        }
    }

    /// Ausdehnung der unteren Ecke
    var corner: CGFloat {
        // Alle Werte aus gemessenen Umrissen (zu, kompakt, HUD, HUD unter dem Zeiger), zusammen mit der Kurve in NotchShape
        switch rounded {
        case .closed: hovering ? 14.6 : 14.1
        case .expanded: openIdle ? 39.7 : 41.5
        case .track, .pluginPeek, .aiDemo: 25.7
        default: hovering ? 16.6 : 16.1
        }
    }

    /// 1 = Kurven der geöffneten Form (siehe NotchShape)
    var openness: CGFloat { rounded == .expanded || rounded.isPeek ? 1 : 0 }

    /// Beim Öffnen festgehalten: Es läuft keine Musik und lief auch eben keine. Dann gibt es eine ruhigere
    /// Fassung der geöffneten Ansicht (etwas kleinere Ohren und Ecken, Cover klein, aber nicht abgedunkelt).
    @Published private(set) var openIdle = false

    /// Läuft Musik oder lief sie bis eben (innerhalb der Ruhedauer)?
    var mediaLive: Bool {
        guard let t = media.track else { return false }
        return t.playing || Date().timeIntervalSince(media.lastPlaying) < NotchModel.ruheDauer
    }

    var shapeSize: CGSize { CGSize(width: bodySize.width + ear * 2, height: bodySize.height) }

    /// Am Anschlag wächst nur eine Seite: die Mitte der Form rückt um die halbe Dehnung mit.
    var shift: CGFloat { shown == .hud ? stretch / 2 : 0 }

    // MARK: Aktionen

    func showHUD(_ s: HUDState, atLimit: Bool) {
        let visible = shown == .hud && pending == nil
        // Anderes HUD, während eines zu sehen ist (Helligkeit → Ton): ganz zusammenziehen
        // und mit dem neuen Inhalt wieder herauswachsen, statt den Inhalt hart zu tauschen.
        let swap = visible && hudContent.map { $0.kind != s.kind } == true
        if swap { hudSwap = true }
        hud = s
        hideHUD(after: duration(s.kind))
        if wantsExpanded {
            // Geöffnet: Die Form zieht sich zusammen und das HUD übernimmt. Sie bleibt danach zu, auch wenn der
            // Zeiger noch darauf steht. Direkt von groß zum HUD, auch wenn Musik läuft, ohne dazwischen
            // kurz die kleine Musik-Anzeige zu zeigen (Richard 07.12.2026).
            if let id = Funktionen.id(aktuelleSeite) { Funktionen.benutzt(id) }
            erzwungen = nil
            wantsExpanded = false
            releaseStretch()
            hideHUD(after: duration(s.kind) + Motion.hudFromOpenExtra)
            contract(for: Motion.closeForHUD, with: Motion.close)
        } else if swap {
            releaseStretch()
            contract(for: Motion.shrinkDuration)
        } else {
            update()
        }

        // Am Anschlag schiebt sich die Form ein Stück heraus, solange die Taste gehalten wird, und gleitet
        // beim Loslassen zurück (hudKeyReleased). Nur wenn das HUD schon steht: Der Druck, der es erst
        // hervorholt, dehnt noch nicht. Am Anschlag bleibt das HUD außerdem kürzer stehen.
        limitHeld = atLimit
        hudExpired = false
        releaseLater?.cancel()
        limitPresses = atLimit ? limitPresses + 1 : 0
        if atLimit {
            // Der erste Druck am Anschlag zählt noch wie ein normaler, ab dem zweiten (auch Wiederholungen beim
            // Halten) bleibt das HUD kürzer stehen (gemessen: ~1,05 s statt ~1,5 s).
            if limitPresses > 1 { hideHUD(after: duration(s.kind) * Motion.limitHideShare) }
            if visible, !swap {
                let side: CGFloat = (s.muted ? 0 : s.level) >= 0.5 ? 1 : -1
                if stretch != Motion.stretchAmount * side {
                    withAnimation(Motion.stretchOut) { stretch = Motion.stretchAmount * side }
                }
            }
        } else {
            releaseStretch()
        }
    }

    /// Lautstärke- oder Helligkeitstaste losgelassen.
    func hudKeyReleased(atLimit: Bool) {
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.limitHeld = false
            self.releaseStretch()
            // War die Zeit schon abgelaufen, während die Taste noch gehalten wurde: jetzt erst zählen
            if self.hudExpired, let h = self.hud {
                self.hudExpired = false
                self.hideHUD(after: self.duration(h.kind) * Motion.limitHideShare)
            }
        }
        releaseLater = w
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.stretchReleaseLag, execute: w)
    }

    private func duration(_ kind: HUDKind) -> Double {
        Pref.double(kind == .volume ? Pref.volumeDuration : Pref.brightnessDuration)
    }

    private func hideHUD(after seconds: Double) {
        hudHide?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            // Solange die Taste am Anschlag gehalten wird, bleibt das HUD stehen
            if self.limitHeld { self.hudExpired = true; return }
            self.limitPresses = 0
            self.hud = nil
            self.releaseStretch()
            self.update()
        }
        hudHide = w
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.35, seconds), execute: w)
    }

    private func releaseStretch() {
        guard stretch != 0 else { return }
        withAnimation(Motion.stretchBack) { stretch = 0 }
    }

    /// Etwas zum Zeigen da? Ohne Inhalt bleibt die Notch zu, statt eine leere Fläche zu öffnen.
    var hasExpandedContent: Bool {
        !seiten.isEmpty || PluginHost.shared.gezeigt?.aktivitaet.expanded != nil
    }

    func showNotice(_ n: Notice, duration: Double) {
        notice = n
        noticeHide?.cancel()
        let w = DispatchWorkItem { [weak self] in
            self?.notice = nil; self?.update()
            Sperrbildschirm.shared.nachMitteilung()
        }
        noticeHide = w
        DispatchQueue.main.asyncAfter(deadline: .now() + max(1, duration), execute: w)
        update()
    }

    /// Was die geöffnete Notch zeigt. Beim Öffnen festgelegt: das, was gerade kompakt zu sehen war.
    enum OpenSource: Hashable { case media, ai, plugin(String), kalender, timer, pomodoro, download, ablage, rest
        /// Geteilte Seite: die zwei laufenden Funktionen aus `paar` nebeneinander
        case paar }
    /// Während auf dem Timer-Lineal gezogen wird: Notch nicht schließen, auch wenn der Zeiger sie verlässt
    var festhalten = false
    @Published private(set) var openSource = OpenSource.rest {
        didSet {
            if openSource == .pomodoro { pomodoroModus = true; stoppuhrModus = false } else if openSource == .timer { pomodoroModus = false }
        }
    }
    /// Timer und Pomodoro teilen sich eine Seite (Richard 17.12.2026, sie „doppelten sich“): Ein runder Knopf neben
    /// dem Timer wechselt zum Pomodoro und wieder zurück. Gemerkt wird, was zuletzt gezeigt war.
    @Published private(set) var pomodoroModus = UserDefaults.standard.bool(forKey: "timerSeitePomodoro") {
        didSet { UserDefaults.standard.set(pomodoroModus, forKey: "timerSeitePomodoro") }
    }
    /// Stoppuhr statt Timer auf der gemeinsamen Seite (Knopf neben dem Timer)
    @Published private(set) var stoppuhrModus = UserDefaults.standard.bool(forKey: "timerSeiteStoppuhr") {
        didSet { UserDefaults.standard.set(stoppuhrModus, forKey: "timerSeiteStoppuhr") }
    }
    /// Stoppuhr eingeschaltet und die Timer-Seite da?
    var stoppuhrMoeglich: Bool { moeglich(.timer) && Pref.bool(Pref.stoppuhrAn) && !aus("timer") && Funktionen.an("timer") }

    /// Per Taste gewählt: S zeigt die Stoppuhr, T den Timer (P den Pomodoro über `openSource`)
    private func uhrWaehlen(_ id: String) {
        if id == "stoppuhr", stoppuhrMoeglich { stoppuhrModus = true; pomodoroModus = false }
        else if id == "timer" { stoppuhrModus = false }
    }

    /// Knopf mit der Stoppuhr: zu ihr wechseln; ist sie schon da (orange), zurück zum Timer
    func stoppuhrWechseln() {
        guard stoppuhrMoeglich else { return }
        let aufSeite = [.timer, .pomodoro].contains(aktuelleSeite) || [.timer, .pomodoro].contains(openSource)
        withAnimation(.spring(duration: 0.35, bounce: 0.1)) {
            pomodoroModus = false
            if aufSeite { openSource = .timer }
            stoppuhrModus.toggle()
        }
        Haptics.tap()
    }

    /// Gibt es beide (Pomodoro eingeschaltet, keins auf „Aus“)? Nur dann steht der Knopf da.
    var timerUndPomodoro: Bool { moeglich(.timer) && moeglich(.pomodoro) && !aus("timer") && !aus("pomodoro") && Funktionen.an("timer") && Funktionen.an("pomodoro") }

    /// Knopf neben dem Timer: zwischen Timer und Pomodoro wechseln (dieselbe Seite, ohne Wischen)
    func timerModusWechseln() {
        guard timerUndPomodoro else { return }
        // Von der Stoppuhr aus führt der Pomodoro-Knopf zum Pomodoro
        let ziel: OpenSource = pomodoroModus && !stoppuhrModus ? .timer : .pomodoro
        withAnimation(.spring(duration: 0.35, bounce: 0.1)) {
            stoppuhrModus = false
            pomodoroModus = ziel == .pomodoro
            if [.timer, .pomodoro].contains(aktuelleSeite) || [.timer, .pomodoro].contains(openSource) { openSource = ziel }
        }
        Haptics.tap()
    }
    /// Richtung des letzten Seitenwechsels (1 = weiter, −1 = zurück), für die Schiebe-Animation
    @Published private(set) var seitenRichtung = 1

    /// Per Taste geöffnete Funktion: bleibt als Seite da, bis die Notch zugeht (auch wenn sie „Wenn aktiv“ ist)
    @Published private(set) var erzwungen: OpenSource?

    /// Alle Funktionen, zwischen denen man in der geöffneten Notch wechseln kann (Wischen mit zwei Fingern, Tab).
    /// Reihenfolge und „Immer / Wenn aktiv / Aus“ stellt man unter Einstellungen → Funktionen ein. Laufen zwei
    /// Funktionen gerade (siehe `paar`), steht vor ihnen eine geteilte Seite; jede ist trotzdem auch einzeln groß
    /// erreichbar (Richard 13.12.2026).
    var seiten: [OpenSource] {
        var s = einzelSeiten()
        if let p = paar, let i = [p.links, p.rechts].compactMap({ s.firstIndex(of: $0) }).min() { s.insert(.paar, at: i) }
        // Zuerst die Funktion, mit der die Notch aufging (was klein zu sehen war), danach die eigene Reihenfolge
        // (Richard 14.12.2026). Vorher stand sie an ihrem Platz in der Liste, und nach unten ging es von dort weiter.
        if let a = seitenAnker, let i = s.firstIndex(of: a), i > 0 { s.insert(s.remove(at: i), at: 0) }
        // Liegt etwas in der Ablage, ist sie nur einen Schritt entfernt (Richard 12.12.2026): direkt nach der Seite,
        // mit der die Notch aufging, also einmal Tab oder einmal nach unten wischen
        if Ablage.shared.anzahl > 0, s.count > 2, let i = s.firstIndex(of: .ablage) {
            s.remove(at: i)
            let anker = seitenAnker.flatMap { a -> Int? in a == .ablage ? nil : s.firstIndex(of: a) } ?? 0
            s.insert(.ablage, at: min(s.count, anker + 1))
        }
        return s
    }

    /// Die zwei Funktionen, die sich eine Seite teilen. Es gibt sie nur, wenn die kleine Anzeige beim Öffnen beide
    /// zeigte (Richard 14.12.2026: „Es muss sich immer das öffnen, was angezeigt wird“). Zeigte sie nur eine
    /// Funktion, öffnet nur diese, ohne geteilte Seite. Die Seiten liegen wie klein: Musik und KI zugleich zeigen
    /// links das Cover und rechts die Punkte; Timer, Kalender, Downloads und Plugins links sich, rechts KI oder Musik.
    /// Hört eine der beiden auf (Musik pausiert, KI fertig), verschwindet die geteilte Seite.
    var paar: (links: OpenSource, rechts: OpenSource)? {
        guard Pref.bool(Pref.zweiNebeneinander), let p = oeffnungsPaar,
              laeuftGerade(p.links), laeuftGerade(p.rechts) else { return nil }
        return p
    }
    /// Beim Öffnen festgehalten: das Paar der kleinen Anzeige (nil, wenn sie nur eine Funktion zeigte)
    private var oeffnungsPaar: (links: OpenSource, rechts: OpenSource)?

    /// Welches Paar zeigt die kleine Anzeige gerade? Genau dieselben Bedingungen wie in den kleinen Ansichten.
    private func paarInKlein() -> (links: OpenSource, rechts: OpenSource)? {
        guard Pref.bool(Pref.zweiNebeneinander) else { return nil }
        switch shown {
        case .timer, .termin, .download, .plugin:
            guard kleinPartner != .keiner else { return nil }
            let q = sourceForOpening()
            guard q != .rest, q != .ai, q != .media else { return nil }
            return (q, kleinPartner == .ki ? .ai : .media)
        case .media, .track:
            // Musik und KI zugleich: links das Cover, rechts die Punkte (CompactView)
            guard let ai = agentIndicator, ai != .done, !aus("ai"), Pref.bool(Pref.aiEnabled) else { return nil }
            return (.media, .ai)
        default:
            return nil
        }
    }

    /// Liefert NotchController: Wo steht der Zeiger waagerecht in der (kleinen) Notch? 0 = linker Rand, 1 = rechter
    /// Rand; nil, wenn er nicht über ihr steht
    static var zeigerAnteil: (() -> CGFloat?)?

    /// Dritteln (Richard 14.12.2026): Von links geöffnet die linke Funktion groß, von rechts die rechte, aus der
    /// Mitte die geteilte Seite. „Links und rechts“ teilt nur in zwei Hälften, „Geteilt“ zeigt immer beide.
    private func gedrittelt(_ p: (links: OpenSource, rechts: OpenSource)) -> OpenSource {
        let modus = Pref.string(Pref.oeffnenDritteln)
        if modus == "geteilt" { return .paar }
        guard let x = Self.zeigerAnteil?() else { return modus == "seiten" ? openSource : .paar }
        if modus == "seiten" { return x < 0.5 ? p.links : p.rechts }
        return x < 1.0 / 3 ? p.links : x > 2.0 / 3 ? p.rechts : .paar
    }


    /// Zeigt diese Funktion gerade etwas Lebendiges (das, was auch klein in der Notch stünde)?
    private func laeuftGerade(_ q: OpenSource) -> Bool {
        switch q {
        case .media: mediaLive && !aus("media")
        case .ai: !agents.working.isEmpty && Pref.bool(Pref.aiEnabled) && !aus("ai")
        case .timer, .pomodoro: funktionAktiv(q) && !aus(q == .timer ? "timer" : "pomodoro")
        case .download: DownloadWaechter.shared.zeigen && !aus("download")
        case .kalender: calendar.aktiv != nil && !aus("kalender")
        case .plugin(let id): funktionAktiv(q) && !aus("plugin:" + id)
        case .ablage, .rest, .paar: false
        }
    }

    private func einzelSeiten() -> [OpenSource] {
        var s: [OpenSource] = []
        let liste = Funktionen.geordnet()
        for e in liste where e.modus != .aus {
            guard let q = Funktionen.quelle(e.id), moeglich(q) else { continue }
            // Stoppuhr und Timer teilen sich eine Seite: nur einmal
            if (e.modus == .immer || funktionAktiv(q) || q == erzwungen), !s.contains(q) { s.append(q) }
        }
        // Timer und Pomodoro: nur eine Seite, an der Stelle der ersten; welche, wählt der Knopf neben dem Timer
        if timerUndPomodoro, let i = s.firstIndex(where: { $0 == .timer || $0 == .pomodoro }) {
            s.removeAll { $0 == .timer || $0 == .pomodoro }
            s.insert(pomodoroModus && !stoppuhrModus ? .pomodoro : .timer, at: min(i, s.count))
        }
        // Aktivitäten von außen (extern.<id>) stehen nicht in der Liste: zeigen, solange sie laufen
        for k in PluginHost.shared.aktivitaeten.filter({ $0.value.expanded != nil }).keys.sorted()
        where !liste.contains(where: { $0.id == "plugin:" + k }) {
            s.append(.plugin(k))
        }
        return s
    }

    /// Seite, mit der die Notch zuletzt aufging: steht vorn, die Ablage direkt danach (siehe `seiten`)
    private var seitenAnker: OpenSource?

    /// Es wird etwas zur Notch gezogen: aufklappen und die Ablage zeigen
    func ablageOeffnen() {
        guard moeglich(.ablage), !gesperrt else { return }
        let vorher = expanded ? seiten.firstIndex(of: aktuelleSeite) : nil
        erzwungen = .ablage
        if !expanded { setExpanded(true) }
        guard wantsExpanded, openSource != .ablage else { return }
        if let v = vorher, let n = seiten.firstIndex(of: .ablage) { seitenRichtung = n >= v ? 1 : -1 }
        if vorher == nil { openSource = .ablage; seitenAnker = .ablage; return }
        withAnimation(.spring(duration: 0.38, bounce: 0.12)) { openSource = .ablage }
    }

    /// Ist die Funktion eingeschaltet (eigene Einstellungsseite, Kalenderzugriff)?
    func moeglich(_ q: OpenSource) -> Bool {
        switch q {
        case .media: Pref.bool(Pref.enableNowPlaying)
        case .kalender: Pref.bool(Pref.enableCalendar) && calendar.authorized
        case .timer: Pref.bool(Pref.timerAn)
        case .pomodoro: Pref.bool(Pref.timerAn) && Pref.bool(Pref.pomodoroAn)
        case .download: Pref.bool(Pref.downloadsAn)
        case .ablage: Pref.bool(Pref.ablageAn)
        case .ai, .plugin: true
        case .rest: false
        case .paar: paar != nil
        }
    }

    /// Läuft gerade etwas (für „Wenn aktiv“)?
    func funktionAktiv(_ q: OpenSource) -> Bool {
        switch q {
        case .media: media.track != nil
        case .ai: !agents.relevant.isEmpty
        case .kalender: !calendar.today.isEmpty || !calendar.tomorrow.isEmpty
        case .timer: (NischeTimer.shared.aktiv && NischeTimer.shared.pomodoro == nil) || (Stoppuhr.an && Stoppuhr.shared.laeuft)
        case .pomodoro: NischeTimer.shared.aktiv && NischeTimer.shared.pomodoro != nil
        case .download: !DownloadWaechter.shared.eintraege.isEmpty
        case .ablage: Ablage.shared.anzahl > 0 || Ablage.shared.ziehen || Ablage.shared.laufend != nil
        case .plugin(let id): PluginHost.shared.aktivitaeten[id]?.expanded != nil
        case .rest: false
        case .paar: paar != nil
        }
    }

    /// Was die geöffnete Notch gerade zeigt. Fällt das Gewählte weg (Chats erledigt, Musik beendet), kommt das Nächste.
    var aktuelleSeite: OpenSource {
        let da = seiten
        if da.contains(openSource) { return openSource }
        // Die geteilte Seite ist weg (Musik pausiert, KI fertig): die Funktion, die noch läuft
        if openSource == .paar, let a = da.first(where: laeuftGerade) { return a }
        // Läuft Musik, kommt Musik – unabhängig von der eigenen Reihenfolge (Richard 09.12.2026)
        if mediaLive, da.contains(.media) { return .media }
        if let a = da.first(where: funktionAktiv) { return a }
        if da.contains(.kalender) { return .kalender }
        return da.first ?? .rest
    }

    /// Taste über der Notch (Einstellungen → Funktionen): Notch öffnen und genau diese Funktion zeigen
    func zeigeFunktion(_ id: String) {
        guard let q = Funktionen.quelle(id), moeglich(q) else { return }
        uhrWaehlen(id)
        let vorher = expanded ? seiten.firstIndex(of: aktuelleSeite) : nil
        erzwungen = q
        if !expanded {
            setExpanded(true)
            // Per Taste geöffnet: diese Funktion steht vorn, danach die eigene Reihenfolge
            if expanded { seitenAnker = q }
        }
        guard expanded else { return }
        if let v = vorher, let n = seiten.firstIndex(of: q) { seitenRichtung = n >= v ? 1 : -1 }
        DispatchQueue.main.async { [weak self] in
            // Per Taste gewählt: diese Funktion groß, auch wenn sie sich sonst eine Seite teilt
            withAnimation(.spring(duration: 0.38, bounce: 0.12)) { self?.openSource = q }
        }
        Haptics.tap()
    }

    /// Öffnen per Zeiger oder Klick. Ist dabei ⌘ oder ⌥ gedrückt, öffnet die dafür eingestellte Funktion
    /// (Einstellungen → Funktionen → Mit gedrückter Taste öffnen, Richard 17.12.2026: z. B. ⌘ öffnet die Ablage).
    func oeffnen(mit flags: NSEvent.ModifierFlags) {
        guard !expanded else { return }
        guard let id = Funktionen.mitTaste(flags), let q = Funktionen.quelle(id), moeglich(q), Funktionen.an(id) else {
            setExpanded(true); return
        }
        uhrWaehlen(id)
        erzwungen = q
        setExpanded(true)
        guard expanded else { erzwungen = nil; return }
        openSource = q
        seitenAnker = q
    }

    /// Klick auf eine Hälfte einer geteilten Seite: zur Seite dieser Funktion (groß)
    func zeigeVoll(_ q: OpenSource) {
        guard expanded, seiten.contains(q) else { return }
        let da = seiten
        if let v = da.firstIndex(of: aktuelleSeite), let n = da.firstIndex(of: q) { seitenRichtung = n >= v ? 1 : -1 }
        withAnimation(.spring(duration: 0.38, bounce: 0.12)) { openSource = q }
        Haptics.tap()
    }

    /// Zur nächsten (1) oder vorigen (−1) Funktion. false, wenn es nichts zu wechseln gibt.
    @discardableResult
    func blaettern(_ richtung: Int) -> Bool {
        guard expanded else { return false }
        let da = seiten
        guard da.count > 1 else { return false }
        let i = da.firstIndex(of: aktuelleSeite) ?? (richtung > 0 ? -1 : 0)
        let ziel = da[(i + richtung + da.count) % da.count]
        seitenRichtung = richtung
        Probe.log("Seite: \(ziel)")
        // Erst die Richtung zeichnen lassen, dann wechseln: so schiebt die alte Seite in die richtige Richtung hinaus.
        // Vertikal: kurzes Überblenden mit Unschärfe (gemessen gut 0,2 s)
        let vertikal = Pref.string(Pref.seitenWechsel) != "horizontal"
        DispatchQueue.main.async { [weak self] in
            withAnimation(vertikal ? .easeOut(duration: 0.24) : .spring(duration: 0.38, bounce: 0.12)) {
                self?.openSource = ziel
            }
        }
        Haptics.tap()
        return true
    }

    private func sourceForOpening() -> OpenSource {
        switch shown {
        case .media, .track: return .media
        // Ein laufender (bzw. eben fertiger) Pomodoro öffnet seine eigene Seite
        case .timer, .timerAlarm:
            let t = NischeTimer.shared
            let pomodoro = shown == .timer ? t.pomodoro != nil : t.letzterPomodoro != nil
            return pomodoro && moeglich(.pomodoro) ? .pomodoro : .timer
        case .download: return .download
        case .ablage: return moeglich(.ablage) ? .ablage : .rest
        case .termin: return moeglich(.kalender) ? .kalender : .rest
        case .ai, .peek, .aiDemo: return agents.relevant.isEmpty ? .rest : .ai
        case .plugin, .pluginPeek:
            if let g = PluginHost.shared.gezeigt, g.aktivitaet.expanded != nil { return .plugin(g.id) }
            fallthrough
        default:
            // Nichts Passendes zu sehen: Musik nur, wenn sie läuft oder eben lief, sonst die KI-Chats, sonst ein Plugin
            if Pref.bool(Pref.enableNowPlaying), media.track != nil, mediaLive || agents.relevant.isEmpty { return .media }
            if !agents.relevant.isEmpty { return .ai }
            if let g = PluginHost.shared.gezeigt, g.aktivitaet.expanded != nil { return .plugin(g.id) }
            return .rest
        }
    }

    func setExpanded(_ on: Bool) {
        // Gesperrt nie aufklappen: sonst sähe man Termine, Chats und Steuerung ohne Entsperren (Fehleranalyse 09.12.2026)
        guard on != wantsExpanded, !on || (hasExpandedContent && !gesperrt) else { return }
        if on {
            schliessZug = 0
            oeffnungsPaar = paarInKlein()
            // Läuft ein Timer, zeigt die gemeinsame Seite ihn (Timer oder Pomodoro)
            // (Nicht, wenn per Taste S, T oder P gewählt: dann gilt die Taste)
            let t = NischeTimer.shared
            let perTaste = erzwungen == .timer || erzwungen == .pomodoro
            if perTaste {}
            else if t.aktiv { pomodoroModus = t.pomodoro != nil; stoppuhrModus = false }
            else if Stoppuhr.shared.laeuft, stoppuhrMoeglich { stoppuhrModus = true; pomodoroModus = false }
            openSource = sourceForOpening()
            // Zeigte die kleine Anzeige zwei Funktionen: je nachdem, wo man öffnet, die linke, die rechte oder die
            // geteilte Seite (Allgemein → Bei zwei Funktionen zugleich). Zeigte sie eine, öffnet genau diese.
            if let p = paar { openSource = gedrittelt(p) }
            // Per ⌘/⌥ oder Taste gewählt: gleich diese Seite, noch bevor die Notch aufgeht. Vorher kam sie erst danach,
            // die Notch wuchs zur falschen Seite und sprang dann um – das ruckelte (Richard 17.12.2026, Video)
            if let e = erzwungen { openSource = e }
            seitenAnker = openSource
        } else {
            // „Zuletzt benutzt“: was zuletzt offen war, steht beim nächsten Mal vorn
            if expanded, let id = Funktionen.id(aktuelleSeite) { Funktionen.benutzt(id) }
            erzwungen = nil
        }
        if !on, wantsExpanded { zugeklapptUm = Date() }
        wantsExpanded = on
        if on {
            openIdle = !mediaLive
            agents.dismissAlert()
            Haptics.tap()
        }
        pending?.cancel(); pending = nil
        hudSwap = false
        update()
    }

    func setHovering(_ on: Bool, stays: Bool = false) {
        guard on != hovering || (on && stays != hoverStays) else { return }
        // Die Form springt dem Zeiger zügig entgegen (+8 pt in ~0,08 s) und federt beim Verlassen zurück
        let running = motion.flatMap { Date().timeIntervalSince($0.at) < 0.3 ? $0.animation : nil }
        withAnimation(running ?? (on && !hovering ? Motion.bloomIn : Motion.bloom)) {
            hovering = on
            hoverStays = on && stays
        }
    }
}

/// Notch-Form: oben nach außen auslaufende Ohren, unten fließende Ecken (an gemessene Umrisse angepasst).
///
/// `open` (0…1) blendet von der Kurve der geschlossenen und kompakten Form zur Kurve der geöffneten. Die erste
/// ist eine gemeinsame Anpassung an vier gemessene Umrisse (zu, Musik, HUD, HUD unter dem Zeiger; Abweichung
/// unter 0,5 pt): weich auslaufende Ohren, die Ecke beginnt früh und läuft flach aus. Von der geöffneten hat
/// es zwei, beide am 03.12.2026 an gemessene Umrisse angepasst (Abweichung danach unter 0,3 pt):
/// läuft Musik oder lief sie eben noch, sind Ohren und Ecken etwas größer als im Ruhezustand (`idle`).
struct NotchShape: Shape {
    var ear: CGFloat
    var corner: CGFloat
    var open: CGFloat = 0
    var idle = false
    /// Kurve der Titelwechsel-Anzeige statt der geöffneten
    var peek = false

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(ear, corner), open) }
        set { ear = newValue.first.first; corner = newValue.first.second; open = newValue.second }
    }

    /// Kurvenwerte: Breite des Ohrs (Anteil der Höhe), seine zwei Stützpunkte, dann dasselbe für die Ecke
    private typealias Curve = (earWidth: CGFloat, ear1: CGFloat, ear2: CGFloat, cornerWidth: CGFloat, corner1: CGFloat, corner2: CGFloat)
    private static let closed: Curve = (0.83, 0.176, 0.082, 0.854, 0.597, 0.012)
    private static let live: Curve = (0.934, 0.361, 0.179, 0.989, 0.385, 0.287)
    private static let rest: Curve = (0.868, 0.155, 0.105, 0.981, 0.259, 0.426)
    private static let peekCurve: Curve = (0.818, 0.534, 0.23, 0.982, 0.084, 0.596)

    /// Faktor für Ohr und Ecke, solange die Form über ihre Ruhehöhe hinausschwingt
    static func overshoot(height: CGFloat, rest: CGFloat) -> CGFloat {
        rest > 0 ? max(1, height / rest) : 1
    }

    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        let o = max(0, min(1, open))
        let a = Self.closed, b = peek ? Self.peekCurve : idle ? Self.rest : Self.live
        func mix(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * o }
        // Ohr: t hoch, tw breit; der Körper beginnt immer bei x = t
        let t = min(ear, w / 4, h / 2)
        let tw = t * mix(a.earWidth, b.earWidth)
        let e1 = tw * mix(a.ear1, b.ear1), e2 = t * mix(a.ear2, b.ear2)
        // Ecke: c hoch, cw breit
        let c = min(corner, h - t, (w - 2 * t) / 2)
        let cw = c * mix(a.cornerWidth, b.cornerWidth)
        let c1 = c * mix(a.corner1, b.corner1), c2 = cw * mix(a.corner2, b.corner2)
        var p = Path()
        p.move(to: CGPoint(x: t - tw, y: 0))
        p.addCurve(to: CGPoint(x: t, y: t), control1: CGPoint(x: t - tw + e1, y: 0), control2: CGPoint(x: t, y: e2))
        p.addLine(to: CGPoint(x: t, y: h - c))
        p.addCurve(to: CGPoint(x: t + cw, y: h), control1: CGPoint(x: t, y: h - c1), control2: CGPoint(x: t + c2, y: h))
        p.addLine(to: CGPoint(x: w - t - cw, y: h))
        p.addCurve(to: CGPoint(x: w - t, y: h - c), control1: CGPoint(x: w - t - c2, y: h), control2: CGPoint(x: w - t, y: h - c1))
        p.addLine(to: CGPoint(x: w - t, y: t))
        p.addCurve(to: CGPoint(x: w - t + tw, y: 0), control1: CGPoint(x: w - t, y: e2), control2: CGPoint(x: w - t + tw - e1, y: 0))
        p.closeSubpath()
        return p.offsetBy(dx: r.minX, dy: r.minY)
    }
}
