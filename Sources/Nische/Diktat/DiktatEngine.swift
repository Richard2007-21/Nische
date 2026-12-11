import Ausnahme
import AVFoundation
import CTranscribe

/// Spracherkennung über transcribe.cpp (dieselbe Engine wie in der App Handy, rechnet auf der Grafikeinheit).
/// Alle Aufrufe laufen nacheinander in einer eigenen Warteschlange. Das Modell bleibt nach dem Benutzen
/// 5 Minuten geladen (wie Handys Voreinstellung), danach gibt es den Speicher wieder frei.
final class DiktatEngine: @unchecked Sendable {
    static let shared = DiktatEngine()
    private let queue = DispatchQueue(label: "Nische.DiktatEngine", qos: .userInitiated)
    private var session: OpaquePointer?
    private var geladen: String?
    private var entladen: DispatchWorkItem?
    private static let haltezeit: TimeInterval = 300

    private init() {
        // Die Engine schreibt sonst jede Kleinigkeit in die Fehlerausgabe
        transcribe_log_set({ _, _, _ in }, nil)
    }

    /// Modell schon beim Start der Aufnahme laden, damit es beim Loslassen bereitsteht
    func vorbereiten(_ pfad: String) {
        // Auch ohne fertige Erkennung (verworfen, zu kurz) wird der Speicher nach der Haltezeit wieder frei
        queue.async { if self.oeffnen(pfad) { self.spaeterEntladen() } }
    }

    /// Lässt sich diese Datei als Modell öffnen? (eigenes Modell nach dem Laden; danach wieder freigeben)
    func pruefen(_ pfad: String, done: @escaping @MainActor (Bool) -> Void) {
        queue.async {
            let ok = self.oeffnen(pfad)
            self.schliessen()
            Task { @MainActor in done(ok) }
        }
    }

    private func oeffnen(_ pfad: String) -> Bool {
        entladen?.cancel()
        if geladen == pfad, session != nil { return true }
        schliessen()
        var lp = transcribe_model_load_params(); transcribe_model_load_params_init(&lp)
        var sp = transcribe_session_params(); transcribe_session_params_init(&sp)
        var s: OpaquePointer?
        let t0 = Date()
        let status = transcribe_open(pfad, &lp, &sp, &s)
        guard status == TRANSCRIBE_OK, let s else {
            Probe.logAnywhere("diktat modell fehler \(String(cString: transcribe_status_string(Int32(status.rawValue))))")
            return false
        }
        session = s
        geladen = pfad
        Probe.logAnywhere("diktat modell geladen in \(String(format: "%.2f", Date().timeIntervalSince(t0))) s")
        return true
    }

    private func schliessen() {
        if let session { transcribe_close(session) }
        session = nil
        geladen = nil
    }

    /// Beim Beenden: Modell freigeben, solange die App noch läuft. Sonst bricht die Engine beim Aufräumen hart ab
    /// (ggml prüft, dass kein Speicher auf der Grafikkarte mehr belegt ist; Absturzberichte vom 04. und 05.12.2026).
    func beenden() {
        entladen?.cancel()
        queue.sync { schliessen() }
    }

    private func spaeterEntladen() {
        entladen?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.schliessen() }
        entladen = w
        queue.asyncAfter(deadline: .now() + Self.haltezeit, execute: w)
    }

    /// Töne (16 kHz, ein Kanal) in Text umsetzen. `sprache`: Kürzel wie „de“ oder nil für automatisch.
    func erkennen(_ toene: [Float], pfad: String, sprache: String?, done: @escaping @MainActor (String?) -> Void) {
        queue.async {
            let text = self.lauf(toene, pfad: pfad, sprache: sprache)
            self.spaeterEntladen()
            Task { @MainActor in done(text) }
        }
    }

    private func lauf(_ toene: [Float], pfad: String, sprache: String?) -> String? {
        guard oeffnen(pfad), let session else { return nil }
        let t0 = Date()
        func einmal(_ sprache: String?) -> transcribe_status {
            var rp = transcribe_run_params(); transcribe_run_params_init(&rp)
            return toene.withUnsafeBufferPointer { b in
                if let sprache {
                    return sprache.withCString { c in
                        rp.language = c
                        return transcribe_run(session, b.baseAddress, Int32(b.count), &rp)
                    }
                }
                return transcribe_run(session, b.baseAddress, Int32(b.count), &rp)
            }
        }
        var status = einmal(sprache)
        // Manche Modelle nehmen keine Sprachvorgabe an: dann ohne
        if status != TRANSCRIBE_OK, sprache != nil { status = einmal(nil) }
        guard status == TRANSCRIBE_OK, let c = transcribe_full_text(session) else {
            Probe.logAnywhere("diktat lauf fehler \(String(cString: transcribe_status_string(Int32(status.rawValue))))")
            return nil
        }
        // Manche Modelle (Canary) setzen ein Leerzeichen vor Satzzeichen
        let text = String(cString: c).trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"\s+([,.!?;:])"#, with: "$1", options: .regularExpression)
        Probe.logAnywhere("diktat erkannt in \(String(format: "%.2f", Date().timeIntervalSince(t0))) s (\(String(format: "%.1f", Double(toene.count) / 16000)) s Ton)")
        return text
    }

    /// Tondatei lesen und auf 16 kHz, ein Kanal umrechnen (für den Probelauf)
    static func toene(aus datei: URL) -> [Float]? {
        guard let file = try? AVAudioFile(forReading: datei),
              let ziel = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false),
              let ein = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: ein)) != nil,
              let conv = AVAudioConverter(from: file.processingFormat, to: ziel),
              let aus = AVAudioPCMBuffer(pcmFormat: ziel, frameCapacity: AVAudioFrameCount(Double(file.length) * 16000 / file.processingFormat.sampleRate) + 1024)
        else { return nil }
        var gegeben = false
        conv.convert(to: aus, error: nil) { _, status in
            if gegeben { status.pointee = .endOfStream; return nil }
            gegeben = true; status.pointee = .haveData; return ein
        }
        guard let k = aus.floatChannelData else { return nil }
        return Array(UnsafeBufferPointer(start: k[0], count: Int(aus.frameLength)))
    }
}

/// Nimmt das Mikrofon auf und rechnet gleich auf 16 kHz, ein Kanal um.
final class DiktatAufnahme: @unchecked Sendable {
    private var engine: AVAudioEngine?
    private var converter: AVAudioConverter?
    private let ziel = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    private let lock = NSLock()
    private var toene: [Float] = []
    /// Lautstärke je Tonblock, 0…1 (kommt aus dem Tonthread)
    var beiPegel: (@Sendable (Float) -> Void)?

    static var erlaubt: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .audio) }

    /// Starten und Stoppen laufen nacheinander auf einem eigenen Faden: Das Mikrofon zu öffnen dauert spürbar
    /// (eingebaut etwa 0,1 bis 0,3 s, mit Bluetooth länger) und hielt vorher den Hauptfaden an, bevor die Notch
    /// überhaupt reagierte (Richard 11.12.2026: Die Animation beim Start des Diktats hakt).
    private let queue = DispatchQueue(label: "Nische.DiktatAufnahme", qos: .userInteractive)

    /// Mikrofon im Hintergrund öffnen; `fertig` kommt auf dem Hauptfaden (nil = läuft)
    func start(fertig: @escaping @Sendable (Error?) -> Void) {
        queue.async {
            let t0 = Date()
            var fehler: Error?
            do { try self.oeffnen() } catch { fehler = error }
            Probe.logAnywhere("diktat mikrofon \(fehler == nil ? "offen" : "fehler") nach \(String(format: "%.0f", Date().timeIntervalSince(t0) * 1000)) ms")
            DispatchQueue.main.async { fertig(fehler) }
        }
    }

    private func oeffnen() throws {
        // Jedes Mal ein frisches Gerät: Nach einem Wechsel der Ein- oder Ausgabe (AirPods) bliebe ein altes stumm
        let engine = AVAudioEngine()
        // AVAudioEngine meldet manche Fehler als Objective-C-Ausnahme statt als Fehler, etwa wenn das Mikrofon
        // zwischen dem Lesen des Formats und dem Einhängen wechselt (AirPods verbinden sich gerade). Swift kann
        // die nicht fangen, Nische wäre abgestürzt. Jetzt endet nur dieses Diktat mit einer Meldung.
        var fehler: Error?
        let ausnahme = NischeAusnahmeFangen {
            do { try self.einrichten(engine) } catch { fehler = error }
        }
        if let ausnahme {
            Probe.logAnywhere("diktat mikrofon ausnahme \(ausnahme.name.rawValue): \(ausnahme.reason ?? "")")
            throw NSError(domain: "Nische.Diktat", code: 2, userInfo: [NSLocalizedDescriptionKey: "Mikrofon nicht bereit, bitte gleich noch einmal"])
        }
        if let fehler { throw fehler }
        self.engine = engine
    }

    private func einrichten(_ engine: AVAudioEngine) throws {
        let ein = engine.inputNode
        let format = ein.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0, let conv = AVAudioConverter(from: format, to: ziel) else {
            throw NSError(domain: "Nische.Diktat", code: 1, userInfo: [NSLocalizedDescriptionKey: "Kein Mikrofon"])
        }
        converter = conv
        lock.lock(); toene.removeAll(keepingCapacity: true); lock.unlock()
        ein.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] puffer, _ in self?.nimm(puffer) }
        engine.prepare()
        try engine.start()
    }

    private func nimm(_ puffer: AVAudioPCMBuffer) {
        guard let converter else { return }
        let menge = AVAudioFrameCount(Double(puffer.frameLength) * 16000 / puffer.format.sampleRate) + 32
        guard let aus = AVAudioPCMBuffer(pcmFormat: ziel, frameCapacity: menge) else { return }
        var gegeben = false
        converter.convert(to: aus, error: nil) { _, status in
            if gegeben { status.pointee = .noDataNow; return nil }
            gegeben = true; status.pointee = .haveData; return puffer
        }
        guard let k = aus.floatChannelData, aus.frameLength > 0 else { return }
        let teil = UnsafeBufferPointer(start: k[0], count: Int(aus.frameLength))
        var summe: Float = 0
        for v in teil { summe += v * v }
        let rms = (summe / Float(teil.count)).squareRoot()
        // −50 dB … −12 dB auf 0…1 (leises Sprechen soll schon sichtbar ausschlagen)
        let db = 20 * log10(max(rms, 1e-6))
        beiPegel?(min(1, max(0, (db + 50) / 38)))
        lock.lock(); toene.append(contentsOf: teil); lock.unlock()
    }

    /// Aufnahme verwerfen, ohne darauf zu warten (Abbruch, oder das Mikrofon war noch gar nicht offen):
    /// Sonst stünde der Hauptfaden, bis das Mikrofon fertig geöffnet ist (gemessen 0,36 s).
    func verwerfen() {
        queue.async {
            self.engine?.inputNode.removeTap(onBus: 0)
            self.engine?.stop()
            self.engine = nil
            self.converter = nil
            self.lock.lock(); self.toene.removeAll(); self.lock.unlock()
        }
    }

    /// Aufnahme beenden und die Töne herausgeben. Wartet, falls das Mikrofon gerade erst geöffnet wird.
    func stop() -> [Float] {
        let t0 = Date()
        defer { Probe.logAnywhere("diktat mikrofon zu nach \(String(format: "%.0f", Date().timeIntervalSince(t0) * 1000)) ms") }
        return queue.sync {
            engine?.inputNode.removeTap(onBus: 0)
            engine?.stop()
            engine = nil
            converter = nil
            lock.lock(); defer { lock.unlock() }
            let t = toene
            toene.removeAll()
            return t
        }
    }
}
