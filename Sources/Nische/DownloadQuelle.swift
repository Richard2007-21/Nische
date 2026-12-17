import AppKit
import SwiftUI
import SQLite3

/// Herkunft eines Downloads (Richard 17.12.2026): Symbol und Ring färben sich nach der Website, von der geladen
/// wird. TikTok türkis, YouTube rot, Instagram lila bis pink, Spotify grün, Apple Music weiß. Einstellungen →
/// Downloads → Farbe der Website.
///
/// Woher eine Datei kommt, schreibt macOS selbst an die Datei: Browser setzen `kMDItemWhereFroms` (Adresse der
/// Datei und der Seite, von der sie kam), und die Quarantäne-Kennung führt zu einem Eintrag in der Datenbank von
/// LaunchServices mit denselben Adressen. Beides wird nur gelesen. Dazu zählt der Dateiname, weil Download-Seiten
/// wie ssstik oder snapinsta ihn so benennen.
enum DownloadQuelle: String, CaseIterable {
    case tiktok, youtube, instagram, spotify, appleMusic

    /// Stichwörter in den Adressen oder im Dateinamen, auch bekannter Download-Seiten
    static let stichwoerter: [(DownloadQuelle, [String])] = [
        (.tiktok, ["tiktok", "musical.ly", "ssstik", "snaptik", "tikmate", "musicaldown"]),
        (.youtube, ["youtube", "youtu.be", "googlevideo", "ytimg", "y2mate", "y2meta", "yt1s", "ytmp3", "yt-dlp"]),
        (.instagram, ["instagram", "cdninstagram", "snapinsta", "fastdl.app", "saveig", "instadl"]),
        (.spotify, ["spotify", "scdn.co", "spotdl", "spotidown", "spowload"]),
        (.appleMusic, ["music.apple", "itunes.apple", "mzstatic", "applemusic", "apple music"]),
    ]

    /// Erste passende Quelle in diesem Text (Adressen und Name, klein geschrieben)
    static func erkennen(_ text: String) -> DownloadQuelle? {
        let t = text.lowercased()
        return stichwoerter.first { _, woerter in woerter.contains { t.contains($0) } }?.0
    }

    /// Quelle einer Datei: Adressen aus ihren Metadaten, sonst der Name
    static func von(_ url: URL) -> DownloadQuelle? {
        if let q = erkennen(adressen(url).joined(separator: " ")) { return q }
        return erkennen(url.lastPathComponent)
    }

    /// Adressen, die macOS an der Datei vermerkt hat (nur lesen)
    static func adressen(_ url: URL) -> [String] {
        var l: [String] = []
        if let d = attribut(url, "com.apple.metadata:kMDItemWhereFroms"),
           let a = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String] {
            l += a
        }
        // „0083;676a1b2c;Google Chrome;<Kennung>“: die Kennung steht in der Datenbank von LaunchServices
        if let d = attribut(url, "com.apple.quarantine"), let s = String(data: d, encoding: .utf8) {
            let teile = s.split(separator: ";", omittingEmptySubsequences: false)
            if teile.count >= 4 { l += quarantaene(String(teile[3])) }
        }
        return l
    }

    private static func attribut(_ url: URL, _ name: String) -> Data? {
        url.withUnsafeFileSystemRepresentation { pfad -> Data? in
            guard let pfad else { return nil }
            let n = getxattr(pfad, name, nil, 0, 0, 0)
            guard n > 0 else { return nil }
            var d = Data(count: n)
            let m = d.withUnsafeMutableBytes { getxattr(pfad, name, $0.baseAddress, n, 0, 0) }
            return m > 0 ? d.prefix(m) : nil
        }
    }

    /// Adresse und Seite zu einer Quarantäne-Kennung (Datenbank nur lesend geöffnet)
    private static func quarantaene(_ kennung: String) -> [String] {
        guard !kennung.isEmpty else { return [] }
        // NISCHE_QUARANTAENE_DB: eigene Datenbank für den Test (--download-quelle), sonst die des Systems
        let pfad = ProcessInfo.processInfo.environment["NISCHE_QUARANTAENE_DB"]
            ?? NSHomeDirectory() + "/Library/Preferences/com.apple.LaunchServices.QuarantineEventsV2"
        var db: OpaquePointer?
        guard sqlite3_open_v2(pfad, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { sqlite3_close(db); return [] }
        defer { sqlite3_close(db) }
        var st: OpaquePointer?
        let sql = "SELECT LSQuarantineDataURLString, LSQuarantineOriginURLString FROM LSQuarantineEvent WHERE LSQuarantineEventIdentifier = ? COLLATE NOCASE"
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(st) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(st, 1, kennung, -1, transient)
        var l: [String] = []
        if sqlite3_step(st) == SQLITE_ROW {
            for i in Int32(0)...1 { if let c = sqlite3_column_text(st, i) { l.append(String(cString: c)) } }
        }
        return l
    }

    /// Farbe (Instagram als Verlauf)
    var stil: AnyShapeStyle {
        switch self {
        case .tiktok: AnyShapeStyle(Color(red: 0.145, green: 0.957, blue: 0.933))      // #25F4EE
        case .youtube: AnyShapeStyle(Color(red: 1, green: 0.0, blue: 0.2))             // #FF0033
        case .instagram: AnyShapeStyle(LinearGradient(colors: [Color(red: 0.51, green: 0.23, blue: 0.85),
                                                               Color(red: 0.76, green: 0.21, blue: 0.62),
                                                               Color(red: 0.88, green: 0.19, blue: 0.42)],
                                                      startPoint: .bottomLeading, endPoint: .topTrailing))
        case .spotify: AnyShapeStyle(Color(red: 0.118, green: 0.843, blue: 0.376))     // #1ED760
        case .appleMusic: AnyShapeStyle(Color.white)
        }
    }

    /// Eine Farbe (für Kacheln, die einen Verlauf aus mehreren Farben selbst bilden); Instagram lila-pink
    var farbe: Color {
        switch self {
        case .tiktok: Color(red: 0.145, green: 0.957, blue: 0.933)
        case .youtube: Color(red: 1, green: 0.0, blue: 0.2)
        case .instagram: Color(red: 0.76, green: 0.21, blue: 0.62)
        case .spotify: Color(red: 0.118, green: 0.843, blue: 0.376)
        case .appleMusic: .white
        }
    }

    /// Farbe der Website, wenn „Farbe der Website“ an ist
    static func farbeWennAn(_ q: DownloadQuelle?) -> Color? {
        guard let q, Pref.bool(Pref.downloadQuelleFarbe) else { return nil }
        return q.farbe
    }

    /// Pfeil im Abzeichen: auf hellen Farben schwarz, auf dunklen weiß
    var hell: Bool { self == .tiktok || self == .spotify || self == .appleMusic }

    var name: String {
        switch self {
        case .tiktok: "TikTok"
        case .youtube: "YouTube"
        case .instagram: "Instagram"
        case .spotify: "Spotify"
        case .appleMusic: "Apple Music"
        }
    }
}

/// Farbe für Symbol und Ring: die der Website, wenn eingeschaltet und erkannt, sonst Weiß oder Akzentfarbe
func downloadStil(_ wahl: String, _ quelle: DownloadQuelle?) -> AnyShapeStyle {
    if let quelle, Pref.bool(Pref.downloadQuelleFarbe) { return quelle.stil }
    return AnyShapeStyle(downloadFarbe(wahl))
}

/// Pfeil im Abzeichen hell (schwarz auf der Farbe) oder weiß
func downloadPfeilSchwarz(_ wahl: String, _ quelle: DownloadQuelle?) -> Bool {
    if let quelle, Pref.bool(Pref.downloadQuelleFarbe) { return quelle.hell }
    return wahl != "akzent"
}
