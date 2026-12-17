import AppKit
import UniformTypeIdentifiers

/// Ausführlicher Selbsttest der Ablage ohne Fenster (Richard 16.12.2026: „sehr ausführlich testen“).
/// `NISCHE_ABLAGE_ORDNER=<leer> NISCHE_DOWNLOADS=<leer> Nische --ablage-dateitest <Testordner>`
/// Fasst nur die Testordner an, nimmt eine eigene Zwischenablage und eigene Einstellungen (nie die der App).
/// Ein Test legt eine Testdatei kurz in den Papierkorb und holt sie mit Widerrufen zurück.
@MainActor
enum AblageSelbsttest {
    private static var fehler = 0
    private static var zahl = 0
    private static let fm = FileManager.default
    private static var d: URL!

    private static func pruefe(_ ok: Bool, _ was: String) {
        zahl += 1
        AblageTest.ausgabe((ok ? "OK     " : "FEHLER ") + was)
        if !ok { fehler += 1 }
    }
    private static func abschnitt(_ t: String) { AblageTest.ausgabe("\n== \(t)") }
    private static func da(_ u: URL) -> Bool { fm.fileExists(atPath: u.path) }
    private static func datei(_ name: String, _ inhalt: String = "x", in ordner: URL? = nil) -> URL {
        let u = (ordner ?? d).appendingPathComponent(name)
        try? fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? inhalt.write(to: u, atomically: true, encoding: .utf8)
        return u
    }
    private static func setze(_ k: String, _ v: Any?) {
        if let v { UserDefaults.standard.set(v, forKey: k) } else { UserDefaults.standard.removeObject(forKey: k) }
    }
    /// Run-Loop laufen lassen, bis `fertig` stimmt (für Rückrufe von macOS)
    private static func warte(_ s: Double = 3, bis fertig: () -> Bool) {
        let ende = Date().addingTimeInterval(s)
        while !fertig() && Date() < ende { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    }
    private static func neu() {
        let a = Ablage.shared
        a.setzeObjekte([])
        a.auswahl = []
        a.offenerStapel = nil
        a.auswahlAnker = nil; a.auswahlFokus = nil
        a.rueckgaengigListe = []; a.wiederholenListe = []
        a.rausGezogen = nil; a.rausMit = []
    }
    private static func taste(_ code: Int64, _ z: String = "", befehl: Bool = false, umschalt: Bool = false, wahl: Bool = false,
                              wiederholt: Bool = false, geschlossen: UnsafeMutablePointer<Bool>? = nil) -> Bool {
        Ablage.shared.taste(code: code, zeichen: z, befehl: befehl, umschalt: umschalt, wahl: wahl, wiederholt: wiederholt,
                            schliessen: { geschlossen?.pointee = true })
    }
    private static func namen() -> [String] { Ablage.shared.objekte.map(\.url.lastPathComponent) }

    static func laufen(_ ordner: String) {
        let env = ProcessInfo.processInfo.environment
        guard env["NISCHE_ABLAGE_ORDNER"] != nil, env["NISCHE_DOWNLOADS"] != nil else {
            AblageTest.ausgabe("Nur mit NISCHE_ABLAGE_ORDNER und NISCHE_DOWNLOADS (Testordner)")
            exit(2)
        }
        d = URL(fileURLWithPath: ordner)
        // Reste eines früheren Laufs: nur in den eigenen Testordnern
        for u in [d!, Ablage.ordner, Ablage.downloads!] {
            for k in (try? fm.contentsOfDirectory(at: u, includingPropertiesForKeys: nil)) ?? [] {
                try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: k.path)
                try? fm.removeItem(at: k)
            }
        }
        let a = Ablage.shared
        Ablage.test = true
        let pb = NSPasteboard(name: NSPasteboard.Name("de.johann.nische.selbsttest"))
        Ablage.zwischenablage = pb
        for k in [Pref.ablageFinder, Pref.ablageStapel, Pref.ablageNachVerwenden, Pref.ablageAutoEntfernen, Pref.ablageWebBilder] { setze(k, nil) }
        setze(Pref.ablageStapel, 0.0)
        setze(Pref.ablageNachVerwenden, "behalten")
        setze(Pref.ablageWebBilder, true)

        // MARK: Original
        abschnitt("Original: verschieben und zurücklegen")
        neu(); setze(Pref.ablageFinder, "original")
        let f1 = datei("eins.txt", "1")
        a.hinzufuegen([.datei(f1)], ausFinder: true)
        pruefe(!da(f1), "Datei ist im Finder weg")
        pruefe(a.objekte.count == 1 && a.objekte[0].url.path.contains("/Originale/") && da(a.objekte[0].url), "liegt im Ordner Originale")
        pruefe(a.objekte.first?.verschoben == true && a.objekte.first?.original == f1.standardizedFileURL, "merkt sich den alten Ort")
        a.entfernen(a.objekte[0].id)
        pruefe(da(f1) && a.objekte.isEmpty, "Entfernen legt sie zurück")
        pruefe((try? String(contentsOf: f1, encoding: .utf8)) == "1", "Inhalt unverändert")

        // Zurück an einen Ort, an dem inzwischen eine gleichnamige Datei liegt
        a.hinzufuegen([.datei(f1)], ausFinder: true)
        let platz = datei("eins.txt", "neu")
        a.leeren()
        pruefe(da(platz) && (try? String(contentsOf: platz, encoding: .utf8)) == "neu", "fremde gleichnamige Datei bleibt unberührt")
        let zwei = d.appendingPathComponent("eins 2.txt")
        pruefe(da(zwei) && (try? String(contentsOf: zwei, encoding: .utf8)) == "1", "zurückgelegt als „eins 2.txt“")
        try? fm.removeItem(at: zwei)

        // Alter Ordner gelöscht: in die Downloads (im Test umgelenkt)
        let unter = datei("weg/drei.txt", "3")
        a.hinzufuegen([.datei(unter)], ausFinder: true)
        try? fm.removeItem(at: d.appendingPathComponent("weg"))
        a.leeren()
        let downloads = Ablage.downloads!
        pruefe(da(downloads.appendingPathComponent("drei.txt")), "Ordner weg → Datei landet in den Downloads")

        // Ordner als Original
        let ord = d.appendingPathComponent("Ordner A")
        _ = datei("Ordner A/innen.txt", "i")
        a.hinzufuegen([.datei(ord)], ausFinder: true)
        pruefe(!da(ord) && a.objekte.count == 1 && da(a.objekte[0].url.appendingPathComponent("innen.txt")), "Ordner wird mit Inhalt verschoben")
        a.leeren()
        pruefe(da(ord.appendingPathComponent("innen.txt")), "Ordner kommt mit Inhalt zurück")

        // Schreibgeschützt: nicht verschieben, nur merken
        let schutz = d.appendingPathComponent("schutz")
        let fs = datei("schutz/fest.txt")
        try? fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: schutz.path)
        a.hinzufuegen([.datei(fs)], ausFinder: true)
        pruefe(da(fs) && a.objekte.first?.url == fs && a.objekte.first?.verschoben == nil, "schreibgeschützt: bleibt liegen, nur Verweis")
        a.leeren()
        pruefe(da(fs), "Verweis entfernen löscht nichts")
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: schutz.path)

        // Nicht aus dem Finder (Erweiterung, Bildschirmfoto): nie verschieben
        let erg = datei("ergebnis.txt")
        a.hinzufuegen([.datei(erg)])
        pruefe(da(erg) && a.objekte.first?.url == erg, "ohne ausFinder: nur Verweis")
        a.leeren()
        pruefe(da(erg), "Verweis entfernen löscht nichts")

        // Datei, die es nicht gibt
        a.hinzufuegen([.datei(d.appendingPathComponent("gibtsnicht.txt"))], ausFinder: true)
        pruefe(a.objekte.isEmpty, "fehlende Datei wird nicht aufgenommen")

        // Aus einem temporären Ordner (Mail-Anhang, Vorschaubild): nie verschieben
        let tmpOrd = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("nische-selbsttest-\(UUID().uuidString)")
        let tmpDatei = datei("anhang.txt", "A", in: tmpOrd)
        neu()
        a.hinzufuegen([.datei(tmpDatei)], ausFinder: true)
        pruefe(da(tmpDatei) && a.objekte.count == 1 && Ablage.imEigenenOrdner(a.objekte[0].url) && a.objekte[0].verschoben == nil,
               "aus einem temporären Ordner: kopiert statt verschoben")
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        pruefe(Ablage.nurKopieren(URL(fileURLWithPath: home + "/Library/Containers/com.apple.mail/Data/x.pdf")), "Mail-Anhang: nur kopieren")
        pruefe(!Ablage.nurKopieren(URL(fileURLWithPath: home + "/Library/Mobile Documents/com~apple~CloudDocs/x.pdf")), "iCloud Drive: verschieben erlaubt")
        pruefe(!Ablage.nurKopieren(URL(fileURLWithPath: home + "/Desktop/x.pdf")), "Schreibtisch: verschieben erlaubt")
        a.leeren()
        try? fm.removeItem(at: tmpOrd)

        // Eigener Platz je Original: gleicher Name zweimal, Widerrufen erwischt nie das falsche
        neu()
        let ga = datei("A/x.txt", "A"), gb = datei("B/x.txt", "B")
        a.hinzufuegen([.datei(ga)], ausFinder: true)
        a.herausnehmen([a.objekte[0].id])
        a.hinzufuegen([.datei(gb)], ausFinder: true)
        a.widerrufen()
        a.widerrufen()
        pruefe(a.objekte.count == 1 && (try? String(contentsOf: a.objekte[0].url, encoding: .utf8)) == "A" && da(gb),
               "zwei Originale mit gleichem Namen: Widerrufen holt das richtige, das andere bleibt an seinem Ort")
        a.leeren()
        pruefe((try? String(contentsOf: ga, encoding: .utf8)) == "A" && (try? String(contentsOf: gb, encoding: .utf8)) == "B", "beide an ihrem richtigen Ort")
        // Wieder abgelegt aus Originale (⌘C, ⌘V): bleibt Original mit Herkunft
        a.hinzufuegen([.datei(ga)], ausFinder: true)
        let inOrig = a.objekte[0].url
        a.setzeObjekte([])
        a.hinzufuegen([.datei(inOrig)], ausFinder: true)
        pruefe(a.objekte.first?.verschoben == true && a.objekte.first?.original == ga.standardizedFileURL, "aus Originale wieder abgelegt: Herkunft bleibt")
        a.leeren()
        pruefe(da(ga), "und kommt beim Entfernen heim")

        // MARK: Kopie
        abschnitt("Kopie")
        neu(); setze(Pref.ablageFinder, "kopie")
        let f2 = datei("zwei.txt", "2")
        a.hinzufuegen([.datei(f2)], ausFinder: true)
        pruefe(da(f2), "Original bleibt")
        pruefe(a.objekte.count == 1 && a.objekte[0].url != f2 && da(a.objekte[0].url) && Ablage.imEigenenOrdner(a.objekte[0].url), "Kopie im eigenen Ordner")
        a.hinzufuegen([.datei(f2)], ausFinder: true)
        pruefe(a.objekte.count == 1, "dieselbe Datei nicht zweimal kopiert")
        let kopie = a.objekte[0].url
        a.leeren()
        pruefe(da(f2) && da(kopie), "Entfernen: Original bleibt, Kopie liegt noch (räumt später auf)")
        a.hinzufuegen([.datei(ord)], ausFinder: true)
        pruefe(da(ord) && a.objekte.count == 1 && da(a.objekte[0].url.appendingPathComponent("innen.txt")), "Ordner wird mit Inhalt kopiert")
        a.leeren()

        // MARK: Aufräumen
        abschnitt("Aufräumen des eigenen Ordners")
        neu(); setze(Pref.ablageFinder, "original")
        let behalten = datei("behalten.txt")
        a.hinzufuegen([.datei(behalten)], ausFinder: true)
        let verwaistesOriginal = Ablage.originale.appendingPathComponent("verwaist.txt")
        try? "v".write(to: verwaistesOriginal, atomically: true, encoding: .utf8)
        setze(Pref.ablageFinder, "kopie")
        a.hinzufuegen([.datei(f2)], ausFinder: true)
        let gebrauchteKopie = a.objekte.last!.url
        a.aufraeumen(sofort: true)
        pruefe(!da(kopie), "verwaiste Kopie gelöscht")
        pruefe(da(gebrauchteKopie), "gebrauchte Kopie bleibt")
        pruefe(da(a.objekte[0].url), "Original in der Ablage bleibt")
        pruefe(da(verwaistesOriginal), "verwaistes Original wird NIE gelöscht")
        let spaeter = datei("spaeter.txt", in: Ablage.eigene)
        a.aufraeumen(sofort: false)
        pruefe(da(spaeter), "nicht sofort: erst nach 30 Minuten")
        try? fm.removeItem(at: verwaistesOriginal)
        a.leeren()
        pruefe(da(behalten), "Original nach dem Leeren zurück")

        // MARK: Stapel
        abschnitt("Stapel")
        neu(); setze(Pref.ablageFinder, "kopie")
        let s1 = datei("s1.txt"), s2 = datei("s2.txt"), s3 = datei("s3.txt"), s4 = datei("s4.txt")
        setze(Pref.ablageStapel, 0.0)
        a.hinzufuegen([.datei(s1), .datei(s2)], ausFinder: true)
        pruefe(a.einheiten().count == 2, "Nie: kein Stapel")
        neu(); setze(Pref.ablageStapel, 3.0)
        a.hinzufuegen([.datei(s1), .datei(s2)], ausFinder: true)
        pruefe(a.einheiten().count == 2, "ab 3: zwei Dateien bleiben einzeln")
        neu()
        a.hinzufuegen([.datei(s1), .datei(s2), .datei(s3)], ausFinder: true)
        pruefe(a.einheiten().count == 1 && a.einheiten()[0].objekte.count == 3, "ab 3: drei Dateien ein Stapel")
        setze(Pref.ablageStapel, 2.0)
        a.hinzufuegen([.datei(s4)], ausFinder: true)
        pruefe(a.einheiten().count == 2, "einzelne Datei danach steht neben dem Stapel")
        let st = a.einheiten()[0].id
        setze(Pref.ablageStapel, 0.0)
        pruefe(a.einheiten().count == 4, "Einstellung „Nie“: vorhandene Stapel einzeln angezeigt")
        setze(Pref.ablageStapel, 2.0)
        a.stapelOeffnen(st)
        pruefe(a.einheiten().count == 3 && a.einheiten().allSatisfy { $0.objekte.count == 1 }, "geöffneter Stapel zeigt nur seine Objekte")
        a.stapelVerlassen()
        pruefe(a.offenerStapel == nil && a.auswahl.count == 3, "Verlassen wählt den Stapel aus")
        a.aufloesen(st)
        pruefe(a.einheiten().count == 4, "Auflösen: alles einzeln")
        a.widerrufen()
        pruefe(a.einheiten().count == 2, "Widerrufen: Stapel wieder da")
        // Bis auf einen entfernt: kein Stapel mehr
        let glieder = a.mitglieder(st)
        a.stapelOeffnen(st)
        a.herausnehmen(Set(glieder.dropFirst().map(\.id)))
        pruefe(a.einheiten().count == 2 && a.einheiten().allSatisfy { $0.objekte.count == 1 }, "Stapel mit einem Objekt wird zur Einzelkachel")
        a.herausnehmen([glieder[0].id])
        pruefe(a.offenerStapel == nil, "offener Stapel ohne Objekte schließt sich")
        neu()
        a.hinzufuegen([.datei(s1), .datei(s2)], ausFinder: true)
        let st2 = a.einheiten()[0].id
        a.entfernen(st2)
        pruefe(a.objekte.isEmpty, "Entfernen des Stapels nimmt alle heraus")

        // MARK: Auswahl
        abschnitt("Auswahl mit der Maus")
        neu(); setze(Pref.ablageStapel, 2.0)
        a.hinzufuegen([.datei(s1)], ausFinder: true)
        a.hinzufuegen([.datei(s2)], ausFinder: true)
        a.hinzufuegen([.datei(s3), .datei(s4)], ausFinder: true)
        a.hinzufuegen([.link(URL(string: "https://example.com")!)])
        var e = a.einheiten()
        pruefe(e.count == 4, "vier Einheiten (2 einzeln, 1 Stapel, 1 Link)")
        a.klickAuf(e[0].id, [])
        pruefe(a.auswahl == [e[0].id], "Klick wählt nur dieses")
        a.klickAuf(e[1].id, [])
        pruefe(a.auswahl == [e[1].id], "zweiter Klick: nur das neue gewählt")
        a.klickAuf(e[3].id, .command)
        pruefe(a.auswahl == [e[1].id, e[3].id], "⌘-Klick nimmt dazu")
        a.klickAuf(e[3].id, .command)
        pruefe(a.auswahl == [e[1].id], "⌘-Klick nochmal nimmt heraus")
        a.klickAuf(e[0].id, [])
        a.klickAuf(e[2].id, .shift)
        pruefe(a.auswahl.count == 4 && a.auswahl.isSuperset(of: Set(e[2].objekte.map(\.id))), "⇧-Klick wählt den Bereich (mit Stapel)")
        a.klickAuf(e[2].id, [])
        pruefe(a.auswahl == Set(e[2].objekte.map(\.id)), "Klick auf Stapel wählt alle seine Objekte")

        abschnitt("Herausziehen")
        // Über der Notch: x < 0 (nur im Test)
        a.istUeberNotch = { $0.x < 0 }
        let draussen = NSPoint(x: 500, y: 500), drinnen = NSPoint(x: -5, y: 0)
        a.klickAuf(e[0].id, [])
        var gezogen = a.ziehBeginn(e[1].id)
        pruefe(gezogen.map(\.id) == [e[1].id] && a.auswahl == [e[1].id] && a.rausMit.isEmpty, "nicht gewählte Kachel: nur sie, Auswahl springt zu ihr")
        a.rausEnde(Set(gezogen.map(\.id)), punkt: drinnen, ergebnis: [])
        a.klickAuf(e[0].id, []); a.klickAuf(e[2].id, .command)
        gezogen = a.ziehBeginn(e[0].id)
        pruefe(gezogen.count == 3 && a.rausMit.count == 2, "gewählte Kachel: ganze Auswahl kommt mit")
        setze(Pref.ablageNachVerwenden, "behalten")
        a.rausEnde(Set(gezogen.map(\.id)), punkt: draussen, ergebnis: .copy)
        pruefe(a.objekte.count == 5 && a.rausMit.isEmpty, "Behalten: nichts entfernt")
        setze(Pref.ablageNachVerwenden, "rausziehen")
        a.rausEnde(Set(gezogen.map(\.id)), punkt: drinnen, ergebnis: .copy)
        pruefe(a.objekte.count == 5, "über der Notch losgelassen: nichts entfernt")
        a.rausEnde(Set(gezogen.map(\.id)), punkt: draussen, ergebnis: [])
        pruefe(a.objekte.count == 5, "Ablegen abgelehnt oder abgebrochen: nichts entfernt")
        a.rausEnde(Set(gezogen.map(\.id)), punkt: draussen, ergebnis: .copy)
        pruefe(a.objekte.count == 2, "Nach Herausziehen entfernen: alle drei gezogenen weg")
        let vorViele = a.objekte.count
        a.rausEnde(Set(gezogen.map(\.id)), punkt: draussen, ergebnis: .copy)
        pruefe(a.objekte.count == vorViele, "spätes zweites Ende ändert nichts mehr")

        // Viele auf einmal: alle gezogen, alle entfernt (keine Grenze bei 30)
        neu(); setze(Pref.ablageStapel, 0.0)
        a.hinzufuegen((1...40).map { .link(URL(string: "https://example.com/\($0)")!) })
        _ = taste(0, "a", befehl: true)
        gezogen = a.ziehBeginn(a.objekte[0].id)
        pruefe(gezogen.count == 40, "40 gewählt: alle 40 werden gezogen")
        a.rausEnde(Set(gezogen.map(\.id)), punkt: draussen, ergebnis: .copy)
        pruefe(a.objekte.isEmpty, "und alle 40 verlassen die Ablage")
        setze(Pref.ablageStapel, 2.0)

        // Original herausgezogen: Finder verschiebt (Datei weg) gegenüber App liest (Datei bleibt)
        neu(); setze(Pref.ablageFinder, "original"); setze(Pref.ablageNachVerwenden, "rausziehen")
        let o1 = datei("raus1.txt"), o2 = datei("raus2.txt")
        a.hinzufuegen([.datei(o1)], ausFinder: true)
        a.hinzufuegen([.datei(o2)], ausFinder: true)
        let ziel = d.appendingPathComponent("Ziel")
        try? fm.removeItem(at: ziel); try? fm.createDirectory(at: ziel, withIntermediateDirectories: true)
        let x1 = a.objekte[0]
        try? fm.moveItem(at: x1.url, to: ziel.appendingPathComponent("raus1.txt"))
        a.rausEnde([x1.id], punkt: draussen, ergebnis: .move)
        pruefe(da(ziel.appendingPathComponent("raus1.txt")) && !da(o1) && a.objekte.count == 1, "vom Finder verschoben: liegt am Ziel, nicht zurückgelegt")
        let x2 = a.objekte[0]
        a.rausEnde([x2.id], punkt: draussen, ergebnis: .copy)
        pruefe(a.objekte.isEmpty && da(x2.url) && !da(o2), "App hat nur kopiert: aus der Ablage, Datei bleibt erst noch liegen")
        warte(3) { da(o2) }
        pruefe(da(o2) && !da(x2.url), "kurz danach zurück an ihrem Ort")
        setze(Pref.ablageNachVerwenden, "behalten")
        a.hinzufuegen([.datei(o2)], ausFinder: true)
        try? fm.moveItem(at: a.objekte[0].url, to: ziel.appendingPathComponent("raus2.txt"))
        a.rausEnde([a.objekte[0].id], punkt: draussen, ergebnis: .move)
        pruefe(a.objekte.isEmpty, "Behalten, aber Finder hat verschoben: Kachel ohne Datei verschwindet")

        abschnitt("Originale retten und schwierige Orte")
        neu(); setze(Pref.ablageFinder, "original")
        let r1 = datei("retten/r1.txt", "R")
        a.hinzufuegen([.datei(r1)], ausFinder: true)
        // Absturz simuliert: Objekt weg, Datei noch in Originale
        a.setzeObjekte([])
        a.originaleRetten()
        pruefe(da(r1) && (try? fm.contentsOfDirectory(atPath: Ablage.originale.path))?.filter { $0 != ".DS_Store" }.isEmpty == true, "verwaistes Original kehrt beim Start an seinen Ort zurück")
        // Alter Ordner schreibgeschützt: Ersatz Downloads
        let rs = datei("nurlesen/rs.txt")
        a.hinzufuegen([.datei(rs)], ausFinder: true)
        try? fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: d.appendingPathComponent("nurlesen").path)
        a.leeren()
        pruefe(da(downloads.appendingPathComponent("rs.txt")) && a.objekte.isEmpty, "alter Ordner schreibgeschützt: in die Downloads")
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: d.appendingPathComponent("nurlesen").path)
        // Neue Datei am selben Ort mit gleichem Namen, während das Original in der Ablage liegt
        let gl = datei("gleich.txt", "alt")
        a.hinzufuegen([.datei(gl)], ausFinder: true)
        _ = datei("gleich.txt", "neu")
        a.hinzufuegen([.datei(gl)], ausFinder: true)
        pruefe(a.objekte.count == 2, "neue gleichnamige Datei am alten Ort wird angenommen")
        a.leeren()
        pruefe(da(gl) && da(d.appendingPathComponent("gleich 2.txt")), "beide kommen zurück, keine überschrieben")

        abschnitt("Erweiterungen und Zwischenablage beim Aufräumen")
        neu(); setze(Pref.ablageFinder, "kopie")
        let plug = Ablage.ordner.appendingPathComponent("de.test.downloader")
        let video = datei("video.mp4", "v", in: plug)
        a.hinzufuegen([.datei(video)])
        let teil = datei("laeuft.part", "p", in: plug)
        a.aufraeumen(sofort: true)
        pruefe(da(video) && da(teil), "Ordner einer Erweiterung wird nie aufgeräumt")
        a.hinzufuegen([.text("bleibt in der Zwischenablage")])
        let txt = a.objekte.last!.url
        a.klickAuf(a.objekte.last!.id, [])
        _ = taste(7, "x", befehl: true)
        a.aufraeumen(sofort: true)
        pruefe(da(txt), "ausgeschnittener Text bleibt, solange er in der Zwischenablage ist")
        pb.clearContents()
        a.aufraeumen(sofort: true)
        pruefe(!da(txt), "danach wird er aufgeräumt")

        abschnitt("Aktionen, die nicht gehen")
        neu(); setze(Pref.ablageFinder, "original"); setze(Pref.ablageNachVerwenden, "aktion")
        let ng = datei("nichtgehen.txt")
        a.hinzufuegen([.datei(ng)], ausFinder: true)
        a.ausfuehren(AblageAktion(art: .app, pfad: "/Applications/GibtEsNicht.app"), [.datei(a.objekte[0].url)])
        pruefe(a.objekte.count == 1, "App fehlt: bleibt in der Ablage")
        a.ausfuehren(AblageAktion(art: .teilen), [.datei(a.objekte[0].url)])
        pruefe(a.objekte.count == 1, "Teilen ohne Auswahlfenster: bleibt in der Ablage")
        a.leeren()

        abschnitt("Ablegen im geöffneten Stapel")
        neu(); setze(Pref.ablageFinder, "kopie"); setze(Pref.ablageStapel, 2.0)
        a.hinzufuegen([.datei(s1), .datei(s2)], ausFinder: true)
        let offen = a.einheiten()[0].id
        a.stapelOeffnen(offen)
        a.hinzufuegen([.datei(s3)], ausFinder: true)
        pruefe(a.einheiten().count == 3 && a.mitglieder(offen).count == 3, "landet im offenen Stapel und ist zu sehen")
        a.stapelVerlassen()
        a.hinzufuegen([.datei(s4)], ausFinder: true)
        pruefe(a.einheiten().count == 2, "danach wieder neben dem Stapel")

        // MARK: Tasten
        abschnitt("Tastenkürzel")
        neu(); setze(Pref.ablageFinder, "kopie"); setze(Pref.ablageStapel, 2.0)
        for n in ["t1", "t2", "t3"] { a.hinzufuegen([.datei(datei(n + ".txt"))], ausFinder: true) }
        a.hinzufuegen([.datei(s1), .datei(s2)], ausFinder: true)
        e = a.einheiten()
        pruefe(e.count == 4, "drei Dateien und ein Stapel")
        pruefe(!taste(48), "Tab gehört nicht der Ablage")
        pruefe(!taste(0, "a"), "Buchstabe ohne ⌘ gehört nicht der Ablage")
        pruefe(!taste(12, "q", befehl: true), "⌘Q gehört nicht der Ablage")
        pruefe(!taste(46, "m", befehl: true), "unbekanntes ⌘-Kürzel gehört nicht der Ablage")
        pruefe(taste(124), "→ wird geschluckt")
        pruefe(a.auswahl == [e[0].id], "→ ohne Auswahl: erstes Objekt")
        _ = taste(124); _ = taste(124)
        pruefe(a.auswahl == Set(e[2].id == e[2].objekte[0].id ? [e[2].id] : e[2].objekte.map(\.id)), "→ → : drittes")
        _ = taste(124); _ = taste(124)
        pruefe(a.auswahl == Set(e[3].objekte.map(\.id)), "→ am Ende bleibt beim letzten (Stapel)")
        _ = taste(123, umschalt: true)
        pruefe(a.auswahl.count == 3, "⇧← erweitert um eins")
        _ = taste(126)
        pruefe(a.auswahl == [e[1].id], "↑ bewegt zurück")
        pruefe(taste(0, "a", befehl: true) && a.auswahl.count == 5, "⌘A wählt alles")
        a.klickAuf(e[3].id, [])
        pruefe(taste(125, befehl: true) && a.offenerStapel == e[3].id, "⌘↓ öffnet den gewählten Stapel")
        pruefe(a.einheiten().count == 2, "im Stapel zwei Einheiten")
        pruefe(taste(126, befehl: true) && a.offenerStapel == nil, "⌘↑ verlässt den Stapel")
        a.stapelOeffnen(e[3].id)
        var zu = false
        pruefe(taste(53, geschlossen: &zu) && a.offenerStapel == nil && !zu, "esc verlässt zuerst den Stapel")
        _ = taste(53, geschlossen: &zu)
        pruefe(zu, "esc danach schließt die Notch")
        a.klickAuf(e[0].id, [])
        pruefe(taste(51) && a.objekte.count == 4 && !a.objekte.contains { $0.id == e[0].id }, "⌫ entfernt die Auswahl")
        pruefe(taste(6, "z", befehl: true) && a.objekte.count == 5, "⌘Z holt es zurück")
        pruefe(taste(6, "z", befehl: true, umschalt: true) && a.objekte.count == 4, "⇧⌘Z entfernt es wieder")
        _ = taste(6, "z", befehl: true)
        pruefe(taste(51, wiederholt: true) && a.objekte.count == 5, "gehaltenes ⌫ entfernt nichts doppelt")
        // Leerer Verlauf: kein Absturz
        a.rueckgaengigListe = []; a.wiederholenListe = []
        _ = taste(6, "z", befehl: true); _ = taste(6, "z", befehl: true, umschalt: true)
        pruefe(a.objekte.count == 5, "Widerrufen ohne Verlauf: nichts passiert")

        abschnitt("Zwischenablage (eigene, nicht die des Nutzers)")
        a.klickAuf(e[0].id, []); a.klickAuf(e[1].id, .command)
        pb.clearContents()
        _ = taste(8, "c", befehl: true)
        let kopiert = pb.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []
        pruefe(kopiert.count == 2, "⌘C legt beide Dateien in die Zwischenablage")
        _ = taste(8, "c", befehl: true, wahl: true)
        pruefe(pb.string(forType: .string)?.components(separatedBy: "\n").count == 2, "⌥⌘C legt beide Pfade als Text hinein")
        pb.clearContents(); pb.writeObjects([datei("einsetzen.txt") as NSURL])
        _ = taste(9, "v", befehl: true)
        pruefe(a.objekte.contains { $0.url.lastPathComponent == "einsetzen.txt" && Ablage.imEigenenOrdner($0.url) }, "⌘V Datei (Kopie-Modus): als Kopie")
        pb.clearContents(); pb.setString("https://nische.example/seite", forType: .string)
        _ = taste(9, "v", befehl: true)
        // Mit „Bilder aus dem Web“ fragt Nische erst nach, ob ein Bild dahinter steckt
        warte(20) { a.objekte.last?.istLink == true }
        pruefe(a.objekte.last?.istLink == true, "⌘V Adresse als Text: wird Link")
        pb.clearContents(); pb.setString("Hallo Ablage\nZeile zwei", forType: .string)
        _ = taste(9, "v", befehl: true)
        pruefe(a.objekte.last?.url.pathExtension == "txt" && (try? String(contentsOf: a.objekte.last!.url, encoding: .utf8)) == "Hallo Ablage\nZeile zwei", "⌘V Text: Textdatei mit dem Text")
        pb.clearContents()
        let vorV = a.objekte.count
        _ = taste(9, "v", befehl: true)
        pruefe(a.objekte.count == vorV, "⌘V mit leerer Zwischenablage: nichts")

        // Ausschneiden eines Originals: zurück an den alten Ort, Zwischenablage zeigt dorthin
        setze(Pref.ablageFinder, "original")
        let aus = datei("ausschneiden.txt")
        a.hinzufuegen([.datei(aus)], ausFinder: true)
        a.klickAuf(a.objekte.last!.id, [])
        _ = taste(7, "x", befehl: true)
        let geschnitten = pb.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []
        pruefe(da(aus) && geschnitten.first?.standardizedFileURL == aus.standardizedFileURL && !a.objekte.contains { $0.url.lastPathComponent == "ausschneiden.txt" },
               "⌘X Original: zurück am alten Ort, Zwischenablage zeigt dorthin")

        abschnitt("Duplizieren, neuer Ordner, Umbenennen")
        neu(); setze(Pref.ablageFinder, "kopie")
        a.hinzufuegen([.datei(datei("dup.txt", "D"))], ausFinder: true)
        a.klickAuf(a.objekte[0].id, [])
        _ = taste(2, "d", befehl: true)
        pruefe(a.objekte.count == 2 && a.objekte[1].url.lastPathComponent == "dup Kopie.txt"
               && (try? String(contentsOf: a.objekte[1].url, encoding: .utf8)) == "D", "⌘D: „dup Kopie.txt“ mit gleichem Inhalt")
        _ = taste(2, "d", befehl: true)
        pruefe(a.objekte.last?.url.lastPathComponent == "dup Kopie 2.txt", "⌘D nochmal: „dup Kopie 2.txt“")
        a.klickAuf(a.objekte[0].id, []); a.klickAuf(a.objekte[1].id, .command)
        _ = taste(45, "n", befehl: true, umschalt: true)
        warte(1) { a.objekte.last?.url.lastPathComponent == L("Neuer Ordner") }
        let neuOrd = a.objekte.last!.url
        pruefe(neuOrd.lastPathComponent == L("Neuer Ordner") && (try? fm.contentsOfDirectory(atPath: neuOrd.path))?.count == 2, "⇧⌘N: neuer Ordner mit den zwei Dateien")
        pruefe(a.auswahl == [a.objekte.last!.id], "neuer Ordner ist ausgewählt")
        _ = taste(45, "n", befehl: false, umschalt: true)
        let id0 = a.objekte[0].id
        pruefe(a.umbenennen(id0, zu: "umbenannt.txt") == nil && a.objekte[0].url.lastPathComponent == "umbenannt.txt" && da(a.objekte[0].url), "Umbenennen")
        pruefe(a.umbenennen(id0, zu: "dup Kopie.txt") != nil && a.objekte[0].url.lastPathComponent == "umbenannt.txt", "Name schon vergeben: Hinweis, nichts geändert")
        pruefe(a.umbenennen(id0, zu: "   ") == nil && a.objekte[0].url.lastPathComponent == "umbenannt.txt", "leerer Name: nichts passiert")
        pruefe(a.umbenennen(id0, zu: "a/b:c.txt") == nil && !a.objekte[0].url.lastPathComponent.contains("/") && da(a.objekte[0].url), "Schrägstrich im Namen wird ersetzt")
        pruefe(a.umbenennen(id0, zu: "Umbenannt.TXT") == nil && a.objekte[0].url.lastPathComponent == "Umbenannt.TXT", "nur Groß-/Kleinschreibung ändern geht")
        let vorUmb = a.objekte[0].url
        a.widerrufen()
        pruefe(a.objekte[0].url.lastPathComponent != "Umbenannt.TXT" && da(a.objekte[0].url) && !da(vorUmb) || vorUmb.path.lowercased() == a.objekte[0].url.path.lowercased(),
               "Widerrufen nimmt das Umbenennen zurück")
        a.hinzufuegen([.link(URL(string: "https://example.org")!)])
        pruefe(a.umbenennen(a.objekte.last!.id, zu: "x") != nil, "Link umbenennen: Hinweis")

        abschnitt("Papierkorb und Widerrufen")
        neu(); setze(Pref.ablageFinder, "original")
        let pk = datei("papierkorb-test-nische.txt", "P")
        a.hinzufuegen([.datei(pk)], ausFinder: true)
        a.klickAuf(a.objekte[0].id, [])
        _ = taste(51, befehl: true)
        warte(5) { a.objekte.isEmpty }
        pruefe(a.objekte.isEmpty, "⌘⌫ legt in den Papierkorb und nimmt aus der Ablage")
        _ = taste(6, "z", befehl: true)
        pruefe(a.objekte.count == 1 && da(a.objekte[0].url) && (try? String(contentsOf: a.objekte[0].url, encoding: .utf8)) == "P", "⌘Z holt sie aus dem Papierkorb zurück")
        a.leeren()
        pruefe(da(pk), "danach wieder am alten Ort")

        abschnitt("Widerrufen mit Originalen")
        neu()
        let w1 = datei("w1.txt")
        a.hinzufuegen([.datei(w1)], ausFinder: true)
        a.leeren()
        pruefe(da(w1), "Leeren legt zurück")
        a.widerrufen()
        pruefe(!da(w1) && a.objekte.count == 1 && da(a.objekte[0].url), "Widerrufen holt sie wieder in die Ablage")
        a.widerrufen()
        pruefe(a.objekte.isEmpty && da(w1), "nochmal Widerrufen (das Hinzufügen): Datei zurück im Finder")
        a.wiederholen()
        pruefe(a.objekte.count == 1 && !da(w1), "Wiederholen: wieder in der Ablage")
        a.leeren()

        // MARK: Nach einer Aktion
        abschnitt("Nach dem Verwenden: Aktion")
        neu(); setze(Pref.ablageNachVerwenden, "aktion")
        let ak = datei("aktion.txt")
        a.hinzufuegen([.datei(ak)], ausFinder: true)
        a.ausfuehren(AblageAktion(art: .zwischenablage), [.datei(a.objekte[0].url)])
        let inAblage = pb.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []
        pruefe(a.objekte.isEmpty && da(ak), "Kopieren-Aktion: aus der Ablage, Original zurück")
        pruefe(inAblage.first?.standardizedFileURL == ak.standardizedFileURL, "Aktion bekommt den neuen Ort (nicht den alten in der Ablage)")
        setze(Pref.ablageNachVerwenden, "behalten")
        a.hinzufuegen([.datei(ak)], ausFinder: true)
        a.ausfuehren(AblageAktion(art: .zwischenablage), [.datei(a.objekte[0].url)])
        pruefe(a.objekte.count == 1, "Behalten: bleibt nach der Aktion")
        let zielOrd = d.appendingPathComponent("Angeheftet"); try? fm.createDirectory(at: zielOrd, withIntermediateDirectories: true)
        a.ausfuehren(AblageAktion(art: .ordner, pfad: zielOrd.path), [.datei(a.objekte[0].url)])
        pruefe(a.objekte.isEmpty && da(zielOrd.appendingPathComponent("aktion.txt")), "Ordner-Aktion verschiebt die Datei hinein")

        // MARK: Automatisch entfernen
        abschnitt("Automatisch entfernen")
        neu()
        let alt = datei("alt.txt"), jung = datei("jung.txt")
        a.hinzufuegen([.datei(alt)], ausFinder: true)
        a.hinzufuegen([.datei(jung)], ausFinder: true)
        var l = a.objekte; l[0].hinzugefuegt = Date().addingTimeInterval(-7200); a.setzeObjekte(l)
        setze(Pref.ablageAutoEntfernen, 0.0); a.autoEntfernen()
        pruefe(a.objekte.count == 2, "Nie: bleibt")
        setze(Pref.ablageAutoEntfernen, 3600.0); a.autoEntfernen()
        pruefe(a.objekte.count == 1 && a.objekte[0].url.lastPathComponent == "jung.txt" && da(alt), "nach 1 Stunde: altes heraus, Original zurück")
        setze(Pref.ablageAutoEntfernen, 0.0)
        a.leeren()

        // MARK: Bilder und Ablegen
        abschnitt("Bilder aus dem Web")
        func bild(alpha: Bool) -> Data {
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: alpha ? 4 : 3,
                                       hasAlpha: alpha, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            return rep.tiffRepresentation!
        }
        setze(Pref.ablageWebBilder, true)
        pruefe(Ablage.bildSichern(bild(alpha: true), endung: "tiff")?.pathExtension == "png", "mit Transparenz → PNG")
        pruefe(Ablage.bildSichern(bild(alpha: false), endung: "tiff")?.pathExtension == "jpg", "ohne Transparenz → JPEG")
        let png = NSBitmapImageRep(data: bild(alpha: true))!.representation(using: .png, properties: [:])!
        pruefe(Ablage.bildSichern(png, endung: "png")?.pathExtension == "png", "PNG bleibt PNG")
        setze(Pref.ablageWebBilder, false)
        pruefe(Ablage.bildSichern(bild(alpha: false), endung: "tiff")?.pathExtension == "tiff", "Einstellung aus: Format bleibt")
        setze(Pref.ablageWebBilder, true)

        abschnitt("Ablegen: was ankommt")
        var ergebnis: [Abgelegt] = []
        func lade(_ p: [NSItemProvider]) -> [Abgelegt] {
            var r: [Abgelegt]?
            Task { r = await Ablage.laden(p) }
            warte(5) { r != nil }
            return r ?? []
        }
        let bildLink = NSItemProvider()
        bildLink.registerDataRepresentation(forTypeIdentifier: UTType.png.identifier, visibility: .all) { k in k(png, nil); return nil }
        bildLink.registerObject(URL(string: "https://bilder.example/foto.webp")! as NSURL, visibility: .all)
        ergebnis = lade([bildLink])
        if case .datei(let u)? = ergebnis.first { pruefe(u.pathExtension == "png", "Bild aus dem Browser mit Adresse: Bild, nicht Link") } else { pruefe(false, "Bild aus dem Browser mit Adresse: Bild, nicht Link") }
        let nurLink = NSItemProvider(object: URL(string: "https://example.com/x")! as NSURL)
        ergebnis = lade([nurLink])
        if case .link? = ergebnis.first { pruefe(true, "Link bleibt Link") } else { pruefe(false, "Link bleibt Link") }
        ergebnis = lade([NSItemProvider(object: "https://example.com/text" as NSString)])
        if case .link? = ergebnis.first { pruefe(true, "Adresse als Text wird Link") } else { pruefe(false, "Adresse als Text wird Link") }
        ergebnis = lade([NSItemProvider(object: "zwei Wörter" as NSString)])
        if case .text("zwei Wörter")? = ergebnis.first { pruefe(true, "Text bleibt Text") } else { pruefe(false, "Text bleibt Text") }
        let fd = datei("fuerprovider.txt")
        ergebnis = lade([NSItemProvider(contentsOf: fd)!])
        if case .datei(let u)? = ergebnis.first { pruefe(u.standardizedFileURL == fd.standardizedFileURL, "Datei bleibt Datei") } else { pruefe(false, "Datei bleibt Datei") }
        // Wie Sprachmemos: nur der Inhalt als Datei (ohne Pfad), mit Namensvorschlag ohne Endung
        let memoQuelle = datei("memo-quelle.m4a", "AUDIO")
        let memo = NSItemProvider()
        memo.suggestedName = "Ritterstraße 78"
        memo.registerFileRepresentation(forTypeIdentifier: "com.apple.m4a-audio", fileOptions: [], visibility: .all) { k in
            k(memoQuelle, false, nil); return nil
        }
        ergebnis = lade([memo])
        if case .datei(let u)? = ergebnis.first {
            pruefe(u.lastPathComponent == "Ritterstraße 78.m4a" && Ablage.imEigenenOrdner(u), "Memo (nur Inhalt): als Datei mit Namen und Endung in der Ablage")
            pruefe((try? String(contentsOf: u, encoding: .utf8)) == "AUDIO" && da(memoQuelle), "Memo: Inhalt kopiert, Quelle unverändert")
            try? fm.removeItem(at: u)
        } else { pruefe(false, "Memo (nur Inhalt): als Datei in der Ablage") }
        pruefe(Ablage.versprechen.contains(NSPasteboard.PasteboardType("com.apple.NSFilePromiseItemMetaData")), "Dateiversprechen öffnen die Ablage beim Ziehen")
        // Bild-Links (Richard 17.12.2026): nur mit einem Testserver (NISCHE_BILDLINK_TEST=http://127.0.0.1:port)
        if let basis = ProcessInfo.processInfo.environment["NISCHE_BILDLINK_TEST"] {
            setze(Pref.ablageWebBilder, true)
            ergebnis = lade([NSItemProvider(object: URL(string: basis + "/foto.webp")! as NSURL)])
            if case .datei(let u)? = ergebnis.first { pruefe(u.pathExtension == "jpg" && Ablage.imEigenenOrdner(u), "Bild-Link (WebP) wird JPEG-Bild") } else { pruefe(false, "Bild-Link (WebP) wird JPEG-Bild") }
            ergebnis = lade([NSItemProvider(object: URL(string: basis + "/seite.html")! as NSURL)])
            if case .link? = ergebnis.first { pruefe(true, "Link auf eine Seite bleibt Link") } else { pruefe(false, "Link auf eine Seite bleibt Link") }
            let google = "https://www.google.com/imgres?imgurl=" + (basis + "/foto.webp").addingPercentEncoding(withAllowedCharacters: .alphanumerics)! + "&imgrefurl=x"
            ergebnis = lade([NSItemProvider(object: URL(string: google)! as NSURL)])
            if case .datei? = ergebnis.first { pruefe(true, "Google-Bildersuche-Link wird Bild") } else { pruefe(false, "Google-Bildersuche-Link wird Bild") }
            setze(Pref.ablageWebBilder, false)
            ergebnis = lade([NSItemProvider(object: URL(string: basis + "/foto.webp")! as NSURL)])
            if case .link? = ergebnis.first { pruefe(true, "Einstellung aus: Bild-Link bleibt Link") } else { pruefe(false, "Einstellung aus: Bild-Link bleibt Link") }
            setze(Pref.ablageWebBilder, true)
        }

        abschnitt("Text und Speichern")
        neu()
        a.hinzufuegen([.text("   ")])
        pruefe(a.objekte.isEmpty, "leerer Text: nichts")
        a.hinzufuegen([.text("Einkauf: Milch / Brot")])
        pruefe(a.objekte.count == 1 && !a.objekte[0].url.lastPathComponent.contains("/") && da(a.objekte[0].url), "Text mit Schrägstrich: gültiger Dateiname")
        setze(Pref.ablageFinder, "original"); setze(Pref.ablageStapel, 2.0)
        a.hinzufuegen([.datei(datei("p1.txt")), .datei(datei("p2.txt"))], ausFinder: true)
        let gespeichert = UserDefaults.standard.data(forKey: "ablageObjekte").flatMap { try? JSONDecoder().decode([AblageObjekt].self, from: $0) }
        pruefe(gespeichert == a.objekte, "gespeichert und gelesen: gleich (Stapel, Original, verschoben)")
        let altesFormat = #"[{"id":"\#(UUID().uuidString)","url":"file:///tmp/x","hinzugefuegt":0}]"#
        pruefe((try? JSONDecoder().decode([AblageObjekt].self, from: Data(altesFormat.utf8)))?.count == 1, "älteres Format ohne neue Felder lässt sich lesen")
        a.leeren()

        abschnitt("Doppelt ablegen")
        neu(); setze(Pref.ablageFinder, "original")
        let dd = datei("doppelt.txt")
        a.hinzufuegen([.datei(dd), .datei(dd)], ausFinder: true)
        pruefe(a.objekte.count == 1 && !da(dd), "dieselbe Datei zweimal in einem Ablegen: einmal")
        a.leeren()
        setze(Pref.ablageFinder, "kopie")
        a.hinzufuegen([.datei(dd), .datei(dd)], ausFinder: true)
        pruefe(a.objekte.count == 1, "Kopie: dieselbe Datei zweimal in einem Ablegen: einmal")
        a.leeren()

        // Aufräumen der Testeinstellungen
        neu()
        for k in [Pref.ablageFinder, Pref.ablageStapel, Pref.ablageNachVerwenden, Pref.ablageAutoEntfernen, Pref.ablageWebBilder, "ablageObjekte"] { setze(k, nil) }
        pb.releaseGlobally()
        // Links, die der Downloader sofort lädt (auch eingesetzt und als Text mit Link darin)
        if let dl = PluginAblage(["actionTitle": "Download", "automatic": ["links": ["hosts": ["youtube.com", "youtu.be", "tiktok.com", "instagram.com", "open.spotify.com", "music.apple.com"]]]], name: "Downloader") {
            pruefe(dl.automatischerLink(.link(URL(string: "https://www.youtube.com/shorts/abc")!)) != nil, "Auto: YouTube-Link")
            pruefe(dl.automatischerLink(.text("https://vm.tiktok.com/ZNabc/")) != nil, "Auto: TikTok als Text")
            pruefe(dl.automatischerLink(.text("Schau dir dieses Video an! https://vm.tiktok.com/ZNabc/ #fyp"))?.host == "vm.tiktok.com", "Auto: TikTok-Link in Teilen-Text")
            pruefe(dl.automatischerLink(.text("Hör mal: https://open.spotify.com/track/1?si=x")) != nil, "Auto: Spotify in Text")
            pruefe(dl.automatischerLink(.text("Siehe https://example.com/x und so")) == nil, "Auto: fremder Link in Text bleibt Text")
            pruefe(dl.automatischerLink(.link(URL(string: "https://example.com")!)) == nil, "Auto: fremder Link bleibt Link")
        } else { pruefe(false, "Auto: Manifest lesbar") }

        AblageTest.ausgabe("\n\(zahl) Prüfungen, " + (fehler == 0 ? "ALLES OK" : "\(fehler) FEHLER"))
        exit(fehler == 0 ? 0 : 1)
    }
}
