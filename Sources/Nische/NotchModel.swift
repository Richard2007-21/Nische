import AppKit
import SwiftUI
import Combine

@MainActor
final class NotchModel: ObservableObject {
    @Published var expanded = false
    @Published var hud: HUDState?
    @Published var notchSize = CGSize(width: 185, height: 32)
    @Published var hidden = false

    let media: NowPlayingService
    let agents: AgentMonitor
    private var hudHide: DispatchWorkItem?
    private var bag = Set<AnyCancellable>()

    init(media: NowPlayingService, agents: AgentMonitor) {
        self.media = media
        self.agents = agents
        // Änderungen an Medien und KI sollen die Notch-Größe neu berechnen.
        media.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
        agents.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &bag)
    }

    var showsCompactMedia: Bool {
        Pref.bool(Pref.enableNowPlaying) && (media.track?.playing ?? false)
    }

    var agentIndicator: AgentIndicator? { agents.indicator }

    /// Kurze Meldung unter der Notch (nur, wenn nichts anderes Vorrang hat)
    var peek: AgentAlert? { expanded || hud != nil ? nil : agents.alert }

    var hasCompact: Bool { showsCompactMedia || agentIndicator != nil }

    /// Geöffnet mit Musik und KI nebeneinander
    var duo: Bool { media.track != nil && Pref.bool(Pref.enableNowPlaying) && !agents.relevant.isEmpty }

    // MARK: Maße

    var hudWing: CGFloat { Pref.bool(Pref.hudShowPercentage) ? 96 : 78 }
    var mediaWing: CGFloat { notchSize.height + 8 }

    /// Größe des Inhalts ohne die nach außen gebogenen oberen Ecken.
    var contentSize: CGSize {
        if expanded {
            let w = duo ? max(notchSize.width + 450, 650) : max(notchSize.width + 230, 430)
            return CGSize(width: w, height: notchSize.height + 158)
        }
        if hud != nil { return CGSize(width: notchSize.width + hudWing * 2, height: notchSize.height) }
        if peek != nil { return CGSize(width: max(notchSize.width + 170, 360), height: notchSize.height + 50) }
        if hasCompact { return CGSize(width: notchSize.width + mediaWing * 2, height: notchSize.height) }
        return notchSize
    }

    var topRadius: CGFloat { expanded ? 14 : (peek != nil ? 10 : 6) }
    var bottomRadius: CGFloat {
        if expanded { return 30 }
        if peek != nil { return 22 }
        return hud != nil || hasCompact ? 12 : 10
    }

    /// Gesamtgröße der Form inklusive Ohren.
    var shapeSize: CGSize { CGSize(width: contentSize.width + topRadius * 2, height: contentSize.height) }

    /// Schlüssel für die Feder-Animation.
    var phaseKey: String {
        "\(expanded)-\(duo)-\(hud?.kind == .volume ? "v" : hud?.kind == .brightness ? "b" : "-")-\(showsCompactMedia)-\(agentIndicator != nil)-\(peek?.id ?? "")"
    }

    // MARK: Aktionen

    func showHUD(_ s: HUDState) {
        hud = s
        hudHide?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.hud = nil }
        hudHide = w
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.5, Pref.double(Pref.hudDuration)), execute: w)
    }

    func setExpanded(_ on: Bool) {
        guard on != expanded else { return }
        expanded = on
        if on {
            agents.dismissAlert()
            Haptics.tap()
        }
    }
}

/// Notch-Form: oben nach außen gebogene Ecken, unten gerundet.
struct NotchShape: Shape {
    var top: CGFloat
    var bottom: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(top, bottom) }
        set { top = newValue.first; bottom = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        let t = min(top, w / 4), b = min(bottom, h / 2, (w - 2 * t) / 2)
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 0))
        p.addQuadCurve(to: CGPoint(x: t, y: t), control: CGPoint(x: t, y: 0))
        p.addLine(to: CGPoint(x: t, y: h - b))
        p.addQuadCurve(to: CGPoint(x: t + b, y: h), control: CGPoint(x: t, y: h))
        p.addLine(to: CGPoint(x: w - t - b, y: h))
        p.addQuadCurve(to: CGPoint(x: w - t, y: h - b), control: CGPoint(x: w - t, y: h))
        p.addLine(to: CGPoint(x: w - t, y: t))
        p.addQuadCurve(to: CGPoint(x: w, y: 0), control: CGPoint(x: w - t, y: 0))
        p.closeSubpath()
        return p.offsetBy(dx: r.minX, dy: r.minY)
    }
}
