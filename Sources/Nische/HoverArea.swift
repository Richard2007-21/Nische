import AppKit
import SwiftUI

/// Hover, das auch funktioniert, wenn Nische nicht die aktive App ist (SwiftUIs onHover meldet im
/// nicht aktivierenden Notch-Fenster nichts). Klicks gehen durch.
private struct HoverArea: NSViewRepresentable {
    let onChange: (Bool) -> Void

    final class Tracker: NSView {
        var onChange: (Bool) -> Void = { _ in }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                           owner: self))
        }
        override func mouseEntered(with event: NSEvent) { onChange(true) }
        override func mouseExited(with event: NSEvent) { onChange(false) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Tracker { let t = Tracker(); t.onChange = onChange; return t }
    func updateNSView(_ t: Tracker, context: Context) { t.onChange = onChange }
}

extension View {
    func alwaysHover(_ action: @escaping (Bool) -> Void) -> some View { overlay(HoverArea(onChange: action)) }
}
