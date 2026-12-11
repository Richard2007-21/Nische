import AppKit

/// Wach halten auch bei zugeklapptem MacBook (Richard 07.12.2026, in den Einstellungen, Voreinstellung an).
///
/// Beim Zuklappen schläft ein MacBook immer ein, auch mit Sperren gegen den Ruhezustand. Verhindern kann das nur
/// `pmset -a disablesleep 1`, und das braucht Administratorrechte. Deshalb wird einmal (mit Passwort) eine kleine Regel
/// angelegt, die genau diese zwei Befehle ohne Passwort erlaubt: `/etc/sudoers.d/nische-wach`. Danach schaltet Nische
/// den Schlaf nur ab, solange eine KI arbeitet, und gleich danach wieder an. Beim Start und Beenden wird er immer
/// wieder eingeschaltet, falls er noch aus war (z. B. nach einem Absturz). Unter 10 % Akku ohne Netzteil bleibt er an.
enum Zugeklappt {
    static let regel = "/etc/sudoers.d/nische-wach"
    private static let pmset = "/usr/bin/pmset"
    private static let schlange = DispatchQueue(label: "Nische.Zugeklappt")
    /// Hat Nische den Schlaf gerade abgeschaltet? (in den Einstellungen gemerkt, damit es auch nach einem Absturz zurückgeht)
    static let merker = "aiWachGesetzt"

    static var eingerichtet: Bool { FileManager.default.fileExists(atPath: regel) }

    /// Schlaf beim Zuklappen ab- oder wieder einschalten. Tut nichts, wenn es schon so ist.
    @MainActor static func setze(_ wach: Bool) {
        guard wach != UserDefaults.standard.bool(forKey: merker) else { return }
        guard !wach || eingerichtet else { return }
        UserDefaults.standard.set(wach, forKey: merker)
        schlange.async { ausfuehren(wach) }
    }

    /// Beim Start und Beenden: auf jeden Fall wieder normal schlafen lassen, falls Nische es abgeschaltet hatte
    static func zuruecksetzen(warten: Bool) {
        guard UserDefaults.standard.bool(forKey: merker) else { return }
        UserDefaults.standard.set(false, forKey: merker)
        if warten { schlange.sync { ausfuehren(false) } } else { schlange.async { ausfuehren(false) } }
    }

    private static func ausfuehren(_ wach: Bool) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        p.arguments = ["-n", pmset, "-a", "disablesleep", wach ? "1" : "0"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do {
            try p.run(); p.waitUntilExit()
            Probe.logAnywhere("zugeklappt wach=\(wach) status=\(p.terminationStatus)")
        } catch {
            // Nie gestartet: terminationStatus löst dann eine Ausnahme aus, die Swift nicht fangen kann
            Probe.logAnywhere("zugeklappt wach=\(wach) nicht gestartet: \(error)")
        }
    }

    /// Einmal einrichten: fragt nach dem Passwort und legt die Regel an. Rückgabe: Fehlertext oder nil.
    static func einrichten() -> String? {
        let nutzer = NSUserName()
        guard nutzer.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil else { return L("Unbekannter Benutzername") }
        let inhalt = "\(nutzer) ALL=(root) NOPASSWD: \(pmset) -a disablesleep 0, \(pmset) -a disablesleep 1\\n"
        let befehl = "t=$(/usr/bin/mktemp) && /usr/bin/printf '\(inhalt)' > \"$t\" && /usr/sbin/visudo -cf \"$t\" >/dev/null"
            + " && /usr/bin/install -m 0440 -o root -g wheel \"$t\" \(regel); r=$?; /bin/rm -f \"$t\"; exit $r"
        return admin(befehl)
    }

    /// Regel wieder entfernen (und Schlaf sicher wieder einschalten)
    static func entfernen() -> String? {
        admin("\(pmset) -a disablesleep 0; /bin/rm -f \(regel)")
    }

    private static func admin(_ befehl: String) -> String? {
        let quelle = "do shell script \"\(befehl.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\" with administrator privileges"
        var fehler: NSDictionary?
        NSAppleScript(source: quelle)?.executeAndReturnError(&fehler)
        if let f = fehler {
            if (f[NSAppleScript.errorNumber] as? Int) == -128 { return L("Abgebrochen") }
            return f[NSAppleScript.errorMessage] as? String ?? "Fehler"
        }
        return nil
    }

    /// Akku fast leer und kein Netzteil: dann lieber schlafen lassen.
    /// Höchstens einmal je Minute neu gelesen: Gefragt wird bei jedem Durchlauf des KI-Monitors, solange ein Chat arbeitet.
    @MainActor static var akkuZuKnapp: Bool {
        let jetzt = Date()
        if let g = akkuGelesen, abs(jetzt.timeIntervalSince(g.wann)) < 60 { return g.knapp }
        var knapp = false
        if let b = BatteryWatcher.read() { knapp = !b.plugged && b.level < 10 }
        akkuGelesen = (jetzt, knapp)
        return knapp
    }
    @MainActor private static var akkuGelesen: (wann: Date, knapp: Bool)?
}
