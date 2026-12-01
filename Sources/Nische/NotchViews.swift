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
    @ObservedObject var model: NotchModel
    @ObservedObject var media: NowPlayingService

    var body: some View {
        let size = model.shapeSize
        let shape = NotchShape(ear: model.ear, corner: model.corner)
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                Color.black
                content
                    .padding(.horizontal, model.ear)
                    .frame(width: size.width, height: size.height, alignment: .top)
            }
            .frame(width: size.width, height: size.height)
            // Eine Ebene, als Ganzes zugeschnitten: Auch ausblendender Inhalt bleibt in der Form
            .compositingGroup()
            .clipShape(shape)
            .overlay {
                // Kontur wie Alcoves „Contrast outline“: hebt die Form von dunklen Hintergründen ab,
                // oben offen, damit sie in die Menüleiste übergeht
                if Pref.bool(Pref.contrastOutline), model.shown != .closed {
                    shape.stroke(Color.white.opacity(0.16), lineWidth: 1)
                        .mask(VStack(spacing: 0) { Color.clear.frame(height: 3); Color.black })
                        .transition(.opacity)
                }
            }
            .background(shape.fill(Color.black)
                .shadow(color: .black.opacity(model.expanded ? 0.32 : 0), radius: 22, y: 10))
            .contentShape(shape)
            .onTapGesture { if !model.expanded { model.setExpanded(true) } }
            .contextMenu { NotchMenu(media: media) }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(model.hidden ? 0 : 1)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var content: some View {
        switch model.shown {
        case .expanded:
            // Feste Größe: Die Form schneidet zu, der Inhalt wird beim Zusammenziehen nicht gestaucht
            ExpandedView(model: model, media: media, agents: model.agents)
                .frame(width: 345, height: model.notchSize.height + 143, alignment: .top)
                .transition(.blurFade(scale: 0.92))
        case .hud:
            if let hud = model.hud {
                HUDCompactView(state: hud, notch: model.notchSize, stretch: model.stretch)
                    .frame(width: model.notchSize.width + model.hudWing * 2 + model.stretch * 2)
                    .transition(.blurFade(scale: 0.85))
            }
        case .peek:
            if let alert = model.agents.alert {
                AgentPeekView(alert: alert, notch: model.notchSize, agents: model.agents)
                    .frame(width: model.notchSize.width + model.hudWing * 2)
                    .transition(.blurFade(scale: 0.85))
            }
        case .media, .ai:
            CompactView(model: model, media: media, notch: model.notchSize)
                .transition(.blurFade(scale: 0.8))
        case .closed:
            EmptyView()
        }
    }
}

// MARK: - Übergang mit Unschärfe

private struct BlurFade: ViewModifier {
    let active: Bool
    let scale: CGFloat
    func body(content: Content) -> some View {
        content
            .blur(radius: active ? 10 : 0)
            .opacity(active ? 0 : 1)
            .scaleEffect(active ? scale : 1, anchor: .top)
    }
}

extension AnyTransition {
    /// Rein: weich aus der Unschärfe. Raus: schnell ausblenden, damit beim Zusammenziehen
    /// nichts verschmiert oder gequetscht mitläuft.
    static func blurFade(scale: CGFloat) -> AnyTransition {
        .asymmetric(
            insertion: .modifier(active: BlurFade(active: true, scale: scale), identity: BlurFade(active: false, scale: scale))
                .animation(.easeOut(duration: 0.26)),
            removal: .opacity.animation(.easeIn(duration: 0.09)))
    }
}

// MARK: - Kompakt: links Cover (oder KI), rechts Wellenform (oder KI-Zustand)

struct CompactView: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var media: NowPlayingService
    let notch: CGSize

    var body: some View {
        let ai = model.agentIndicator
        HStack(spacing: 0) {
            Group {
                if model.shown == .media {
                    Artwork(image: media.artwork, width: 20, maxHeight: 20, radius: 4, flipKey: media.trackChange)
                } else {
                    AppIcon(bundleID: model.agents.leadApp, size: 18)
                }
            }
            .padding(.leading, 7)
            Spacer(minLength: 0)
            Group {
                if let ai, model.shown == .ai || ai != .done {
                    AgentStateGlyph(indicator: ai, dot: 3.4)
                } else if Pref.bool(Pref.compactWaveform) {
                    Waveform(playing: media.track?.playing ?? false, color: waveColor, height: 10, bar: 1.75, gap: 1.75)
                }
            }
            .padding(.trailing, 9)
        }
        .frame(height: notch.height)
    }

    private var waveColor: Color { Pref.string(Pref.nowPlayingColor) == "artwork" ? media.artworkColor : Palette.secondary }
}

// MARK: - HUD: Symbol und Name links, Balken rechts

struct HUDCompactView: View {
    let state: HUDState
    let notch: CGSize
    let stretch: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 20)
                Text(state.kind == .volume ? "Ton" : "Display")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .padding(.leading, 9)
            Spacer(minLength: 0)
            HStack(spacing: 7) {
                if Pref.bool(Pref.hudShowPercentage) {
                    Text("\(Int((shownLevel * 100).rounded()))")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Palette.secondary)
                }
                LevelBar(level: shownLevel)
                    .frame(width: 67.5 + stretch, height: 4.5)
            }
            .padding(.trailing, 11.5)
        }
        .frame(height: notch.height)
    }

    private var shownLevel: Double { state.muted ? 0 : state.level }

    private var symbol: String {
        switch state.kind {
        case .brightness: return state.level < 0.5 ? "sun.min.fill" : "sun.max.fill"
        case .volume:
            if state.muted || state.level == 0 { return "speaker.slash.fill" }
            if state.level < 0.34 { return "speaker.wave.1.fill" }
            if state.level < 0.67 { return "speaker.wave.2.fill" }
            return "speaker.wave.3.fill"
        }
    }
}

struct LevelBar: View {
    let level: Double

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

    private var fill: Color {
        switch Pref.string(Pref.hudProgressStyle) {
        case "accent": return .accentColor
        default: return .white
        }
    }

    private var glow: Color { Pref.string(Pref.hudProgressStyle) == "stylized" ? .white.opacity(0.55) : .clear }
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
                Artwork(image: media.artwork, width: 55.5, maxHeight: 44, radius: 6, flipKey: media.trackChange)
                    // Pausiert wird das Cover wie bei Alcove dunkler und blasser
                    .saturation(track.playing ? 1 : 0.55)
                    .opacity(track.playing ? 1 : 0.42)
                    .animation(.easeOut(duration: 0.3), value: track.playing)
                    .onTapGesture { media.openSourceApp() }
                    .frame(width: 55.5, height: 44, alignment: .topLeading)
                VStack(alignment: .leading, spacing: -2) {
                    Marquee(text: track.title, font: .system(size: 13.5, weight: .semibold), color: .white)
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

    private var waveColor: Color { Pref.string(Pref.nowPlayingColor) == "artwork" ? media.artworkColor : Palette.secondary }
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
            ControlButton(symbol: device, size: 18, dim: true) { AudioOutput.showMenu() }
                .offset(x: 130.5)
        }
        .frame(maxWidth: .infinity)
        .onAppear { device = AudioOutput.currentSymbol }
    }
}

struct ProgressRow: View {
    @ObservedObject var media: NowPlayingService
    let track: Track
    @State private var dragValue: Double?
    @State private var hovering = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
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
                Text("-" + format(max(0, track.duration - elapsed)))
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
    let text: String
    let font: Font
    let color: Color
    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0

    var body: some View {
        let overflow = textWidth > boxWidth + 1 && boxWidth > 0
        GeometryReader { g in
            TimelineView(.animation(minimumInterval: 1 / 60, paused: !overflow)) { ctx in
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
    let flipKey: Int
    @State private var angle: Double = 0

    var body: some View {
        let aspect = image.map { $0.size.height / max($0.size.width, 1) } ?? 1
        let h = min(maxHeight, width * aspect)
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
        .frame(width: width, height: h)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
        .onChange(of: flipKey) { _, _ in
            guard Pref.bool(Pref.artworkFlip) else { return }
            withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) { angle += 360 }
        }
    }
}

/// Sechs dünne Striche; pausiert werden sie zu Punkten.
struct Waveform: View {
    let playing: Bool
    let color: Color
    let height: CGFloat
    var bar: CGFloat = 2
    var gap: CGFloat = 2
    private let speeds: [Double] = [4.7, 6.9, 5.6, 7.8, 5.1, 6.3]
    private let phases: [Double] = [0, 1.3, 2.9, 4.1, 0.7, 3.6]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !playing)) { ctx in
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
