import AppKit
import SwiftUI

private let spring = Animation.spring(response: 0.42, dampingFraction: 0.82)

struct NotchRootView: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var media: NowPlayingService

    var body: some View {
        let size = model.shapeSize
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                NotchShape(top: model.topRadius, bottom: model.bottomRadius)
                    .fill(Color.black)
                content
                    .padding(.horizontal, model.topRadius)
                    .frame(width: size.width, height: size.height, alignment: .top)
            }
            .frame(width: size.width, height: size.height)
            .clipShape(NotchShape(top: model.topRadius, bottom: model.bottomRadius))
            .shadow(color: .black.opacity(model.expanded ? 0.45 : 0), radius: 18, y: 6)
            .contentShape(NotchShape(top: model.topRadius, bottom: model.bottomRadius))
            .onTapGesture { if !model.expanded { model.setExpanded(true) } }
            .contextMenu { NotchMenu(media: media) }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(model.hidden ? 0 : 1)
        .animation(spring, value: model.phaseKey)
        .animation(spring, value: model.notchSize)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var content: some View {
        if model.expanded {
            ExpandedView(model: model, media: media, agents: model.agents)
                .transition(.blurFade(scale: 0.86))
        } else if let hud = model.hud {
            HUDCompactView(state: hud, notch: model.notchSize, wing: model.hudWing)
                .transition(.blurFade(scale: 0.8))
        } else if let alert = model.peek {
            AgentPeekView(alert: alert, notch: model.notchSize, agents: model.agents)
                .id(alert.id)
                .transition(.blurFade(scale: 0.85))
        } else if model.hasCompact {
            CompactView(model: model, media: media, notch: model.notchSize, wing: model.mediaWing)
                .transition(.blurFade(scale: 0.8))
        }
    }
}

// MARK: - Übergang mit Unschärfe

private struct BlurFade: ViewModifier {
    let active: Bool
    let scale: CGFloat
    func body(content: Content) -> some View {
        content
            .blur(radius: active ? 8 : 0)
            .opacity(active ? 0 : 1)
            .scaleEffect(active ? scale : 1, anchor: .top)
    }
}

extension AnyTransition {
    static func blurFade(scale: CGFloat) -> AnyTransition {
        .modifier(active: BlurFade(active: true, scale: scale), identity: BlurFade(active: false, scale: scale))
    }
}

// MARK: - Kompakt: links Cover oder KI, rechts Wellenform oder KI-Zustand

struct CompactView: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var media: NowPlayingService
    let notch: CGSize
    let wing: CGFloat

    var body: some View {
        let ai = model.agentIndicator
        let music = model.showsCompactMedia
        HStack(spacing: 0) {
            Group {
                if music {
                    Artwork(image: media.artwork, size: notch.height - 12, radius: 5, flipKey: media.trackChange)
                } else {
                    AgentMark(size: 15)
                }
            }
            .frame(width: wing, height: notch.height)
            Color.clear.frame(width: notch.width)
            Group {
                if let ai {
                    AgentStateGlyph(indicator: ai)
                } else if Pref.bool(Pref.compactWaveform) {
                    Waveform(playing: media.track?.playing ?? false, color: barColor, barWidth: 2.6, maxHeight: 13)
                }
            }
            .frame(width: wing, height: notch.height)
        }
    }

    private var barColor: Color { Pref.string(Pref.nowPlayingColor) == "mono" ? .white : media.artworkColor }
}

// MARK: - HUD: Symbol links, Balken rechts

struct HUDCompactView: View {
    let state: HUDState
    let notch: CGSize
    let wing: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: wing, height: notch.height)
            Color.clear.frame(width: notch.width)
            HStack(spacing: 6) {
                LevelBar(level: state.muted ? 0 : state.level)
                    .frame(height: 6)
                if Pref.bool(Pref.hudShowPercentage) {
                    Text("\(Int((state.muted ? 0 : state.level) * 100))")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(width: 22, alignment: .trailing)
                }
            }
            .padding(.horizontal, 14)
            .frame(width: wing, height: notch.height)
        }
    }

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
                Capsule().fill(.white.opacity(0.18))
                Capsule()
                    .fill(fill)
                    .frame(width: max(0, g.size.width * level))
                    .shadow(color: glow, radius: 4)
            }
        }
        .animation(.spring(response: 0.25, dampingFraction: 0.9), value: level)
    }

    private var fill: AnyShapeStyle {
        switch Pref.string(Pref.hudProgressStyle) {
        case "white": return AnyShapeStyle(Color.white)
        case "accent": return AnyShapeStyle(Color.accentColor)
        default: return AnyShapeStyle(LinearGradient(colors: [.white.opacity(0.75), .white], startPoint: .leading, endPoint: .trailing))
        }
    }

    private var glow: Color { Pref.string(Pref.hudProgressStyle) == "stylized" ? .white.opacity(0.45) : .clear }
}

// MARK: - Geöffnet

struct ExpandedView: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var media: NowPlayingService
    @ObservedObject var agents: AgentMonitor

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: model.notchSize.height)
            let chats = agents.relevant
            let showMedia = Pref.bool(Pref.enableNowPlaying) && media.track != nil
            Group {
                if showMedia, let track = media.track, !chats.isEmpty {
                    HStack(alignment: .top, spacing: 18) {
                        ExpandedMediaView(media: media, track: track)
                        Rectangle().fill(.white.opacity(0.08)).frame(width: 1).padding(.vertical, 4)
                        AgentListView(chats: chats, agents: agents)
                            .frame(width: 210)
                    }
                } else if showMedia, let track = media.track {
                    ExpandedMediaView(media: media, track: track)
                } else if !chats.isEmpty {
                    AgentListView(chats: chats, agents: agents)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "music.note")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(.white.opacity(0.35))
                        Text("Nichts wird abgespielt")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 14)
        }
    }
}

struct ExpandedMediaView: View {
    @ObservedObject var media: NowPlayingService
    let track: Track

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Artwork(image: media.artwork, size: 62, radius: 12, flipKey: media.trackChange)
                    .onTapGesture { media.openSourceApp() }
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(track.artist.isEmpty ? track.album : track.artist)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                Waveform(playing: track.playing, color: color, barWidth: 3, maxHeight: 18)
                    .frame(width: 26, height: 22)
            }
            ProgressRow(media: media, track: track)
            HStack(spacing: 34) {
                ControlButton(symbol: "backward.fill", size: 17) { media.previous() }
                ControlButton(symbol: track.playing ? "pause.fill" : "play.fill", size: 24) { media.togglePlayPause() }
                ControlButton(symbol: "forward.fill", size: 17) { media.next() }
            }
        }
    }

    private var color: Color { Pref.string(Pref.nowPlayingColor) == "mono" ? .white : media.artworkColor }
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
                Text(format(elapsed)).frame(width: 38, alignment: .leading)
                GeometryReader { g in
                    let p = track.duration > 0 ? elapsed / track.duration : 0
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18))
                        Capsule().fill(.white).frame(width: g.size.width * min(max(p, 0), 1))
                    }
                    .frame(height: hovering || dragValue != nil ? 8 : 5)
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
                .frame(height: 14)
                .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
                Text("-" + format(max(0, track.duration - elapsed))).frame(width: 42, alignment: .trailing)
            }
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.5))
        }
    }

    private func format(_ s: Double) -> String {
        guard s.isFinite else { return "0:00" }
        let t = Int(s.rounded(.down))
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t % 3600 / 60, t % 60)
                         : String(format: "%d:%02d", t / 60, t % 60)
    }
}

struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    let action: () -> Void
    @State private var hover = false
    @State private var pressed = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(.white)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: size + 18, height: size + 10)
            .background(Circle().fill(.white.opacity(hover ? 0.12 : 0)))
            .scaleEffect(pressed ? 0.86 : 1)
            .contentShape(Circle())
            .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
            .onTapGesture {
                withAnimation(.spring(response: 0.2, dampingFraction: 0.6)) { pressed = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { pressed = false }
                }
                action()
            }
    }
}

// MARK: - Bausteine

struct Artwork: View {
    let image: NSImage?
    let size: CGFloat
    let radius: CGFloat
    let flipKey: Int
    @State private var angle: Double = 0

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.1)
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.42, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        .onChange(of: flipKey) { _, _ in
            guard Pref.bool(Pref.artworkFlip) else { return }
            withAnimation(.spring(response: 0.55, dampingFraction: 0.75)) { angle += 360 }
        }
    }
}

/// Animierte Balken (keine echte Audioanalyse).
struct Waveform: View {
    let playing: Bool
    let color: Color
    let barWidth: CGFloat
    let maxHeight: CGFloat
    private let speeds: [Double] = [5.1, 7.3, 6.2, 8.4]
    private let phases: [Double] = [0, 1.7, 3.1, 4.6]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: !playing)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: barWidth * 0.9) {
                ForEach(0..<4, id: \.self) { i in
                    let v = playing
                        ? 0.35 + 0.65 * abs(sin(t * speeds[i] * 0.5 + phases[i]) * cos(t * speeds[(i + 1) % 4] * 0.23))
                        : 0.18
                    Capsule()
                        .fill(color)
                        .frame(width: barWidth, height: max(barWidth, maxHeight * v))
                }
            }
            .animation(.easeOut(duration: 0.25), value: playing)
        }
        .frame(height: maxHeight)
    }
}

struct NotchMenu: View {
    @ObservedObject var media: NowPlayingService

    var body: some View {
        if let t = media.track {
            Button(t.playing ? "Pause" : "Abspielen") { media.togglePlayPause() }
            Button("Nächster Titel") { media.next() }
            Button("Vorheriger Titel") { media.previous() }
            Divider()
            Button("In App zeigen") { media.openSourceApp() }
            Button("Titel kopieren") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString([t.title, t.artist].filter { !$0.isEmpty }.joined(separator: " – "), forType: .string)
            }
            Divider()
        }
        Button("Einstellungen …") { AppDelegate.shared?.openSettings() }
        Button("Nische beenden") { NSApp.terminate(nil) }
    }
}
