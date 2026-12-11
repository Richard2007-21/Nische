import AppKit

/// Hilfsprozesse, die mit Nische enden. Das Programm läuft in einer kleinen Hülle, die über eine Leitung an
/// Nisches Leben hängt: Endet Nische (auch per kill -9 oder Absturz), schließt das System die Leitung, die Hülle
/// liest das Ende und beendet das Programm. Ohne Abfrage-Schleife. Die Ausgabe des Programms kommt wie gewohnt
/// über `standardOutput`; `terminate()` am zurückgegebenen Prozess beendet auch das Programm.
enum Kindprozess {
    private static let huelle = """
    exec 3<&0
    "$@" </dev/null & L=$!
    (cat <&3 >/dev/null; kill $L 2>/dev/null) & W=$!
    exec 3<&-
    trap 'kill $L $W 2>/dev/null; exit 0' TERM
    wait $L
    kill $W 2>/dev/null
    """

    /// Prozess (noch nicht gestartet) und die Leitung, die der Aufrufer so lange festhalten muss, wie er läuft
    static func gebunden(_ programm: String, _ args: [String]) -> (Process, Pipe) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", huelle, "sh", programm] + args
        let leitung = Pipe()
        p.standardInput = leitung
        return (p, leitung)
    }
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
