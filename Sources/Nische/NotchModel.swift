import AppKit
import SwiftUI
import Combine

/// Was die Notch gerade zeigt. Werte aus Vorlage.md (an Alcove gemessen).
enum Activity: Equatable {
    case closed, media, ai, hud, notice, peek, expanded

    var isCompact: Bool { self == .media || self == .ai || self == .hud || self == .notice }
}

enum Motion {
    // Federn wie in Alcove: Werte aus dessen Programmcode (Spring(duration:bounce:)),
    // per Video bestätigt (Öffnen überschwingt ~7 %, Spitze nach ~0,3 s).
    static let open = Animation.spring(duration: 0.55, bounce: 0.375)
    static let close = Animation.spring(duration: 0.32, bounce: -0.195)
    /// Aktivität wächst seitlich heraus (ohne Überschwingen, ~0,5 s).
    static let grow = Animation.spring(duration: 0.45, bounce: -0.1)
    /// Erst in die Notch zurückziehen, bevor eine andere Aktivität kommt (~0,3 s).
    static let shrink = Animation.spring(duration: 0.35, bounce: -0.198)
    static let shrinkDuration = 0.3
    /// Leichtes Anschwellen unter dem Zeiger.
    static let bloom = Animation.spring(duration: 0.3, bounce: 0.25)
    /// Gummiband am Anschlag.
    static let rubber = Animation.spring(duration: 0.3, bounce: 0.5)
}

@MainActor
final class NotchModel: ObservableObject {
    @Published private(set) var shown: Activity = .closed
    @Published var hovering = false
    @Published var hud: HUDState?
    @Published var notice: Notice?
    private var noticeHide: DispatchWorkItem?
    /// Kurzes Dehnen am Anschlag (pt)
    @Published var stretch: CGFloat = 0
    /// Wie weit der Finger beim Wischen schon gezogen hat (0…1): Die Notch folgt ihm, wie bei Alcove
    @Published var pull: CGFloat = 0
    @Published var notchSize = CGSize(width: 179, height: 32)
    @Published var hidden = false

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
            withAnimation(Motion.shrink) { shown = .closed }
            let w = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.pending = nil
                let now = self.desired
                withAnimation(now == .expanded ? Motion.open : Motion.grow) { self.shown = now }
            }
            pending = w
            DispatchQueue.main.asyncAfter(deadline: .now() + Motion.shrinkDuration, execute: w)
            return
        }
        let anim: Animation
        switch target {
        case .expanded: anim = Motion.open
        case .closed: anim = Motion.close
        default: anim = from == .expanded ? Motion.close : Motion.grow
        }
        withAnimation(anim) { shown = target }
    }

    /// Nur für die Bildprüfung: Zustand ohne Animation setzen
    func forceShown(_ a: Activity) { wantsExpanded = a == .expanded; shown = a }

    // MARK: Maße (Körper ohne Ohren)

    var hudWing: CGFloat { 92.5 }
    var mediaWing: CGFloat { 37 }

    var bodySize: CGSize {
        let n = notchSize
        var s: CGSize
        switch shown {
        case .closed: s = n
        case .media, .ai: s = CGSize(width: n.width + mediaWing * 2, height: n.height)
        case .hud: s = CGSize(width: n.width + hudWing * 2 + stretch * 2, height: n.height)
        case .peek: s = CGSize(width: n.width + hudWing * 2, height: n.height)
        case .notice: s = CGSize(width: n.width + (notice?.wing ?? hudWing) * 2, height: n.height)
        case .expanded: s = CGSize(width: 345, height: n.height + 143)
        }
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

    // MARK: Aktionen

    func showHUD(_ s: HUDState, atLimit: Bool) {
        hud = s
        hudHide?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.hud = nil; self?.update() }
        hudHide = w
        let d = Pref.double(s.kind == .volume ? Pref.volumeDuration : Pref.brightnessDuration)
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.5, d), execute: w)
        update()
        if atLimit, shown == .hud {
            withAnimation(Motion.rubber) { stretch = 4 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in
                withAnimation(Motion.rubber) { self?.stretch = 0 }
            }
        }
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
