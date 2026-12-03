import AppKit
import SwiftUI

/// Hof um die geöffnete Notch wie bei Alcove. Er besteht aus zwei Teilen, beide am 03.12.2026 an Alcove
/// gemessen (gestreifte Hintergründe, Dämpfung der Streifen → Stärke der Unschärfe; graue Fläche → Schatten):
///
/// 1. Weichzeichner: liegt fest an der Stelle der fertig geöffneten Form und wird nur ein- und ausgeblendet.
///    Direkt an der Form ist er am stärksten (σ ≈ 1,8 pt) und läuft bis ~78 pt Abstand stufenlos aus.
/// 2. Schatten: schwarz, hängt an der Form und macht jede Bewegung mit (auch das Überschwingen).
struct Halo: View {
    var width: CGFloat
    var height: CGFloat
    /// Ruhehöhe der Form, siehe NotchSilhouette
    var rest: CGFloat
    var ear: CGFloat
    var corner: CGFloat
    var openness: CGFloat
    var idle = false
    var peek = false
    var open: Bool
    /// Nur der Schatten, ohne Weichzeichner (Titelwechsel)
    var shadowOnly = false

    var body: some View {
        ZStack {
            HaloBlur(amount: open ? 1 : 0)
                .animation(open ? Motion.haloIn : Motion.haloOut, value: open)
            HaloShadow(width: width, height: height, rest: rest, ear: ear, corner: corner, openness: openness, idle: idle, peek: peek,
                       amount: open || shadowOnly ? 1 : 0)
        }
    }
}

// MARK: - Weichzeichner

private struct HaloBlur: View, Animatable {
    var amount: CGFloat
    var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }
    var body: some View { HaloBlurHost(amount: amount) }
}

private struct HaloBlurHost: NSViewRepresentable {
    let amount: CGFloat
    func makeNSView(context: Context) -> HaloBlurView { HaloBlurView() }
    func updateNSView(_ v: HaloBlurView, context: Context) { v.set(amount: amount) }
}

/// Stufenlos zunehmende Unschärfe hinter dem Fenster.
///
/// Dafür gibt es den privaten Filter „variableBlur“: Ein Bild bestimmt für jede Stelle, wie stark dort
/// weichgezeichnet wird. Er braucht eine eigene Schicht, die den Bildschirm hinter dem Fenster liefert
/// (CABackdropLayer, privat). Die Schicht aus NSVisualEffectView taugt dafür nicht: Sie rechnet mit einem
/// Achtel der Auflösung (scale 0,125), das Ergebnis ist grob gerastert. Hier steht `scale` auf 1.
final class HaloBlurView: NSView {
    /// Größe der geöffneten Form (ohne Ohren), für die das Verlaufsbild gerechnet ist
    static let full = CGSize(width: 345, height: 175)
    /// So weit reicht die Unschärfe über die Form hinaus
    static let reach: CGFloat = 80
    /// Stärke an der Form (Filterwert; ergibt gemessen σ ≈ 1,8 pt wie bei Alcove)
    static let radius = 1.03
    /// Anteil der vollen Stärke je Abstand zur Form in pt (aus Alcoves Verlauf zurückgerechnet)
    static let falloff: [(d: Double, a: Double)] = [
        (0, 1), (2, 0.985), (10, 0.975), (18, 0.94), (22, 0.92), (26, 0.885), (30, 0.84), (34, 0.77), (38, 0.67),
        (42, 0.54), (46, 0.44), (50, 0.345), (54, 0.255), (58, 0.19), (62, 0.12), (66, 0.075), (70, 0.045), (74, 0.03), (78, 0),
    ]

    private var backdrop: CALayer?
    private var applied = -1.0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        guard let type = NSClassFromString("CABackdropLayer") as? CALayer.Type,
              let filterType = NSClassFromString("CAFilter") as? NSObject.Type,
              let f = filterType.perform(NSSelectorFromString("filterWithType:"), with: "variableBlur")?.takeUnretainedValue() as? NSObject,
              let mask = Self.mask()
        else { return }
        let b = type.init()
        b.setValue(true, forKey: "windowServerAware")
        b.setValue(1.0, forKey: "scale")
        b.setValue("de.johann.nische.halo", forKey: "groupName")
        f.setValue("halo", forKey: "name")
        f.setValue(0.0, forKey: "inputRadius")
        f.setValue(mask, forKey: "inputMaskImage")
        f.setValue(true, forKey: "inputNormalizeEdges")
        b.filters = [f]
        b.isHidden = true
        layer?.addSublayer(b)
        backdrop = b
    }

    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        place()
    }

    private func place() {
        guard let b = backdrop else { return }
        let w = Self.full.width + 2 * Self.reach, h = Self.full.height + Self.reach
        let r = CGRect(x: bounds.midX - w / 2, y: bounds.maxY - h, width: w, height: h)
        if b.frame != r {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            b.frame = r
            CATransaction.commit()
        }
    }

    func set(amount: CGFloat) {
        guard let b = backdrop else { return }
        let r = Self.radius * Double(max(0, min(1, amount)))
        let on = r > 0.01
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if b.isHidden == on { b.isHidden = !on }
        if on, abs(r - applied) > 0.004 {
            b.setValue(r, forKeyPath: "filters.halo.inputRadius")
            applied = r
        }
        CATransaction.commit()
        place()
    }

    /// Verlaufsbild: Deckkraft = Anteil der vollen Unschärfe, aus dem Abstand zur geöffneten Form
    /// (abgerundetes Rechteck, nach oben offen).
    private static func mask() -> CGImage? {
        let w = Int(full.width + 2 * reach), h = Int(full.height + reach)
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let radius = 32.0
        let halfW = Double(full.width) / 2, bottom = Double(full.height)
        for y in 0..<h {
            for x in 0..<w {
                let ax = abs(Double(x) + 0.5 - Double(w) / 2), py = Double(y) + 0.5
                let qx = ax - halfW + radius
                let qy = py - bottom + radius
                let d = hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - radius
                px[(y * w + x) * 4 + 3] = UInt8((share(d) * 255).rounded())
            }
        }
        // Eigene Kopie der Bilddaten: Das Bild lebt länger als das Feld oben
        guard let provider = CGDataProvider(data: Data(px) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private static func share(_ d: Double) -> Double {
        guard d > 0 else { return 1 }
        for (lo, hi) in zip(falloff, falloff.dropFirst()) where d <= hi.d {
            return lo.a + (hi.a - lo.a) * (d - lo.d) / (hi.d - lo.d)
        }
        return 0
    }
}

// MARK: - Schatten

private struct HaloShadow: View, Animatable {
    var width: CGFloat
    var height: CGFloat
    var rest: CGFloat
    var ear: CGFloat
    var corner: CGFloat
    var openness: CGFloat
    var idle: Bool
    var peek: Bool
    var amount: CGFloat

    /// Ohr, Ecke und Öffnungsgrad kommen fertig animiert von außen (Rounding in NotchViews.swift)
    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(width, height), amount) }
        set { width = newValue.first.first; height = newValue.first.second; amount = newValue.second }
    }

    var body: some View {
        HaloShadowHost(width: width, height: height, rest: rest, ear: ear, corner: corner, openness: openness, idle: idle, peek: peek, amount: amount)
    }
}

private struct HaloShadowHost: NSViewRepresentable {
    let width: CGFloat
    let height: CGFloat
    let rest: CGFloat
    let ear: CGFloat
    let corner: CGFloat
    let openness: CGFloat
    let idle: Bool
    let peek: Bool
    let amount: CGFloat

    func makeNSView(context: Context) -> HaloShadowView { HaloShadowView() }
    func updateNSView(_ v: HaloShadowView, context: Context) {
        v.set(width: width, height: height, rest: rest, ear: ear, corner: corner, openness: openness, idle: idle, peek: peek, amount: amount)
    }
}

/// Schatten der Form. An Alcove gemessen: schwarz, Deckkraft ~0,6, weich über gut 20 pt, 6 pt nach unten versetzt.
final class HaloShadowView: NSView {
    static let opacity: Float = 0.61
    static let blur: CGFloat = 20
    static let drop: CGFloat = 6

    private let cast = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        cast.shadowColor = .black
        cast.shadowRadius = Self.blur
        cast.shadowOffset = CGSize(width: 0, height: -Self.drop)
        cast.shadowOpacity = 0
        layer?.addSublayer(cast)
    }

    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func set(width: CGFloat, height: CGFloat, rest: CGFloat, ear: CGFloat, corner: CGFloat, openness: CGFloat, idle: Bool, peek: Bool, amount: CGFloat) {
        let a = Float(max(0, min(1, amount)))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cast.frame = bounds
        cast.shadowOpacity = Self.opacity * a
        if a > 0.005 {
            // Form oben mittig; die Schicht rechnet von unten nach oben, darum gespiegelt
            // `width` ist der Körper; die Ohren kommen wie in NotchSilhouette dazu
            let k = NotchShape.overshoot(height: height, rest: rest)
            let t = max(0, min(ear * k, height / 2))
            let path = NotchShape(ear: t, corner: corner * k, open: openness, idle: idle, peek: peek)
                .path(in: CGRect(x: bounds.midX - width / 2 - t, y: 0, width: width + 2 * t, height: height)).cgPath
            var flip = CGAffineTransform(translationX: 0, y: bounds.height).scaledBy(x: 1, y: -1)
            cast.shadowPath = path.copy(using: &flip)
        }
        CATransaction.commit()
    }
}

// MARK: - Heller Rand

/// Heller Rand um die Form, an Alcove gemessen: weiß mit ~10 % Deckkraft, 1,5 pt breit, läuft nach oben aus
/// (unter der Notch-Höhe ist nichts mehr zu sehen, ab ~145 pt volle Stärke).
/// „Automatisch“ zeigt ihn nur vor dunklem Hintergrund. Das entscheidet nicht die App (sie dürfte den Bildschirm
/// gar nicht lesen), sondern der Fensterserver: Eine Schicht mit dem Bild hinter dem Fenster wird weichgezeichnet
/// und per Farbmatrix zu „weiß, deckend je dunkler der Hintergrund“ umgerechnet; sichtbar ist davon nur die Linie.
struct Outline: View, Animatable {
    var width: CGFloat
    var height: CGFloat
    var rest: CGFloat
    var ear: CGFloat
    var corner: CGFloat
    var openness: CGFloat
    var idle: Bool
    var peek: Bool
    var shift: CGFloat
    var auto: Bool

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(width, height), shift) }
        set { width = newValue.first.first; height = newValue.first.second; shift = newValue.second }
    }

    var body: some View {
        OutlineHost(width: width, height: height, rest: rest, ear: ear, corner: corner, openness: openness,
                    idle: idle, peek: peek, shift: shift, auto: auto)
    }
}

private struct OutlineHost: NSViewRepresentable {
    let width: CGFloat
    let height: CGFloat
    let rest: CGFloat
    let ear: CGFloat
    let corner: CGFloat
    let openness: CGFloat
    let idle: Bool
    let peek: Bool
    let shift: CGFloat
    let auto: Bool

    func makeNSView(context: Context) -> OutlineView { OutlineView() }
    func updateNSView(_ v: OutlineView, context: Context) {
        let k = NotchShape.overshoot(height: height, rest: rest)
        let t = max(0, min(ear * k, height / 2))
        let path = NotchShape(ear: t, corner: corner * k, open: openness, idle: idle, peek: peek)
            .path(in: CGRect(x: v.bounds.midX - width / 2 - t + shift, y: 0, width: width + 2 * t, height: height)).cgPath
        v.set(path: path, auto: auto)
    }
}

final class OutlineView: NSView {
    static let opacity: Float = 0.1
    static let lineWidth: CGFloat = 1.5
    /// Abstand von der Oberkante, ab dem der Rand beginnt, und ab dem er die volle Stärke hat
    static let fadeFrom: CGFloat = 37
    static let fadeTo: CGFloat = 145
    /// Helligkeit des Hintergrunds (0…1), bis zu der der Rand voll steht, und ab der er ganz verschwindet
    static let darkBelow: Float = 0.22
    static let goneAbove: Float = 0.42

    private let fade = CALayer()
    private let fadeMask = CAGradientLayer()
    private let line = CALayer()
    private let stroke = CAShapeLayer()
    private let white = CALayer()
    private var backdrop: CALayer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        fadeMask.colors = [CGColor.clear, CGColor.clear, CGColor.white, CGColor.white]
        fadeMask.startPoint = CGPoint(x: 0.5, y: 1)
        fadeMask.endPoint = CGPoint(x: 0.5, y: 0)
        fade.mask = fadeMask
        stroke.fillColor = nil
        stroke.strokeColor = .white
        stroke.lineWidth = Self.lineWidth
        line.mask = stroke
        line.opacity = Self.opacity
        white.backgroundColor = .white
        line.addSublayer(white)
        if let type = NSClassFromString("CABackdropLayer") as? CALayer.Type,
           let filterType = NSClassFromString("CAFilter") as? NSObject.Type,
           let blur = filterType.perform(NSSelectorFromString("filterWithType:"), with: "gaussianBlur")?.takeUnretainedValue() as? NSObject,
           let matrix = filterType.perform(NSSelectorFromString("filterWithType:"), with: "colorMatrix")?.takeUnretainedValue() as? NSObject {
            let b = type.init()
            b.setValue(true, forKey: "windowServerAware")
            b.setValue(0.25, forKey: "scale")
            b.setValue("de.johann.nische.outline", forKey: "groupName")
            blur.setValue(14.0, forKey: "inputRadius")
            blur.setValue(true, forKey: "inputNormalizeEdges")
            // Jede Ausgabe (Rot, Grün, Blau, Deckkraft) = k · (Schwelle − Helligkeit): weiß, deckend vor Dunklem
            let k = 1 / (Self.goneAbove - Self.darkBelow)
            let row: [Float] = [-k * 0.2126, -k * 0.7152, -k * 0.0722, 0, k * Self.goneAbove]
            var m = row + row + row + row
            matrix.setValue(NSValue(bytes: &m, objCType: "{CAColorMatrix=ffffffffffffffffffff}"), forKey: "inputColorMatrix")
            b.filters = [blur, matrix]
            b.isHidden = true
            line.addSublayer(b)
            backdrop = b
        }
        fade.addSublayer(line)
        layer?.addSublayer(fade)
    }

    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func set(path: CGPath, auto: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for l in [fade, fadeMask, line, stroke, white] where l.frame != bounds { l.frame = bounds }
        if let b = backdrop, b.frame != bounds { b.frame = bounds }
        let h = max(bounds.height, 1)
        fadeMask.locations = [0, NSNumber(value: Double(Self.fadeFrom / h)), NSNumber(value: Double(Self.fadeTo / h)), 1]
        // Form oben mittig; die Schicht rechnet von unten nach oben, darum gespiegelt
        var flip = CGAffineTransform(translationX: 0, y: bounds.height).scaledBy(x: 1, y: -1)
        stroke.path = path.copy(using: &flip)
        // Zu oder kompakt reicht die Form nicht in den sichtbaren Teil des Rands: dann ruht alles
        // (sonst würde der Fensterserver den Hintergrund dauernd weichzeichnen)
        let visible = path.boundingBoxOfPath.height > Self.fadeFrom + 0.5
        let useBackdrop = auto && backdrop != nil
        fade.isHidden = !visible
        white.isHidden = useBackdrop
        backdrop?.isHidden = !useBackdrop || !visible
        CATransaction.commit()
    }
}
