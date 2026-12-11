import AppKit
import SwiftUI

/// Hover, das auch funktioniert, wenn Nische nicht die aktive App ist (SwiftUIs onHover meldet im
/// nicht aktivierenden Notch-Fenster nichts). Klicks gehen durch.
private struct HoverArea: NSViewRepresentable {
    let onChange: (Bool) -> Void

    final class Tracker: NSView {
        var onChange: (Bool) -> Void = { _ in }
        /// Gemeldeter Stand. macOS meldet das Verlassen nicht immer: Wird die Fläche unter dem Zeiger neu angelegt
        /// (bei jeder Bewegung der Notch) und der Zeiger ist weg, bevor sie wieder greift, bliebe die Markierung stehen
        /// (Richard, 04.12.2026: zwei Knöpfe zugleich markiert). Darum wird nachgeprüft, solange „darauf“ gilt.
        private var innen = false
        private var pruefer: Timer?

        private func setze(_ neu: Bool) {
            guard neu != innen else { return }
            innen = neu
            onChange(neu)
            pruefer?.invalidate(); pruefer = nil
            guard neu else { return }
            let t = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { guard let self else { return }; if !self.zeigerInnen { self.setze(false) } }
            }
            t.tolerance = 0.05
            RunLoop.main.add(t, forMode: .common)
            pruefer = t
        }

        /// Steht der Zeiger wirklich auf der Fläche?
        private var zeigerInnen: Bool {
            guard let window, window.isVisible, !isHiddenOrHasHiddenAncestor else { return false }
            return bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                           owner: self))
            if innen, !zeigerInnen { setze(false) }
        }
        override func mouseEntered(with event: NSEvent) { setze(true) }
        override func mouseExited(with event: NSEvent) { setze(false) }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { setze(false) }
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        deinit { pruefer?.invalidate() }
    }

    func makeNSView(context: Context) -> Tracker { let t = Tracker(); t.onChange = onChange; return t }
    func updateNSView(_ t: Tracker, context: Context) { t.onChange = onChange }
}

extension View {
    func alwaysHover(_ action: @escaping (Bool) -> Void) -> some View { overlay(HoverArea(onChange: action)) }
}
