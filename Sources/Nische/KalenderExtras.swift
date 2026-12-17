import AppKit
import CoreLocation
import MapKit
import SwiftUI

/// Töne des Kalenders: Töne einer installierten App, falls vorhanden (nur lesen, nie kopieren,
/// wie bei den AirPods-Videos), sonst Nisches eigene Töne (Resources/Toene), zuletzt ähnliche Töne des Systems.
@MainActor
enum KalenderTon {
    private static var laeuft: NSSound?

    private static func spielen(_ name: String, ersatz: String) {
        // Erst die Töne der installierten App, dann Nisches eigene (Resources/Toene), zuletzt ein Ton von macOS
        let orte = ["/Applications/Alcove.app/Contents/Resources/\(name).caf", SperrTon.eigener(name)].compactMap { $0 }
        let ton = orte.lazy.filter { FileManager.default.fileExists(atPath: $0) }
            .compactMap { NSSound(contentsOf: URL(fileURLWithPath: $0), byReference: true) }.first
        laeuft?.stop()
        laeuft = ton ?? NSSound(named: ersatz)
        laeuft?.play()
    }

    /// Termin beginnt bald oder jetzt
    static func termin() { spielen("event", ersatz: "Glass") }
    /// Zur vollen Stunde
    static func gong() { spielen("chime", ersatz: "Tink") }
    /// Zeit zu gehen
    static func losgehen() { spielen("directions", ersatz: "Purr") }
}

// MARK: - Standort

/// Ungefährer Standort für Wetter und „Zeit zu gehen“. Fragt erst, wenn eine der beiden Einstellungen an ist.
@MainActor
final class Standort: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = Standort()
    @Published private(set) var ort: CLLocation?
    @Published private(set) var status: CLAuthorizationStatus
    private let manager = CLLocationManager()
    private var zuletzt: Date?

    override init() {
        status = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var erlaubt: Bool { status == .authorizedAlways || status == .authorized }
    var verweigert: Bool { status == .denied || status == .restricted }

    private var gefragt = false
    /// Gebraucht? Dann (einmal) fragen und den Ort höchstens alle 10 Minuten neu bestimmen
    func anfordern() {
        if status == .notDetermined {
            // Nur einmal fragen: Der Aufruf kommt im Sekundentakt (Fehleranalyse 11.12.2026)
            if !gefragt { gefragt = true; manager.requestWhenInUseAuthorization() }
            return
        }
        guard erlaubt else { return }
        // Ohne Ort nach 30 s neu versuchen, mit Ort alle 10 Minuten (vorher ohne Ort bei jedem Aufruf)
        if let z = zuletzt, Date().timeIntervalSince(z) < (ort == nil ? 30 : 600) { return }
        zuletzt = Date()
        manager.requestLocation()
    }

    /// Ortungsdienste in den Systemeinstellungen öffnen (nach einer Absage)
    func einstellungenOeffnen() {
        if status == .notDetermined { anfordern(); return }
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(u)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        let s = m.authorizationStatus
        Task { @MainActor in
            self.status = s
            if self.erlaubt { self.zuletzt = nil; self.anfordern() }
        }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) {
        guard let o = l.last else { return }
        Task { @MainActor in self.ort = o }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        // `zuletzt` bleibt stehen: neuer Versuch erst nach 30 s (anfordern), nicht sofort und endlos
    }
}

// MARK: - Wetter

/// Wetter für leere Tage (Einstellung „Wetter an leeren Tagen“). Quelle: Open-Meteo, ohne Schlüssel; der Ort geht
/// nur gerundet hinaus (zwei Nachkommastellen, etwa 1 km).
@MainActor
final class KalenderWetter: ObservableObject {
    static let shared = KalenderWetter()
    struct Lage: Equatable { let symbol: String; let text: String }
    @Published private(set) var lage: Lage?
    private var geholt: Date?
    /// Letzter Versuch, auch ein gescheiterter: ohne Netz nicht bei jedem Neuladen des Kalenders wieder fragen
    private var versucht: Date?
    private var laedt = false

    /// Bei Bedarf (Einstellung an) Ort holen und höchstens alle 30 Minuten neu laden
    func auffrischen() {
        guard Pref.bool(Pref.enableCalendar), Pref.bool(Pref.calendarWeather) else { return }
        Standort.shared.anfordern()
        guard let o = Standort.shared.ort, !laedt else { return }
        if let g = geholt, Date().timeIntervalSince(g) < 1800, lage != nil { return }
        if let v = versucht, Date().timeIntervalSince(v) < 300 { return }
        versucht = Date()
        laedt = true
        let lat = (o.coordinate.latitude * 100).rounded() / 100, lon = (o.coordinate.longitude * 100).rounded() / 100
        let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=weather_code,is_day")!
        Task {
            defer { laedt = false }
            guard let (d, _) = try? await URLSession.shared.data(from: url),
                  let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let c = j["current"] as? [String: Any],
                  let code = (c["weather_code"] as? NSNumber)?.intValue else { return }
            let tag = ((c["is_day"] as? NSNumber)?.intValue ?? 1) == 1
            geholt = Date()
            lage = Self.lage(code, tag: tag)
        }
    }

    /// WMO-Wettercode → Symbol und Wort (Symbol und Zustand, z. B. Mond mit Sternen und „Klar“)
    static func lage(_ code: Int, tag: Bool) -> Lage {
        switch code {
        case 0: Lage(symbol: tag ? "sun.max.fill" : "moon.stars.fill", text: L("Klar"))
        case 1, 2: Lage(symbol: tag ? "cloud.sun.fill" : "cloud.moon.fill", text: code == 1 ? L("Überwiegend klar") : L("Teils bewölkt"))
        case 3: Lage(symbol: "cloud.fill", text: L("Bewölkt"))
        case 45, 48: Lage(symbol: "cloud.fog.fill", text: L("Nebel"))
        case 51...57: Lage(symbol: "cloud.drizzle.fill", text: L("Nieselregen"))
        case 61...67, 80...82: Lage(symbol: "cloud.rain.fill", text: L("Regen"))
        case 71...77, 85, 86: Lage(symbol: "cloud.snow.fill", text: L("Schnee"))
        case 95...99: Lage(symbol: "cloud.bolt.rain.fill", text: L("Gewitter"))
        default: Lage(symbol: "cloud.fill", text: L("Bewölkt"))
        }
    }
}

// MARK: - Zeit zu gehen

/// „Notify when time to leave“: Für Termine mit Ort die Fahrzeit (Apple Karten) holen und rechtzeitig melden:
/// Beginn − Fahrzeit − Puffer.
@MainActor
final class Losgehen {
    static let shared = Losgehen()
    var melden: ((CalendarService.Item, TimeInterval) -> Void)?

    private var fahrzeit: [String: (sekunden: TimeInterval, um: Date, art: String)] = [:]
    private var orte: [String: CLLocation] = [:]
    private var fragt: Set<String> = []
    private var gemeldet: Set<String> = []
    /// Gescheiterte Abfragen (Ort nicht gefunden, keine Route, kein Netz): erst nach 10 Minuten wieder. Vorher lief
    /// die Abfrage im Sekundentakt bis zu vier Stunden lang (Fehleranalyse 11.12.2026)
    private var fehlschlag: [String: Date] = [:]

    static func symbol(_ art: String) -> String {
        switch art { case "walk": "figure.walk"; case "transit": "tram.fill"; default: "car.fill" }
    }

    /// Aus dem Takt des Kalenders: prüft die Termine der nächsten Stunden
    func pruefen(_ termine: [CalendarService.Item]) {
        guard Pref.bool(Pref.enableCalendar), Pref.bool(Pref.leaveNotify) else { return }
        Standort.shared.anfordern()
        guard let hier = Standort.shared.ort else { return }
        let jetzt = Date(), art = Pref.string(Pref.leaveTransport)
        let puffer = Pref.double(Pref.leaveBuffer) * 60
        for t in termine where !t.allDay && t.start > jetzt && t.start.timeIntervalSince(jetzt) < 4 * 3600 && t.ort != nil {
            guard !gemeldet.contains(t.id) else { continue }
            if let f = fahrzeit[t.id], f.art == art, jetzt.timeIntervalSince(f.um) < 600 {
                if jetzt >= t.start.addingTimeInterval(-f.sekunden - puffer) {
                    gemeldet.insert(t.id)
                    melden?(t, f.sekunden)
                }
                continue
            }
            if let f = fehlschlag[t.id + art], jetzt.timeIntervalSince(f) < 600 { continue }
            holen(t, von: hier, art: art)
        }
    }

    private func holen(_ t: CalendarService.Item, von hier: CLLocation, art: String) {
        guard !fragt.contains(t.id) else { return }
        fragt.insert(t.id)
        Task {
            defer { fragt.remove(t.id) }
            guard let ziel = await ziel(t) else { fehlschlag[t.id + art] = Date(); return }
            let r = MKDirections.Request()
            r.source = MKMapItem(location: hier, address: nil)
            r.destination = MKMapItem(location: ziel, address: nil)
            r.transportType = art == "walk" ? .walking : art == "transit" ? .transit : .automobile
            r.departureDate = Date()
            guard let eta = try? await MKDirections(request: r).calculateETA() else { fehlschlag[t.id + art] = Date(); return }
            fehlschlag[t.id + art] = nil
            fahrzeit[t.id] = (eta.expectedTravelTime, Date(), art)
        }
    }

    private func ziel(_ t: CalendarService.Item) async -> CLLocation? {
        if let lat = t.lat, let lon = t.lon { return CLLocation(latitude: lat, longitude: lon) }
        guard let text = t.ort, !text.isEmpty else { return nil }
        if let o = orte[text] { return o }
        guard let anfrage = MKGeocodingRequest(addressString: text),
              let o = try? await anfrage.mapItems.first?.location else { return nil }
        orte[text] = o
        return o
    }
}
