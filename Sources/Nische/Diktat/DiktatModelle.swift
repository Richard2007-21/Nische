import AppKit
import CryptoKit

/// Ein Sprachmodell aus dem Katalog (GGUF-Datei auf Hugging Face).
struct DiktatModell: Identifiable, Codable, Equatable {
    let id: String
    let name: String
    let beschreibung: String
    let repository: String
    let revision: String
    let familie: String
    let parameter: String
    let sprachen: [String]
    let live: Bool
    /// Erkennt das Modell die Sprache selbst? Sonst braucht es eine Vorgabe (z. B. Canary: ohne übersetzt es ins Englische)
    let sprachErkennung: Bool
    let empfohlen: Bool
    let datei: String
    /// Bei eigenen Modellen erst nach dem Laden bekannt (vorher 0)
    var groesse: Int64
    let sha256: String
    /// Eigenes Modell (nicht aus dem Katalog, Richard 11.12.2026): die ganze Adresse der Datei; sonst nil
    var url: String? = nil

    var eigen: Bool { url != nil }
    var kannDeutsch: Bool { sprachen.contains("de") }
    var adresse: URL { url.flatMap { URL(string: $0) } ?? URL(string: "https://huggingface.co/\(repository)/resolve/\(revision)/\(datei)")! }
    /// Zeile unter dem Namen
    var zeile: String {
        if eigen { return groesse > 0 ? L("Eigenes Modell") + " · \(groesseText)" : L("Eigenes Modell") }
        return "\(groesseText) · \(sprachenText)"
    }
    var groesseText: String {
        guard groesse >= 1_000_000_000 else { return "\(Int((Double(groesse) / 1e6).rounded())) MB" }
        let gb = String(format: "%.1f GB", Double(groesse) / 1e9)
        return Sprache.englisch ? gb : gb.replacingOccurrences(of: ".", with: ",")
    }
    /// Nennt die Sprache der App (Richard 14.12.2026): auf Deutsch „auch Deutsch“, auf Englisch „including English“
    var sprachenText: String {
        if sprachen.count == 1 { return sprachen[0] == "en" ? L("nur Englisch") : L("nur %@", sprachen[0].uppercased()) }
        if Sprache.englisch {
            return "\(sprachen.count) languages" + (sprachen.contains("en") ? ", including English" : ", no English")
        }
        return "\(sprachen.count) Sprachen" + (kannDeutsch ? ", auch Deutsch" : ", kein Deutsch")
    }
}

/// Katalog, Laden und Löschen der Sprachmodelle.
/// Eigene Downloads liegen in `~/Library/Application Support/Nische/Diktat/Modelle`. Modelle, die schon im
/// Hugging-Face-Zwischenspeicher `~/.cache/huggingface/hub` liegen, benutzt Nische mit, ohne sie
/// noch einmal zu laden. Dort wird nur gelesen.
@MainActor
final class DiktatModelle: NSObject, ObservableObject {
    static let shared = DiktatModelle()

    @Published private(set) var alle: [DiktatModell] = []
    /// Laufende Downloads: Kennung → Fortschritt 0…1
    @Published private(set) var fortschritt: [String: Double] = [:]
    @Published private(set) var fehler: [String: String] = [:]
    /// Zählt bei jeder Änderung an den Dateien hoch (für die Ansicht)
    @Published private(set) var stand = 0

    nonisolated static let ordner = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Nische/Diktat/Modelle")
    private static let cacheOrdner = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cache/huggingface/hub")

    /// Die Meldungen des Downloads kommen auf einem eigenen Faden an, nicht auf dem Hauptfaden: Bei schneller Leitung
    /// sind das Hunderte je Sekunde, und jede zeichnete die ganze Diktat-Seite neu (100 % CPU, alles ruckelte,
    /// Richard 11.12.2026). Der Fortschritt geht jetzt höchstens 4-mal je Sekunde an die Ansicht.
    private let meldeQueue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .utility
        return q
    }()
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.default
        c.networkServiceType = .background
        return URLSession(configuration: c, delegate: self, delegateQueue: meldeQueue)
    }()
    private var aufgaben: [String: URLSessionDownloadTask] = [:]
    /// Nur auf `meldeQueue`: wann und mit welchem Wert zuletzt gemeldet wurde
    nonisolated(unsafe) private var gemeldet: [String: (Date, Double)] = [:]
    /// Gemerkte Antworten von `pfad` (die Ansicht fragt bei jedem Zeichnen für jedes Modell): gilt 5 s oder bis sich
    /// etwas ändert
    private var pfadMerker: [String: (URL?, Date)] = [:]

    override private init() {
        super.init()
        let orte = [Bundle.main.resourceURL?.appendingPathComponent("diktat-katalog.json"),
                    URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("diktat-katalog.json")]
        struct Katalog: Decodable { let modelle: [DiktatModell] }
        for ort in orte.compactMap({ $0 }) {
            if let d = try? Data(contentsOf: ort), let k = try? JSONDecoder().decode(Katalog.self, from: d) {
                alle = k.modelle
                break
            }
        }
        alle += eigene
    }

    // MARK: Eigene Modelle

    /// Selbst hinzugefügte Modelle (Link zu einer GGUF-Datei), gemerkt in den Einstellungen
    private static let eigeneSchluessel = "diktatEigeneModelle"
    private var eigene: [DiktatModell] {
        get { UserDefaults.standard.data(forKey: Self.eigeneSchluessel).flatMap { try? JSONDecoder().decode([DiktatModell].self, from: $0) } ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: Self.eigeneSchluessel) }
    }

    /// Eigenes Modell laden: Link zu einer GGUF-Datei für transcribe.cpp (z. B. von Hugging Face; auch der Link
    /// zur Seite der Datei geht). Rückgabe: Fehlertext, oder nil, wenn das Laden begonnen hat.
    func eigenesLaden(_ eingabe: String) -> String? {
        var text = eingabe.trimmingCharacters(in: .whitespacesAndNewlines)
        // Hugging Face: Seite der Datei („blob“) → die Datei selbst („resolve“)
        if text.contains("huggingface.co/") { text = text.replacingOccurrences(of: "/blob/", with: "/resolve/") }
        guard let u = URL(string: text), u.scheme == "https", let host = u.host, !host.isEmpty else { return L("Das ist kein Link (https://…).") }
        guard u.pathExtension.lowercased() == "gguf" else { return L("Der Link muss auf eine GGUF-Datei zeigen (endet auf .gguf).") }
        let name = u.deletingPathExtension().lastPathComponent
        let kennung = "eigen-" + String(name.lowercased().map { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" ? $0 : "-" })
        // Schon bekannt (Katalog oder früher hinzugefügt): dieses laden
        if let da = alle.first(where: { $0.id == kennung || $0.adresse == u }) {
            if istDa(da) { return L("Dieses Modell ist schon da.") }
            laden(da)
            return nil
        }
        let m = DiktatModell(id: kennung, name: name, beschreibung: "", repository: "", revision: "", familie: "eigen", parameter: "",
                             sprachen: [], live: false, sprachErkennung: true, empfohlen: false, datei: kennung + ".gguf",
                             groesse: 0, sha256: "", url: u.absoluteString)
        alle.append(m)
        eigene.append(m)
        laden(m)
        return nil
    }

    /// Eigenes Modell nach dem Laden: Größe merken
    private func eigenesGeladen(_ id: String, groesse: Int64) {
        if let i = alle.firstIndex(where: { $0.id == id }) { alle[i].groesse = groesse }
        var e = eigene
        if let i = e.firstIndex(where: { $0.id == id }) { e[i].groesse = groesse; eigene = e }
    }

    // MARK: Dateien

    private func eigen(_ m: DiktatModell) -> URL { Self.ordner.appendingPathComponent(m.datei) }

    private func ausCache(_ m: DiktatModell) -> URL? {
        let repo = Self.cacheOrdner.appendingPathComponent("models--" + m.repository.replacingOccurrences(of: "/", with: "--"))
            .appendingPathComponent("snapshots")
        guard let fassungen = try? FileManager.default.contentsOfDirectory(at: repo, includingPropertiesForKeys: nil) else { return nil }
        return fassungen.map { $0.appendingPathComponent(m.datei) }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Datei des Modells, wenn es da ist (eigener Download oder aus dem Hugging-Face-Zwischenspeicher)
    func pfad(_ m: DiktatModell) -> URL? {
        if let (u, wann) = pfadMerker[m.id], Date().timeIntervalSince(wann) < 5 { return u }
        let e = eigen(m)
        let u = FileManager.default.fileExists(atPath: e.path) ? e : ausCache(m)
        pfadMerker[m.id] = (u, Date())
        return u
    }

    func istDa(_ m: DiktatModell) -> Bool { pfad(m) != nil }
    /// Liegt das Modell nur im Hugging-Face-Zwischenspeicher? Dann löscht Nische es nicht.
    func nurImCache(_ m: DiktatModell) -> Bool { !FileManager.default.fileExists(atPath: eigen(m).path) && ausCache(m) != nil }

    /// Gewähltes Modell; ohne Wahl das erste vorhandene (deutschfähige zuerst)
    var gewaehlt: DiktatModell? {
        let id = Pref.string(Pref.diktatModell)
        if let m = alle.first(where: { $0.id == id }), istDa(m) { return m }
        let da = alle.filter(istDa)
        return da.first(where: \.kannDeutsch) ?? da.first
    }

    func waehlen(_ m: DiktatModell) {
        UserDefaults.standard.set(m.id, forKey: Pref.diktatModell)
        stand += 1
    }

    // MARK: Laden

    func laden(_ m: DiktatModell) {
        guard aufgaben[m.id] == nil, !istDa(m) else { return }
        // Die bisherige Wahl festhalten, damit ein neu geladenes Modell sie nicht still ablöst
        if Pref.string(Pref.diktatModell).isEmpty, let g = gewaehlt { UserDefaults.standard.set(g.id, forKey: Pref.diktatModell) }
        fehler[m.id] = nil
        // Platz prüfen: die Datei plus 1 GB Luft
        if let frei = try? Self.ordner.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
           frei < m.groesse + 1_000_000_000 {
            fehler[m.id] = "Zu wenig Platz: frei sind \(String(format: "%.1f", Double(frei) / 1e9).replacingOccurrences(of: ".", with: ",")) GB"
            return
        }
        let t = session.downloadTask(with: m.adresse)
        t.taskDescription = m.id
        t.countOfBytesClientExpectsToReceive = m.groesse
        aufgaben[m.id] = t
        fortschritt[m.id] = 0
        t.resume()
    }

    func abbrechen(_ m: DiktatModell) {
        aufgaben[m.id]?.cancel()
        aufgaben[m.id] = nil
        fortschritt[m.id] = nil
    }

    func loeschen(_ m: DiktatModell) {
        try? FileManager.default.removeItem(at: eigen(m))
        // Ein eigenes Modell verschwindet auch aus der Liste
        if m.eigen {
            abbrechen(m)
            fehler[m.id] = nil
            alle.removeAll { $0.id == m.id }
            eigene = eigene.filter { $0.id != m.id }
        }
        pfadMerker = [:]
        stand += 1
    }

    private func fertig(_ id: String, fehler text: String?) {
        pfadMerker = [:]
        aufgaben[id] = nil
        fortschritt[id] = nil
        fehler[id] = text
        stand += 1
    }
}

extension DiktatModelle: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                                totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let id = downloadTask.taskDescription ?? ""
        // Nennt der Server keine Länge, gilt die Größe aus dem Katalog (beim Start an der Aufgabe hinterlegt)
        let gesamt = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : downloadTask.countOfBytesClientExpectsToReceive
        guard gesamt > 0 else { return }
        // Die Prüfung am Ende braucht auch einen Moment: der Balken endet bei 97 %
        let anteil = min(0.97, Double(totalBytesWritten) / Double(gesamt))
        let jetzt = Date()
        if let (wann, wert) = gemeldet[id], jetzt.timeIntervalSince(wann) < 0.25 || anteil - wert < 0.002 { return }
        gemeldet[id] = (jetzt, anteil)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard self.aufgaben[id] != nil else { return }
                self.fortschritt[id] = anteil
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // Die Datei verschwindet, sobald diese Funktion endet: sofort an ihren Platz legen
        let id = downloadTask.taskDescription ?? ""
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        let teil = Self.ordner.appendingPathComponent(id + ".teil")
        var problem: String?
        if status != 200 {
            problem = L("Server antwortet mit %@", status)
        } else {
            do {
                try FileManager.default.createDirectory(at: Self.ordner, withIntermediateDirectories: true)
                try? FileManager.default.removeItem(at: teil)
                try FileManager.default.moveItem(at: location, to: teil)
            } catch { problem = error.localizedDescription }
        }
        gemeldet[id] = nil
        DispatchQueue.main.async { MainActor.assumeIsolated {
            guard let m = self.alle.first(where: { $0.id == id }) else { return }
            if let problem { self.fertig(id, fehler: problem); return }
            let ziel = self.eigen(m)
            // Prüfsumme im Hintergrund (liest die ganze Datei), mit niedrigem Vorrang. Ein eigenes Modell hat keine:
            // dort zählt, ob es eine GGUF-Datei ist und ob die Engine sie öffnen kann.
            DispatchQueue.global(qos: .background).async {
                let stimmt = m.eigen ? Self.istGGUF(teil) : Self.sha256(teil) == m.sha256
                DispatchQueue.main.async {
                    guard stimmt else {
                        try? FileManager.default.removeItem(at: teil)
                        self.fertig(id, fehler: m.eigen ? L("Das ist keine GGUF-Datei.") : L("Datei beschädigt (Prüfsumme stimmt nicht), bitte noch einmal laden"))
                        return
                    }
                    try? FileManager.default.removeItem(at: ziel)
                    do { try FileManager.default.moveItem(at: teil, to: ziel) }
                    catch { self.fertig(id, fehler: error.localizedDescription); return }
                    guard m.eigen else { self.fertig(id, fehler: nil); return }
                    self.fortschritt[id] = 0.99
                    DiktatEngine.shared.pruefen(ziel.path) { lesbar in
                        if lesbar {
                            let groesse = ((try? FileManager.default.attributesOfItem(atPath: ziel.path))?[.size] as? Int64) ?? 0
                            self.eigenesGeladen(id, groesse: groesse)
                            self.fertig(id, fehler: nil)
                        } else {
                            try? FileManager.default.removeItem(at: ziel)
                            self.fertig(id, fehler: L("Nische kann diese Datei nicht als Sprachmodell lesen."))
                        }
                    }
                }
            }
        } }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let id = task.taskDescription ?? ""
        // Sonst hielte der alte Stand nach Abbruch oder Fehler den Balken beim neuen Versuch bei 0 % fest
        gemeldet[id] = nil
        guard let error else { return }
        let abgebrochen = (error as NSError).code == NSURLErrorCancelled
        let text = abgebrochen ? nil : error.localizedDescription
        DispatchQueue.main.async { MainActor.assumeIsolated { self.fertig(id, fehler: text) } }
    }

    /// Beginnt die Datei mit „GGUF“?
    nonisolated private static func istGGUF(_ datei: URL) -> Bool {
        guard let h = try? FileHandle(forReadingFrom: datei) else { return false }
        defer { try? h.close() }
        return (try? h.read(upToCount: 4)) == Data("GGUF".utf8)
    }

    nonisolated private static func sha256(_ datei: URL) -> String? {
        guard let h = try? FileHandle(forReadingFrom: datei) else { return nil }
        defer { try? h.close() }
        var hash = SHA256()
        while true {
            let weiter: Bool = autoreleasepool {
                guard let d = try? h.read(upToCount: 4 << 20), !d.isEmpty else { return false }
                hash.update(data: d)
                return true
            }
            if !weiter { break }
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
