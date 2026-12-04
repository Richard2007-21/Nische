import AppKit
import CryptoKit

/// Ein Sprachmodell aus Handys Katalog (GGUF-Datei auf Hugging Face, Sammlung „handy-computer“).
struct DiktatModell: Identifiable, Decodable, Equatable {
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
    let groesse: Int64
    let sha256: String

    var kannDeutsch: Bool { sprachen.contains("de") }
    var adresse: URL { URL(string: "https://huggingface.co/\(repository)/resolve/\(revision)/\(datei)")! }
    var groesseText: String {
        groesse >= 1_000_000_000 ? String(format: "%.1f GB", Double(groesse) / 1e9).replacingOccurrences(of: ".", with: ",")
                                 : "\(Int((Double(groesse) / 1e6).rounded())) MB"
    }
    var sprachenText: String {
        if sprachen.count == 1 { return sprachen[0] == "en" ? "nur Englisch" : "nur \(sprachen[0].uppercased())" }
        return "\(sprachen.count) Sprachen" + (kannDeutsch ? ", auch Deutsch" : ", kein Deutsch")
    }
}

/// Katalog, Laden und Löschen der Sprachmodelle.
/// Eigene Downloads liegen in `~/Library/Application Support/Nische/Diktat/Modelle`. Modelle, die die App Handy
/// schon geladen hat (im Hugging-Face-Zwischenspeicher `~/.cache/huggingface/hub`), benutzt Nische mit, ohne sie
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
    private static let handyOrdner = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cache/huggingface/hub")

    private lazy var session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
    private var aufgaben: [String: URLSessionDownloadTask] = [:]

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
    }

    // MARK: Dateien

    private func eigen(_ m: DiktatModell) -> URL { Self.ordner.appendingPathComponent(m.datei) }

    private func vonHandy(_ m: DiktatModell) -> URL? {
        let repo = Self.handyOrdner.appendingPathComponent("models--" + m.repository.replacingOccurrences(of: "/", with: "--"))
            .appendingPathComponent("snapshots")
        guard let fassungen = try? FileManager.default.contentsOfDirectory(at: repo, includingPropertiesForKeys: nil) else { return nil }
        return fassungen.map { $0.appendingPathComponent(m.datei) }.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Datei des Modells, wenn es da ist (eigener Download oder aus Handy)
    func pfad(_ m: DiktatModell) -> URL? {
        let e = eigen(m)
        if FileManager.default.fileExists(atPath: e.path) { return e }
        return vonHandy(m)
    }

    func istDa(_ m: DiktatModell) -> Bool { pfad(m) != nil }
    /// Liegt das Modell nur bei Handy? Dann löscht Nische es nicht.
    func nurVonHandy(_ m: DiktatModell) -> Bool { !FileManager.default.fileExists(atPath: eigen(m).path) && vonHandy(m) != nil }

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
        stand += 1
    }

    private func fertig(_ id: String, fehler text: String?) {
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
        MainActor.assumeIsolated {
            guard let m = alle.first(where: { $0.id == id }), aufgaben[id] != nil else { return }
            let gesamt = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : m.groesse
            // Die Prüfung am Ende braucht auch einen Moment: der Balken endet bei 97 %
            fortschritt[id] = min(0.97, Double(totalBytesWritten) / Double(max(gesamt, 1)))
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // Die Datei verschwindet, sobald diese Funktion endet: sofort an ihren Platz legen
        let id = downloadTask.taskDescription ?? ""
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        let teil = Self.ordner.appendingPathComponent(id + ".teil")
        var problem: String?
        if status != 200 {
            problem = "Server antwortet mit \(status)"
        } else {
            do {
                try FileManager.default.createDirectory(at: Self.ordner, withIntermediateDirectories: true)
                try? FileManager.default.removeItem(at: teil)
                try FileManager.default.moveItem(at: location, to: teil)
            } catch { problem = error.localizedDescription }
        }
        MainActor.assumeIsolated {
            guard let m = alle.first(where: { $0.id == id }) else { return }
            if let problem { fertig(id, fehler: problem); return }
            let ziel = eigen(m)
            // Prüfsumme im Hintergrund (liest die ganze Datei)
            DispatchQueue.global(qos: .utility).async {
                let stimmt = Self.sha256(teil) == m.sha256
                DispatchQueue.main.async {
                    if stimmt {
                        try? FileManager.default.removeItem(at: ziel)
                        do { try FileManager.default.moveItem(at: teil, to: ziel); self.fertig(id, fehler: nil) }
                        catch { self.fertig(id, fehler: error.localizedDescription) }
                    } else {
                        try? FileManager.default.removeItem(at: teil)
                        self.fertig(id, fehler: "Datei beschädigt (Prüfsumme stimmt nicht), bitte noch einmal laden")
                    }
                }
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let id = task.taskDescription ?? ""
        let abgebrochen = (error as NSError).code == NSURLErrorCancelled
        MainActor.assumeIsolated { fertig(id, fehler: abgebrochen ? nil : error.localizedDescription) }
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
