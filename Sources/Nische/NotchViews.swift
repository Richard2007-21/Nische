import AppKit
import SwiftUI

// Maße und Abstände aus Vorlage.md (an Alcove gemessen).

enum Palette {
    static let secondary = Color(white: 0.56)
    static let tertiary = Color(white: 0.36)
    static let track = Color(white: 0.17)
    static let fill = Color(white: 0.54)
    static let hover = Color(white: 0.11)
}

struct NotchRootView: View {
    static let noShadow = ProcessInfo.processInfo.environment["NISCHE_NOSHADOW"] != nil
    static let noBlur = ProcessInfo.processInfo.environment["NISCHE_NOBLUR"] != nil
    /// Von der Bildprüfung gesetzt: dort gibt es kein Fenster, hinter dem etwas weichgezeichnet werden könnte
    static var offline = false
    @ObservedObject var model: NotchModel
    @ObservedObject var media: NowPlayingService

    var body: some View {
        let size = model.shapeSize
        // Form als Maske, deren Größe in jedem Bild neu berechnet wird. Der Inhalt darunter wird
        // im selben Takt mitskaliert (FollowShape), so wächst und schrumpft er mit der Form.
        let sil = NotchSilhouette(width: size.width, height: size.height, ear: model.ear, corner: model.corner, shift: model.shift)
        let win = NotchController.windowSize
        ZStack(alignment: .top) {
            Color.black
            content
                .frame(width: size.width, height: size.height, alignment: .top)
                .offset(x: model.shift)
                .frame(maxWidth: .infinity, alignment: .top)
        }
        .frame(width: win.width, height: win.height, alignment: .top)
        .compositingGroup()
        .clipShape(sil)
        .overlay {
            // Kontur wie Alcoves „Contrast outline“, oben offen, blendet mit der Form ein
            sil.stroke(Color.white.opacity(0.1), lineWidth: 1)
                .mask(VStack(spacing: 0) { Color.clear.frame(height: 3); Color.black })
                .opacity(Pref.bool(Pref.contrastOutline) && model.expanded ? 1 : 0)
        }
        .background {
            if Self.offline {
                // Bildprüfung ohne Fenster: einfacher Schatten statt des Hofs
                sil.fill(Color.black).shadow(color: .black.opacity(model.expanded && !Self.noShadow ? 0.32 : 0), radius: 22, y: 10)
            } else {
                Halo(width: model.bodySize.width, height: size.height, amount: model.expanded && !Self.noShadow ? 1 : 0)
            }
        }
        .contentShape(sil)
        .onTapGesture { if !model.expanded { model.setExpanded(true) } }
        .contextMenu { NotchMenu(media: media) }
        .opacity(model.hidden || model.inMissionControl ? 0 : 1)
        .environment(\.colorScheme, .dark)
    }

    /// Alle Anzeigen liegen übereinander und bleiben bestehen; sichtbar ist nur die aktuelle.
    /// Beim Wechsel blendet die alte mit Unschärfe aus und die neue ein, beide folgen dabei der Form.
    /// (Mit SwiftUI-Übergängen ginge das nicht: entfernte Ansichten bekommen die laufende Breite nicht mehr.)
    private var content: some View {
        let width = model.bodySize.width
        let notch = model.notchSize
        return ZStack(alignment: .top) {
            ExpandedView(model: model, media: media, agents: model.agents)
                .frame(width: 345, height: notch.height + 143, alignment: .top)
                .modifier(BlurFade(active: !model.expanded))
                .animation(model.expanded ? Motion.fadeInOpen : Motion.fadeOutOpen, value: model.expanded)
                .modifier(FollowShape(width: width, full: 345, anchor: .top))
                .allowsHitTesting(model.expanded)
                .environment(\.notchActive, model.expanded)
            layer(.hud) {
                if let hud = model.hudContent {
                    HUDCompactView(state: hud, notch: notch, stretch: abs(model.stretch))
                }
            }
            layer(.notice) {
                if let n = model.noticeContent { NoticeView(notice: n, notch: notch) }
            }
            layer(.peek) {
                if let alert = model.alertContent {
                    AgentPeekView(alert: alert, notch: notch, agents: model.agents)
                }
            }
            layer(model.compactKind) {
                CompactView(model: model, media: media, notch: notch)
            }
        }
    }

    private func layer<V: View>(_ activity: Activity, @ViewBuilder _ view: () -> V) -> some View {
        let on = model.shown == activity
        let full = model.restSize(activity).width
        return view()
            .frame(width: full, height: model.notchSize.height)
            .modifier(BlurFade(active: !on))
            .animation(on ? Motion.fadeIn : Motion.fadeOut, value: on)
            .modifier(FollowShape(width: model.bodySize.width, full: full, anchor: .center))
            .allowsHitTesting(on)
            .environment(\.notchActive, on)
    }
}

private struct NotchActiveKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    /// Geöffnete Ansicht sichtbar? Sonst ruhen Lauftext, Wellenform und Zeitleiste.
    var notchActive: Bool {
        get { self[NotchActiveKey.self] }
        set { self[NotchActiveKey.self] = newValue }
    }
}

/// Notch-Form mittig oben im Fenster; Breite, Höhe, Ohren und Ecken werden animiert.
struct NotchSilhouette: Shape {
    var width: CGFloat
    var height: CGFloat
    var ear: CGFloat
    var corner: CGFloat
    /// Versatz der Mitte (Dehnen am Anschlag nach einer Seite)
    var shift: CGFloat = 0

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat>> {
        get { AnimatablePair(AnimatablePair(width, height), AnimatablePair(AnimatablePair(ear, corner), shift)) }
        set {
            width = newValue.first.first; height = newValue.first.second
            ear = newValue.second.first.first; corner = newValue.second.first.second; shift = newValue.second.second
        }
    }

    func path(in r: CGRect) -> Path {
        NotchShape(ear: ear, corner: corner)
            .path(in: CGRect(x: r.midX - width / 2 + shift, y: r.minY, width: width, height: height))
    }
}

/// Skaliert den Inhalt gleichmäßig auf (aktuelle Breite der Form / Breite, für die er gebaut ist).
/// Die Breite wird mit derselben Feder animiert wie die Form, der Inhalt wächst also Bild für Bild mit
/// (an Alcove gemessen: beim Öffnen stehen z. B. die Knöpfe erst klein am unteren Rand der halb offenen Form).
struct FollowShape: ViewModifier, Animatable {
    var width: CGFloat
    let full: CGFloat
    let anchor: UnitPoint

    var animatableData: CGFloat {
        get { width }
        set { width = newValue }
    }

    func body(content: Content) -> some View {
        content.scaleEffect(max(0.01, width / max(full, 1)), anchor: anchor)
    }
}

// MARK: - Übergang mit Unschärfe

struct BlurFade: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        content
            .blur(radius: active && !NotchRootView.noBlur ? 10 : 0)
            .opacity(active ? 0 : 1)
    }
}

// MARK: - Kompakt: links Cover (oder KI), rechts Wellenform (oder KI-Zustand)

struct CompactView: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var media: NowPlayingService
    let notch: CGSize

    var body: some View {
        let ai = model.agentIndicator
        let kind = model.compactKind
        // Jede Seite bleibt in ihrem sichtbaren Flügel, nichts rutscht unter die Kamera-Aussparung
        let wing = model.mediaWing
        HStack(spacing: 0) {
            Group {
                if kind == .media {
                    Artwork(image: media.artwork, width: 20, maxHeight: 20, radius: 3)
                } else {
                    AppIcon(bundleID: model.agents.leadApp, size: 18)
                }
            }
            .frame(width: wing, alignment: .center)
            Spacer(minLength: 0)
            Group {
                if let ai, kind == .ai || ai != .done {
                    AgentStateGlyph(indicator: ai, dot: 3.2, showCount: false)
                } else if Pref.bool(Pref.compactWaveform) {
                    Waveform(playing: media.track?.playing ?? false, color: waveColor, height: 10, bar: 1.75, gap: 1.75)
                }
            }
            .frame(width: wing, alignment: .center)
        }
        .frame(height: notch.height)
    }

    private var waveColor: Color { waveTint(media) }
}

// MARK: - HUD: Symbol und Name links, Balken rechts

struct HUDCompactView: View {
    let state: HUDState
    let notch: CGSize
    let stretch: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                // Ein Symbol mit stufenlosem Wert: Wellen bzw. Strahlen kommen hinzu, statt dass
                // das ganze Symbol neu geladen wird
                Image(systemName: symbol, variableValue: shownLevel)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 20)
                if !Pref.bool(Pref.hudHideLabel) {
                    Text(state.kind == .volume ? "Ton" : "Display")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .padding(.leading, 8)
            Spacer(minLength: 0)
            HStack(spacing: 7) {
                if Pref.bool(Pref.hudShowPercentage) {
                    Text("\(Int((shownLevel * 100).rounded()))")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Palette.secondary)
                }
                LevelBar(level: shownLevel, style: Pref.string(state.kind == .volume ? Pref.volumeStyle : Pref.brightnessStyle))
                    // Am Anschlag wird der Balken etwas länger und rückt zum Rand (gemessen: +2,5 lang, +7 am Ende)
                    .frame(width: 67.5 + stretch * 0.32, height: 4.5)
            }
            .padding(.trailing, 11.5 - stretch * 0.44)
        }
        .frame(height: notch.height)
    }

    private var shownLevel: Double { state.muted ? 0 : state.level }

    private var symbol: String {
        switch state.kind {
        case .brightness: return "sun.max.fill"
        case .volume:
            if state.muted { return "speaker.slash.fill" }
            if Pref.string(Pref.soundIcon) == "device" {
                let d = AudioOutput.currentSymbol
                if d != "laptopcomputer" { return d }
            }
            return "speaker.wave.3.fill"
        }
    }
}

struct LevelBar: View {
    let level: Double
    var style = "white"

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(white: 0.23))
                Capsule()
                    .fill(fill)
                    .frame(width: max(g.size.height, g.size.width * level))
                    .opacity(level > 0 ? 1 : 0)
                    .shadow(color: glow, radius: 5)
            }
        }
        .animation(.spring(response: 0.22, dampingFraction: 0.9), value: level)
    }

    private var fill: AnyShapeStyle {
        switch style {
        case "accent": return AnyShapeStyle(Color.accentColor)
        // „Dezibel“ wie Alcove: grün, zum Ende hin gelb
        case "decibel": return AnyShapeStyle(LinearGradient(colors: [AlcoveColor.charging, AlcoveColor.amber], startPoint: .leading, endPoint: .trailing))
        default: return AnyShapeStyle(Color.white)
        }
    }

    private var glow: Color { style == "stylized" ? .white.opacity(0.55) : .clear }
}

// MARK: - Geöffnet

struct ExpandedView: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var media: NowPlayingService
    @ObservedObject var agents: AgentMonitor

    var body: some View {
        let chats = agents.relevant
        let showMedia = Pref.bool(Pref.enableNowPlaying) && media.track != nil
        Group {
            if showMedia, let track = media.track {
                ExpandedMediaView(media: media, track: track, notch: model.notchSize)
            } else if !chats.isEmpty {
                AgentListView(chats: chats, agents: agents)
                    .padding(.top, model.notchSize.height + 4)
                    .padding(.horizontal, 18)
            } else if Pref.bool(Pref.enableCalendar), Pref.string(Pref.idleActivity) == "calendar" {
                CalendarIdleView(calendar: model.calendar, notch: model.notchSize)
            } else {
                VStack(spacing: 5) {
                    Text("Nichts läuft")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .padding(.top, model.notchSize.height)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

struct ExpandedMediaView: View {
    @ObservedObject var media: NowPlayingService
    let track: Track
    let notch: CGSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: notch.height + 1)
            // Cover, Titel, Wellenform
            HStack(alignment: .top, spacing: 0) {
                Artwork(image: media.artwork, width: 55.5, maxHeight: 44, radius: 5)
                    // Pausiert wird das Cover wie bei Alcove dunkler und blasser
                    .saturation(track.playing ? 1 : 0.55)
                    .opacity(track.playing ? 1 : 0.42)
                    .animation(.easeOut(duration: 0.3), value: track.playing)
                    .onTapGesture { media.openSourceApp() }
                    .frame(width: 55.5, height: 44, alignment: .topLeading)
                VStack(alignment: .leading, spacing: -2) {
                    Marquee(text: cleanTitle(track.title), font: .system(size: 13.5, weight: .semibold), color: .white)
                    Marquee(text: track.artist.isEmpty ? track.album : track.artist,
                            font: .system(size: 13.5), color: Palette.secondary)
                }
                .padding(.leading, 14)
                .padding(.top, 8)
                Spacer(minLength: 10)
                Waveform(playing: track.playing, color: waveColor, height: 14)
                    .padding(.top, 9)
                    .padding(.trailing, 25)
            }
            .frame(height: 44)
            .padding(.leading, 18)

            ProgressRow(media: media, track: track)
                .padding(.horizontal, 21)
                .padding(.top, 11)

            ControlsRow(media: media, track: track)
                .padding(.top, 10)
            Spacer(minLength: 0)
        }
    }

    private var waveColor: Color { waveTint(media) }
}

/// Farbe der Wellenform: grau, Coverfarbe oder (Verlauf) etwas heller gezogene Coverfarbe
@MainActor func waveTint(_ media: NowPlayingService) -> Color {
    switch Pref.string(Pref.nowPlayingColor) {
    case "artwork": return media.artworkColor
    case "gradient": return Color(nsColor: NSColor(media.artworkColor).blended(withFraction: 0.35, of: .white) ?? .white)
    default: return Palette.secondary
    }
}

struct ControlsRow: View {
    @ObservedObject var media: NowPlayingService
    let track: Track
    @State private var device = AudioOutput.currentSymbol

    var body: some View {
        ZStack {
            HStack(spacing: 18) {
                ControlButton(symbol: track.hasTrackSkip ? "backward.end.fill" : "gobackward.15", size: 20) { media.previous() }
                ControlButton(symbol: track.playing ? "pause.fill" : "play.fill", size: 25) { media.togglePlayPause() }
                ControlButton(symbol: track.hasTrackSkip ? "forward.end.fill" : "goforward.15", size: 20) { media.next() }
            }
            if let extra {
                ControlButton(symbol: extra.symbol, size: 17, dim: true, action: extra.action)
                    .offset(x: -130.5)
            }
            ControlButton(symbol: device, size: 18, dim: true) { AudioOutput.showMenu() }
                .offset(x: 130.5)
        }
        .frame(maxWidth: .infinity)
        .onAppear { device = AudioOutput.currentSymbol }
    }

    /// Zusätzlicher Knopf links (wie Alcoves Wahl: Mischen, Wiederholen, Kopieren)
    private var extra: (symbol: String, action: () -> Void)? {
        switch Pref.string(Pref.extraControl) {
        case "shuffle": return ("shuffle", media.toggleShuffle)
        case "repeat": return ("repeat", media.toggleRepeat)
        case "copy": return ("link", media.copyTitle)
        default: return nil
        }
    }
}

struct ProgressRow: View {
    @Environment(\.notchActive) private var active
    @ObservedObject var media: NowPlayingService
    let track: Track
    @State private var dragValue: Double?
    @State private var hovering = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.5, paused: !active)) { ctx in
            let elapsed = dragValue ?? track.elapsed(at: ctx.date)
            HStack(spacing: 10) {
                Text(format(elapsed))
                GeometryReader { g in
                    let p = track.duration > 0 ? min(max(elapsed / track.duration, 0), 1) : 0
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.track)
                        Capsule().fill(dragValue != nil || hovering ? Color.white : Palette.fill)
                            .frame(width: g.size.width * p)
                    }
                    .frame(height: hovering || dragValue != nil ? 8 : 6)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            guard track.duration > 0 else { return }
                            dragValue = min(max(v.location.x / g.size.width, 0), 1) * track.duration
                        }
                        .onEnded { _ in
                            if let d = dragValue { media.seek(to: d) }
                            dragValue = nil
                        })
                }
                .frame(height: 12)
                .alwaysHover { h in withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { hovering = h } }
                Text(Pref.bool(Pref.showRemainingTime) ? "-" + format(max(0, track.duration - elapsed)) : format(track.duration))
                    .onTapGesture { UserDefaults.standard.set(!Pref.bool(Pref.showRemainingTime), forKey: Pref.showRemainingTime) }
            }
            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
            .foregroundStyle(Palette.secondary)
        }
    }

    private func format(_ s: Double) -> String {
        guard s.isFinite else { return "0:00" }
        let t = Int(s.rounded(.down))
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t % 3600 / 60, t % 60)
                         : String(format: "%d:%02d", t / 60, t % 60)
    }
}

/// Knopf wie im Original: beim Darüberfahren eine dunkelgraue, abgerundete Fläche, beim Drücken kleiner.
struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    var dim = false
    let action: () -> Void
    @State private var hover = false
    @State private var pressed = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size, weight: size > 24 ? .bold : .semibold))
            .foregroundStyle(dim && !hover ? Color(white: 0.6) : .white)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 47, height: 46)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.hover.opacity(hover ? 1 : 0)))
            .scaleEffect(pressed ? 0.88 : 1)
            .contentShape(Rectangle())
            .alwaysHover { h in withAnimation(.easeOut(duration: 0.14)) { hover = h } }
            .simultaneousGesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if !pressed { withAnimation(.spring(response: 0.2, dampingFraction: 0.7)) { pressed = true } } }
                .onEnded { _ in
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { pressed = false }
                    if hover { action() }
                })
    }
}

// MARK: - Bausteine

/// Lauftext mit weichen Rändern, nur wenn der Text nicht passt.
struct Marquee: View {
    @Environment(\.notchActive) private var active
    let text: String
    let font: Font
    let color: Color
    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0

    var body: some View {
        let overflow = textWidth > boxWidth + 1 && boxWidth > 0
        GeometryReader { g in
            TimelineView(.animation(minimumInterval: 1 / 60, paused: !overflow || !active)) { ctx in
                let gap: CGFloat = 36
                let cycle = Double(textWidth + gap) / 30 + 2.5 // 30 pt/s, 2,5 s Pause
                let t = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cycle)
                let x = overflow ? -CGFloat(max(0, t - 2.5) * 30) : 0
                HStack(spacing: gap) {
                    label
                    if overflow { label }
                }
                .offset(x: x)
            }
            .frame(width: g.size.width, alignment: .leading)
            .clipped()
            .mask(
                HStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                        .frame(width: overflow ? 10 : 0)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: overflow ? 14 : 0)
                }
            )
            .onAppear { boxWidth = g.size.width }
            .onChange(of: g.size.width) { _, w in boxWidth = w }
        }
        .frame(height: 19)
        .background(label.fixedSize().hidden().background(GeometryReader { tg in
            Color.clear.onAppear { textWidth = tg.size.width }
                .onChange(of: tg.size.width) { _, w in textWidth = w }
        }))
    }

    private var label: some View {
        Text(text).font(font).foregroundStyle(color).lineLimit(1).fixedSize()
    }
}

struct Artwork: View {
    let image: NSImage?
    let width: CGFloat
    let maxHeight: CGFloat
    let radius: CGFloat
    /// Die Karte hat reihum drei Seiten. `position` zählt die Wendungen, die gezeigte Seite ist `position % 3`.
    /// Das alte Bild bleibt beim Titelwechsel stehen, bis das neue Cover da ist; dann wendet die Karte.
    @State private var faces: [NSImage?] = [nil, nil, nil]
    @State private var position = 0
    @State private var started = false
    @State private var turn = 0

    var body: some View {
        ArtworkCard(progress: Double(position), faces: started ? faces : [image, image, image],
                    width: width, maxHeight: maxHeight, radius: radius)
            .onAppear { faces[0] = image; started = true }
            .onChange(of: image) { _, new in change(to: new) }
    }

    private var current: NSImage? { faces[position % 3] }

    private func change(to new: NSImage?) {
        turn += 1
        let mine = turn
        guard let new else {
            // Zwischen zwei Titeln fehlt das Cover kurz. Erst wenn es wirklich ausbleibt, den Platzhalter zeigen.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { if turn == mine, current != nil { flip(to: nil) } }
            return
        }
        flip(to: new)
    }

    /// Neues Cover: eine einzige Feder dreht die Karte über die Kante. Das Bild wechselt genau dort, wo die
    /// Karte hochkant steht (siehe `ArtworkCard`), nicht nach einer Uhr; so sieht man den Tausch nie.
    private func flip(to new: NSImage?) {
        guard current !== new else { return }
        guard Pref.bool(Pref.artworkFlip) else { faces[position % 3] = new; return }
        faces[(position + 1) % 3] = new
        withAnimation(.spring(duration: 0.55, bounce: 0.22)) { position += 1 }
    }
}

/// Die Cover-Karte. `progress` läuft bei jeder Wendung um 1 weiter: bis zur Hälfte dreht die alte Seite
/// bis zur Kante (90°), danach kommt die neue von der anderen Seite (−90° → 0°) und federt leicht nach.
private struct ArtworkCard: View, Animatable {
    var progress: Double
    let faces: [NSImage?]
    let width: CGFloat
    let maxHeight: CGFloat
    let radius: CGFloat

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let side = Int(progress.rounded())
        let image = faces[((side % 3) + 3) % 3]
        let angle = (progress - Double(side)) * 180
        // Form folgt dem Bild: Videos breit (16:9), Cover quadratisch, nie beschnitten
        let aspect = image.map { $0.size.height / max($0.size.width, 1) } ?? 1
        let w = min(width, maxHeight / max(aspect, 0.01))
        let h = w * aspect
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color(white: 0.14)
                    Image(systemName: "music.note")
                        .font(.system(size: width * 0.4, weight: .semibold))
                        .foregroundStyle(Palette.secondary)
                }
            }
        }
        .frame(width: w, height: h)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
    }
}

/// Sechs dünne Striche; pausiert werden sie zu Punkten.
struct Waveform: View {
    @Environment(\.notchActive) private var active
    let playing: Bool
    let color: Color
    let height: CGFloat
    var bar: CGFloat = 2
    var gap: CGFloat = 2
    private let speeds: [Double] = [4.7, 6.9, 5.6, 7.8, 5.1, 6.3]
    private let phases: [Double] = [0, 1.3, 2.9, 4.1, 0.7, 3.6]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !playing || !active)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: gap) {
                ForEach(0..<6, id: \.self) { i in
                    let v = playing
                        ? 0.25 + 0.75 * abs(sin(t * speeds[i] * 0.5 + phases[i]) * cos(t * speeds[(i + 2) % 6] * 0.21 + phases[i]))
                        : 0
                    Capsule()
                        .fill(color)
                        .frame(width: bar, height: max(bar, height * v))
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: playing)
        }
        .frame(height: height)
    }
}

struct NotchMenu: View {
    @ObservedObject var media: NowPlayingService

    var body: some View {
        Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
        Button("Einstellungen …") { AppDelegate.shared?.openSettings() }
            .keyboardShortcut(",", modifiers: .command)
        Divider()
        Button("Nische beenden") { NSApp.terminate(nil) }
            .keyboardShortcut("q", modifiers: .command)
    }
}

/// Symbol der App, aus der ein Chat stammt (T3 Code, Terminal …)
struct AppIcon: View {
    let bundleID: String?
    var size: CGFloat = 18

    var body: some View {
        if let id = bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        } else {
            Circle().fill(Palette.secondary).frame(width: size * 0.4, height: size * 0.4)
        }
    }
}
