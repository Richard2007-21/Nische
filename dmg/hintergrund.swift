// Zeichnet das Hintergrundbild des Installationsfensters der DMG (640 x 400 Punkte, einfach und doppelt aufgelöst):
//   swift dmg/hintergrund.swift dmg/hintergrund.tiff
// Nur nötig, wenn sich der Text oder die Anordnung ändert; das fertige Bild liegt im Repository.
import AppKit

func bild(_ faktor: CGFloat) -> NSBitmapImageRep {
    let b = 640.0, h = 400.0
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b * faktor), pixelsHigh: Int(h * faktor), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: b, height: h)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: b, height: h).fill()
    // Pfeil zwischen App (x 170) und Programme (x 470), auf Höhe der Symbole (y 160 von oben)
    let y = h - 160
    let pfeil = NSBezierPath()
    pfeil.move(to: NSPoint(x: 262, y: y)); pfeil.line(to: NSPoint(x: 374, y: y))
    pfeil.move(to: NSPoint(x: 362, y: y + 10)); pfeil.line(to: NSPoint(x: 374, y: y)); pfeil.line(to: NSPoint(x: 362, y: y - 10))
    pfeil.lineWidth = 2
    pfeil.lineCapStyle = .round
    pfeil.lineJoinStyle = .round
    NSColor(white: 0.72, alpha: 1).setStroke()
    pfeil.stroke()
    // Hinweis zum ersten Start
    let absatz = NSMutableParagraphStyle()
    absatz.lineSpacing = 3
    let text = NSMutableAttributedString(string: "Erster Start. ", attributes: [
        .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor(white: 0.15, alpha: 1), .paragraphStyle: absatz])
    text.append(NSAttributedString(string: "macOS warnt, weil diese kostenlose App nicht von Apple notarisiert ist; dafür bräuchte es ein bezahltes Entwicklerkonto. Es heißt nicht, dass etwas nicht stimmt. Klick auf „Fertig“, öffne dann Systemeinstellungen › Datenschutz & Sicherheit und wähle „Dennoch öffnen“. Das ist nur einmal nötig.", attributes: [
        .font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor(white: 0.42, alpha: 1), .paragraphStyle: absatz]))
    text.draw(with: NSRect(x: 48, y: 28, width: 544, height: 82), options: [.usesLineFragmentOrigin])
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let ziel = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "hintergrund.tiff")
let tiff = NSBitmapImageRep.representationOfImageReps(in: [bild(1), bild(2)], using: .tiff, properties: [.compressionMethod: NSNumber(value: NSBitmapImageRep.TIFFCompression.lzw.rawValue)])!
try tiff.write(to: ziel)
