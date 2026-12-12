import AppKit

/// Wer hinter einem Chat steckt. Der Name steht im Tooltip; gleiche Anbieter aus T3 und aus eigenen Dateien
/// werden zusammengelegt, damit ein Chat nicht doppelt zählt.
enum Anbieter: Hashable {
    case claude, codex, gemini, cursor, opencode, copilot, kiro, pi, grok, goose
    /// Die ChatGPT-App (gleiches Zeichen wie Codex, aber eigener Name)
    case chatgpt
    case andere(name: String)

    /// T3 speichert pro Lauf die Instanz-ID (z. B. "claude-proxy"). Entscheidend ist ihr Treiber
    /// aus settings.json und bei ACP-Agenten die agentId.
    static func zu(treiber: String, agent: String? = nil) -> Anbieter {
        switch treiber {
        case "claudeAgent": return .claude
        case "codex": return .codex
        case "cursor": return .cursor
        case "opencode": return .opencode
        case "grok": return .grok
        case "kiro": return .kiro
        case "pi": return .pi
        case "muse": return .andere(name: L("Muse Code"))
        case "fx": return .andere(name: "fx")
        case "antigravity": return .andere(name: L("Antigravity"))
        case "acpRegistry":
            let k = (agent ?? "").lowercased()
            if k.hasPrefix("gemini") { return .gemini }
            if k.contains("copilot") { return .copilot }
            if k.hasPrefix("goose") { return .goose }
            if k.hasPrefix("claude") { return .claude }
            if k.hasPrefix("codex") { return .codex }
            if k.hasPrefix("cursor") { return .cursor }
            if k.hasPrefix("opencode") { return .opencode }
            if k.hasPrefix("kiro") { return .kiro }
            if k.hasPrefix("pi") { return .pi }
            if k.hasPrefix("grok") { return .grok }
            // Weitere Agenten aus der ACP-Registry (Devin, Cline, Amp, Droid …): Name lesbar machen
            let name = (agent ?? "ACP").split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
            return .andere(name: name)
        default:
            // Unbekannter Treiber: am Namen erkennen
            let k = treiber.lowercased()
            if k.contains("claude") { return .claude }
            if k.contains("codex") { return .codex }
            if k.contains("gemini") { return .gemini }
            return .andere(name: treiber)
        }
    }

    /// Anbieter einer Chat-App nach ihrem Namen (Richard 12.12.2026: In der Claude-App stand statt des Zeichens nur
    /// ein „C“, weil die Apps als „andere“ geführt wurden und für die kein Zeichen da ist)
    static func zu(appName n: String) -> Anbieter {
        switch n.lowercased() {
        case let k where k.contains("claude"): .claude
        case let k where k.contains("chatgpt") || k.contains("openai"): .chatgpt
        case let k where k.contains("gemini"): .gemini
        case let k where k.contains("copilot"): .copilot
        case let k where k.contains("grok"): .grok
        case let k where k.contains("cursor"): .cursor
        default: .andere(name: n)
        }
    }

    var name: String {
        switch self {
        case .claude: L("Claude")
        case .codex: L("Codex")
        case .gemini: L("Gemini")
        case .cursor: L("Cursor")
        case .opencode: "OpenCode"
        case .copilot: L("Copilot")
        case .kiro: L("Kiro")
        case .pi: L("Pi")
        case .grok: L("Grok")
        case .goose: L("Goose")
        case .chatgpt: "ChatGPT"
        case .andere(let n): n
        }
    }
}
