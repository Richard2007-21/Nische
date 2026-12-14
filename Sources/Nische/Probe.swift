import AppKit
import CoreAudio
import SwiftUI

/// Probelauf: Zustände von außen auslösen, um Animationen aufzunehmen und zu messen, ohne die Maus zu bewegen.
/// Nur aktiv, wenn Nische mit `--probe` gestartet wurde. Befehle kommen als verteilte Mitteilung:
///
///     Nische --probe-send "hover open"      (mehrere Befehle mit Leerzeichen)
///
/// Befehle: hover, unhover, open, close, titel (Titelwechsel-Anzeige), vol:<0…1>, bri:<0…1>, vol:<wert>:limit, laden (Mitteilung), cover (anderes Cover), frei (Maus wieder an)
///
/// taste:<code>:<down|up> spielt eine Lautstärke- oder Helligkeitstaste (0 lauter, 1 leiser, 7 stumm, 2 heller,
/// 3 dunkler), als wäre sie gedrückt worden. Das geht ohne Bedienungshilfen, die nach jedem Neubau weg sind.
/// Die Maus bleibt dabei an.
@MainActor
enum Probe {
    static let name = Notification.Name("de.johann.nische.probe")
    /// Solange ein Probelauf steuert, hört die Notch nicht auf die Maus.
    static var active = false
    private static var coverTurn = 0

    static func listen(_ model: NotchModel, _ hud: HUDService) {
        DistributedNotificationCenter.default().addObserver(forName: name, object: nil, queue: .main) { n in
            let text = n.object as? String ?? ""
            MainActor.assumeIsolated { text.split(separator: " ").forEach { run(String($0), model, hud) } }
        }
    }

    /// Im Probelauf: Zeile mit Uhrzeit nach /tmp/nische-probe.log (zum Nachsehen, was der Musik-Dienst gemeldet hat)
    /// Geht auch ins Diagnoseprotokoll (wenn an), außer `privat` (Titel, diktierter Text, Chat-Namen)
    static func log(_ text: String, privat: Bool = false) { logAnywhere(text, privat: privat) }
    nonisolated static func logAnywhere(_ text: String, privat: Bool = false) {
        if !privat { Diagnose.notiz("ablauf", text) }
        guard logging else { return }
        let line = String(format: "%.3f %@\n", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 100_000), text)
        guard let h = FileHandle(forWritingAtPath: logPath) ?? { FileManager.default.createFile(atPath: logPath, contents: nil); return FileHandle(forWritingAtPath: logPath) }() else { return }
        h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
    }
    /// Auch im normalen Betrieb protokollieren: mit NISCHE_LOG=1 starten (zum Prüfen von Tasten, die der Probelauf nicht abgreift)
    nonisolated private static let logging = CommandLine.arguments.contains("--probe") || ProcessInfo.processInfo.environment["NISCHE_LOG"] != nil
    nonisolated private static let logPath = "/tmp/nische-probe.log"

    /// Setzt NotchController: Wischgeste nachstellen
    static var wischen: ((CGFloat, CGFloat) -> Void)?
    /// Ablage: Notch wie beim Ziehen unter das Zeigerbild legen (an) oder wieder ganz nach oben (aus)
    static var ziehEbene: ((Bool) -> Void)?

    static func send(_ text: String) {
        DistributedNotificationCenter.default().postNotificationName(name, object: text, userInfo: nil, deliverImmediately: true)
    }

    private static func run(_ cmd: String, _ model: NotchModel, _ hud: HUDService) {
        let p = cmd.split(separator: ":").map(String.init)
        if p[0] == "taste" {
            if p.count > 2, let code = Int(p[1]) { hud.key(code, down: p[2] == "down") }
            return
        }
        active = p[0] != "frei"
        switch p[0] {
        case "hover": model.setHovering(true)
        case "unhover": model.setHovering(false)
        case "open": model.setExpanded(true)
        case "timer": NischeTimer.shared.starten(p.count > 1 ? Double(p[1]) ?? 15 : 15)
        case "blaettern": model.blaettern(p.count > 1 ? Int(p[1]) ?? 1 : 1)
        case "close": model.setHovering(false); model.setExpanded(false)
        case "vol", "bri":
            let level = p.count > 1 ? Double(p[1]) ?? 0.5 : 0.5
            model.showHUD(HUDState(kind: p[0] == "vol" ? .volume : .brightness, level: level, muted: false),
                          atLimit: p.count > 2 && p[2] == "limit")
        case "laden":
            // „laden:<Prozent>“, Farbe wie die echte Meldung (Stromsparmodus gelb, wenig Akku rot)
            let level = p.count > 1 ? Int(p[1]) ?? 64 : 64
            model.showNotice(Notice(symbol: "bolt.fill", label: L("Laden"), tint: BatteryWatcher.farbe(level: level, sonst: NotchFarbe.iosGruen),
                                    trailing: .battery(level: level, charging: true)), duration: 3)
        case "titel": model.trackChanged()
        case "leer": model.media.probeLeeren()
        case "ausblenden":
            // Wie „… ausblenden/einblenden“ im Rechtsklick-Menü
            if let id = model.menuFunktion { model.ausblendenUmschalten(id) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { Probe.log("ausgeblendet=\(model.ausgeblendet.sorted()) gezeigt=\(model.shown)") }
        case "wisch":
            // „wisch:dx:dy“ in Punkten (dy > 0 = Rad nach oben, wie CGEvent)
            if p.count > 2, let x = Double(p[1]), let y = Double(p[2]) { wischen?(CGFloat(x), CGFloat(y)) }
        case "update":
            // „update:suchen“, „update:los“ (Über Nische)
            if p.count > 1, p[1] == "los" { NischeUpdate.shared.aktualisieren() } else { NischeUpdate.shared.suchen() }
        // Kalender ohne echten Termin: „termin:bald“, „termin:jetzt“, „termin:lang“, „termin:aus“
        case "termin":
            // „termin:oeffnen“: den nächsten echten Termin in der Kalender-App zeigen (wie ein Klick darauf)
            if p.count > 1, p[1] == "oeffnen" {
                if let e = model.calendar.today.first ?? model.calendar.tomorrow.first { CalendarService.oeffnen(e) }
                else { Probe.log("kalender: kein Termin zum Öffnen") }
                break
            }
            model.calendar.probe(p.count > 1 ? p[1] : "aus")
        case "download":
            // „download:stopp“ bricht den neuesten laufenden Download ab (wie der Stopp-Knopf)
            // „download:ordner:<Pfad>“ nimmt genau diesen Ordner (wie in den Einstellungen gewählt), „download:ordner“ wieder Downloads
            if p.count > 1, p[1] == "ordner" {
                DownloadWaechter.ordnerSetzen(p.count > 2 ? [URL(fileURLWithPath: p[2...].joined(separator: ":"))] : [])
                return
            }
            if let e = DownloadWaechter.shared.eintraege.first(where: { !$0.fertig }) { DownloadWaechter.shared.abbrechen(e.id) }
        case "funktion":
            // „funktion:timer“ wie die eigene Taste der Funktion
            if p.count > 1 { model.zeigeFunktion(p.dropFirst().joined(separator: ":")) }
        case "fokus":
            // „fokus:datei:<Pfad>:<Nr>“: die Nr-te Meldung aus einer ndjson-Datei von `log show` durch den echten
            // Auswerter schicken (prüft den ganzen Weg, nicht nur das Bild)
            if p.count > 3, p[1] == "datei" {
                let pfad = p[2..<(p.count - 1)].joined(separator: ":"), nr = Int(p[p.count - 1]) ?? 0
                let zeilen = ((try? String(contentsOfFile: pfad, encoding: .utf8)) ?? "").split(separator: "\n")
                let texte = zeilen.compactMap { z in
                    ((try? JSONSerialization.jsonObject(with: Data(z.utf8))) as? [String: Any])?["eventMessage"] as? String
                }
                if nr < texte.count { FokusWaechter.shared.probe(meldung: texte[nr]) } else { Probe.log("fokus: keine Meldung \(nr)") }
                break
            }
            // „fokus:an“ / „fokus:aus“: Meldung wie beim Umschalten (Nicht stören)
            let f = FokusWaechter.Fokus(name: L("Nicht stören"), kennung: "com.apple.donotdisturb.mode.default", symbol: "moon.fill",
                                         farbe: FokusWaechter.farbe("systemIndigoColor"))
            model.showNotice(FokusWaechter.meldung(f, an: p.count > 1 && p[1] == "an"), duration: 3)
        case "sperre":
            // „sperre:an“ / „sperre:aus“ wie Sperren und Entsperren (ohne den Bildschirm wirklich zu sperren)
            if p.count > 1, p[1] == "an" { Sperrbildschirm.shared.gesperrt() } else { Sperrbildschirm.shared.entsperrt() }
        case "jetztlaeuft":
            // „jetztlaeuft:<Bundle-ID>:<Titel>[:<Interpret>]“: Meldung wie aus „Jetzt läuft“ des Systems von dieser App
            // (prüft die Quelle „eigene App“); ohne Titel: nichts läuft
            if p.count > 1 {
                model.media.probeSystem(["bundleIdentifier": p[1], "title": p.count > 2 ? p[2].replacingOccurrences(of: "_", with: " ") : "",
                                         "artist": p.count > 3 ? p[3].replacingOccurrences(of: "_", with: " ") : L("Probe"), "playing": true, "duration": 200.0, "elapsedTime": 10.0])
                Probe.log("jetztlaeuft von \(p[1]): gezeigt=\(model.media.track.map { "\($0.title) (\($0.bundleID))" } ?? "nichts") quelle=\(Pref.string(Pref.mediaSource))")
            }
        case "klinke":
            // „klinke“: Meldung wie beim Einstecken von Kabelkopfhörern; dazu ins Protokoll, wie Nische die
            // Geräte einordnet (Kopfhörerbuchse, eingebauter Lautsprecher, die jetzige Ausgabe)
            let b = kAudioDeviceTransportTypeBuiltIn
            Probe.log("klinke buchse=\(AudioOutput.istKlinke(transport: b, uid: "BuiltInHeadphoneOutputDevice", quelle: 0x6864_706E, name: "Externe Kopfhörer")) nurName=\(AudioOutput.istKlinke(transport: b, uid: "", quelle: nil, name: "External Headphones")) lautsprecher=\(AudioOutput.istKlinke(transport: b, uid: "BuiltInSpeakerDevice", quelle: 0x6973_706B, name: "MacBook Pro-Lautsprecher")) jetzt=\(SystemVolume.defaultOutput().map { "\(AudioOutput.name($0)) klinke=\(AudioOutput.istKlinke($0)) symbol=\(AudioOutput.symbol(for: $0))" } ?? "–")")
            model.showNotice(KopfhoererWaechter.kabel(symbol: p.count > 1 ? p[1] : "headphones"), duration: 6)
        case "geraet":
            // „geraet:<Name>“: Symbol, das Nische für dieses Gerät wählt, ins Protokoll; dazu die Meldung
            // wie beim Verbinden (ohne Akku). „geraet“ allein: alle bekannten gekoppelten Geräte.
            if p.count > 1 {
                // Leerzeichen trennen Befehle, darum steht im Namen „_“ dafür
                let name = p[1...].joined(separator: ":").replacingOccurrences(of: "_", with: " ")
                Probe.log("geraet \(name): symbol=\(GeraeteKatalog.symbol(name: name) ?? "–") kennung=\(GeraeteKatalog.info(name)?.produkt ?? "–") typ=\(GeraeteKatalog.info(name)?.typ ?? "–")")
                model.showNotice(KopfhoererWaechter.meldung(name: name, akku: nil, schwach: false), duration: 6)
            }
        case "kopfhoerer":
            // „kopfhoerer“ oder „kopfhoerer:schwach“: Meldung mit dem echten Akku der verbundenen Kopfhörer
            KopfhoererAkku.lesen(name: "") { akku in
                model.showNotice(KopfhoererWaechter.meldung(name: "AirPods Pro", akku: akku, schwach: p.count > 1 && p[1] == "schwach"), duration: 6)
            }
        // Ablage: „ablage:dazu:<Pfad|Link>“, „ablage:oeffnen“, „ablage:ziehen:an|aus“, „ablage:leeren“,
        // „ablage:waehlen:<n>“, „ablage:stand“ (Objekte, Aktionen und Reihenfolge der Seiten ins Protokoll)
        case "ablage":
            let a = Ablage.shared
            let rest = p.count > 2 ? p.dropFirst(2).joined(separator: ":") : ""
            switch p.count > 1 ? p[1] : "stand" {
            case "dazu":
                if let u = URL(string: rest), ["http", "https"].contains(u.scheme ?? "") { a.hinzufuegen([.link(u)]) }
                else { a.hinzufuegen([.datei(URL(fileURLWithPath: rest))]) }
            case "oeffnen": model.ablageOeffnen()
            case "ziehen": a.ziehen = rest != "aus"; ziehEbene?(rest != "aus")
            case "leeren": a.leeren()
            case "waehlen": if let n = Int(rest), a.objekte.indices.contains(n) { a.auswaehlen(a.objekte[n].id) }
            default:
                Probe.log("ablage stand objekte=\(a.objekte.map(\.name)) auswahl=\(a.auswahl.count) aktionen=\(a.sichtbareAktionen.map(\.titel)) seiten=\(model.seiten) paar=\(model.paar.map { "\($0.links)|\($0.rechts)" } ?? "–") aktuell=\(model.aktuelleSeite) form=\(model.shown)")
            }
        // Chat öffnen wie mit einem Klick auf die Zeile in der KI-Ansicht („ki:oeffnen:<Chat-ID>“)
        case "ki":
            if p.count > 2, p[1] == "oeffnen" { model.agents.open(p.dropFirst(2).joined(separator: ":")) }
        // Knopf eines Plugins drücken („plugin:knopf:<Plugin>:<Knopf>“) oder den Stand ins Protokoll („plugin:stand“)
        case "plugin":
            let host = PluginHost.shared
            if p.count > 3, p[1] == "knopf" { host.knopf(p[2], PluginButton(id: p[3])) }
            else if p.count > 2, p[1] == "an" || p[1] == "aus" || p[1] == "weg", let e = host.plugins.first(where: { $0.id == p[2] }) {
                if p[1] == "weg" { host.entfernen(e) } else { host.setze(e, an: p[1] == "an") }
            }
            else {
                Probe.log("plugin stand geladen=\(host.plugins.map { "\($0.id)\(host.istAn($0) ? "+" : "-")\($0.fehler.map { " FEHLER \($0)" } ?? "")" }) zeigt=\(host.gezeigt?.id ?? "–") aktiv=\(host.aktivitaeten.keys.sorted()) zeile=\(host.peek?.text ?? "–") form=\(model.shown)")
            }
        // Punkte der KI-Anzeige von Hand in einen Stand setzen (hält nur bis zum nächsten Lesen der Chats, etwa 3 s)
        case "punkte":
            let namen: [String: Stand] = ["ruhe": .ruhe, "fertig": .fertig, "denkt": .denkt, "werkzeug": .werkzeug,
                                          "limit": .limit, "fehler": .fehler, "wartet": .wartet]
            if p.count > 1, let st = namen[p[1]] { model.agents.punkte.setze(st) }
        // Einstellungen auf einer Seite öffnen („einstellungen:dictation“) oder schließen („einstellungen:zu“)
        case "einstellungen":
            if p.count > 1, let pane = SettingsPane(rawValue: p[1]) {
                SettingsNavigation.shared.pane = pane
                AppDelegate.shared?.openSettings()
            } else {
                NSApp.windows.first { $0.title == "Nische" }?.close()
            }
        // Diktat ohne Tasten: „diktat:an“ / „diktat:los“ wie Drücken und Loslassen des Kürzels (echtes Mikrofon),
        // „diktat:datei:<Pfad>“ setzt eine Tondatei um, „diktat:bild:aufnahme|erkennt|ruhe“ zeigt nur die Anzeige
        case "diktat":
            Diktat.shared.nurProtokoll = true
            switch p.count > 1 ? p[1] : "" {
            case "an": Diktat.shared.gedrueckt()
            case "los": Diktat.shared.losgelassen()
            case "ende": Diktat.shared.beenden()
            case "abbruch": Diktat.shared.abbrechen()
            case "datei": Diktat.shared.probe(datei: URL(fileURLWithPath: p.dropFirst(2).joined(separator: ":")))
            case "bild":
                let z = p.count > 2 ? p[2] : "ruhe"
                Diktat.shared.probe(zustand: z == "aufnahme" ? .aufnahme : z == "erkennt" ? .erkennt : .ruhe,
                                    pegel: [0.15, 0.4, 0.75, 0.5, 0.95, 0.6, 0.3, 0.7, 0.2])
            // „diktat:eigen:<Link>“: eigenes Modell laden wie über das Feld in den Einstellungen
            case "eigen":
                Probe.log("diktat eigen: \(DiktatModelle.shared.eigenesLaden(p.dropFirst(2).joined(separator: ":")) ?? "lädt")")
            case "laden", "waehlen", "loeschen", "stopp":
                let ms = DiktatModelle.shared
                guard p.count > 2, let m = ms.alle.first(where: { $0.id == p[2] }) else { Probe.log("diktat: Modell unbekannt, es gibt \(ms.alle.map { "\($0.id) (\($0.groesseText))" })"); break }
                if p[1] == "laden" { ms.laden(m) } else if p[1] == "waehlen" { ms.waehlen(m) } else if p[1] == "stopp" { ms.abbrechen(m) } else { ms.loeschen(m) }
            case "modelle":
                let ms = DiktatModelle.shared
                Probe.log("diktat modelle da=\(ms.alle.filter(ms.istDa).map(\.id)) laedt=\(ms.fortschritt.mapValues { Int($0 * 100) }) fehler=\(ms.fehler) gewaehlt=\(ms.gewaehlt?.id ?? "–")")
            case "ausgabe": Diktat.shared.ausgeben(p.dropFirst(2).joined(separator: ":"))
            case "seite":
                // Einstellungsseite in voller Länge als Bild sichern (zum Prüfen ohne Rollen)
                let v = NSHostingView(rootView: DiktatPane().frame(width: 440, height: 2200).background(Color(white: 0.16))
                    .environment(\.colorScheme, .dark))
                v.frame = NSRect(x: 0, y: 0, width: 440, height: 2200)
                v.appearance = NSAppearance(named: .darkAqua)
                let w = NSWindow(contentRect: v.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                w.contentView = v
                v.layoutSubtreeIfNeeded()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    if let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                        v.cacheDisplay(in: v.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: p.dropFirst(2).joined(separator: ":")))
                    }
                    _ = w
                }
            case "stand":
                Probe.log("diktat stand=\(Diktat.shared.zustand) mikrofon=\(DiktatAufnahme.erlaubt.rawValue) modell=\(DiktatModelle.shared.gewaehlt?.id ?? "–") katalog=\(DiktatModelle.shared.alle.count)")
            default: break
            }
        // Steuerung wie die Knöpfe im Player (geht an die gewählte Quelle) und Stand ins Protokoll
        case "spiel": model.media.togglePlayPause()
        case "weiter": model.media.next()
        case "stand":
            let t = model.media.track
            Probe.log("stand titel=\(t?.title ?? "–") app=\(t?.bundleID ?? "–") playing=\(t?.playing ?? false) pos=\(Int(t?.elapsed(at: Date()) ?? -1)) dauer=\(Int(t?.duration ?? -1)) cover=\(model.media.artwork != nil) stern=\(model.media.favorite.map { "\($0)" } ?? "–")", privat: true)
        case "cover":
            // „cover:<Pfad>“: dieses Bild als Cover (prüft auch die beiden Farben für „Verlauf“)
            if p.count > 1, let bild = NSImage(contentsOfFile: p[1...].joined(separator: ":")) {
                model.media.probeArtwork(bild)
                func rgb(_ c: Color) -> String {
                    NSColor(c).usingColorSpace(.deviceRGB).map { String(format: "%.2f/%.2f/%.2f", $0.redComponent, $0.greenComponent, $0.blueComponent) } ?? "–"
                }
                Probe.log("cover farbig=\(rgb(model.media.artworkColor)) verlauf=\(model.media.artworkVerlauf.map(rgb).joined(separator: " → "))")
                break
            }
            // Einfarbiges Testbild, jedes Mal eine andere Farbe
            coverTurn += 1
            let img = NSImage(size: NSSize(width: 200, height: 200), flipped: false) { r in
                NSColor(hue: CGFloat(coverTurn % 5) / 5, saturation: 0.7, brightness: 0.9, alpha: 1).setFill()
                r.fill()
                NSColor.white.setFill()
                NSBezierPath(ovalIn: r.insetBy(dx: 60, dy: 60).offsetBy(dx: -30, dy: 20)).fill()
                return true
            }
            model.media.probeArtwork(img)
        default: break
        }
    }
}
