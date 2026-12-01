import AppKit

/// Nische ist nur deutsch; L() bleibt, damit übernommene Bausteine aus BarDrop passen.
func L(_ english: String, _ german: String) -> String { german }

enum Format {
    static func percent(_ value: Int) -> String { "\(value) %" }
}

/// Menüeintrag mit Closure statt Target/Action.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, key: String = "",
         modifiers: NSEvent.ModifierFlags = .command, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: key)
        keyEquivalentModifierMask = modifiers
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) not supported") }

    @objc private func fire() { handler() }
}
