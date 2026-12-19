import AppKit
import SwiftUI
import UniformTypeIdentifiers
import QuickLookThumbnailing

/// Farbe von Symbol und Ring: weiß (Vorgabe) oder die Akzentfarbe des Systems (Richard 14.12.2026,
/// Einstellungen → Downloads → Farbe; vorher fest Blau wie AirDrop)
func downloadFarbe(_ wahl: String) -> Color { wahl == "akzent" ? Color(nsColor: .controlAccentColor) : .white }

// MARK: - Wächter

/// Downloads aus dem Browser in der Notch (Richard 10.12.2026, nach einem
/// iPhone-Video): klein links das Download-Symbol, rechts ein Ring, der sich füllt, am Ende ein Haken.
///
/// Browser melden laufende Downloads über `NSProgress` (so zeigt auch der Finder den Balken an der Datei):
/// Safari, Chrome, Arc, Ardia, Helium, Edge, Brave … Nische abonniert diese Meldungen für den Ordner Downloads.
/// Die Werte werden 10-mal je Sekunde abgefragt, solange etwas lädt; die Notch selbst hört nur auf `kennung`.
@MainActor
final class DownloadWaechter: ObservableObject {
    static let shared = DownloadWaechter()

    struct Eintrag: Identifiable, Equatable {
        let id: UUID
        /// Dateiname ohne Endung des Browsers (.crdownload, .download, .part)
        var name: String
        var datei: URL?
        var anteil: Double = 0
        var geladen: Int64 = 0
        var gesamt: Int64 = 0
        var unbestimmt = false
        var abbrechbar = false
        /// Bytes je Sekunde (geglättet)
        var tempo: Double = 0
        /// Restzeit, wie sie dasteht („noch 36 Min“), ruhig gerechnet (Restzeit.swift); leer: keine ehrliche Angabe
        var restText = ""
        /// Dasselbe ohne „noch“ („36 Min“), wo es eng ist
        var restKurz = ""
        /// Gezeigte Restzeit in Sekunden (nil: keine Angabe), für die kleine Anzeige
        var rest: TimeInterval?
        var fertigUm: Date?
        var fertig: Bool { fertigUm != nil }
        /// Website, von der geladen wird (für die Farbe), nil = unbekannt
        var quelle: DownloadQuelle?
    }

    /// Laufende und eben fertige Downloads, neueste zuerst
    @Published private(set) var eintraege: [Eintrag] = []
    /// Ändert sich nur, wenn die Notch etwas anderes zeigen muss (neuer Download, fertig, weg)
    @Published private(set) var kennung = ""

    /// So lange bleibt die kleine Anzeige mit dem Haken nach dem Ende stehen
    static let hakenDauer: TimeInterval = 2.5
    /// So lange steht ein fertiger Download noch auf der Seite (zum Anklicken)
    static let seitenDauer: TimeInterval = 60

    private var abos: [Any] = []
    private var laufend: [UUID: Progress] = [:]
    /// Restzeit und Tempo je Download, ruhig gerechnet (Restzeit.swift)
    private var schaetzer: [UUID: Restzeit] = [:]
    private var kleinStand = RestKlein(), gesamtStand = RestGesamt()
    /// Restzeit für die kleine Notch („36m“), nur mit der Einstellung und ab 2 Minuten; für alle laufenden zusammen
    @Published private(set) var kleinRest: String?
    private var takt: Timer?
    /// Zählt die Takte: die Herkunft wird nur jede Sekunde neu gelesen, solange sie unbekannt ist
    private var takte = 0

    private init() {}

    /// Kleine Anzeige gerade sinnvoll: etwas lädt, oder etwas ist eben fertig geworden
    var zeigen: Bool {
        eintraege.contains { e in !e.fertig || Date().timeIntervalSince(e.fertigUm!) < Self.hakenDauer }
    }

    /// Alle laufenden zusammen (0…1), für den Ring in der kleinen Anzeige
    var gesamtAnteil: Double {
        let l = eintraege.filter { !$0.fertig }
        guard !l.isEmpty else { return 1 }
        let g = l.reduce(Int64(0)) { $0 + max(0, $1.gesamt) }
        if g > 0, l.allSatisfy({ $0.gesamt > 0 }) { return Double(l.reduce(Int64(0)) { $0 + $1.geladen }) / Double(g) }
        return l.map(\.anteil).reduce(0, +) / Double(l.count)
    }
    /// Website für die kleine Anzeige: die des neuesten laufenden Downloads, sonst des neuesten
    var gesamtQuelle: DownloadQuelle? {
        (eintraege.first { !$0.fertig } ?? eintraege.first)?.quelle
    }
    var allesFertig: Bool { !eintraege.isEmpty && eintraege.allSatisfy(\.fertig) }
    var unbestimmt: Bool { eintraege.contains { !$0.fertig && $0.unbestimmt } }

    func start() {
        guard abos.isEmpty else { return }
        for ordner in Self.ordner() {
            let abo = Progress.addSubscriber(forFileURL: ordner) { [weak self] p in
                // Kommt nicht auf dem Hauptfaden an
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.neu(p) } }
                return { DispatchQueue.main.async { MainActor.assumeIsolated { self?.weg(p) } } }
            }
            abos.append(abo)
        }
        Probe.log("Download-Ordner: \(Self.ordner().map(\.path).joined(separator: " | "))")
    }

    /// Nach einer Änderung der Ordner in den Einstellungen: alte Abos lösen, die neuen Ordner abonnieren.
    /// Laufende Downloads bleiben stehen (der Takt fragt sie weiter ab).
    func ordnerGeaendert() {
        for a in abos { Progress.removeSubscriber(a) }
        abos = []
        start()
    }

    /// Der Ordner Downloads des Systems (Vorgabe)
    static var standardOrdner: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads")
    }

    /// Der Ordner Downloads gilt immer, dazu die in den Einstellungen hinzugefügten (Richard 14.12.2026: der
    /// Downloads-Eintrag mit grauem „Entfernen“ in der Liste ist weg)
    static var gewaehlteOrdner: [URL] { [standardOrdner] + eigeneOrdner }

    /// Nur die selbst hinzugefügten Ordner (ohne Downloads)
    static var eigeneOrdner: [URL] {
        let standard = standardOrdner.standardizedFileURL.path
        return (UserDefaults.standard.stringArray(forKey: Pref.downloadOrdner) ?? [])
            .filter { !$0.isEmpty && $0 != standard }.map { URL(fileURLWithPath: $0) }
    }

    /// Setzt die eigenen Ordner (Downloads zählt ohnehin)
    static func ordnerSetzen(_ l: [URL]) {
        var gesehen = Set<String>([standardOrdner.standardizedFileURL.path])
        let pfade = l.map(\.standardizedFileURL.path).filter { gesehen.insert($0).inserted }
        if pfade.isEmpty {
            UserDefaults.standard.removeObject(forKey: Pref.downloadOrdner)
        } else {
            UserDefaults.standard.set(pfade, forKey: Pref.downloadOrdner)
        }
        shared.ordnerGeaendert()
    }

    private static func ordner() -> [URL] { gewaehlteOrdner }

    static let browserEndungen = ["crdownload", "download", "part", "partial", "opdownload"]

    private static func dateiURL(_ p: Progress) -> URL? {
        p.fileURL ?? (p.userInfo[.fileURLKey] as? URL)
    }

    private static func anzeigeName(_ url: URL?) -> String {
        guard var u = url else { return L("Download") }
        if browserEndungen.contains(u.pathExtension.lowercased()) { u.deletePathExtension() }
        let n = u.lastPathComponent
        return n.isEmpty ? L("Download") : n
    }

    private func neu(_ p: Progress) {
        let op = p.fileOperationKind ?? (p.userInfo[.fileOperationKindKey] as? Progress.FileOperationKind)
        let url = Self.dateiURL(p)
        // Nur Downloads: Kopieren, Entpacken und Ähnliches meldet der Finder genauso, das gehört nicht hierher
        let browserDatei = url.map { Self.browserEndungen.contains($0.pathExtension.lowercased()) } ?? false
        guard op == .downloading || (op == nil && browserDatei) else { return }
        // Dieselbe Datei neu gemeldet (Chrome meldet nach dem Umbenennen neu): den alten Eintrag ersetzen
        // Die Messung der Restzeit geht dabei mit: Der Zähler läuft ja weiter (läuft er zurück, beginnt sie von selbst neu)
        var uebernommen: Restzeit?
        if let url, let alt = eintraege.first(where: { $0.datei == url && !$0.fertig }) {
            uebernommen = schaetzer[alt.id]
            entfernen(alt.id)
        }
        let id = UUID()
        laufend[id] = p
        schaetzer[id] = uebernommen
        objc_setAssociatedObject(p, &Self.schluessel, id, .OBJC_ASSOCIATION_RETAIN)
        var e = Eintrag(id: id, name: Self.anzeigeName(url), datei: url)
        lesen(p, in: &e)
        e.quelle = url.flatMap(DownloadQuelle.von)
        eintraege.insert(e, at: 0)
        Diagnose.notiz("download", "neu: \(e.name)")
        Probe.log("Download neu: \(e.name)")
        taktStarten()
        kennungSetzen()
    }

    nonisolated(unsafe) private static var schluessel: UInt8 = 0

    private func weg(_ p: Progress) {
        guard let id = objc_getAssociatedObject(p, &Self.schluessel) as? UUID,
              let i = eintraege.firstIndex(where: { $0.id == id }) else { return }
        laufend[id] = nil
        schaetzer[id] = nil
        var e = eintraege[i]
        lesen(p, in: &e)
        e.rest = nil; e.restText = ""; e.restKurz = ""; e.tempo = 0
        // Fertig, wenn alles geladen ist oder die fertige Datei (ohne Endung des Browsers) jetzt da liegt.
        // Abgebrochen oder umbenannt (Chrome meldet die Datei dann neu): still entfernen.
        let fertigeDatei = e.datei.map { u -> URL in
            var f = u
            if Self.browserEndungen.contains(f.pathExtension.lowercased()) { f.deletePathExtension() }
            return f
        }
        let liegtDa = fertigeDatei.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        let alles = e.anteil >= 0.98 || (e.gesamt > 0 && e.geladen >= e.gesamt)
        if !p.isCancelled, alles || (liegtDa && e.anteil > 0.5) {
            e.anteil = 1
            e.fertigUm = Date()
            if liegtDa { e.datei = fertigeDatei }
            // Manche Browser schreiben die Herkunft erst an die fertige Datei
            if e.quelle == nil, let u = e.datei { e.quelle = DownloadQuelle.von(u) }
            eintraege[i] = e
            Probe.log("Download fertig: \(e.name)")
            Diagnose.notiz("download", "fertig: \(e.name)")
            // Haken stehen lassen, dann klein ausblenden; auf der Seite bleibt er noch eine Weile
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.hakenDauer + 0.05) { [weak self] in self?.kennungSetzen() }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.seitenDauer) { [weak self] in self?.entfernen(id) }
        } else {
            Probe.log("Download weg: \(e.name) abgebrochen=\(p.isCancelled)")
            eintraege.remove(at: i)
        }
        kleinSetzen(eintraege)
        kennungSetzen()
    }

    private func entfernen(_ id: UUID) {
        laufend[id] = nil
        schaetzer[id] = nil
        eintraege.removeAll { $0.id == id }
        kleinSetzen(eintraege)
        kennungSetzen()
    }

    private func lesen(_ p: Progress, in e: inout Eintrag) {
        e.gesamt = p.totalUnitCount
        e.geladen = p.completedUnitCount
        e.unbestimmt = p.isIndeterminate || p.totalUnitCount <= 0
        e.anteil = max(e.anteil, min(1, max(0, p.fractionCompleted)))
        e.abbrechbar = p.isCancellable
        if let u = Self.dateiURL(p), u != e.datei { e.datei = u; e.name = Self.anzeigeName(u) }
    }

    private func taktStarten() {
        guard takt == nil else { return }
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.ticken() }
        }
        t.tolerance = 0.02
        RunLoop.main.add(t, forMode: .common)
        takt = t
    }

    private func ticken() {
        guard !laufend.isEmpty else { takt?.invalidate(); takt = nil; return }
        var neu = eintraege
        // Gleichmäßig laufende Uhr (die Wanduhr kann springen)
        let jetzt = ProcessInfo.processInfo.systemUptime
        takte += 1
        for i in neu.indices {
            guard let p = laufend[neu[i].id] else { continue }
            lesen(p, in: &neu[i])
            if neu[i].quelle == nil, takte % 10 == 0, let u = neu[i].datei { neu[i].quelle = DownloadQuelle.von(u) }
            // Restzeit und Tempo: gemessen wird nur, wenn sich der Zähler bewegt (Browser melden in Schüben; das
            // frühere feste Fenster von einer halben Sekunde zählte mal einen Schub, mal zwei, das Tempo sprang)
            var r = schaetzer[neu[i].id] ?? Restzeit()
            r.messen(t: jetzt, geladen: Double(neu[i].geladen), gesamt: neu[i].unbestimmt ? 0 : Double(neu[i].gesamt))
            schaetzer[neu[i].id] = r
            // Auf drei Stellen: sonst gälte jede Winzigkeit als Änderung und die Seite zeichnete zehnmal je Sekunde neu
            neu[i].tempo = Self.gerundet(r.tempo(t: jetzt))
            if let s = r.sekunden {
                let a = Restzeit.text(s)
                neu[i].rest = a.wert; neu[i].restText = a.text; neu[i].restKurz = a.kurz
            } else {
                neu[i].rest = nil; neu[i].restText = ""; neu[i].restKurz = ""
            }
        }
        if neu != eintraege { eintraege = neu }
        kleinSetzen(neu)
    }

    /// Auf drei geltende Stellen (für das angezeigte Tempo)
    private static func gerundet(_ x: Double) -> Double {
        guard x > 0, x.isFinite else { return 0 }
        let stufe = pow(10, floor(log10(x)) - 2)
        return (x / stufe).rounded() * stufe
    }

    /// Restzeit der kleinen Notch neu bestimmen: für alle laufenden zusammen, mit eigener Schwelle (RestKlein)
    private func kleinSetzen(_ l: [Eintrag]) {
        let g = gesamtStand.wert(l.filter { !$0.fertig }.compactMap { schaetzer[$0.id] })
        let k = kleinStand.text(g)
        let neu = !k.isEmpty && Pref.bool(Pref.downloadRestzeit) && Pref.bool(Pref.downloadRestKlein) ? k : nil
        if neu != kleinRest { kleinRest = neu; kennungSetzen() }
    }

    /// Nur für RenderCheck: feste Einträge und Restzeit der kleinen Notch
    func fuerRender(_ l: [Eintrag], klein: String? = nil) { eintraege = l; kleinRest = klein }

    private func kennungSetzen() {
        // Auch die Breite der kleinen Restzeit zählt: Mit ihr wird die Notch breiter („36m“ bzw. „1h 05m“)
        let klein = kleinRest.map { $0.count > 3 ? "2" : "1" } ?? "0"
        let k = (zeigen ? "z|" : "-|") + eintraege.map { $0.id.uuidString.prefix(8) + ($0.fertig ? "f" : "l") }.joined(separator: ",") + "|k" + klein
        if k != kennung { kennung = k }
    }

    // MARK: Aktionen

    func abbrechen(_ id: UUID) {
        guard let p = laufend[id], p.isCancellable else { return }
        p.cancel()
        Haptics.tap()
    }

    /// Fertige Datei im Finder zeigen, laufende: den Ordner
    func imFinder(_ e: Eintrag) {
        guard let u = e.datei else { return }
        if e.fertig, FileManager.default.fileExists(atPath: u.path) {
            NSWorkspace.shared.activateFileViewerSelecting([u])
        } else {
            NSWorkspace.shared.open(u.deletingLastPathComponent())
        }
    }

    func oeffnen(_ e: Eintrag) {
        guard e.fertig, let u = e.datei, FileManager.default.fileExists(atPath: u.path) else { return }
        NSWorkspace.shared.open(u)
    }

    // MARK: Text

    static func groesse(_ b: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: b, countStyle: .file)
    }

    /// „12,3 MB von 45 MB · 2,1 MB/s“, fertig: „Fertig · 45 MB“
    static func zeile(_ e: Eintrag) -> String {
        if e.fertig { return e.gesamt > 0 ? "Fertig · \(groesse(e.gesamt))" : L("Fertig") }
        // Gleiche Einheit nur einmal („1,16 von 6,83 GB“): kürzer, in der großen Ansicht war die Zeile sonst abgeschnitten
        var s = e.gesamt > 0 ? L("%@ von %@", ohneGleicheEinheit(groesse(e.geladen), groesse(e.gesamt)), groesse(e.gesamt))
            : (e.geladen > 0 ? groesse(e.geladen) : L("Lädt …"))
        if e.tempo > 1024 { s += " · \(groesse(Int64(e.tempo)))/s" }
        return s
    }

    /// Gilt die Restzeit für diesen Eintrag (Einstellung an, läuft, es gibt eine ehrliche Angabe)?
    static func mitRest(_ e: Eintrag) -> Bool {
        !e.fertig && !e.restText.isEmpty && e.gesamt > 0 && Pref.bool(Pref.downloadRestzeit)
    }

    /// Dieselbe Zeile mit Restzeit, von lang nach kurz; gezeigt wird die längste, die in die Breite passt:
    /// „1,16 von 6,83 GB · 2,6 MB/s · noch 36 Min“, „1,16 von 6,83 GB · noch 36 Min“,
    /// „1,16 von 6,83 GB · 36 Min“, „noch 36 Min“.
    /// Ohne Restzeit (Einstellung aus, fertig, steht, Größe unbekannt) nur die gewohnte Zeile.
    static func zeilen(_ e: Eintrag) -> [String] {
        guard mitRest(e) else { return [zeile(e)] }
        let groessen = L("%@ von %@", ohneGleicheEinheit(groesse(e.geladen), groesse(e.gesamt)), groesse(e.gesamt))
        var l: [String] = []
        if e.tempo > 1024 { l.append("\(groessen) · \(groesse(Int64(e.tempo)))/s · \(e.restText)") }
        l.append("\(groessen) · \(e.restText)")
        if !e.restKurz.isEmpty, e.restKurz != e.restText { l.append("\(groessen) · \(e.restKurz)") }
        return l + [e.restText]
    }

    /// „1,16 GB“ neben „6,83 GB“ → „1,16“ (die Einheit steht dann nur einmal: „1,16 von 6,83 GB“)
    static func ohneGleicheEinheit(_ a: String, _ b: String) -> String {
        let trenner = CharacterSet.whitespaces
        guard let ia = a.rangeOfCharacter(from: trenner, options: .backwards), let ib = b.rangeOfCharacter(from: trenner, options: .backwards),
              a[ia.upperBound...] == b[ib.upperBound...] else { return a }
        return String(a[..<ia.lowerBound])
    }

    /// Symbol der Dateiart (nach der Endung des fertigen Namens)
    static func symbol(_ name: String) -> NSImage {
        let ext = (name as NSString).pathExtension.lowercased()
        // Je Endung nur einmal holen: Die Zeile zeichnet beim Laden zehnmal je Sekunde neu
        if let da = symbole[ext] { return da }
        let typ = ext.isEmpty ? UTType.data : (UTType(filenameExtension: ext) ?? .data)
        let bild = NSWorkspace.shared.icon(for: typ)
        symbole[ext] = bild
        return bild
    }
    private static var symbole: [String: NSImage] = [:]
}

// MARK: - Ring

/// Fortschrittsring wie bei AirDrop: dunkle Spur, Blau füllt sich ab 12 Uhr. Ohne bekannte Größe dreht sich
/// ein kurzes Stück. Fertig wie auf dem iPhone (Richard 11.12.2026, zwei Fotos von AirDrop): Der Ring wird
/// weiß und etwas dünner, darin zeichnet sich ein weißer Haken. Der Haken berührt den Ring nicht (Richard).
struct DownloadRing: View {
    var anteil: Double
    var fertig = false
    var unbestimmt = false
    var strich: CGFloat = 2.4
    /// Stopp-Quadrat in der Mitte (große Ansicht, abbrechbar)
    var stopp = false
    /// Website des Downloads: färbt Ring und Stopp (Einstellungen → Downloads → Farbe der Website)
    var quelle: DownloadQuelle? = nil
    @AppStorage(Pref.downloadFarbe) private var farbwahl = "weiss"
    @AppStorage(Pref.downloadQuelleFarbe) private var nachQuelle = true

    @State private var drehung = 0.0

    var body: some View {
        GeometryReader { g in
            let d = min(g.size.width, g.size.height)
            // Am Foto gemessen: Der weiße Ring ist gut 9 % des Durchmessers dick, der Haken genauso
            let duenn = max(1.3, strich * 0.74)
            let farbe = downloadStil(farbwahl, nachQuelle ? quelle : nil)
            ZStack {
                Circle().stroke(farbe.opacity(fertig ? 0 : 0.28), lineWidth: strich)
                if unbestimmt && !fertig {
                    Circle()
                        .trim(from: 0, to: 0.28)
                        .stroke(farbe, style: StrokeStyle(lineWidth: strich, lineCap: .round))
                        .rotationEffect(.degrees(drehung))
                        .onAppear {
                            withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) { drehung = 360 }
                        }
                } else {
                    Circle()
                        .trim(from: 0, to: fertig ? 1 : max(0.02, anteil))
                        .stroke(fertig ? AnyShapeStyle(Color.white) : farbe,
                                style: StrokeStyle(lineWidth: fertig ? duenn : strich, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.12), value: anteil)
                }
                // Der Haken zeichnet sich von links nach rechts, kurz nachdem der Ring weiß geworden ist
                DownloadHaken()
                    .trim(from: 0, to: fertig ? 1 : 0)
                    .stroke(Color.white, style: StrokeStyle(lineWidth: duenn * 1.05, lineCap: .round, lineJoin: .round))
                    .opacity(fertig ? 1 : 0)
                    .animation(fertig ? .easeOut(duration: 0.32).delay(0.12) : nil, value: fertig)
                if !fertig, stopp {
                    RoundedRectangle(cornerRadius: d * 0.07, style: .continuous)
                        .fill(farbe)
                        .frame(width: d * 0.32, height: d * 0.32)
                        .transition(.opacity)
                }
            }
            .padding(strich / 2)
            .frame(width: g.size.width, height: g.size.height)
            .animation(.easeInOut(duration: 0.28), value: fertig)
        }
    }
}

/// Der Haken im fertigen Ring, als Linie (damit er sich zeichnen kann). Maße vom vergrößerten iPhone-Foto
/// abgenommen: Start links knapp unter der Mitte, Knick unten bei 42 %, Spitze oben rechts bei 72 %.
/// Rundum bleibt Abstand zum Ring, der Haken berührt ihn nicht.
struct DownloadHaken: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.255, y: r.minY + r.height * 0.535))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.425, y: r.minY + r.height * 0.70))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.715, y: r.minY + r.height * 0.315))
        return p
    }
}

// MARK: - Kompakt

/// Klein in der Notch: links das Download-Symbol, rechts der Ring
struct DownloadCompactView: View {
    @ObservedObject var dl = DownloadWaechter.shared
    @AppStorage(Pref.downloadFarbe) private var farbwahl = "weiss"
    @AppStorage(Pref.downloadQuelleFarbe) private var nachQuelle = true
    let notch: CGSize
    let wing: CGFloat
    /// Doppelanzeige (Richard 14.12.2026): links der Ring, rechts die KI-Punkte oder das Cover
    var punkte: PunkteLauf?
    /// Für die eingestellte KI-Anzeige (sonst nur die Punkte)
    var agents: AgentMonitor? = nil
    var media: NowPlayingService?

    var body: some View {
        let farbe = downloadStil(farbwahl, nachQuelle ? dl.gesamtQuelle : nil)
        let partner = punkte != nil || media != nil
        // Restzeit in der kleinen Notch (Einstellung, ab 2 Minuten): rechts die Minuten, der Ring rückt nach links
        let rest = partner ? nil : dl.kleinRest
        HStack(spacing: 0) {
            Group {
                if partner || rest != nil {
                    ring.transition(.unscharfBlenden)
                } else {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(farbe)
                        .symbolEffect(.bounce, value: dl.allesFertig)
                        .transition(.unscharfBlenden)
                }
            }
                .padding(.leading, 9)
                .frame(width: wing, alignment: .leading)
            Spacer(minLength: 0)
            Group {
                if let punkte {
                    KIPartner(lauf: punkte, agents: agents).transition(.unscharfBlenden)
                } else if let media {
                    CoverKlein(media: media).transition(.unscharfBlenden)
                } else if let rest {
                    Text(rest)
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(farbe)
                        .lineLimit(1)
                        .fixedSize()
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.snappy(duration: 0.3), value: rest)
                        .transition(.unscharfBlenden)
                } else {
                    ring.transition(.unscharfBlenden)
                }
            }
                .padding(.trailing, 9.5)
                .frame(width: wing, alignment: .trailing)
        }
        .frame(height: notch.height)
    }

    private var ring: some View {
        DownloadRing(anteil: dl.gesamtAnteil, fertig: dl.allesFertig, unbestimmt: dl.unbestimmt, strich: 2.2, quelle: dl.gesamtQuelle)
            .frame(width: 17, height: 17)
    }
}

// MARK: - Geöffnet

/// Seite in der geöffneten Notch: wie AirDrop auf dem iPhone. Ein Download groß (Dateisymbol mit Abzeichen,
/// „Download“ und Name, rechts Ring mit Stopp), mehrere als Liste. Klick auf einen fertigen zeigt ihn im Finder.
struct DownloadSeite: View {
    @ObservedObject var dl = DownloadWaechter.shared
    let notch: CGSize

    /// Was die Seite zeigt: Läuft genau ein Download, nur ihn groß (wie AirDrop), auch wenn eben fertige noch da
    /// sind. Laufen mehrere, alle laufenden als Liste; läuft nichts, die eben fertigen.
    private var gezeigt: [DownloadWaechter.Eintrag] {
        let laufend = dl.eintraege.filter { !$0.fertig }
        return Array((laufend.isEmpty ? dl.eintraege : laufend).prefix(3))
    }

    var body: some View {
        let l = gezeigt
        VStack(spacing: 0) {
            Color.clear.frame(height: notch.height)
            if l.isEmpty {
                Spacer(minLength: 0)
                VStack(spacing: 7) {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 20, weight: .semibold))
                    Text(L("Keine Downloads"))
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(Palette.secondary)
                Spacer(minLength: 0)
            } else if l.count == 1, let e = l.first {
                Spacer(minLength: 0)
                DownloadZeile(e: e, gross: true)
                Spacer(minLength: 0)
            } else {
                VStack(spacing: 4) {
                    ForEach(l) { e in DownloadZeile(e: e, gross: false) }
                }
                .padding(.top, 8)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 18)
        .animation(.spring(duration: 0.35, bounce: 0.1), value: l.map(\.id))
    }
}

private struct DownloadZeile: View {
    let e: DownloadWaechter.Eintrag
    let gross: Bool
    @State private var ueber = false
    @AppStorage(Pref.downloadFarbe) private var farbwahl = "weiss"
    @AppStorage(Pref.downloadQuelleFarbe) private var nachQuelle = true
    @AppStorage(Pref.downloadRestzeit) private var restzeit = true

    var body: some View {
        let bild: CGFloat = gross ? 46 : 32
        let mitRest = restzeit && DownloadWaechter.mitRest(e)
        HStack(spacing: gross ? 12 : 10) {
            DownloadBild(e: e, groesse: bild)
                .overlay(alignment: .bottomTrailing) {
                    // Abzeichen wie bei AirDrop: kleines Download-Symbol unten rechts
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: gross ? 15 : 11, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(downloadPfeilSchwarz(farbwahl, nachQuelle ? e.quelle : nil) ? Color.black : .white,
                                         downloadStil(farbwahl, nachQuelle ? e.quelle : nil))
                        .background(Circle().fill(.black).padding(-1.5))
                        .offset(x: 3, y: 3)
                }
            VStack(alignment: .leading, spacing: gross ? 2 : 1) {
                if gross {
                    // Ein Download groß: die Restzeit steht gleich neben „Download“, darunter Name, Größe und Tempo
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(L("Download"))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .fixedSize()
                        if mitRest {
                            Text(e.restText)
                                .font(.system(size: 12.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(downloadStil(farbwahl, nachQuelle ? e.quelle : nil).opacity(0.75))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .contentTransition(.numericText(countsDown: true))
                                .animation(.snappy(duration: 0.3), value: e.restText)
                                .transition(.opacity)
                        }
                    }
                    .animation(.easeOut(duration: 0.25), value: mitRest)
                    Text(e.name)
                        .font(.system(size: 13, weight: .medium).monospacedDigit())
                        .foregroundStyle(Palette.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(DownloadWaechter.zeile(e))
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(Palette.tertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                } else {
                    Text(e.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    DownloadInfoZeile(e: e)
                        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(Palette.secondary)
                }
            }
            Spacer(minLength: 6)
            Button {
                if e.fertig { DownloadWaechter.shared.imFinder(e) } else { DownloadWaechter.shared.abbrechen(e.id) }
            } label: {
                DownloadRing(anteil: e.anteil, fertig: e.fertig, unbestimmt: e.unbestimmt,
                             strich: gross ? 3.4 : 2.4, stopp: e.abbrechbar, quelle: e.quelle)
                    .frame(width: gross ? 40 : 26, height: gross ? 40 : 26)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(e.fertig ? L("Im Finder zeigen") : L("Download stoppen"))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, gross ? 6 : 4)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(ueber && e.fertig ? Palette.hover : .clear))
        .contentShape(Rectangle())
        .onHover { ueber = $0 }
        .onTapGesture(count: 2) { DownloadWaechter.shared.oeffnen(e) }
        .onTapGesture { DownloadWaechter.shared.imFinder(e) }
    }
}

/// Größe, Tempo und Restzeit in einer Zeile: die längste Fassung, die in die Breite passt
struct DownloadInfoZeile: View {
    let e: DownloadWaechter.Eintrag
    @AppStorage(Pref.downloadRestzeit) private var restzeit = true

    var body: some View {
        let l = DownloadWaechter.zeilen(e)
        if l.count == 1 {
            Text(l[0]).lineLimit(1).truncationMode(.middle)
        } else {
            ViewThatFits(in: .horizontal) {
                ForEach(l.indices, id: \.self) { i in Text(l[i]).lineLimit(1) }
            }
        }
    }
}

/// Links in der Zeile: Vorschau der fertigen Datei (Quick Look, wie das Foto bei AirDrop), sonst das Symbol der Dateiart
private struct DownloadBild: View {
    let e: DownloadWaechter.Eintrag
    let groesse: CGFloat
    @State private var vorschau: NSImage?

    var body: some View {
        Group {
            if let v = vorschau {
                Image(nsImage: v)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: groesse, height: groesse)
                    .clipShape(RoundedRectangle(cornerRadius: groesse * 0.2, style: .continuous))
            } else {
                Image(nsImage: DownloadWaechter.symbol(e.name))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: groesse, height: groesse)
            }
        }
        .task(id: e.fertig ? e.datei : nil) { await laden() }
    }

    private func laden() async {
        guard e.fertig, let u = e.datei, FileManager.default.fileExists(atPath: u.path) else { return }
        let skala = NSScreen.main?.backingScaleFactor ?? 2
        let anfrage = QLThumbnailGenerator.Request(fileAt: u, size: CGSize(width: groesse, height: groesse), scale: skala,
                                                   representationTypes: .thumbnail)
        guard let t = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: anfrage) else { return }
        withAnimation(.easeOut(duration: 0.2)) { vorschau = t.nsImage }
    }
}
