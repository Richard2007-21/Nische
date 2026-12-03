import AppKit
import SwiftUI

/// Probelauf: Zustände von außen auslösen, um Animationen aufzunehmen und zu messen, ohne die Maus zu bewegen.
/// Nur aktiv, wenn Nische mit `--probe` gestartet wurde. Befehle kommen als verteilte Mitteilung:
///
///     Nische --probe-send "hover open"      (mehrere Befehle mit Leerzeichen)
///
/// Befehle: hover, unhover, open, close, vol:<0…1>, bri:<0…1>, vol:<wert>:limit, laden (Mitteilung), cover (anderes Cover), frei (Maus wieder an)
@MainActor
enum Probe {
    static let name = Notification.Name("de.johann.nische.probe")
    /// Solange ein Probelauf steuert, hört die Notch nicht auf die Maus.
    static var active = false
    private static var coverTurn = 0

    static func listen(_ model: NotchModel) {
        DistributedNotificationCenter.default().addObserver(forName: name, object: nil, queue: .main) { n in
            let text = n.object as? String ?? ""
            MainActor.assumeIsolated { text.split(separator: " ").forEach { run(String($0), model) } }
        }
    }

    static func send(_ text: String) {
        DistributedNotificationCenter.default().postNotificationName(name, object: text, userInfo: nil, deliverImmediately: true)
    }

    private static func run(_ cmd: String, _ model: NotchModel) {
        let p = cmd.split(separator: ":").map(String.init)
        active = p[0] != "frei"
        switch p[0] {
        case "hover": model.setHovering(true)
        case "unhover": model.setHovering(false)
        case "open": model.setExpanded(true)
        case "close": model.setHovering(false); model.setExpanded(false)
        case "vol", "bri":
            let level = p.count > 1 ? Double(p[1]) ?? 0.5 : 0.5
            model.showHUD(HUDState(kind: p[0] == "vol" ? .volume : .brightness, level: level, muted: false),
                          atLimit: p.count > 2 && p[2] == "limit")
        case "laden":
            model.showNotice(Notice(symbol: "bolt.fill", label: "Laden", tint: AlcoveColor.charging,
                                    trailing: .battery(level: 64, charging: true)), duration: 3)
        case "cover":
            // Einfarbiges Testbild, jedes Mal eine andere Farbe
            coverTurn += 1
            let img = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { r in
                NSColor(hue: CGFloat(coverTurn % 5) / 5, saturation: 0.7, brightness: 0.9, alpha: 1).setFill()
                r.fill()
                NSColor.white.setFill()
                NSBezierPath(ovalIn: r.insetBy(dx: 60, dy: 60).offsetBy(dx: -30, dy: 20)).fill()
                return true
            }
            model.media.probeArtwork(img)
        default: break
        }
    }
}
