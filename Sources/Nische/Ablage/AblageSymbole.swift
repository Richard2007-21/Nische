import AppKit
import SwiftUI

// Symbole der Aktionen in der Ablage: echte App-, Ordner-, Papierkorb- und AirDrop-Symbole des Systems,
// Teilen, Zwischenablage und Erweiterungen als eigene Kacheln im Raster der App-Symbole von macOS.
// Hell oder dunkel folgt dem Erscheinungsbild von macOS (wie die App-Symbole daneben).

/// Hell oder dunkel für die eigenen Kacheln: folgt dem Erscheinungsbild von macOS, nicht dem der App.
/// Die Notch ist immer schwarz, die App-Symbole darin aber hell oder dunkel je nach System.
final class IconAppearance: ObservableObject {
    static let shared = IconAppearance()
    @Published private(set) var isDark: Bool
    private var observers: [NSObjectProtocol] = []

    private init() {
        isDark = Self.systemIsDark
        // Wechsel des Erscheinungsbilds (auch der automatische am Abend)
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                let dark = Self.systemIsDark
                if dark != self.isDark { self.isDark = dark }
            })
    }

    /// Nur für die Bildprüfung: hell oder dunkel erzwingen
    func fuerRender(dunkel: Bool) { isDark = dunkel }

    /// Erscheinungsbild von macOS, jedes Mal frisch aus den globalen Einstellungen
    static var systemIsDark: Bool {
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        return (CFPreferencesCopyAppValue("AppleInterfaceStyle" as CFString, kCFPreferencesAnyApplication) as? String) == "Dark"
    }
}

private struct ColorfulIconsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Erweiterungs-Symbole bleiben hier farbig, auch im dunklen Stil (Einstellungen, Listen)
    var colorfulIcons: Bool {
        get { self[ColorfulIconsKey.self] }
        set { self[ColorfulIconsKey.self] = newValue }
    }
}

/// Form der App-Symbole von macOS 26, nachgemessen an den Symbolen des Systems (Rechner, Notizen bei 256 pt):
/// Die Kachel nimmt 824 von 1024 Punkten ein (80,5 %), die Ecken sind „continuous“ mit 26 % der Kachel.
enum AppIconShape {
    static let bodyFraction: CGFloat = 824.0 / 1024.0
    static let cornerFraction: CGFloat = 0.26

    static func shape(_ size: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: size * cornerFraction, style: .continuous)
    }
}

/// Grund einer Kachel: hell mit dem übergebenen Verlauf, dunkel wie die App-Symbole im dunklen Symbolstil von
/// macOS (nachgemessen am Rechner und an Nachrichten): neutral grau von 11,8 % oben bis 6,3 % unten, eine
/// Lichtkante oben und eine schwächere unten.
struct AppIconBackground: View {
    let size: CGFloat
    let dark: Bool
    let light: LinearGradient
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let shape = AppIconShape.shape(size)
        if dark {
            shape
                .fill(LinearGradient(colors: [Color(white: 0.122), Color(white: 0.056)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(rim(shape))
                .frame(width: size, height: size)
        } else {
            shape
                .fill(light)
                .overlay(shape.strokeBorder(Color.black.opacity(0.1), lineWidth: max(0.5, size / 60)))
                .frame(width: size, height: size)
        }
    }

    /// Lichtkante wie bei macOS: eine scharfe helle Linie genau auf dem Rand, oben am hellsten, unten schwächer,
    /// an den Seiten fast nichts; dazu ein kurzer Schein nach innen. Stärke hängt von der Größe in Bildpunkten ab.
    private func rim(_ shape: RoundedRectangle) -> some View {
        let pixels = size * displayScale
        let large = max(0, min(1, (pixels - 60) / 240))
        let px = 1 / displayScale
        let line = max(1.5 * px, size * 0.007)
        return ZStack {
            shape.strokeBorder(Self.light(0.06 + 0.06 * large), lineWidth: max(3 * px, size * 0.02))
            shape.strokeBorder(Self.light(0.14 + 0.58 * large), lineWidth: line)
        }
    }

    /// Helligkeit der Kante je Richtung, gemessen (Winkel wie in der Mathematik: 90° oben, 0° rechts, -90° unten)
    private static let edgeLight: [(angle: Double, light: Double)] = [
        (90, 1), (75, 0.95), (60, 0.9), (52, 0.6), (45, 0.4), (38, 0.25), (30, 0.06), (15, 0),
        (0, 0.05), (-30, 0.1), (-45, 0.35), (-60, 0.7), (-75, 0.65), (-90, 0.6)
    ]

    /// Weiß mit der Helligkeit je Richtung als Kreisverlauf um die Mitte der Kachel. SwiftUI zählt die Winkel im
    /// Uhrzeigersinn ab rechts, also unten 90°, oben 270°
    private static func light(_ alpha: Double) -> AngularGradient {
        var stops: [Gradient.Stop] = []
        for (angle, light) in edgeLight {
            let right = (-angle + 360).truncatingRemainder(dividingBy: 360)
            let left = (180 + angle + 360).truncatingRemainder(dividingBy: 360)
            for location in Set([right, left]) {
                stops.append(.init(color: .white.opacity(alpha * light), location: location / 360))
            }
        }
        stops.sort { $0.location < $1.location }
        let east = Color.white.opacity(alpha * 0.1)
        return AngularGradient(stops: [.init(color: east, location: 0)] + stops.filter { $0.location > 0 && $0.location < 1 }
                                   + [.init(color: east, location: 1)],
                               center: .center)
    }
}

extension View {
    /// Schatten unter einer Kachel wie unter App-Symbolen: kurz und nach unten
    func appIconShadow(size: CGFloat) -> some View {
        shadow(color: .black.opacity(0.2), radius: size * 0.03, y: size * 0.02)
    }
}

/// Kachel mit einem SF-Symbol im Stil der App-Symbole: hell ein farbiger Verlauf mit weißem Zeichen, dunkel der
/// dunkle Grund mit dem Zeichen in der Farbe (so färbt macOS App-Symbole im dunklen Stil um). `size` ist die
/// Kante der Kachel selbst.
struct SymbolIconTile: View {
    let symbol: String
    let colors: [Color]
    let size: CGFloat
    var weight: Font.Weight = .bold
    var glyphScale: CGFloat = 0.49
    var glyphOffset: CGFloat = 0
    @ObservedObject private var appearance = IconAppearance.shared
    @Environment(\.colorfulIcons) private var colorful

    var body: some View {
        let dark = appearance.isDark && !colorful
        let shape = AppIconShape.shape(size)
        AppIconBackground(size: size, dark: dark,
                          light: LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom))
            .overlay {
                // Glanz an der Oberkante wie bei den hellen App-Symbolen
                if !dark {
                    shape.fill(LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0)],
                                              startPoint: .top, endPoint: .center))
                }
            }
            .overlay(glyph(dark: dark))
            .appIconShadow(size: size)
    }

    @ViewBuilder
    private func glyph(dark: Bool) -> some View {
        let image = Image(systemName: symbol)
            .font(.system(size: size * glyphScale, weight: weight))
            .offset(y: size * glyphOffset)
        if dark {
            // Wie die farbigen Teile der App-Symbole im dunklen Stil (Mail, Nachrichten): kräftiger Verlauf von
            // deutlich heller oben bis etwas tiefer unten, mit leichtem farbigem Schein darunter
            let base = colors.last ?? .blue
            image.foregroundStyle(LinearGradient(colors: Self.darkGlyphColors(base), startPoint: .top, endPoint: .bottom))
                .shadow(color: base.opacity(0.35), radius: size * 0.05, y: size * 0.02)
        } else {
            image.foregroundStyle(.white)
                .shadow(color: .black.opacity(0.18), radius: max(0.5, size / 30), y: max(0.3, size / 60))
        }
    }

    /// Verlauf eines farbigen Zeichens im dunklen Stil: oben heller, unten tiefer als die Farbe
    static func darkGlyphColors(_ color: Color) -> [Color] {
        let base = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(color)
        return [Color(nsColor: base.blended(withFraction: 0.28, of: .white) ?? base),
                Color(nsColor: base.blended(withFraction: 0.16, of: .black) ?? base)]
    }
}

/// AirDrop im dunklen Stil: außen eine tiefblaue Scheibe (Radius 40 % der Kachel), darüber eine hellere (24,5 %),
/// oben je mit heller Kante; in der Mitte der leuchtende Punkt (9,4 %). Ein Keil von der Punktmitte nach unten
/// (je Seite 31°) schneidet die beiden Scheiben aus, der Punkt liegt darüber. Das Systemsymbol gibt es nur hell.
struct AirDropDarkGlyph: View {
    /// Kante der Kachel
    let size: CGFloat

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color {
        Color(red: r / 255, green: g / 255, blue: b / 255)
    }

    var body: some View {
        let center = CGPoint(x: size / 2, y: size * 0.5)
        let dot = size * 0.094
        ZStack {
            ZStack {
                disc(size * 0.40, top: Self.rgb(14, 66, 132), bottom: Self.rgb(6, 48, 104), edge: Self.rgb(42, 92, 160), center: center)
                disc(size * 0.245, top: Self.rgb(8, 104, 214), bottom: Self.rgb(2, 86, 184), edge: Self.rgb(76, 150, 240), center: center)
            }
            .mask(Self.cutout(size: size, apex: center).fill(style: FillStyle(eoFill: true)))
            Circle()
                .fill(LinearGradient(colors: [Self.rgb(70, 172, 255), Self.rgb(10, 118, 250)], startPoint: .top, endPoint: .bottom))
                .overlay(Circle().strokeBorder(LinearGradient(colors: [Self.rgb(140, 205, 255), .clear],
                                                              startPoint: .top, endPoint: .center),
                                               lineWidth: max(0.5, size / 80)))
                .frame(width: dot * 2, height: dot * 2)
                .shadow(color: .black.opacity(0.35), radius: size * 0.015)
                .position(center)
        }
        .frame(width: size, height: size)
    }

    private func disc(_ radius: CGFloat, top: Color, bottom: Color, edge: Color, center: CGPoint) -> some View {
        Circle()
            .fill(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom))
            .overlay(Circle().strokeBorder(LinearGradient(colors: [edge, edge.opacity(0.5)], startPoint: .top, endPoint: .bottom),
                                           lineWidth: max(0.5, size / 90)))
            .frame(width: radius * 2, height: radius * 2)
            .position(center)
    }

    /// Ganze Fläche minus Keil nach unten (Spitze in der Punktmitte, je Seite 31°)
    static func cutout(size: CGFloat, apex: CGPoint) -> Path {
        var path = Path(CGRect(x: 0, y: 0, width: size, height: size))
        let spread = (size - apex.y) * 0.6
        path.move(to: apex)
        path.addLine(to: CGPoint(x: apex.x - spread, y: size))
        path.addLine(to: CGPoint(x: apex.x + spread, y: size))
        path.closeSubpath()
        return path
    }
}

/// Farben des AirDrop-Symbols des Systems, oben und unten gemessen. Teilen und Zwischenablage übernehmen sie,
/// damit die Kacheln nebeneinander wie aus einem Guss aussehen.
final class AirDropColors {
    static let shared = AirDropColors()

    /// Verlauf von oben nach unten
    let gradient: [Color]

    private static let fallback = [Color(red: 0.42, green: 0.78, blue: 1.0),
                                   Color(red: 0.04, green: 0.46, blue: 0.98)]

    private init() {
        let icon: NSImage? = NSSharingService(named: .sendViaAirDrop)?.image
        gradient = icon.flatMap(Self.measure) ?? Self.fallback
    }

    /// Mittlere Farbe der deckenden, farbigen Bildpunkte im oberen und unteren Viertel
    static func measure(_ image: NSImage) -> [Color]? {
        let size = 48
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        NSGraphicsContext.restoreGraphicsState()

        func average(rows: Range<Int>) -> Color? {
            var r = 0.0, g = 0.0, b = 0.0, n = 0.0
            for y in rows {
                for x in 0..<size {
                    guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                          c.alphaComponent > 0.9, c.saturationComponent > 0.35 else { continue }
                    r += c.redComponent; g += c.greenComponent; b += c.blueComponent; n += 1
                }
            }
            guard n > 20 else { return nil }
            return Color(red: r / n, green: g / n, blue: b / n)
        }
        guard let top = average(rows: 0..<size / 4),
              let bottom = average(rows: size * 3 / 4..<size) else { return nil }
        return [top, bottom]
    }
}

/// Ob der Papierkorb des Mac etwas enthält, damit die Aktion „Papierkorb“ wie im Dock voll oder leer aussieht.
/// Das Dock merkt sich das selbst („trash-full“); den Ordner direkt lesen geht nur mit Festplattenvollzugriff.
final class TrashState: ObservableObject {
    static let shared = TrashState()
    @Published var isFull = false

    private init() { refresh() }

    func refresh() {
        let full = Self.dockSaysFull() ?? Self.folderHasItems() ?? false
        if full != isFull { isFull = full }
    }

    private static func dockSaysFull() -> Bool? {
        guard let dock = UserDefaults(suiteName: "com.apple.dock"),
              dock.object(forKey: "trash-full") != nil else { return nil }
        return dock.bool(forKey: "trash-full")
    }

    private static func folderHasItems() -> Bool? {
        guard let trash = FileManager.default.urls(for: .trashDirectory, in: .userDomainMask).first,
              let items = try? FileManager.default.contentsOfDirectory(atPath: trash.path) else { return nil }
        return items.contains { !$0.hasPrefix(".") }
    }
}

/// Symbol einer Aktion: echte App-, Ordner- und AirDrop-Symbole, Teilen, Zwischenablage und Erweiterungen im
/// selben Kachelstil gezeichnet.
struct AblageAktionSymbol: View {
    let aktion: AblageAktion
    var size: CGFloat = 34
    /// Andere Farbe für eine Erweiterung (Downloader lädt von YouTube: rot, Richard 17.12.2026)
    var farbe: Color? = nil
    @ObservedObject private var trash = TrashState.shared
    @ObservedObject private var appearance = IconAppearance.shared
    @Environment(\.colorfulIcons) private var colorful

    /// App-Symbole und eigene Kacheln etwas größer als die Fläche: Mit dem Rand der App-Symbole von macOS
    /// (Kachel 80,5 %) wirkten sie neben Ordner und Papierkorb, die fast die ganze Fläche füllen, zu klein.
    private var scale: CGFloat { aktion.art == .ordner || aktion.art == .papierkorb ? 1 : 1.1 }

    /// Kante der Kachel in der Fläche des Symbols
    private var tileSize: CGFloat { size * AppIconShape.bodyFraction * scale }

    var body: some View {
        if aktion.art == .airdrop && appearance.isDark {
            // Das AirDrop-Symbol des Systems gibt es nur hell: im dunklen Stil auf dem dunklen Grund nachgezeichnet
            AppIconBackground(size: tileSize, dark: true, light: SettingsTheme.iconGradient(.blue))
                .overlay(AirDropDarkGlyph(size: tileSize))
                .appIconShadow(size: tileSize)
                .frame(width: size, height: size)
        } else if let icon = aktion.systemBild {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size * scale, height: size * scale)
                .frame(width: size, height: size)
        } else {
            SymbolIconTile(symbol: aktion.symbol, colors: kachelFarben, size: tileSize,
                           glyphOffset: aktion.art == .teilen ? -0.043 : 0)
                .environment(\.colorfulIcons, aktion.art == .erweiterung && colorful)
                .frame(width: size, height: size)
        }
    }

    /// Teilen und Zwischenablage im Blau von AirDrop, Erweiterungen in ihrer eigenen Farbe
    private var kachelFarben: [Color] {
        if aktion.art == .erweiterung { return SettingsTheme.iconColors(farbe ?? aktion.erweiterung?.manifest.farbe ?? SettingsPane.plugins.tint) }
        return AirDropColors.shared.gradient
    }
}
