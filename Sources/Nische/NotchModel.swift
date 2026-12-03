import AppKit
import SwiftUI
import Combine

/// Was die Notch gerade zeigt. Werte aus Vorlage.md (an Alcove gemessen).
enum Activity: Equatable {
    case closed, media, ai, hud, notice, peek, expanded

    var isCompact: Bool { self == .media || self == .ai || self == .hud || self == .notice }
}

enum Motion {
    // Federn wie in Alcove. Am 03.12.2026 Bild für Bild an einer Aufnahme von Alcove gemessen
    // (Breite und Höhe der Form in jedem Bild) und die Federwerte rechnerisch angepasst.
    /// Öffnen: Spitze nach ~0,27 s, überschwingt ~7 % (185 statt 175 hoch), ruhig nach ~0,65 s.
    static let open = Animation.spring(duration: 0.45, bounce: 0.37)
    /// Schließen aus der geöffneten Form (~0,5 s, ohne Überschwingen).
    static let close = Animation.spring(duration: 0.39, bounce: -0.02)
    /// HUD und Mitteilungen wachsen seitlich heraus (ohne Überschwingen, ~0,4 s).
    static let grow = Animation.spring(duration: 0.41, bounce: -0.04)
    /// Musik und KI wachsen etwas ruhiger heraus (~0,5 s).
    static let growMedia = Animation.spring(duration: 0.48, bounce: -0.03)
    /// In die Notch zurückziehen: am Ende einer Anzeige und bevor eine andere kommt.
    static let shrink = Animation.spring(duration: 0.35, bounce: -0.198)
    static let shrinkDuration = 0.275
    /// Anderes HUD, solange eines zu sehen ist: nur kurz anziehen, dann wieder heraus.
    static let swapDuration = 0.125
    /// Leichtes Anschwellen unter dem Zeiger.
    static let bloom = Animation.spring(duration: 0.3, bounce: 0.25)
    /// Am Anschlag: langsam ein paar Punkt herausschieben, halten, weich zurück (kein Wackeln).
    static let stretchOut = Animation.spring(duration: 0.5, bounce: 0)
    static let stretchBack = Animation.spring(duration: 0.28, bounce: 0)
    static let stretchAmount: CGFloat = 5
    static let stretchHold = 0.45

    // Inhalt: wird mit Unschärfe ein- und ausgeblendet, während er mit der Form mitwächst.
    static let fadeInOpen = Animation.easeOut(duration: 0.17).delay(0.035)
    static let fadeOutOpen = Animation.easeIn(duration: 0.1)
    static let fadeIn = Animation.easeOut(duration: 0.2).delay(0.06)
    static let fadeOut = Animation.easeIn(duration: 0.12)
}

@MainActor
final class NotchModel: ObservableObject {
    @Published private(set) var shown: Activity = .closed {
        didSet { if shown == .media || shown == .ai { compactKind = shown } }
    }
    @Published var hovering = false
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
    private var noticeHide: DispatchWorkItem?
    /// Dehnen am Anschlag (pt): > 0 schiebt die rechte Kante heraus (Maximum), < 0 die linke (Minimum)
    @Published var stretch: CGFloat = 0
    private var stretchRelease: DispatchWorkItem?
    /// Wie weit der Finger beim Wischen schon gezogen hat (0…1): Die Notch folgt ihm, wie bei Alcove
    @Published var pull: CGFloat = 0
    @Published var notchSize = CGSize(width: 179, height: 32)
    @Published var hidden = false
    /// Mission Control ist offen (nur geprüft, wenn „In Mission Control ausblenden“ an ist)
    @Published var inMissionControl = false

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
    }

    var expanded: Bool { shown == .expanded }

    var showsCompactMedia: Bool {
        guard Pref.bool(Pref.enableNowPlaying), let t = media.track else { return false }
        if Pref.bool(Pref.hideWhenSourceFront),
           NSWorkspace.shared.frontmostApplication?.bundleIdentifier == t.bundleID { return false }
        // Nach dem Pausieren bleibt die Anzeige noch die Ruhedauer lang stehen
        return t.playing || Date().timeIntervalSince(media.lastPlaying) < Pref.double(Pref.idleDuration)
    }
    var agentIndicator: AgentIndicator? { agents.indicator }


    /// Weggewischte Aktivität mit Kennung; kommt erst bei einer Änderung (neuer Titel, neue Meldung) wieder
    private var dismissed: (Activity, String)?

    private func identity(of a: Activity) -> String {
        switch a {
        case .media: return media.track?.identity ?? ""
        case .ai: return agents.working.map(\.id).joined()
        case .peek: return agents.alert?.id ?? ""
        case .notice: return notice?.id.uuidString ?? ""
        default: return ""
        }
    }

    func dismissCurrent() {
        dismissed = (shown, identity(of: shown))
        if shown == .peek { agents.dismissAlert() }
        if shown == .notice { notice = nil }
        if shown == .hud { hud = nil }
        Haptics.tap()
        update()
    }

    private func isDismissed(_ a: Activity) -> Bool {
        guard let d = dismissed, d.0 == a else { return false }
        return d.1 == identity(of: a)
    }

    private var desired: Activity {
        if wantsExpanded { return .expanded }
        if hud != nil { return .hud }
        if notice != nil { return .notice }
        if agents.alert != nil && Pref.bool(Pref.aiEnabled) { return .peek }
        if showsCompactMedia, !isDismissed(.media) { return .media }
        if agentIndicator != nil, !isDismissed(.ai) { return .ai }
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

    /// Übergang wie im Original: Zwischen zwei seitlichen Aktivitäten zieht sich die Notch erst zusammen.
    private var idleTimer: DispatchWorkItem?

    func update() {
        objectWillChange.send()
        if let a = agents.alert { alertContent = a }
        if let t = media.track, !t.playing {
            idleTimer?.cancel()
            let left = Pref.double(Pref.idleDuration) - Date().timeIntervalSince(media.lastPlaying)
            if left > 0 {
                let w = DispatchWorkItem { [weak self] in self?.update() }
                idleTimer = w
                DispatchQueue.main.asyncAfter(deadline: .now() + left + 0.05, execute: w)
            }
        }
        let target = desired
        guard target != shown, pending == nil else { return }
        let from = shown
        if from.isCompact || from == .peek, target.isCompact || target == .peek {
            contract(for: Motion.shrinkDuration)
            return
        }
        let anim: Animation
        switch target {
        case .expanded: anim = Motion.open
        case .closed: anim = from == .expanded ? Motion.close : Motion.shrink
        default: anim = from == .expanded ? Motion.close : growth(target)
        }
        withAnimation(anim) { shown = target }
    }

    private func growth(_ a: Activity) -> Animation {
        switch a {
        case .expanded: Motion.open
        case .media, .ai: Motion.growMedia
        default: Motion.grow
        }
    }

    /// In die Notch zurückziehen und danach mit dem dann gewünschten Inhalt wieder herauswachsen.
    private func contract(for delay: Double) {
        withAnimation(Motion.shrink) { shown = .closed }
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pending = nil
            self.hudSwap = false
            if let hud = self.hud { self.hudContent = hud }
            let now = self.desired
            guard now != self.shown else { return }
            withAnimation(now == .closed ? Motion.shrink : self.growth(now)) { self.shown = now }
        }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
    }

    /// Nur für die Bildprüfung: Zustand ohne Animation setzen
    func forceShown(_ a: Activity) {
        wantsExpanded = a == .expanded
        if let al = agents.alert { alertContent = al }
        shown = a
    }

    // MARK: Maße (Körper ohne Ohren)

    var hudWing: CGFloat { 92.5 }
    var mediaWing: CGFloat { 37 }

    /// Größe einer Anzeige in Ruhe (ohne Zeiger, Dehnen, Ziehen). Für diese Breite ist ihr Inhalt gebaut.
    func restSize(_ a: Activity) -> CGSize {
        let n = notchSize
        switch a {
        case .closed: return n
        case .media, .ai: return CGSize(width: n.width + mediaWing * 2, height: n.height)
        case .hud, .peek: return CGSize(width: n.width + hudWing * 2, height: n.height)
        case .notice: return CGSize(width: n.width + (noticeContent?.wing ?? hudWing) * 2, height: n.height)
        case .expanded: return CGSize(width: 345, height: n.height + 143)
        }
    }

    var bodySize: CGSize {
        var s = restSize(shown)
        if shown == .hud { s.width += abs(stretch) }
        if hovering, shown != .expanded, shown != .hud, shown != .peek, shown != .notice {
            s.width += 22; s.height += 5
        }
        if pull != 0 {
            // Zu: nach unten ziehen macht sie größer. Offen: nach oben ziehen staucht sie etwas.
            s.width += 16 * pull; s.height += 14 * pull
        }
        return s
    }

    /// Breite der Ohren oben
    var ear: CGFloat {
        switch shown {
        case .closed: hovering ? 6 : 3.5
        case .expanded: 23
        default: 6
        }
    }

    /// Ausdehnung der unteren Ecke
    var corner: CGFloat {
        // Zu: wie die echte Notch (gemessen), sonst wirkt sie beim Zusammenziehen kleiner als die Kamera-Aussparung
        switch shown {
        case .closed: hovering ? 11 : 9
        case .expanded: 42
        default: 10
        }
    }

    var shapeSize: CGSize { CGSize(width: bodySize.width + ear * 2, height: bodySize.height) }

    /// Am Anschlag wächst nur eine Seite: die Mitte der Form rückt um die halbe Dehnung mit.
    var shift: CGFloat { shown == .hud ? stretch / 2 : 0 }

    // MARK: Aktionen

    func showHUD(_ s: HUDState, atLimit: Bool) {
        // Anderes HUD, während eines zu sehen ist (Helligkeit → Ton): wie Alcove kurz anziehen
        // und mit dem neuen Inhalt wieder herauswachsen, statt den Inhalt hart zu tauschen.
        let swap = shown == .hud && pending == nil && hudContent.map { $0.kind != s.kind } == true
        if swap { hudSwap = true }
        hud = s
        hudHide?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.hud = nil; self?.update() }
        hudHide = w
        let d = Pref.double(s.kind == .volume ? Pref.volumeDuration : Pref.brightnessDuration)
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.5, d), execute: w)
        if swap { releaseStretch(); contract(for: Motion.swapDuration) } else { update() }

        // Am Anschlag schiebt sich die Form langsam ein Stück heraus und bleibt dort, solange weiter
        // gedrückt wird. Erst danach gleitet sie zurück. Vorher federte sie bei jedem Druck neu: Wackeln.
        if atLimit {
            let side: CGFloat = (s.muted ? 0 : s.level) >= 0.5 ? 1 : -1
            if stretch != Motion.stretchAmount * side {
                withAnimation(Motion.stretchOut) { stretch = Motion.stretchAmount * side }
            }
            stretchRelease?.cancel()
            let r = DispatchWorkItem { [weak self] in self?.releaseStretch() }
            stretchRelease = r
            DispatchQueue.main.asyncAfter(deadline: .now() + Motion.stretchHold, execute: r)
        } else {
            releaseStretch()
        }
    }

    private func releaseStretch() {
        stretchRelease?.cancel(); stretchRelease = nil
        guard stretch != 0 else { return }
        withAnimation(Motion.stretchBack) { stretch = 0 }
    }

    /// Etwas zum Zeigen da? Ohne Inhalt bleibt die Notch zu, statt eine leere Fläche zu öffnen.
    var hasExpandedContent: Bool {
        (Pref.bool(Pref.enableNowPlaying) && media.track != nil) || !agents.relevant.isEmpty
            || (Pref.bool(Pref.enableCalendar) && Pref.string(Pref.idleActivity) == "calendar" && calendar.authorized)
    }

    func showNotice(_ n: Notice, duration: Double) {
        notice = n
        noticeHide?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.notice = nil; self?.update() }
        noticeHide = w
        DispatchQueue.main.asyncAfter(deadline: .now() + max(1, duration), execute: w)
        update()
    }

    func setExpanded(_ on: Bool) {
        guard on != wantsExpanded, !on || hasExpandedContent else { return }
        wantsExpanded = on
        if on {
            agents.dismissAlert()
            Haptics.tap()
        }
        pending?.cancel(); pending = nil
        hudSwap = false
        update()
    }

    func setHovering(_ on: Bool) {
        guard on != hovering else { return }
        withAnimation(Motion.bloom) { hovering = on }
    }
}

/// Notch-Form: oben nach außen auslaufende Ohren, unten fließende Ecken (an Alcove angepasst).
struct NotchShape: Shape {
    var ear: CGFloat
    var corner: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(ear, corner) }
        set { ear = newValue.first; corner = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        let t = min(ear, w / 4, h / 2)
        let b = min(corner, h - t, (w - 2 * t) / 2)
        let cb = b * 0.32
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 0))
        p.addCurve(to: CGPoint(x: t, y: t), control1: CGPoint(x: t * 0.65, y: 0), control2: CGPoint(x: t, y: t * 0.25))
        p.addLine(to: CGPoint(x: t, y: h - b))
        p.addCurve(to: CGPoint(x: t + b, y: h), control1: CGPoint(x: t, y: h - cb), control2: CGPoint(x: t + cb, y: h))
        p.addLine(to: CGPoint(x: w - t - b, y: h))
        p.addCurve(to: CGPoint(x: w - t, y: h - b), control1: CGPoint(x: w - t - cb, y: h), control2: CGPoint(x: w - t, y: h - cb))
        p.addLine(to: CGPoint(x: w - t, y: t))
        p.addCurve(to: CGPoint(x: w, y: 0), control1: CGPoint(x: w - t, y: t * 0.25), control2: CGPoint(x: w - t * 0.65, y: 0))
        p.closeSubpath()
        return p.offsetBy(dx: r.minX, dy: r.minY)
    }
}
