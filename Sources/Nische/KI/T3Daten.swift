import Foundation
import SQLite3

/// Zustand eines Chats, absteigend nach Wichtigkeit für die Menüleiste.
enum Zustand: Int, Comparable {
    case ruhe = 0, fertig, arbeitet, limit, fehler, frage
    /// Vorrang im Symbol: Frage vor Arbeit, Arbeit vor abgeschlossenem Fehler/Limit,
    /// damit ein alter Fehler keinen laufenden Chat verdeckt.
    var rang: Int {
        switch self { case .ruhe: 0; case .fertig: 1; case .limit: 2; case .fehler: 3; case .arbeitet: 4; case .frage: 5 }
    }
    static func < (a: Zustand, b: Zustand) -> Bool { a.rang < b.rang }

}

struct Chat {
    let id: String
    let titel: String
    let anbieter: Anbieter
    let zustand: Zustand
    let seit: Date          // Start des Laufs bzw. Ende
    var schreibt = false    // Antworttext entsteht gerade
    var werkzeug = false    // ein Werkzeug läuft (Befehl, Datei, Suche, Unteragent)
    var taetigkeit: String? // Art des letzten Schritts aus T3 (z. B. command_execution), nur während er arbeitet
    var app: String?        // Bundle der App, in der der Chat läuft (Terminal-Quellen)
    var ungelesen = false   // fertig, Fehler oder Frage, und seitdem in T3 nicht angesehen (wie T3s eigene Markierung)

    /// Was der Chat gerade tut, kurz (fürs Menü)
    var tut: String {
        switch taetigkeit {
        case "assistant_message": L("Schreibt")
        case "reasoning": L("Denkt nach")
        case "command_execution": L("Führt Befehl aus")
        case "file_change": L("Bearbeitet Dateien")
        case "lesen": L("Liest Dateien")
        case "web_search": L("Sucht im Web")
        case "subagent": L("Unteragenten arbeiten")
        case "dynamic_tool", "mcp_tool_call": L("Nutzt Werkzeug")
        case "compaction": L("Fasst Verlauf zusammen")
        default: L("Arbeitet")
        }
    }

}

/// Liest den Zustand aller Chats nur lesend aus der Datenbank von T3 Code.
final class T3Daten {
    static let ordner = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".t3/userdata")
    private let pfad = ordner.appendingPathComponent("statev2.sqlite").path
    private var db: OpaquePointer?

    var umgebung: String? {
        try? String(contentsOf: Self.ordner.appendingPathComponent("environment-id"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Instanz-ID → Anbieter, aus settings.json (Treiber und bei ACP die agentId).
    private var instanzen: [String: Anbieter] = [:]
    private var instanzenStand: Date?
    private var instanzenGeprueft = Date.distantPast
    func anbieter(_ instanz: String) -> Anbieter {
        let datei = Self.ordner.appendingPathComponent("settings.json")
        // Höchstens alle 5 s nachsehen, ob sich die Einstellungen geändert haben (sonst ein Dateizugriff je Chat)
        if Date().timeIntervalSince(instanzenGeprueft) < 5, instanzenStand != nil { return instanzen[instanz] ?? Anbieter.zu(treiber: instanz) }
        instanzenGeprueft = Date()
        let stand = (try? FileManager.default.attributesOfItem(atPath: datei.path))?[.modificationDate] as? Date
        if stand != instanzenStand {
            instanzenStand = stand; instanzen = [:]
            if let d = try? Data(contentsOf: datei),
               let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
               let p = j["providerInstances"] as? [String: Any] {
                for (id, roh) in p {
                    guard let v = roh as? [String: Any] else { continue }  // einzelne kaputte Einträge überspringen
                    let cfg = v["config"] as? [String: Any]
                    instanzen[id] = Anbieter.zu(treiber: v["driver"] as? String ?? id, agent: cfg?["agentId"] as? String)
                }
            }
        }
        return instanzen[instanz] ?? Anbieter.zu(treiber: instanz)
    }

    private func oeffnen() -> Bool {
        if db != nil { return true }
        guard FileManager.default.fileExists(atPath: pfad) else { return false }
        // Nur lesen; WAL erlaubt das parallel zu T3 Code, ohne zu sperren.
        let uri = URL(fileURLWithPath: pfad).absoluteString + "?mode=ro"   // Pfad URI-kodiert
        if sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) != SQLITE_OK {
            sqlite3_close(db); db = nil; return false
        }
        sqlite3_busy_timeout(db, 200)
        return true
    }

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    static func datum(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        return iso.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }

    private static let abfrage = """
    SELECT r.thread_id, r.provider, r.status,
           json_extract(r.payload_json,'$.startedAt'), r.requested_at, r.completed_at,
           t.title,
           json_extract(t.payload_json,'$.lastVisitedAt'),
           json_extract(t.payload_json,'$.lineage.relationshipToParent'),
           (SELECT COUNT(*) FROM orchestration_v2_projection_runtime_requests q
             WHERE q.thread_id = r.thread_id AND q.status = 'pending'),
           CASE WHEN r.status = 'failed' THEN
             (SELECT i.turn_item_id FROM orchestration_v2_projection_turn_items i
               WHERE i.run_id = r.run_id AND i.type = 'system_notice'
                 AND i.turn_item_id LIKE '%usage-limit%' LIMIT 1) END,
           CASE WHEN r.status = 'running' THEN
             (SELECT i.type FROM orchestration_v2_projection_turn_items i
               WHERE i.run_id = r.run_id ORDER BY i.updated_at DESC LIMIT 1) END,
           (SELECT MAX(q.created_at) FROM orchestration_v2_projection_runtime_requests q
             WHERE q.thread_id = r.thread_id AND q.status = 'pending')
    FROM orchestration_v2_projection_runs r
    JOIN orchestration_v2_projection_threads t ON t.thread_id = r.thread_id
    WHERE t.deleted_at IS NULL AND t.archived_at IS NULL
      AND r.status NOT IN ('queued','rolled_back')
      AND r.ordinal = (SELECT MAX(r2.ordinal) FROM orchestration_v2_projection_runs r2
                        WHERE r2.thread_id = r.thread_id AND r2.status NOT IN ('queued','rolled_back'))
      AND (r.completed_at IS NULL OR r.completed_at > ?1)
    """

    /// KI eines Chats nach seiner Kennung (letzter Lauf), auch wenn er lange ruht. Für „Mit der KI sprechen“:
    /// `lesen()` kennt nur Chats der letzten 20 Minuten, mit einem ruhenden Chat kam sonst das bunte Funkeln.
    /// Ohne Kennung: die KI des zuletzt gestarteten Laufs überhaupt.
    func anbieter(chat: String?) -> Anbieter? {
        guard oeffnen() else { return nil }
        let sql = chat == nil
            ? "SELECT provider FROM orchestration_v2_projection_runs WHERE status NOT IN ('queued','rolled_back') ORDER BY requested_at DESC LIMIT 1"
            : "SELECT provider FROM orchestration_v2_projection_runs WHERE thread_id = ?1 AND status NOT IN ('queued','rolled_back') ORDER BY ordinal DESC LIMIT 1"
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { sqlite3_finalize(st); return nil }
        defer { sqlite3_finalize(st) }
        if let chat { sqlite3_bind_text(st, 1, chat, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        guard sqlite3_step(st) == SQLITE_ROW, let p = sqlite3_column_text(st, 0) else { return nil }
        return anbieter(String(cString: p))
    }

    /// So lange bleibt ein beendeter Chat (fertig, Fehler, Limit) sichtbar.
    static let nachlauf: TimeInterval = 20 * 60

    func lesen() -> [Chat] {
        guard oeffnen() else { return [] }
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, Self.abfrage, -1, &st, nil) == SQLITE_OK else {
            sqlite3_close(db); db = nil; return []
        }
        defer { sqlite3_finalize(st) }
        let grenze = Self.iso.string(from: Date().addingTimeInterval(-Self.nachlauf))
        sqlite3_bind_text(st, 1, grenze, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))

        func s(_ i: Int32) -> String? { sqlite3_column_text(st, i).map { String(cString: $0) } }
        var chats: [Chat] = []
        let jetzt = Date()
        while sqlite3_step(st) == SQLITE_ROW {
            if s(8) == "subagent" { continue }  // Unteragenten zeigt ihr Hauptchat
            let status = s(2) ?? ""
            let fertigAm = Self.datum(s(5))
            let frisch = (fertigAm ?? .distantPast) > jetzt.addingTimeInterval(-Self.nachlauf)
            let offen = sqlite3_column_int(st, 9) > 0
            var limitBis: Date?
            // \d trifft auch andere Ziffern (z. B. arabische), die Double nicht liest: ohne ! kein Absturz
            if let id = s(10), let r = id.range(of: #"\d{9,}$"#, options: .regularExpression), let sek = Double(id[r]) {
                limitBis = Date(timeIntervalSince1970: sek)
            }
            let zustand: Zustand
            switch offen ? "waiting" : status {
            case "waiting": zustand = .frage
            case "preparing", "starting", "running": zustand = .arbeitet
            case "failed":
                if !frisch { zustand = .ruhe }
                else if let bis = limitBis { zustand = bis > jetzt ? .limit : .ruhe }   // abgelaufenes Limit ist kein Fehler
                else { zustand = .fehler }
            case "completed": zustand = frisch ? .fertig : .ruhe
            default: zustand = .ruhe
            }
            let seit = zustand == .arbeitet ? (Self.datum(s(3)) ?? Self.datum(s(4)) ?? jetzt)
                : zustand == .frage ? (Self.datum(s(12)) ?? jetzt) : (fertigAm ?? jetzt)
            var chat = Chat(id: s(0) ?? "", titel: s(6) ?? "Chat", anbieter: anbieter(s(1) ?? ""),
                            zustand: zustand, seit: seit)
            let typ = s(11)
            chat.schreibt = typ == "assistant_message"
            chat.taetigkeit = typ
            // T3 merkt sich, wann der Chat zuletzt offen war. Später fertig geworden = noch nicht gesehen.
            // Ist er beim Fertigwerden offen, setzt T3 die Zeit sofort nach (2026-11-30: keine Meldung,
            // wenn man gerade im Chat ist; so ohne Freigabe für Bedienungshilfen).
            let besucht = Self.datum(s(7)) ?? .distantPast
            chat.ungelesen = [.fertig, .fehler, .frage, .limit].contains(zustand) && seit > besucht
            chat.werkzeug = !chat.schreibt && typ != nil
                && !["reasoning", "user_message", "checkpoint", "notification"].contains(typ!)
            chats.append(chat)
        }
        // Chat-ID als letzter Schlüssel: feste Reihenfolge bei gleicher Zeit (sonst springt das Symbol)
        return chats.sorted { ($0.zustand.rang, $0.seit, $0.id) > ($1.zustand.rang, $1.seit, $1.id) }
    }
}

/// Meldet Änderungen an Dateien, statt ständig abzufragen.
final class Beobachter {
    private var stream: FSEventStreamRef?
    private let aktion: ([String]) -> Void

    private let nur: String?
    convenience init(pfad: String = T3Daten.ordner.path, nur: String? = "statev2.sqlite", _ aktion: @escaping () -> Void) {
        self.init(pfade: [pfad], nur: nur) { _ in aktion() }
    }
    /// Mit den geänderten Pfaden (z. B. welche Protokolle von Claude Code)
    init(pfade: [String], nur: String?, latenz: Double = 0.25, _ aktion: @escaping ([String]) -> Void) {
        self.aktion = aktion
        self.nur = nur
        var ctx = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                       retain: nil, release: nil, copyDescription: nil)
        let cb: FSEventStreamCallback = { _, info, n, pfade, _, _ in
            let selbst = Unmanaged<Beobachter>.fromOpaque(info!).takeUnretainedValue()
            let liste = (unsafeBitCast(pfade, to: NSArray.self) as! [String]).prefix(n).filter { p in selbst.nur.map(p.contains) ?? true }
            if !liste.isEmpty { selbst.aktion(Array(liste)) }
        }
        stream = FSEventStreamCreate(nil, cb, &ctx, pfade as CFArray,
                                     FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latenz,
                                     UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes))
        // FSEventStreamCreate kann nil liefern (z. B. Systemgrenze für Beobachter erreicht): dann eben ohne
        guard let stream else { return }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
    }
}
