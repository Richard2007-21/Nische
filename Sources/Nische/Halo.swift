import AppKit
import SwiftUI

/// Hof um die geöffnete Notch wie bei Alcove: Zum Rand der Form hin wird der Hintergrund dunkler und
/// weichgezeichnet (Menüleisten-Symbole neben der Notch verschwimmen). An Alcove gemessen (03.12.2026):
/// direkt am Rand etwa 25 % dunkler, nach rund 40 pt nichts mehr; unten reicht er etwa 5 pt weiter.
///
/// Breite, Höhe und Stärke laufen über dieselbe Feder wie die Form, der Hof wächst also mit ihr mit.
struct Halo: View, Animatable {
    var width: CGFloat
    var height: CGFloat
    var amount: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(width, height), amount) }
        set { width = newValue.first.first; height = newValue.first.second; amount = newValue.second }
    }

    var body: some View { HaloHost(width: width, height: height, amount: amount) }
}

private struct HaloHost: NSViewRepresentable {
    let width: CGFloat
    let height: CGFloat
    let amount: CGFloat

    func makeNSView(context: Context) -> HaloView { HaloView() }
    func updateNSView(_ v: HaloView, context: Context) { v.set(width: width, height: height, amount: amount) }
}

final class HaloView: NSView {
    /// So weit reicht der Hof über die Form hinaus (seitlich; unten kommt `drop` dazu)
    static let spread: CGFloat = 64
    static let drop: CGFloat = 5
    /// Größe der geöffneten Form, für die das Verlaufsbild gerechnet ist
    static let full = CGSize(width: 345, height: 175)
    static let darkness: Float = 0.45

    /// Zwei Weichzeichner übereinander, jeder läuft nach außen weich aus: außen ein schwacher, direkt an der
    /// Form ein starker. So nimmt die Unschärfe zur Form hin zu wie bei Alcove. (Der private Filter
    /// „variableBlur“ wäre dafür gedacht, stuft hinter dem Fenster aber nur grob ab und rastert sichtbar.)
    private let far = Ring(radius: 3.0) { d in max(0, min(1, (58 - d) / 24)) }
    private let near = Ring(radius: 6.0) { d in max(0, min(1, (26 - d) / 22)) }
    private let dim = NSImageView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        addSubview(far.view)
        addSubview(near.view)
        if let g = Self.image({ d in max(0, Self.shadow(d, sigma: 15) - 0.004) }) { dim.image = NSImage(cgImage: g, size: NSSize(width: g.width, height: g.height)) }
        dim.imageScaling = .scaleAxesIndependently
        dim.alphaValue = 0
        addSubview(dim)
    }

    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func set(width: CGFloat, height: CGFloat, amount: CGFloat) {
        let a = max(0, min(1, amount))
        let on = a > 0.01
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dim.alphaValue = CGFloat(Self.darkness) * a
        // Rechteck der Form plus Hof, oben bündig mit dem Fenster (AppKit: y nach oben)
        let s = Self.spread
        let r = CGRect(x: bounds.midX - width / 2 - s, y: bounds.maxY - height - s - Self.drop,
                       width: width + 2 * s, height: height + s + Self.drop)
        if on { dim.frame = r }
        far.set(frame: r, amount: a, on: on)
        near.set(frame: r, amount: a, on: on)
        CATransaction.commit()
    }

    /// Ein Weichzeichner hinter dem Fenster mit eigener Stärke, nach außen weich ausgeblendet.
    private final class Ring {
        let view = NSVisualEffectView()
        private let mask = CALayer()
        private let radius: Double
        private weak var backdrop: CALayer?
        private var applied = -1.0

        init(radius: Double, alpha: (Double) -> Double) {
            self.radius = radius
            view.blendingMode = .behindWindow
            view.state = .active
            view.material = .hudWindow
            view.isHidden = true
            mask.contents = HaloView.image(alpha)
            mask.contentsGravity = .resize
        }

        func set(frame: CGRect, amount: CGFloat, on: Bool) {
            if view.isHidden == on { view.isHidden = !on }
            guard on else { return }
            view.frame = frame
            mask.frame = CGRect(origin: .zero, size: frame.size)
            if view.layer?.mask !== mask { view.layer?.mask = mask }
            blur(radius * Double(amount))
        }

        /// Der Weichzeichner des Systems tönt den Hintergrund und ist viel zu stark. Hier wird sein Filter
        /// durch einen schlichten ersetzt (CAFilter „gaussianBlur“, privat) und die Tönung ausgeblendet.
        /// AppKit baut die Schichten gelegentlich neu auf, darum wird die Schicht bei Bedarf neu gesucht.
        private func blur(_ r: Double) {
            if backdrop == nil { backdrop = HaloView.find("Backdrop", in: view.layer); applied = -1 }
            guard let b = backdrop else { return }
            if abs(r - applied) > 0.02 || b.filters?.count != 1 {
                guard let type = NSClassFromString("CAFilter") as? NSObject.Type,
                      let f = type.perform(NSSelectorFromString("filterWithType:"), with: "gaussianBlur")?.takeUnretainedValue() as? NSObject
                else { return }
                f.setValue(r, forKey: "inputRadius")
                f.setValue(true, forKey: "inputNormalizeEdges")
                b.filters = [f]
                applied = r
            }
            for other in b.superlayer?.sublayers ?? [] where other !== b && !other.isHidden { other.isHidden = true }
        }
    }

    /// Deckkraft eines weichen Schattens im Abstand d vom Rand (Form um 4 pt vergrößert, Unschärfe σ)
    private static func shadow(_ d: Double, sigma: Double) -> Double {
        0.5 * erfc(-(4 - d) / (sigma * 2.0.squareRoot()))
    }

    fileprivate static func find(_ name: String, in layer: CALayer?) -> CALayer? {
        guard let layer else { return nil }
        if String(describing: type(of: layer)).contains(name) { return layer }
        for c in layer.sublayers ?? [] { if let f = find(name, in: c) { return f } }
        return nil
    }

    /// Schwarzes Bild für die geöffnete Form samt Hof. `alpha` bestimmt die Deckkraft aus dem Abstand zum Rand
    /// der Form (innen negativ). Die Form ist 5 pt nach unten versetzt gerechnet, oben gibt es keinen Abfall.
    fileprivate static func image(_ alpha: (Double) -> Double) -> CGImage? {
        let w = Int(full.width + 2 * spread), h = Int(full.height + spread + drop)
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let radius = 32.0
        let halfW = Double(full.width) / 2, bottom = Double(full.height) + Double(drop)
        // Ohren der geöffneten Form: oben läuft sie auf jeder Seite ~23 pt breiter aus (über ~18 pt Höhe)
        let earW = 23.0, earH = 18.0
        for y in 0..<h {
            for x in 0..<w {
                let ax = abs(Double(x) + 0.5 - Double(w) / 2), py = Double(y) + 0.5
                // Abstand zum abgerundeten Rechteck, das nach oben unbegrenzt weiterläuft
                let qx = ax - halfW + radius
                let qy = py - bottom + radius
                var d = hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - radius
                // … und zu den Ohren
                let t = 1 - min(py, earH) / earH
                d = min(d, hypot(max(ax - halfW - earW * t * t, 0), max(py - earH, 0)))
                px[(y * w + x) * 4 + 3] = UInt8((max(0, min(1, alpha(d))) * 255).rounded())
            }
        }
        // Eigene Kopie der Bilddaten: Das Bild lebt länger als das Feld oben
        guard let provider = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
