import Foundation

/// Selbsttest der Restzeit (Nische --restzeit-test): einfache, ganzzahlige Verläufe gegen die Werte der
/// Python-Vorlage (`Desktop/Ki/Nische-ETA/abschluss/vektoren.py`), dazu Text, kleine Notch und mehrere Downloads.
enum RestzeitSelbsttest {
    /// Je Verlauf jede Änderung der Anzeige als „Takt:Sekunden:Minuten der kleinen Notch“ (Takt = Zehntelsekunde)
    static let soll: [String: String] = [
            "gleich": "0:-:- 55:600:10 301:540:9 901:480:8 1501:420:7 2101:360:6 2701:300:5 3301:240:4 3901:180:3 4501:120:2 4801:120:- 5101:60:- 5451:50:- 5551:40:- 5651:30:- 5751:20:- 5851:10:- 5901:5:- 6000:-:-",
            "langsamer": "0:-:- 55:420:7 601:360:6 1201:300:5 2056:1200:20 2619:1140:19 3244:1080:18 3864:1020:17 4478:960:16 5087:900:15 5693:840:14 6296:780:13 6899:720:12 7500:660:11 8101:600:10 8701:540:9 9301:480:8 9901:420:7 10501:360:6 11101:300:5 11701:240:4 12301:180:3 12901:120:2 13201:120:- 13501:60:- 13851:50:- 13951:40:- 14051:30:- 14151:20:- 14251:10:- 14301:5:- 14400:-:-",
            "steht": "0:-:- 55:300:5 301:240:4 680:-:- 955:240:4 1201:180:3 1801:120:2 2101:120:- 2401:60:- 2751:50:- 2851:40:- 2951:30:- 3051:20:- 3151:10:- 3201:5:- 3300:-:-",
            "unbekannt": "0:-:- 300:180:3 501:120:2 801:120:- 1101:60:- 1451:50:-",
            "zurueck": "0:-:- 55:420:7 101:360:6 400:-:- 455:420:7 501:360:6 1101:300:5",
            "kurz": "0:-:-",
    ]

    static let mb = 1_000_000.0

    /// Zählerstand und Größe im Takt i; der Zähler bewegt sich alle 0,5 s
    static func stand(_ name: String, _ i: Int) -> (Double, Double) {
        let schub = Double(i / 5)
        switch name {
        case "gleich": return (min(600 * mb, schub * 500_000), 600 * mb)
        case "langsamer":
            let g = i < 1200 ? schub * 1_000_000 : 240 * 1_000_000 + (schub - 240) * 250_000
            return (min(900 * mb, g), 900 * mb)
        case "steht": return (min(300 * mb, (i < 600 ? schub : i < 900 ? 120 : schub - 60) * 500_000), 300 * mb)
        case "unbekannt": return (min(200 * mb, schub * 500_000), i < 300 ? 0 : 200 * mb)
        case "zurueck": return (i < 400 ? schub * 500_000 : Double((i - 400) / 5) * 500_000, 400 * mb)
        default: return (min(20 * mb, schub * 5_000_000), 20 * mb)
        }
    }

    static let takte = ["gleich": 6100, "langsamer": 28000, "steht": 3400, "unbekannt": 1500, "zurueck": 1500, "kurz": 30]

    static func lauf(_ name: String) -> String {
        var r = Restzeit(), klein = RestKlein(), letzt = "", aus: [String] = []
        for i in 0..<(takte[name] ?? 0) {
            let (g, gesamt) = stand(name, i)
            r.messen(t: Double(i) / 10, geladen: g, gesamt: gesamt)
            var w = "-", m = "-"
            if let s = r.sekunden, let x = Restzeit.text(s).wert {
                w = String(Int(x))
                if !klein.text(s).isEmpty { m = String(Int(x / 60 + 0.5)) }
            } else { _ = klein.text(nil) }
            let z = "\(w):\(m)"
            if z != letzt { aus.append("\(i):\(z)"); letzt = z }
        }
        return aus.joined(separator: " ")
    }

    @MainActor static func pruefen() -> Bool {
        var fehler = 0, anzahl = 0
        func pruefe(_ ok: Bool, _ was: String) {
            anzahl += 1
            if !ok { fehler += 1 }
            print((ok ? "OK     " : "FEHLER ") + was)
        }
        for name in soll.keys.sorted() {
            let ist = lauf(name)
            pruefe(ist == soll[name], "Verlauf „\(name)“ wie die Vorlage")
            if ist != soll[name] { print("       ist:  \(ist)\n       soll: \(soll[name] ?? "")") }
        }
        // Keine Zahl springt nach oben, solange das Tempo gleich bleibt
        let werte = lauf("gleich").split(separator: " ").compactMap { Int($0.split(separator: ":")[1]) }
        pruefe(zip(werte, werte.dropFirst()).allSatisfy { $0 >= $1 }, "gleiches Tempo: die Zahl geht nie nach oben")

        // Text und Stufen
        func wert(_ s: Double) -> Int { Restzeit.text(s).wert.map { Int($0) } ?? -1 }
        pruefe(wert(5) == 5 && wert(9.9) == 5, "unter 10 s: gleich fertig")
        pruefe(wert(14.9) == 10 && wert(15) == 20 && wert(54.9) == 50, "bis 55 s: 10-Sekunden-Schritte")
        pruefe(wert(55) == 60 && wert(89) == 60 && wert(90) == 120 && wert(3569) == 3540, "Minuten")
        pruefe(wert(3570) == 3600 && wert(3900) == 3900 && wert(4040) == 3900 && wert(4060) == 4200, "ab einer Stunde: 5-Minuten-Schritte")
        pruefe(wert(86400) == -1 && !Restzeit.text(86400).text.isEmpty, "ab einem Tag: Text ohne Zahl")
        pruefe(Restzeit.kleinText(2160) == "36m" && Restzeit.kleinText(3900) == "1h 05m" && Restzeit.kleinText(3600) == "1h 00m", "kleine Notch: 36m, 1h 05m")

        // Kleine Notch: an ab 2 min 30 s, aus unter 2 min
        var k = RestKlein()
        pruefe(k.text(149) == "" && k.text(150) == "3m" && k.text(125) == "2m" && k.text(119) == "" && k.text(140) == "", "kleine Notch: eigene Schwelle, flackert nicht um 2 Minuten")
        pruefe(k.text(200) == "3m" && k.text(nil) == "" && k.text(130) == "", "kleine Notch: ohne Zahl aus")

        // Mehrere Downloads: der größte Countdown; steht einer, keine Zahl
        func bis(_ name: String, _ n: Int) -> Restzeit {
            var r = Restzeit()
            for i in 0..<n { let (g, t) = stand(name, i); r.messen(t: Double(i) / 10, geladen: g, gesamt: t) }
            return r
        }
        let a = bis("gleich", 300), b = bis("langsamer", 300), neu = bis("gleich", 20), steht = bis("steht", 700)
        pruefe(a.zustand == .gezeigt && b.zustand == .gezeigt && neu.zustand == .anlauf && steht.zustand == .steht, "Zustände: gezeigt, Anlauf, steht")
        var g = RestGesamt()
        pruefe(g.wert([neu]) == nil && g.wert([a, neu]) == nil, "mehrere: ein Download im Anlauf hält die erste Zahl zurück")
        let beide = g.wert([a, b])
        pruefe(beide != nil && beide == max(a.sekunden ?? 0, b.sekunden ?? 0), "mehrere: der größte Countdown")
        pruefe(g.wert([a, b, neu]) == beide, "mehrere: ein neuer Download nimmt die Zahl nicht weg")
        pruefe(g.wert([a, steht]) == nil, "mehrere: steht einer, keine Zahl")
        pruefe(g.wert([]) == nil, "mehrere: nichts läuft, keine Zahl")

        // Tempo: ruhig beim Fließen, sinkt beim Stehen
        let fliesst = bis("gleich", 300)
        pruefe(abs(fliesst.tempo(t: 29.9) - 1_000_000) < 1, "Tempo beim Fließen: 1 MB/s")
        let stockt = bis("steht", 650)
        pruefe(stockt.tempo(t: 64.9) < 500_000 && stockt.tempo(t: 64.9) > 0, "Tempo beim Stocken: sinkt")
        pruefe(steht.tempo(t: 69.9) == 0, "Tempo beim Stehen: 0")

        // Zeile: Einheit nur einmal, Fassungen von lang nach kurz
        pruefe(DownloadWaechter.ohneGleicheEinheit("1,16 GB", "6,83 GB") == "1,16" && DownloadWaechter.ohneGleicheEinheit("67 MB", "6,89 GB") == "67 MB", "Größen: gleiche Einheit nur einmal")
        var e = DownloadWaechter.Eintrag(id: UUID(), name: "x")
        e.geladen = 1_160_000_000; e.gesamt = 6_830_000_000; e.tempo = 2_600_000
        pruefe(DownloadWaechter.zeilen(e) == [DownloadWaechter.zeile(e)], "ohne Restzeit: die gewohnte Zeile")
        e.restText = "noch 36 Min"; e.rest = 2160
        let l = DownloadWaechter.zeilen(e)
        pruefe(l.count == 3 && l[0].hasSuffix("/s · noch 36 Min") && l[1].hasSuffix("GB · noch 36 Min") && l[2] == "noch 36 Min", "mit Restzeit: Fassungen von lang nach kurz")
        e.restKurz = "36 Min"
        pruefe(DownloadWaechter.zeilen(e).count == 4 && DownloadWaechter.zeilen(e)[2].hasSuffix("GB · 36 Min"), "mit Restzeit: dazu die Fassung ohne „noch“")
        // Ein doppelter Schlüssel in der Übersetzung bricht erst beim Laden ab (also nur bei englischer Sprache): hier laden
        pruefe(Uebersetzung.englisch["Restzeit"] != nil && Uebersetzung.englisch["noch %@ Min"] != nil, "Übersetzung lädt, Texte der Restzeit sind dabei")
        print("\(anzahl) Prüfungen, " + (fehler == 0 ? "ALLES OK" : "\(fehler) FEHLER"))
        return fehler == 0
    }
}
