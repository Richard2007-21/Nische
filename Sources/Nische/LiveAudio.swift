import Accelerate
import AppKit
import CoreAudio

/// Live-Wellenform wie Alcoves „Use live waveform“ (Richard 09.12.2026): Die sechs Striche folgen dem,
/// was der Mac gerade abspielt. Dafür hört ein Audio-Tap von macOS (ab 14.2) die Systemausgabe mit.
/// Beim ersten Mal fragt macOS nach der Erlaubnis („Audio von anderen Apps aufnehmen“). Nichts wird
/// gespeichert oder verschickt: Aus jedem Block bleiben nur sechs Pegel übrig.
final class LiveAudio: @unchecked Sendable {
    static let shared = LiveAudio()

    private let lock = NSLock()
    private var _pegel = [Double](repeating: 0, count: 6)
    private var _letzterBlock = Date.distantPast
    /// Sechs Pegel 0…1 (tief → hoch), geglättet
    var pegel: [Double] { lock.lock(); defer { lock.unlock() }; return _pegel }
    /// Kommen gerade Daten an? Sonst zeigt die Wellenform die nachgebildete Bewegung.
    var liefert: Bool { lock.lock(); defer { lock.unlock() }; return Date().timeIntervalSince(_letzterBlock) < 0.5 }

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var geraetID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "nische.liveaudio", qos: .userInteractive)
    /// Nur auf dem Hauptfaden: Zahl der sichtbaren Wellenformen und geplantes Stoppen
    @MainActor private var nutzer = 0
    @MainActor private var stoppPlan: DispatchWorkItem?
    /// Starten und Stoppen des Taps dauert 20–50 ms (Core Audio legt ein Gerät an). Auf dem Hauptfaden kostete das
    /// beim Öffnen und Schließen der Notch Bilder (gemessen am 10.12.2026), darum auf einer eigenen Reihe.
    private let steuerung = DispatchQueue(label: "nische.liveaudio.steuerung", qos: .userInitiated)
    // Nur auf `steuerung`:
    private var fehlgeschlagen = false
    private var fehlerZeit = Date.distantPast
    private func fehler() { fehlgeschlagen = true; fehlerZeit = Date() }

    // FFT über 1024 Werte (bei 48 kHz etwa 21 ms)
    private let n = 1024
    private lazy var fft = vDSP.FFT(log2n: 10, radix: .radix2, ofType: DSPSplitComplex.self)
    private lazy var fenster = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: n, isHalfWindow: false)
    private var puffer = [Float]()
    private var abtastrate: Double = 48_000

    /// Eine sichtbare Wellenform meldet sich an und ab; der Tap läuft nur, solange jemand zusieht.
    /// Beim Öffnen und Schließen wechselt die Wellenform von der kleinen zur großen Anzeige: Damit der Tap dabei nicht
    /// neu startet, stoppt er erst 3 s nach der letzten Abmeldung.
    @MainActor func anmelden() {
        nutzer += 1
        stoppPlan?.cancel(); stoppPlan = nil
        if nutzer == 1 {
            let erlaubt = Pref.bool(Pref.liveWaveform)
            steuerung.async { self.starten(erlaubt: erlaubt) }
        }
    }

    @MainActor func abmelden() {
        nutzer = max(0, nutzer - 1)
        guard nutzer == 0 else { return }
        stoppPlan?.cancel()
        let w = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.nutzer == 0 else { return }
                self.stoppPlan = nil
                self.steuerung.async { self.stoppen() }
            }
        }
        stoppPlan = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: w)
    }

    private func starten(erlaubt: Bool) {
        // Nach einem Fehler (z. B. Wechsel des Ausgabegeräts) nach 20 s wieder versuchen, statt für immer aus
        if fehlgeschlagen, Date().timeIntervalSince(fehlerZeit) > 20 { fehlgeschlagen = false }
        guard procID == nil, !fehlgeschlagen, erlaubt else { return }
        let desc = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        desc.uuid = UUID()
        desc.isPrivate = true
        desc.muteBehavior = .unmuted
        desc.name = "Nische Wellenform"
        var tap = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateProcessTap(desc, &tap) == noErr, tap != kAudioObjectUnknown else {
            fehler()
            Probe.logAnywhere("Live-Wellenform: kein Tap (keine Erlaubnis?)")
            return
        }
        tapID = tap
        let agg: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Nische Wellenform",
            kAudioAggregateDeviceUIDKey: "nische.wellenform." + UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: desc.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
        ]
        var dev = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateAggregateDevice(agg as CFDictionary, &dev) == noErr else {
            AudioHardwareDestroyProcessTap(tapID); tapID = kAudioObjectUnknown
            fehler()
            return
        }
        geraetID = dev
        abtastrate = Self.rate(dev) ?? 48_000
        var proc: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&proc, dev, queue) { [weak self] _, eingang, _, _, _ in
            self?.verarbeiten(eingang)
        }
        guard status == noErr, let proc else { stoppen(); fehler(); return }
        procID = proc
        if AudioDeviceStart(dev, proc) != noErr { stoppen(); fehler() }
    }

    private func stoppen() {
        if let p = procID {
            AudioDeviceStop(geraetID, p)
            AudioDeviceDestroyIOProcID(geraetID, p)
            procID = nil
        }
        if geraetID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(geraetID); geraetID = kAudioObjectUnknown }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID); tapID = kAudioObjectUnknown }
        lock.lock(); _pegel = [Double](repeating: 0, count: 6); _letzterBlock = .distantPast; lock.unlock()
    }

    /// Einstellung umgeschaltet: neu versuchen (z. B. nach erteilter Erlaubnis)
    @MainActor func neuStarten() {
        let weiter = nutzer > 0, erlaubt = Pref.bool(Pref.liveWaveform)
        steuerung.async {
            self.fehlgeschlagen = false
            self.stoppen()
            if weiter { self.starten(erlaubt: erlaubt) }
        }
    }

    private static func rate(_ dev: AudioObjectID) -> Double? {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var r: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        return AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &r) == noErr && r > 0 ? r : nil
    }

    // MARK: Auswerten (auf der Audio-Warteschlange)

    private func verarbeiten(_ liste: UnsafePointer<AudioBufferList>) {
        let abl = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: liste))
        guard let b = abl.first, let daten = b.mData else { return }
        let kanaele = Int(max(1, b.mNumberChannels))
        let anzahl = Int(b.mDataByteSize) / MemoryLayout<Float>.size / kanaele
        let p = daten.assumingMemoryBound(to: Float.self)
        // Mono (Mittel der Kanäle)
        for i in 0..<anzahl {
            var s: Float = 0
            for k in 0..<kanaele { s += p[i * kanaele + k] }
            puffer.append(s / Float(kanaele))
        }
        while puffer.count >= n {
            let block = Array(puffer.prefix(n))
            puffer.removeFirst(n / 2)   // halb überlappend
            analysieren(block)
        }
    }

    /// Bänder (Hz) für die sechs Striche, tief → hoch
    private let baender: [(Double, Double)] = [(40, 120), (120, 300), (300, 700), (700, 1600), (1600, 4000), (4000, 10000)]

    private func analysieren(_ block: [Float]) {
        let gefenstert = vDSP.multiply(block, fenster)
        var re = [Float](repeating: 0, count: n / 2)
        var im = [Float](repeating: 0, count: n / 2)
        var mag = [Float](repeating: 0, count: n / 2)
        re.withUnsafeMutableBufferPointer { r in
            im.withUnsafeMutableBufferPointer { i in
                var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                gefenstert.withUnsafeBytes { roh in
                    vDSP.convert(interleavedComplexVector: Array(roh.bindMemory(to: DSPComplex.self)), toSplitComplexVector: &split)
                }
                fft?.forward(input: split, output: &split)
                vDSP.absolute(split, result: &mag)
            }
        }
        let hzJeBin = abtastrate / Double(n)
        var neu = [Double](repeating: 0, count: 6)
        for (k, (lo, hi)) in baender.enumerated() {
            // a ebenfalls begrenzen: Bei 8 kHz (Bluetooth-Kopfhörer im Sprechmodus) läge es sonst über e,
            // und `a..<e` bräche die ganze App ab (Fehleranalyse 11.12.2026)
            let a = min(n / 2 - 2, max(1, Int(lo / hzJeBin))), e = min(n / 2 - 1, max(a + 1, Int(hi / hzJeBin)))
            var summe: Float = 0
            for j in a..<e { summe += mag[j] }
            let mittel = Double(summe) / Double(e - a) / Double(n)
            // In dB, dann −60 … −10 dB auf 0…1
            let db = 20 * log10(max(mittel, 1e-9))
            neu[k] = min(1, max(0, (db + 60) / 50))
        }
        lock.lock()
        for k in 0..<6 {
            // Schnell hoch, langsamer zurück (wie ein Pegelmesser)
            let alt = _pegel[k]
            _pegel[k] = neu[k] > alt ? alt + (neu[k] - alt) * 0.6 : alt + (neu[k] - alt) * 0.25
        }
        _letzterBlock = Date()
        lock.unlock()
    }
}
