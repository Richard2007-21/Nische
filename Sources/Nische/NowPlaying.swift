import AppKit
import SwiftUI

struct Track: Equatable {
    var title: String
    var artist: String
    var album: String
    var bundleID: String
    var duration: Double
    var elapsed: Double
    var timestamp: Date
    var rate: Double
    var playing: Bool
    var isLiked: Bool?
    /// Freigegebene MediaRemote-Befehle (4/5 = Titel weiter/zurück, 17/18 = Sprung vor/zurück)
    var commands: Set<Int> = []
    var skipInterval: Double = 15

    /// Wie bei Alcove: Bietet die Quelle Sprünge an (Videos, Podcasts), gibt es -15/+15 s, sonst Titel zurück/weiter.
    var prefersSeconds: Bool { commands.contains(17) || commands.contains(18) }
    var hasTrackSkip: Bool { !prefersSeconds }

    var identity: String { "\(bundleID)|\(title)|\(artist)|\(album)" }

    func elapsed(at now: Date) -> Double {
        guard playing else { return elapsed }
        let e = elapsed + now.timeIntervalSince(timestamp) * (rate == 0 ? 1 : rate)
        return duration > 0 ? min(max(e, 0), duration) : max(e, 0)
    }
}

/// Liest „Now Playing“ über den MediaRemote-Adapter (perl ist von Apple berechtigt,
/// MediaRemote zu nutzen; das funktioniert auch ab macOS 15.4).
@MainActor
final class NowPlayingService: ObservableObject {
    @Published private(set) var track: Track?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var artworkColor: Color = .white
    /// Wird bei jedem Titelwechsel hochgezählt (für die Cover-Drehung).
    @Published private(set) var trackChange = 0

    private var process: Process?
    private var buffer = Data()
    private var lastArtworkHash: Int?
    private var lastIdentity: String?
    private var restartDelay: TimeInterval = 1

    private var adapterDir: URL? {
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("MediaRemoteAdapter"),
            URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
                .appendingPathComponent("MediaRemoteAdapter"),
        ]
        return candidates.compactMap { $0 }.first {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent("mediaremote-adapter.pl").path)
        }
    }

    private func adapterArgs(_ extra: [String]) -> [String]? {
        guard let dir = adapterDir else { return nil }
        return [dir.appendingPathComponent("mediaremote-adapter.pl").path,
                dir.appendingPathComponent("MediaRemoteAdapter.framework").path] + extra
    }

    func start() {
        guard process == nil, let args = adapterArgs(["stream", "--no-diff", "--debounce=40"]) else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            Task { @MainActor in self?.consume(d) }
        }
        p.terminationHandler = { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.process = nil
                let delay = self.restartDelay
                self.restartDelay = min(self.restartDelay * 2, 30)
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self.start() }
            }
        }
        do { try p.run(); process = p } catch { process = nil }
    }

    func stop() {
        process?.terminationHandler = nil
        process?.terminate()
        process = nil
    }

    private func consume(_ d: Data) {
        buffer.append(d)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            guard !line.isEmpty,
                  let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let payload = obj["payload"] as? [String: Any] else { continue }
            restartDelay = 1
            apply(payload)
        }
    }

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain = ISO8601DateFormatter()

    func apply(_ p: [String: Any]) {
        guard let title = p["title"] as? String, !title.isEmpty else {
            track = nil; artwork = nil; lastArtworkHash = nil; lastIdentity = nil
            return
        }
        let ts = (p["timestamp"] as? String).flatMap { Self.iso.date(from: $0) ?? Self.isoPlain.date(from: $0) } ?? Date()
        let t0 = Track(
            title: title,
            artist: p["artist"] as? String ?? "",
            album: p["album"] as? String ?? "",
            bundleID: p["parentApplicationBundleIdentifier"] as? String ?? p["bundleIdentifier"] as? String ?? "",
            duration: p["duration"] as? Double ?? 0,
            elapsed: p["elapsedTime"] as? Double ?? 0,
            timestamp: ts,
            rate: p["playbackRate"] as? Double ?? 1,
            playing: p["playing"] as? Bool ?? false,
            isLiked: p["isLiked"] as? Bool
        )
        var t2 = t0
        for c in p["supportedCommands"] as? [[String: Any]] ?? [] {
            guard (c["enabled"] as? Bool) ?? true, let id = c["id"] as? Int else { continue }
            t2.commands.insert(id)
            if id == 17, let o = c["options"] as? [String: Any],
               let iv = (o["kMRMediaRemoteOptionSkipInterval"] as? [Double])?.first { t2.skipInterval = iv }
        }
        let t = t2
        let changed = t.identity != lastIdentity
        if changed {
            if lastIdentity != nil { trackChange += 1 }
            lastIdentity = t.identity
        }
        track = t

        if let b64 = p["artworkData"] as? String {
            let h = b64.hashValue
            if h != lastArtworkHash, let data = Data(base64Encoded: b64, options: .ignoreUnknownCharacters),
               let img = NSImage(data: data) {
                lastArtworkHash = h
                artwork = img
                artworkColor = img.averageColor.map { Color(nsColor: $0) } ?? .white
            }
        } else if changed {
            artwork = nil; lastArtworkHash = nil; artworkColor = .white
        }
    }

    // MARK: Steuerung

    func send(_ cmd: Int) { run(["send", String(cmd)]) }
    func togglePlayPause() {
        // Sofort umschalten, damit die Oberfläche nicht wartet.
        if var t = track {
            t.elapsed = t.elapsed(at: Date()); t.timestamp = Date(); t.playing.toggle()
            track = t
        }
        send(2)
    }
    func next() {
        if let t = track, t.prefersSeconds { skip(t.skipInterval) } else { send(4) }
    }
    func previous() {
        if let t = track, t.prefersSeconds { skip(-t.skipInterval) } else { send(5) }
    }
    private func skip(_ d: Double) {
        guard let t = track else { return }
        seek(to: max(0, min(t.duration, t.elapsed(at: Date()) + d)))
    }
    func seek(to seconds: Double) {
        if var t = track { t.elapsed = seconds; t.timestamp = Date(); track = t }
        run(["seek", String(Int(seconds * 1_000_000))])
    }
    func openSourceApp() {
        guard let id = track?.bundleID,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    private func run(_ extra: [String]) {
        guard let args = adapterArgs(extra) else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }
}

extension NSImage {
    /// Durchschnittsfarbe, aufgehellt, damit sie auf Schwarz gut sichtbar ist.
    var averageColor: NSColor? {
        guard let cg = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let c = NSColor(red: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
        guard let hsb = c.usingColorSpace(.deviceRGB) else { return c }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        hsb.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return NSColor(hue: h, saturation: min(s * 1.2, 1), brightness: max(b, 0.75), alpha: 1)
    }
}
