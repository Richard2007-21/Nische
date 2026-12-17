import AppKit
import Quartz

// Tastenkürzel der Ablage (Vorbild: BarDrop, Richard 16.12.2026). Die Notch wird nie zum aktiven Fenster: Die
// Tasten kommen über den Abgriff in NotchTasten, solange die Ablage offen ist und der Zeiger über der Notch steht.
// Dazu Enter zum Umbenennen, ⌘O zum Öffnen und die Leertaste für die Vorschau von Apple (Quick Look).

/// Ein Tastenkürzel, wie es in den Einstellungen steht
struct AblageKuerzel: Identifiable {
    let titel: String
    let tasten: String
    var id: String { titel }

    @MainActor static var alle: [AblageKuerzel] {
        [
            .init(titel: L("Vorschau"), tasten: L("Leertaste")),
            .init(titel: L("Öffnen"), tasten: "⌘ O"),
            .init(titel: L("Umbenennen"), tasten: "↩"),
            .init(titel: L("Im Finder zeigen"), tasten: "⌘ R"),
            .init(titel: L("Informationen"), tasten: "⌘ I"),
            .init(titel: L("Alles auswählen"), tasten: "⌘ A"),
            .init(titel: L("Auswahl bewegen"), tasten: "← → ↑ ↓"),
            .init(titel: L("Mehrere auswählen"), tasten: L("⌘ Klick")),
            .init(titel: L("Bereich auswählen"), tasten: L("⇧ Klick")),
            .init(titel: L("Auswahl erweitern"), tasten: "⇧ ←"),
            .init(titel: L("Kopieren"), tasten: "⌘ C"),
            .init(titel: L("Ausschneiden"), tasten: "⌘ X"),
            .init(titel: L("Einsetzen"), tasten: "⌘ V"),
            .init(titel: L("Pfad kopieren"), tasten: "⌥ ⌘ C"),
            .init(titel: L("Duplizieren"), tasten: "⌘ D"),
            .init(titel: L("Neuer Ordner"), tasten: "⇧ ⌘ N"),
            .init(titel: L("Widerrufen"), tasten: "⌘ Z"),
            .init(titel: L("Wiederholen"), tasten: "⇧ ⌘ Z"),
            .init(titel: L("Entfernen"), tasten: "⌫"),
            .init(titel: L("In den Papierkorb legen"), tasten: "⌘ ⌫"),
            .init(titel: L("Stapel verlassen"), tasten: "⌘ ↑"),
            .init(titel: L("Aktion verschieben oder entfernen"), tasten: L("⌘ Ziehen")),
            .init(titel: L("Einstellungen"), tasten: "⌘ ,"),
            .init(titel: L("Zurück oder schließen"), tasten: "esc"),
        ]
    }
}

extension Ablage {
    /// Ausgewählte Objekte in der Reihenfolge der Ablage
    var gewaehlteObjekte: [AblageObjekt] { objekte.filter { auswahl.contains($0.id) } }

    /// Eine Taste, während die Ablage offen ist. true = gehört der Ablage (wird geschluckt).
    /// `schliessen`: Notch zuklappen (esc ohne offenen Stapel)
    func taste(code: Int64, zeichen: String, befehl: Bool, umschalt: Bool, wahl: Bool, wiederholt: Bool,
               schliessen: () -> Void) -> Bool {
        switch code {
        case 53: // esc
            guard !wiederholt else { return true }
            if AblageVorschau.shared.offen { AblageVorschau.shared.schliessen() }
            else if offenerStapel != nil { stapelVerlassen() }
            else { schliessen() }
            return true
        case 51 where !wahl: // ⌫, ⌘⌫
            guard !wiederholt else { return true }
            if Self.test { if befehl { inPapierkorb() } else { herausnehmen(auswahl) } }
            else { DispatchQueue.main.async { if befehl { Ablage.shared.inPapierkorb() } else { Ablage.shared.herausnehmen(Ablage.shared.auswahl) } } }
            return true
        case 36 where !befehl, 76 where !befehl: // Enter
            // Erst nach dem Rückruf des Abgriffs: Ein Fenster darin hielte ihn an, macOS schaltete ihn ab
            if !wiederholt { DispatchQueue.main.async { Ablage.shared.umbenennen() } }
            return true
        case 49 where !befehl: // Leertaste
            if !wiederholt { DispatchQueue.main.async { AblageVorschau.shared.umschalten() } }
            return true
        case 123, 124: // ← →
            auswahlBewegen(code == 123 ? -1 : 1, erweitern: umschalt)
            return true
        case 126: // ↑, ⌘↑
            if befehl { if !wiederholt { stapelVerlassen() } } else { auswahlBewegen(-1, erweitern: umschalt) }
            return true
        case 125: // ↓, ⌘↓ öffnet
            if befehl { if !wiederholt { if Self.test { oeffnenAuswahl() } else { DispatchQueue.main.async { Ablage.shared.oeffnenAuswahl() } } } }
            else { auswahlBewegen(1, erweitern: umschalt) }
            return true
        default: break
        }
        guard befehl, !wiederholt || zeichen == "z" else { return befehl && ["a", "c", "x", "v", "d", "n", "o", "r", "i"].contains(zeichen) }
        let tun: (() -> Void)?
        switch zeichen {
        case "a": tun = { Ablage.shared.alleWaehlen() }
        case "c": tun = wahl ? { Ablage.shared.pfadeKopieren() } : { Ablage.shared.kopieren() }
        case "x": tun = { Ablage.shared.ausschneiden() }
        case "v": tun = { Ablage.shared.einsetzen() }
        case "d": tun = { Ablage.shared.duplizieren() }
        case "n" where umschalt: tun = { Ablage.shared.neuerOrdner() }
        case "o": tun = { Ablage.shared.oeffnenAuswahl() }
        case "r": tun = { NSWorkspace.shared.activateFileViewerSelecting(Ablage.shared.gewaehlteObjekte.map(\.url).filter(\.isFileURL)) }
        case "i": tun = { Ablage.shared.informationen() }
        case "z": tun = umschalt ? { Ablage.shared.wiederholen() } : { Ablage.shared.widerrufen() }
        default: tun = nil
        }
        guard let tun else { return false }
        // Kopieren, Einsetzen, Duplizieren können dauern: erst nach dem Rückruf des Abgriffs, sonst stockt die
        // Tastatur im ganzen System (der Selbsttest wartet nicht)
        if Self.test { tun() } else { DispatchQueue.main.async { tun() } }
        return true
    }

    // MARK: Auswahl

    func alleWaehlen() {
        let ids = einheiten().flatMap { $0.objekte.map(\.id) }
        auswahl = Set(ids)
        auswahlAnker = einheiten().first?.id
        auswahlFokus = einheiten().last?.id
        AblageVorschau.shared.neuLaden()
    }

    /// Pfeiltasten: zur nächsten Einheit (Objekt oder Stapel); mit ⇧ vom Anker bis dorthin
    func auswahlBewegen(_ r: Int, erweitern: Bool) {
        let e = einheiten()
        guard !e.isEmpty else { return }
        // Wo steht die Auswahl? Fokus, sonst die letzte gewählte Einheit
        let jetzt = auswahlFokus.flatMap { f in e.firstIndex { $0.id == f } }
            ?? e.lastIndex { !Set($0.objekte.map(\.id)).isDisjoint(with: auswahl) }
        let ziel = jetzt.map { min(e.count - 1, max(0, $0 + r)) } ?? (r > 0 ? 0 : e.count - 1)
        if erweitern {
            let anker = auswahlAnker.flatMap { a in e.firstIndex { $0.id == a } } ?? jetzt ?? ziel
            auswahlAnker = e[anker].id
            auswahl = Set(e[min(anker, ziel)...max(anker, ziel)].flatMap { $0.objekte.map(\.id) })
        } else {
            auswahlAnker = e[ziel].id
            auswahl = Set(e[ziel].objekte.map(\.id))
        }
        auswahlFokus = e[ziel].id
        AblageVorschau.shared.neuLaden()
    }

    /// Klick auf ein Objekt oder einen Stapel (Richard 16.12.2026, wie im Finder): nur dieses auswählen; mit ⌘
    /// dazunehmen oder herausnehmen, mit ⇧ alles vom letzten Klick bis hier
    func klickAuf(_ einheit: UUID, _ tasten: NSEvent.ModifierFlags) {
        let ids = Set(mitglieder(einheit).map(\.id))
        guard !ids.isEmpty else { return }
        // Lädt der Downloader dieses Objekt gerade: Klick auf den Ring (mit Stopp) bricht ab
        let urls = Set(mitglieder(einheit).map(\.url))
        if let plugin = inArbeit.first(where: { !$0.value.isDisjoint(with: urls) })?.key, fortschritt[plugin]?.fertig != true {
            PluginHost.shared.abbrechen(plugin)
            return
        }
        if tasten.contains(.command) {
            if ids.isSubset(of: auswahl) { auswahl.subtract(ids) } else { auswahl.formUnion(ids) }
            auswahlAnker = einheit
        } else if tasten.contains(.shift), let a = auswahlAnker {
            let e = einheiten()
            if let i = e.firstIndex(where: { $0.id == a }), let j = e.firstIndex(where: { $0.id == einheit }) {
                auswahl = Set(e[min(i, j)...max(i, j)].flatMap { $0.objekte.map(\.id) })
            } else {
                auswahl = ids
                auswahlAnker = einheit
            }
        } else {
            auswahl = ids
            auswahlAnker = einheit
        }
        auswahlFokus = einheit
        AblageVorschau.shared.neuLaden()
    }

    /// Herausziehen beginnt an dieser Kachel: Ist sie ausgewählt, kommt die ganze Auswahl mit, sonst wird nur sie
    /// ausgewählt und gezogen. Gibt die gezogenen Objekte zurück.
    func ziehBeginn(_ einheit: UUID) -> [AblageObjekt] {
        let eigene = mitglieder(einheit)
        let ids = Set(eigene.map(\.id))
        let gezogen: [AblageObjekt]
        if !ids.isEmpty, ids.isSubset(of: auswahl), auswahl.count > ids.count {
            gezogen = gewaehlteObjekte
        } else {
            auswahl = ids
            auswahlAnker = einheit; auswahlFokus = einheit
            gezogen = eigene
        }
        rausGezogen = einheit
        rausMit = Set(gezogen.map(\.id)).subtracting(ids)
        return gezogen
    }

    func stapelOeffnen(_ st: UUID) {
        offenerStapel = st
        auswahl = []
        auswahlAnker = nil; auswahlFokus = nil
    }

    func stapelVerlassen() {
        guard let st = offenerStapel else { return }
        offenerStapel = nil
        auswahl = Set(objekte.filter { $0.stapel == st }.map(\.id))
        auswahlAnker = st; auswahlFokus = st
    }

    // MARK: Befehle

    /// ⌘O: öffnen; ist ein Stapel gewählt, ihn öffnen
    func oeffnenAuswahl() {
        let e = einheiten().filter { $0.objekte.count > 1 && Set($0.objekte.map(\.id)).isSubset(of: auswahl) }
        if e.count == 1, gewaehlteObjekte.count == e[0].objekte.count { stapelOeffnen(e[0].id); return }
        let l = gewaehlteObjekte
        guard !l.isEmpty else { NSSound.beep(); return }
        for o in l { NSWorkspace.shared.open(o.url) }
    }

    func inPapierkorb() {
        let dateien = gewaehlteObjekte.map(\.url).filter(\.isFileURL)
        guard !dateien.isEmpty else { NSSound.beep(); return }
        ausfuehren(AblageAktion(art: .papierkorb), dateien.map { .datei($0) })
    }

    func kopieren() {
        let l = gewaehlteObjekte
        guard !l.isEmpty else { NSSound.beep(); return }
        let pb = Self.zwischenablage
        pb.clearContents()
        pb.writeObjects(l.map { $0.url as NSURL })
        Haptics.tap()
    }

    func pfadeKopieren() {
        let l = gewaehlteObjekte
        guard !l.isEmpty else { NSSound.beep(); return }
        let pb = Self.zwischenablage
        pb.clearContents()
        pb.setString(l.map { $0.istLink ? $0.url.absoluteString : $0.url.path }.joined(separator: "\n"), forType: .string)
        Haptics.tap()
    }

    /// ⌘X: in die Zwischenablage und aus der Ablage. Verschobene Originale liegen danach wieder an ihrem alten Ort;
    /// die Zwischenablage zeigt auf diesen Ort, so fügt der Finder sie richtig ein.
    func ausschneiden() {
        let l = gewaehlteObjekte
        guard !l.isEmpty else { NSSound.beep(); return }
        let orte = herausnehmen(Set(l.map(\.id)))
        let pb = Self.zwischenablage
        pb.clearContents()
        pb.writeObjects(orte.map { $0 as NSURL })
        Haptics.tap()
    }

    /// ⌘V: Dateien, Links, Bilder oder Text aus der Zwischenablage in die Ablage (wie Hineinziehen)
    func einsetzen() {
        let pb = Self.zwischenablage
        var neu: [Abgelegt] = []
        let dateien = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !dateien.isEmpty {
            neu = dateien.map { .datei($0) }
        } else if let d = pb.data(forType: .png), let u = Self.bildSichern(d, endung: "png") {
            neu = [.datei(u)]
        } else if let d = pb.data(forType: .tiff), let u = Self.bildSichern(d, endung: "tiff") {
            neu = [.datei(u)]
        } else if let links = pb.readObjects(forClasses: [NSURL.self]) as? [URL], !links.isEmpty {
            neu = links.map { .link($0) }
        } else if let t = pb.string(forType: .string) {
            let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.contains(where: \.isWhitespace), let u = URL(string: s), ["http", "https"].contains(u.scheme ?? "") {
                neu = [.link(u)]
            } else {
                neu = [.text(t)]
            }
        }
        guard !neu.isEmpty else { NSSound.beep(); return }
        // Eingesetzte Links von YouTube, TikTok, Instagram, Spotify, Apple Music … lädt der Downloader gleich,
        // wie beim Hineinziehen (Richard 17.12.2026). Bild-Links werden vorher zu Bildern (wenn eingestellt).
        let pruefen = Pref.bool(Pref.ablageWebBilder) && neu.contains { if case .link = $0 { return true } else { return false } }
        guard pruefen else { hinzufuegen(PluginHost.shared.automatisch(neu), ausFinder: true); return }
        Task { @MainActor in
            let inhalt = await Self.linksZuBildern(neu)
            hinzufuegen(PluginHost.shared.automatisch(inhalt), ausFinder: true)
        }
    }

    /// ⌘D: Kopien der gewählten Dateien in der Ablage („Name Kopie“)
    func duplizieren() {
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.eigene, withIntermediateDirectories: true)
        var neu: [Abgelegt] = []
        for o in gewaehlteObjekte {
            guard o.url.isFileURL else { neu.append(.link(o.url)); continue }
            let stamm = o.url.deletingPathExtension().lastPathComponent, endung = o.url.pathExtension
            let name = stamm + " " + L("Kopie") + (endung.isEmpty ? "" : "." + endung)
            let ziel = Self.freierName(Self.eigene.appendingPathComponent(name))
            if (try? fm.copyItem(at: o.url, to: ziel)) != nil { neu.append(.datei(ziel)) }
        }
        guard !neu.isEmpty else { NSSound.beep(); return }
        hinzufuegen(neu)
    }

    /// ⇧⌘N: neuer Ordner in der Ablage, mit Kopien der gewählten Dateien; gleich danach umbenennen
    func neuerOrdner() {
        let fm = FileManager.default
        let ordner = Self.freierName(Self.eigene.appendingPathComponent(L("Neuer Ordner")))
        do { try fm.createDirectory(at: ordner, withIntermediateDirectories: true) } catch { NSSound.beep(); return }
        for o in gewaehlteObjekte where o.url.isFileURL {
            try? fm.copyItem(at: o.url, to: Self.freierName(ordner.appendingPathComponent(o.url.lastPathComponent)))
        }
        hinzufuegen([.datei(ordner)])
        if let o = objekte.last, o.url == ordner {
            auswahl = [o.id]
            auswahlAnker = o.id; auswahlFokus = o.id
            if !Self.test { DispatchQueue.main.async { Ablage.shared.umbenennen() } }
        }
    }

    /// ⌘I: Informationen im Finder (Dienst „Finder/Show Info“)
    func informationen() {
        let dateien = gewaehlteObjekte.map(\.url).filter(\.isFileURL)
        guard !dateien.isEmpty else { NSSound.beep(); return }
        let pb = NSPasteboard(name: NSPasteboard.Name("de.johann.nische.info"))
        pb.clearContents()
        pb.writeObjects(dateien.map { $0 as NSURL })
        if !NSPerformService("Finder/Show Info", pb) { NSSound.beep() }
    }

    /// Enter: genau ein Objekt umbenennen (die Datei selbst; Links nicht)
    func umbenennen() {
        guard gewaehlteObjekte.count == 1, let o = gewaehlteObjekte.first else { NSSound.beep(); return }
        guard o.url.isFileURL else { NSSound.beep(); return }
        let alt = o.url.lastPathComponent
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = L("Umbenennen")
        a.informativeText = L("Neuer Name für „%@“", alt)
        a.addButton(withTitle: L("Umbenennen"))
        a.addButton(withTitle: L("Abbrechen"))
        let feld = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        feld.stringValue = alt
        a.accessoryView = feld
        a.window.initialFirstResponder = feld
        // Nur den Namen ohne Endung markieren, wie im Finder
        DispatchQueue.main.async {
            let stamm = (alt as NSString).deletingPathExtension
            feld.currentEditor()?.selectedRange = NSRange(location: 0, length: (stamm as NSString).length)
        }
        guard a.runModal() == .alertFirstButtonReturn else { return }
        if let f = umbenennen(o.id, zu: feld.stringValue) {
            let w = NSAlert()
            w.messageText = f
            w.runModal()
        }
    }

    /// Datei eines Objekts umbenennen. nil = geklappt (oder nichts zu tun), sonst der Grund
    @discardableResult
    func umbenennen(_ id: UUID, zu roh: String) -> String? {
        guard let o = objekte.first(where: { $0.id == id }), o.url.isFileURL else { return L("Links lassen sich nicht umbenennen.") }
        // Leerer Name: nichts tun (dateiname machte sonst „Datei“ daraus)
        let roh = roh.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !roh.isEmpty, roh != "." , roh != ".." else { return nil }
        let name = Self.dateiname(roh)
        guard name != o.url.lastPathComponent else { return nil }
        let ziel = o.url.deletingLastPathComponent().appendingPathComponent(name)
        // Nur Groß- und Kleinschreibung anders: gleiche Datei, darf umbenannt werden
        let nurSchreibung = ziel.path.lowercased() == o.url.path.lowercased()
        guard nurSchreibung || !FileManager.default.fileExists(atPath: ziel.path) else { return L("„%@“ gibt es dort schon.", name) }
        do { try FileManager.default.moveItem(at: o.url, to: ziel) } catch { return error.localizedDescription }
        if o.verschoben == true { Self.vergissOriginal(o.url); Self.merkeOriginal(ziel, o.original) }
        merken()
        setzeObjekte(objekte.map { var n = $0; if n.id == o.id { n.url = ziel }; return n })
        Diagnose.notiz("ablage", "Umbenannt")
        return nil
    }

    // MARK: Widerrufen

    func widerrufen() {
        guard let ziel = rueckgaengigListe.popLast() else { NSSound.beep(); return }
        wiederholenListe.append(objekte)
        anwenden(ziel)
    }

    func wiederholen() {
        guard let ziel = wiederholenListe.popLast() else { NSSound.beep(); return }
        rueckgaengigListe.append(objekte)
        anwenden(ziel)
    }

    /// Einen gemerkten Stand herstellen: Dateien zurückholen (zurückgelegte Originale, Papierkorb, Umbenanntes),
    /// Objekte, die wegfallen, wie beim Entfernen behandeln (verschobene Originale an ihren Ort)
    private func anwenden(_ ziel: [AblageObjekt]) {
        let fm = FileManager.default
        var ziel = ziel
        let soll = Set(ziel.map(\.id))
        for o in objekte where !soll.contains(o.id) && o.verschoben == true && fm.fileExists(atPath: o.url.path) {
            if let neu = Self.zurueckLegen(o) { verlegt[o.url] = neu }
            // Ließ sich nicht zurücklegen: bleibt in der Ablage statt versteckt in Originale
            else { ziel.append(o) }
        }
        for o in ziel where o.url.isFileURL && !fm.fileExists(atPath: o.url.path) {
            // Umbenannt: dasselbe Objekt liegt gerade unter anderem Namen
            let jetzt = objekte.first { $0.id == o.id }?.url
            let quelle = [jetzt, verlegt[o.url], verlegt[o.url.standardizedFileURL]].compactMap { $0 }
                .first { fm.fileExists(atPath: $0.path) }
            guard let quelle else { continue }
            try? fm.createDirectory(at: o.url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if (try? fm.moveItem(at: quelle, to: o.url)) != nil {
                verlegt[o.url] = nil
                if o.verschoben == true { Self.merkeOriginal(o.url, o.original) }
            }
        }
        setzeObjekte(ziel.filter { $0.istLink || fm.fileExists(atPath: $0.url.path) })
        TrashState.shared.refresh()
    }
}

/// Vorschau von Apple (Quick Look) für die gewählten Objekte. Nische hat kein aktives Fenster, darum steht der
/// AppDelegate in der Kette und übernimmt das Fenster (acceptsPreviewPanelControl).
@MainActor
final class AblageVorschau: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = AblageVorschau()
    private var urls: [URL] = []

    var offen: Bool { QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible }

    func umschalten() {
        if offen { schliessen(); return }
        urls = Ablage.shared.gewaehlteObjekte.map(\.url).filter(\.isFileURL)
        guard !urls.isEmpty else { NSSound.beep(); return }
        NSApp.activate(ignoringOtherApps: true)
        let p = QLPreviewPanel.shared()!
        p.makeKeyAndOrderFront(nil)
        p.dataSource = self
        p.delegate = self
        p.reloadData()
    }

    func schliessen() { QLPreviewPanel.shared().orderOut(nil) }

    /// Auswahl geändert: Die offene Vorschau zeigt die neue
    func neuLaden() {
        guard offen else { return }
        let neu = Ablage.shared.gewaehlteObjekte.map(\.url).filter(\.isFileURL)
        guard !neu.isEmpty, neu != urls else { return }
        urls = neu
        QLPreviewPanel.shared().reloadData()
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { urls.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated { urls.indices.contains(index) ? urls[index] as NSURL : nil }
    }
}

extension AppDelegate {
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = AblageVorschau.shared
        panel.delegate = AblageVorschau.shared
    }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {}
}
