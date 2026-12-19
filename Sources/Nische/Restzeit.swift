import Foundation

/// Restzeit eines Downloads, ruhig gerechnet (Richard 19.12.2026, Wunsch eines Freundes: „die Zeit ändert sich
/// ständig, man hat gar keinen Plan“).
///
/// Übliche Anzeigen teilen den Rest durch das Tempo der letzten Sekunden und springen darum mit jeder Schwankung.
/// Hier steht stattdessen ein Countdown auf dem Bildschirm, der von selbst herunterzählt und nur sanft gesteuert
/// wird: Liegt er daneben, läuft er etwas schneller oder langsamer (nie rückwärts). Erst wenn sich das Tempo
/// wirklich und anhaltend geändert hat, springt er einmal auf den neuen Wert.
///
/// Entstanden aus einem Vergleich an simulierten Downloads (drei Entwürfe, dazu die Verfahren von Firefox,
/// Chromium, wget und anderen als Messlatte); die Python-Fassung samt Messwerten liegt in
/// `Desktop/Ki/Nische-ETA/judge/final.py`. Diese Datei ist deren Übertragung, Zeile für Zeile; `Nische
/// --restzeit-test` prüft sie gegen die dort errechneten Werte.
///
/// Gefüttert wird nur mit (Zeit, geladene Bytes, Größe). Gerechnet wird mit den übergebenen Zeiten, nie mit einem
/// angenommenen Takt. Das Tempo wird nur gemessen, wenn sich der Zähler bewegt: Browser melden in Schüben
/// (Chromium alle 0,5 s, Firefox alle 0,4 s), feste Zeitfenster zählten sonst mal einen Schub, mal zwei.
struct Restzeit {
    // MARK: Stellgrößen

    /// Sekunden gemessener Fluss, bevor eine Zahl erscheint (zu Beginn und wieder nach einem Stillstand) …
    static let anlauf = 5.0
    /// … und mindestens so viele Zählerbewegungen
    static let anlaufSchritte = 3
    /// „Ruhig“: Die zwei Hälften der letzten `anlauf` Sekunden stimmen bis auf diesen Faktor überein
    static let ruhig = 1.30
    /// Nach so viel Fluss erscheint in jedem Fall eine Zahl
    static let anlaufHoechstens = 30.0
    /// So lange keine Bewegung = der Download steht: keine Zahl …
    static let stillstand = 8.0
    /// … oder so viele übliche Abstände zwischen zwei Bewegungen, je nachdem, was länger ist
    static let stillstandLuecken = 4.0
    /// Gewicht eines neuen Abstands im „üblichen Abstand“
    static let lueckeGewicht = 0.2
    /// Geduld = geschätzte Restzeit / `weitblick`, mindestens `geduldMin`, höchstens `geduldMax` Sekunden
    static let weitblick = 4.0
    static let geduldMin = 15.0
    static let geduldMax = 180.0
    /// Gedächtnis des schnellen Mittels = `schnell` × Geduld (es dient nur dazu, eine Änderung früh zu bemerken)
    static let schnell = 1.0 / 3.0
    /// Liegt die gezeigte Zahl 10 % daneben, läuft der Countdown 1 s/s schneller oder langsamer
    static let steuern = 0.10
    /// Langsamster und schnellster Countdown (gezeigte Sekunden je Sekunde); rückwärts läuft er nie
    static let tempoMin = 0.25
    static let tempoMax = 2.0
    /// Weicht die schnelle Schätzung um mehr als diesen Anteil von der gezeigten Zahl ab: Zweifel
    static let sprung = 0.25
    /// Ohne Zweifel läuft die Zweifel-Uhr so schnell zurück
    static let abbau = 2.0
    /// Schneller geworden: so viel Geduld lang zweifeln, bevor die Zahl springt; langsamer geworden: so viel
    static let gut = 0.5
    static let schlecht = 1.0
    /// Eine junge Grundlage (jünger als die doppelte Geduld) fällt früher: Zweifel ≥ max(das hier, Alter / 2)
    static let jungMin = 8.0
    /// Ab einem Tag keine Zahl mehr, nur „noch über 1 Tag“
    static let hoechstens = 86400.0
    /// Kleine Notch: Die Minuten erscheinen ab 2 min 30 s und verschwinden unter 2 min
    static let kleinAn = 150.0
    static let kleinAus = 120.0
    /// Gedächtnis des angezeigten Tempos („2,6 MB/s“), Sekunden
    static let tempoGedaechtnis = 3.0

    enum Zustand { case anlauf, gezeigt, steht, unbekannt, fertig }

    // MARK: Stand

    private var letztGeladen: Double?
    private var letztGesamt = 0.0
    private var tTakt = 0.0
    /// Zeit der letzten Zählerbewegung
    private var tBewegt = 0.0
    /// Erst nach der ersten Bewegung
    private var verankert = false
    /// Langsames Mittel: verblassende Summen von Bytes und Sekunden; schnelles Mittel genauso
    private var bytesLang = 0.0, zeitLang = 0.0
    private var bytesKurz = 0.0, zeitKurz = 0.0
    /// Dasselbe mit kurzem Gedächtnis, nur für das angezeigte Tempo
    private var bytesTempo = 0.0, zeitTempo = 0.0
    /// Üblicher Abstand zwischen zwei Bewegungen, Sekunden
    private var luecke = 1.0
    /// Sekunden gemessener Fluss (ohne Stillstände) und die Bytes darin
    private var fluss = 0.0, summe = 0.0
    /// (Fluss, Summe) der letzten Bewegungen, über `anlauf` Sekunden
    private var letzte: [(Double, Double)] = [(0, 0)]
    /// Fluss beim Start bzw. beim letzten Weiterlaufen, und die Bewegungen seither
    private var frischAb = 0.0
    private var frischSchritte = 0
    /// Fluss, ab dem die jetzige Tempo-Grundlage gilt
    private var seit = 0.0
    /// Neueste Schätzung (Rest / langsames Tempo)
    private var schaetzung: Double?
    /// Der Countdown auf dem Bildschirm, ungerundet; nil = keine Zahl
    private(set) var sekunden: Double?
    /// Zweifel-Uhr (Sekunden) und Richtung: +1 sieht langsamer aus als gezeigt, −1 schneller
    private var zweifel = 0.0
    private var zweifelRichtung = 0
    /// Zeit und Zählerstand, als die Zweifel-Uhr die Hälfte erreichte
    private var halbZeit: Double?
    private var halbGeladen = 0.0
    private(set) var zustand = Zustand.anlauf

    // MARK: Rechnen

    private mutating func zuruecksetzen(_ t: Double) {
        tBewegt = t; verankert = false
        bytesLang = 0; zeitLang = 0; bytesKurz = 0; zeitKurz = 0; bytesTempo = 0; zeitTempo = 0
        luecke = 1; fluss = 0; summe = 0; letzte = [(0, 0)]
        frischAb = 0; frischSchritte = 0; seit = 0
        schaetzung = nil; sekunden = nil
        zweifel = 0; zweifelRichtung = 0; halbZeit = nil; halbGeladen = 0
        zustand = .anlauf
    }

    private var geduld: Double {
        guard let e = schaetzung else { return Self.geduldMax }
        return min(Self.geduldMax, max(Self.geduldMin, e / Self.weitblick))
    }

    private var stillstandGrenze: Double { max(Self.stillstand, Self.stillstandLuecken * luecke) }

    /// Gemessene Bytes nach `a` Sekunden Fluss (gerade Linie zwischen zwei Bewegungen)
    private func bytesBei(_ a: Double) -> Double {
        var i = letzte.count - 1
        while i > 0 {
            let (a0, b0) = letzte[i - 1]
            if a0 <= a {
                let (a1, b1) = letzte[i]
                return a1 > a0 ? b0 + (b1 - b0) * (a - a0) / (a1 - a0) : b1
            }
            i -= 1
        }
        return letzte[0].1
    }

    /// Darf eine Zahl erscheinen (die erste, nach einem Stillstand, nach geänderter Größe)?
    private mutating func bereit() -> Bool {
        let frisch = fluss - frischAb
        if frisch < Self.anlauf || frischSchritte < Self.anlaufSchritte { return false }
        let b2 = summe, b1 = bytesBei(fluss - Self.anlauf / 2), b0 = bytesBei(fluss - Self.anlauf)
        let neu = b2 - b1, alt = b1 - b0
        let gleichmaessig = neu > 0 && alt > 0 && max(neu, alt) <= Self.ruhig * min(neu, alt)
        if !gleichmaessig { return frisch >= Self.anlaufHoechstens }
        let juengst = (b2 - b0) / Self.anlauf
        let q = juengst * zeitLang / bytesLang
        if q > Self.ruhig || q < 1 / Self.ruhig {
            // Das Ältere passt nicht zum ruhigen Stück: von diesem Stück aus neu beginnen
            bytesLang = juengst * Self.anlauf; zeitLang = Self.anlauf
            bytesKurz = bytesLang; zeitKurz = zeitLang
            seit = fluss - Self.anlauf
        }
        return true
    }

    private mutating func verbergen(_ z: Zustand) {
        sekunden = nil
        zweifel = 0; zweifelRichtung = 0; halbZeit = nil
        zustand = z
    }

    /// Eine Messung. `t`: Sekunden einer gleichmäßig laufenden Uhr; `gesamt` ≤ 0 = Größe unbekannt.
    /// Danach stehen `sekunden` (nil = keine ehrliche Angabe) und `zustand` bereit.
    mutating func messen(t: Double, geladen: Double, gesamt: Double) {
        guard let vorher = letztGeladen, geladen >= vorher else {
            // Erste Messung, oder der Zähler lief zurück (der Browser hat den Download neu begonnen)
            zuruecksetzen(t)
            letztGeladen = geladen; letztGesamt = gesamt; tTakt = t
            return
        }
        let dt = max(0, t - tTakt)
        tTakt = t
        if gesamt != letztGesamt {
            // Die Größe hat sich geändert: Das gemessene Tempo gilt weiter. Eine gezeigte Zahl wird auf den neuen
            // Rest umgerechnet (gleiches Tempo); ohne Zahl entsteht sie, sobald die Größe bekannt ist.
            let alterRest = letztGesamt - geladen
            letztGesamt = gesamt
            if let s = sekunden, alterRest > 0, gesamt > geladen {
                sekunden = max(1, s * (gesamt - geladen) / alterRest)
                zweifel = 0; zweifelRichtung = 0; halbZeit = nil
            } else {
                verbergen(.anlauf)
            }
        }

        // 1. Tempo: nur wenn sich der Zähler bewegt
        if geladen > vorher {
            let bytes = geladen - vorher
            let abstand = t - tBewegt
            let grenze = stillstandGrenze
            if verankert { luecke += Self.lueckeGewicht * (min(abstand, 2 * luecke) - luecke) }
            if verankert, abstand < grenze {
                let p = geduld
                var w = exp(-abstand / p)
                bytesLang = bytesLang * w + bytes; zeitLang = zeitLang * w + abstand
                w = exp(-abstand / (p * Self.schnell))
                bytesKurz = bytesKurz * w + bytes; zeitKurz = zeitKurz * w + abstand
                w = exp(-abstand / Self.tempoGedaechtnis)
                bytesTempo = bytesTempo * w + bytes; zeitTempo = zeitTempo * w + abstand
                fluss += abstand
                summe += bytes
                frischSchritte += 1
                letzte.append((fluss, summe))
                while letzte.count > 2, letzte[1].0 <= fluss - Self.anlauf { letzte.removeFirst() }
            } else {
                // Die allererste Bewegung, oder die erste nach einem Stillstand: Ihre Bytes gehören zu einer Zeit,
                // die sich nicht messen lässt. Sie setzt nur den Anker; nach einem Stillstand beginnt der Anlauf neu.
                if verankert {
                    frischAb = fluss; frischSchritte = 0
                    letzte = [(fluss, summe)]
                    bytesTempo = 0; zeitTempo = 0
                    verbergen(.steht)
                }
                verankert = true
            }
            letztGeladen = geladen; tBewegt = t
        }

        // 2. Ehrlichkeit
        if gesamt <= 0 { verbergen(.unbekannt); return }
        if geladen >= gesamt { verbergen(.fertig); return }
        let grenze = stillstandGrenze
        // Stille, oder die App selbst hat geschlafen
        if verankert, t - tBewegt >= grenze || dt >= grenze { verbergen(.steht); return }
        if bytesLang <= 0 || zeitLang <= 0 { return }
        let rest = gesamt - geladen

        // 3. Der Countdown
        guard var s = sekunden else {
            guard bereit() else { return }
            let e = rest * zeitLang / bytesLang
            schaetzung = e; sekunden = e
            zustand = .gezeigt
            return
        }
        var e = rest * zeitLang / bytesLang
        schaetzung = e
        let k = 1 + (s - e) / (Self.steuern * max(s, 1))
        s -= dt * min(Self.tempoMax, max(Self.tempoMin, k))
        s = max(s, 1)
        // 4. Hat sich das Tempo für länger geändert?
        let schnellGeschaetzt = bytesKurz > 0 ? rest * zeitKurz / bytesKurz : e
        let richtung = schnellGeschaetzt - s > Self.sprung * s ? 1 : (s - schnellGeschaetzt > Self.sprung * s ? -1 : 0)
        if richtung != 0 {
            if richtung != zweifelRichtung { zweifel = 0; zweifelRichtung = richtung; halbZeit = nil }
            zweifel += dt
        } else {
            zweifel = max(0, zweifel - Self.abbau * dt)
            if zweifel <= 0 { zweifelRichtung = 0 }
        }
        if zweifelRichtung != 0 {
            let faktor = zweifelRichtung > 0 ? Self.schlecht : Self.gut
            var noetig = min(Self.geduldMax, max(Self.geduldMin, faktor * min(s, schnellGeschaetzt) / Self.weitblick))
            noetig = min(noetig, max(Self.jungMin, (fluss - seit) / 2))
            if zweifel < noetig / 2 {
                halbZeit = nil
            } else if halbZeit == nil {
                // Ab hier wird neu gemessen
                halbZeit = t; halbGeladen = geladen
            }
            if zweifel >= noetig, let h = halbZeit {
                if geladen > halbGeladen, t > h {
                    // Die zweite Hälfte des Zweifels wird die neue Grundlage beider Mittel
                    zeitLang = t - h
                    bytesLang = geladen - halbGeladen
                    zeitKurz = zeitLang; bytesKurz = bytesLang
                    seit = fluss - zeitLang
                    e = rest * zeitLang / bytesLang
                    schaetzung = e
                }
                s = max(e, 1)
                zweifel = 0; zweifelRichtung = 0; halbZeit = nil
            }
        } else {
            halbZeit = nil
        }
        sekunden = s
        zustand = .gezeigt
    }

    /// Tempo für die Anzeige (Bytes je Sekunde), ruhiger als ein festes Zeitfenster: Mittel über die letzten
    /// Sekunden Fluss; bleibt der Zähler länger stehen als üblich, sinkt es, und steht der Download, ist es 0.
    func tempo(t: Double) -> Double {
        guard zeitTempo > 0, zustand != .fertig, t - tBewegt < stillstandGrenze else { return 0 }
        let stille = max(0, t - tBewegt - 1.5 * luecke)
        return bytesTempo / (zeitTempo + stille)
    }

    // MARK: Text

    /// (Sekunden, für die der Text steht; Text). Gerundet wird zur nächsten Stufe, die Stufen werden nach oben
    /// gröber: unter 10 s „gleich fertig“, dann 10-Sekunden-Schritte, Minuten, ab einer Stunde 5-Minuten-Schritte.
    /// `kurz`: dasselbe ohne „noch“ („36 Min“), für Stellen, an denen es eng ist.
    static func text(_ s: Double) -> (wert: Double?, text: String, kurz: String) {
        if s >= hoechstens { return (nil, L("noch über 1 Tag"), L("über 1 Tag")) }
        if s < 10 { return (5, L("gleich fertig"), L("gleich fertig")) }
        if s < 55 {
            let x = Int(s / 10 + 0.5) * 10
            return (Double(x), L("noch %@ Sek", x), L("%@ Sek", x))
        }
        if s < 3570 {
            let m = max(1, Int(s / 60 + 0.5))
            return (Double(m) * 60, L("noch %@ Min", m), L("%@ Min", m))
        }
        let m = Int(s / 300 + 0.5) * 5
        let h = m / 60, mm = m % 60
        return (Double(m) * 60, mm > 0 ? L("noch %@ Std %@ Min", h, mm) : L("noch %@ Std", h), mm > 0 ? L("%@ Std %@ Min", h, mm) : L("%@ Std", h))
    }

    /// Kurz für die kleine Notch, gleich gerundet: „36m“, ab einer Stunde „1h 05m“ (wie der Timer mit „Nur Minuten“)
    static func kleinText(_ s: Double) -> String {
        guard let wert = text(s).wert else { return "" }
        let m = Int(wert / 60 + 0.5)
        return m >= 60 ? "\(m / 60)h " + String(format: "%02dm", m % 60) : "\(m)m"
    }
}

/// Minuten in der kleinen Notch, mit eigener Schwelle: an ab 2 min 30 s, aus unter 2 min, aus ohne Zahl.
/// So flackert die Anzeige um die 2 Minuten nicht.
struct RestKlein {
    private(set) var sichtbar = false

    mutating func text(_ s: Double?) -> String {
        guard let s, s < Restzeit.hoechstens else { sichtbar = false; return "" }
        if s >= Restzeit.kleinAn { sichtbar = true } else if s < Restzeit.kleinAus { sichtbar = false }
        return sichtbar ? Restzeit.kleinText(s) : ""
    }
}

/// Eine Zahl für mehrere laufende Downloads: wann der LETZTE fertig ist, also der größte Countdown.
/// Steht einer, lässt sich das Ende nicht sagen: keine Zahl. Einer im Anlauf hält die Zahl nur zurück, solange
/// noch keine dasteht. Downloads ohne bekannte Größe und fertige zählen nicht mit.
struct RestGesamt {
    private(set) var sichtbar = false

    mutating func wert(_ l: [Restzeit]) -> Double? {
        let werte = l.compactMap { $0.zustand == .gezeigt ? $0.sekunden : nil }
        let steht = l.contains { $0.zustand == .steht }, anlauf = l.contains { $0.zustand == .anlauf }
        if steht || werte.isEmpty || (!sichtbar && anlauf) { sichtbar = false; return nil }
        sichtbar = true
        return werte.max()
    }
}
