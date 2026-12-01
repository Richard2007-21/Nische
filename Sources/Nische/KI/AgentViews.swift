import SwiftUI

/// Zustand als Punkte (Formensprache von Threepoint): Laufband = arbeitet, Punkt mit Kennzeichen = wartet,
/// weißer Punkt = fertig, verstreute graue Punkte = Fehler.
struct AgentStateGlyph: View {
    let indicator: AgentIndicator
    var dot: CGFloat = 4.2
    var showCount = true

    var body: some View {
        HStack(spacing: 5) {
            glyph.frame(width: dot * 6, height: dot * 3)
            if showCount, let n = count, n > 1 {
                Text("\(n)")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
    }

    private var count: Int? {
        switch indicator {
        case .working(let n, _), .waiting(let n): n
        default: nil
        }
    }

    @ViewBuilder private var glyph: some View {
        switch indicator {
        case .working: DotMarquee(dot: dot)
        case .waiting: WaitingDot(dot: dot)
        case .done: Circle().fill(.white).frame(width: dot * 1.5, height: dot * 1.5)
        case .error:
            ZStack {
                Circle().frame(width: dot, height: dot).offset(x: -dot * 1.4, y: dot * 0.5)
                Circle().frame(width: dot, height: dot).offset(x: dot * 0.2, y: -dot * 0.6)
                Circle().frame(width: dot, height: dot).offset(x: dot * 1.5, y: dot * 0.3)
            }
            .foregroundStyle(.white.opacity(0.45))
        }
    }
}

/// Drei Punkte gleiten gleichmäßig nach rechts und werden am Rand kleiner und blasser.
private struct DotMarquee: View {
    let dot: CGFloat
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate * 0.55
            Canvas { g, size in
                for i in 0..<4 {
                    let p = (t + Double(i) / 4).truncatingRemainder(dividingBy: 1)
                    let fade = sin(p * .pi)
                    let d = dot * (0.45 + 0.55 * fade)
                    let x = size.width * p
                    let r = CGRect(x: x - d / 2, y: size.height / 2 - d / 2, width: d, height: d)
                    g.fill(Path(ellipseIn: r), with: .color(.white.opacity(0.25 + 0.75 * fade)))
                }
            }
        }
    }
}

/// Großer Punkt mit kleinem Kennzeichen oben rechts, atmet leicht.
private struct WaitingDot: View {
    let dot: CGFloat
    @State private var on = false
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Circle().fill(.white).frame(width: dot * 2, height: dot * 2)
            Circle().fill(Color(red: 1, green: 0.36, blue: 0.32))
                .frame(width: dot * 1.05, height: dot * 1.05)
                .overlay(Circle().stroke(.black, lineWidth: 1.2))
                .offset(x: dot * 0.45, y: -dot * 0.35)
        }
        .scaleEffect(on ? 1.08 : 0.94)
        .opacity(on ? 1 : 0.7)
        .onAppear { withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { on = true } }
    }
}

/// Meldung wie die HUDs: links App-Symbol und Zustand, rechts das Zeichen. Klick öffnet den Chat.
struct AgentPeekView: View {
    let alert: AgentAlert
    let notch: CGSize
    @ObservedObject var agents: AgentMonitor

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                AppIcon(bundleID: alert.app, size: 18)
                Text(alert.state.short)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .padding(.leading, 9)
            Spacer(minLength: 0)
            AgentStateGlyph(indicator: alert.state == .frage ? .waiting(count: 1)
                            : alert.state == .fertig ? .done : .error, dot: 3.4)
                .padding(.trailing, 13)
        }
        .frame(height: notch.height)
        .contentShape(Rectangle())
        .onTapGesture { agents.open(alert.chatID) }
    }
}

/// Laufende, wartende und ungesehen fertige Chats (geöffnete Notch ohne Musik).
struct AgentListView: View {
    let chats: [Chat]
    @ObservedObject var agents: AgentMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(chats.prefix(3), id: \.id) { c in
                AgentRow(chat: c, unseen: agents.unseen.contains(AgentMonitor.key(c))) { agents.open(c.id) }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct AgentRow: View {
    let chat: Chat
    let unseen: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 11) {
            AppIcon(bundleID: AgentMonitor.app(of: chat), size: 26)
            VStack(alignment: .leading, spacing: 0) {
                Text(chat.titel)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(unseen || chat.zustand != .fertig ? .white : Palette.secondary)
                Text(chat.zustand == .arbeitet ? chat.tut : chat.zustand.short)
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            if chat.zustand == .arbeitet {
                AgentStateGlyph(indicator: .working(count: 1, tool: chat.werkzeug), dot: 3)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.hover.opacity(hover ? 1 : 0)))
        .contentShape(Rectangle())
        .alwaysHover { h in withAnimation(.easeOut(duration: 0.14)) { hover = h } }
        .onTapGesture(perform: action)
    }
}

extension Zustand {
    var short: String {
        switch self {
        case .frage: "Wartet"
        case .fertig: "Fertig"
        case .fehler: "Fehler"
        case .limit: "Limit"
        case .arbeitet: "Arbeitet"
        case .ruhe: ""
        }
    }
}
