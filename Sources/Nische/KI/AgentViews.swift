import SwiftUI

/// Kleines KI-Zeichen für den linken Flügel.
struct AgentMark: View {
    var size: CGFloat = 15
    var body: some View {
        Image(systemName: "sparkle")
            .font(.system(size: size * 0.85, weight: .semibold))
            .foregroundStyle(.white.opacity(0.9))
            .frame(width: size, height: size)
    }
}

/// Zustand als Punkte (Formensprache von Threepoint): Laufband = arbeitet, Punkt mit Kennzeichen = wartet,
/// weißer Punkt = fertig, verstreute graue Punkte = Fehler.
struct AgentStateGlyph: View {
    let indicator: AgentIndicator
    var dot: CGFloat = 4.2

    var body: some View {
        HStack(spacing: 5) {
            glyph.frame(width: dot * 6, height: dot * 3)
            if let n = count, n > 1 {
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

private extension Zustand {
    var label: String {
        switch self {
        case .frage: "wartet auf dich"
        case .fertig: "fertig"
        case .fehler: "Fehler"
        case .limit: "Limit erreicht"
        case .arbeitet: "arbeitet"
        case .ruhe: ""
        }
    }

    var symbol: String {
        switch self {
        case .frage: "hand.raised.fill"
        case .fertig: "checkmark"
        case .fehler: "exclamationmark.triangle.fill"
        case .limit: "hourglass"
        default: "sparkle"
        }
    }
}

/// Meldung, die aus der Notch herauskommt: was, wer, Klick öffnet den Chat.
struct AgentPeekView: View {
    let alert: AgentAlert
    let notch: CGSize
    @ObservedObject var agents: AgentMonitor
    @State private var hover = false

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: notch.height)
            HStack(spacing: 11) {
                Image(systemName: alert.state.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(.white.opacity(0.12)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(alert.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("\(alert.provider) \(alert.state.label)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .lineLimit(1)
                Spacer(minLength: 6)
                Image(systemName: "arrow.up.forward")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(hover ? 0.8 : 0.3))
            }
            .padding(.horizontal, 16)
            .frame(maxHeight: .infinity)
            .padding(.bottom, 4)
        }
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .onTapGesture { agents.open(alert.chatID) }
    }
}

/// Liste der laufenden, wartenden und ungesehen fertigen Chats (geöffnete Notch).
struct AgentListView: View {
    let chats: [Chat]
    @ObservedObject var agents: AgentMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(chats.prefix(3), id: \.id) { c in
                AgentRow(chat: c, unseen: agents.unseen.contains(AgentMonitor.key(c))) { agents.open(c.id) }
            }
            if chats.count > 3 {
                Text("+\(chats.count - 3) weitere")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.4))
                    .padding(.leading, 38)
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
        HStack(spacing: 10) {
            Group {
                if chat.zustand == .arbeitet {
                    AgentStateGlyph(indicator: .working(count: 1, tool: chat.werkzeug), dot: 3.2)
                } else {
                    Image(systemName: chat.zustand.symbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(chat.zustand == .fehler || chat.zustand == .limit ? 0.5 : 0.9))
                }
            }
            .frame(width: 26, height: 26)
            .background(Circle().fill(.white.opacity(0.08)))
            VStack(alignment: .leading, spacing: 1) {
                Text(chat.titel)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(unseen || chat.zustand != .fertig ? 1 : 0.6))
                Text("\(chat.anbieter.name) · \(chat.zustand == .arbeitet ? chat.tut : chat.zustand.label.prefix(1).uppercased() + chat.zustand.label.dropFirst())")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            if unseen { Circle().fill(Color(red: 0.25, green: 0.55, blue: 1)).frame(width: 6, height: 6) }
        }
        .padding(.horizontal, 6)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(hover ? 0.07 : 0)))
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
        .onTapGesture(perform: action)
    }
}
