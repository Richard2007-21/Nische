import Foundation

/// Sprache der App (Richard 11.12.2026): Deutsch oder Englisch. Standard ist die Sprache des Macs: Deutsch, wenn
/// macOS auf Deutsch steht, sonst Englisch. Die Texte stehen im Code auf Deutsch und laufen durch `L(...)`;
/// die englischen stehen in `Uebersetzung.swift`. Ein Wechsel gilt nach einem Neustart von Nische.
enum Sprache {
    /// "system", "de" oder "en"
    static var gewaehlt: String { UserDefaults.standard.string(forKey: Pref.sprache) ?? "system" }

    /// Beim Start festgelegt, damit nicht mitten im Betrieb Deutsch und Englisch gemischt erscheinen
    static let englisch: Bool = {
        switch gewaehlt {
        case "de": return false
        case "en": return true
        default: return !systemDeutsch
        }
    }()

    /// Steht macOS auf Deutsch? (erste bevorzugte Sprache, nicht die von Nische gesetzte)
    static var systemDeutsch: Bool {
        let erste = (UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleLanguages"] as? [String])?.first
            ?? Locale.preferredLanguages.first ?? "de"
        return erste.hasPrefix("de")
    }

    /// Für Datums- und Zahlenformate
    static var locale: Locale { Locale(identifier: englisch ? "en_US" : "de_DE") }

    static func text(_ deutsch: String) -> String {
        guard englisch else { return deutsch }
        return Uebersetzung.englisch[deutsch] ?? deutsch
    }
}

/// Deutscher Text → Text in der Sprache der App. Mit Werten: `%@` im Text steht für den nächsten Wert,
/// `%1$@`, `%2$@` … für einen bestimmten (falls das Englische die Reihenfolge ändert).
func L(_ deutsch: String) -> String { Sprache.text(deutsch) }

/// Derselbe deutsche Text mit anderer Bedeutung: Das Englische steht unter einem eigenen Schlüssel, z. B. „Laden“
/// als Akku („Charging“) und als Knopf für ein Sprachmodell („Download“), „Verlauf“ als Farbverlauf und als Liste.
func L(_ deutsch: String, schluessel: String) -> String {
    guard Sprache.englisch else { return deutsch }
    return Uebersetzung.englisch[schluessel] ?? Uebersetzung.englisch[deutsch] ?? deutsch
}

func L(_ deutsch: String, _ werte: Any...) -> String {
    let muster = Sprache.text(deutsch)
    var aus = ""
    var naechster = 0
    var i = muster.startIndex
    while i < muster.endIndex {
        let c = muster[i]
        guard c == "%" else { aus.append(c); i = muster.index(after: i); continue }
        let j = muster.index(after: i)
        guard j < muster.endIndex else { aus.append(c); break }
        if muster[j] == "%" { aus.append("%"); i = muster.index(after: j); continue }
        if muster[j] == "@" {
            if naechster < werte.count { aus += String(describing: werte[naechster]) }
            naechster += 1
            i = muster.index(after: j); continue
        }
        // %2$@
        var k = j, zahl = ""
        while k < muster.endIndex, muster[k].isNumber { zahl.append(muster[k]); k = muster.index(after: k) }
        if !zahl.isEmpty, k < muster.endIndex, muster[k] == "$" {
            let l = muster.index(after: k)
            if l < muster.endIndex, muster[l] == "@", let n = Int(zahl), n >= 1, n <= werte.count {
                aus += String(describing: werte[n - 1])
                i = muster.index(after: l); continue
            }
        }
        aus.append(c); i = j
    }
    return aus
}
