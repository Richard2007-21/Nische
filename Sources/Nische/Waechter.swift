import AppKit

/// Hält Nische am Laufen (Richard 11.12.2026: „mach, dass die App nie wieder abstürzen kann“).
///
/// Ein kleiner Hilfsprozess (`/bin/sh`) liest an einer Leitung, deren anderes Ende nur Nische hält. Beim
/// bewussten Beenden (Menü, ⌘Q, Abmelden, Update, `kill`) schreibt Nische „q“ hinein, und der Wächter endet
/// still. Stirbt Nische dagegen (Absturz, von einem anderen Programm mit SIGKILL beendet), schließt das System
/// die Leitung ohne „q“: Der Wächter wartet, bis der Prozess weg ist, und öffnet die App nach 2 s neu.
///
/// Der Wächter läuft mit leerer Umgebung. Programme wie T3 Code beenden alles, was sie an ihren Variablen
/// erkennen (so verschwand Nische am 11.12.2026 zweimal); den Wächter und die von ihm neu geöffnete App
/// erkennen sie nicht mehr.
///
/// Häufen sich die Neustarts (drei in zehn Minuten), bleibt der Wächter aus: Ein Fehler, der Nische gleich
/// nach dem Start abstürzen lässt, soll den Mac nicht in einer Schleife beschäftigen.
@MainActor
enum Waechter {
    private static var leitung: FileHandle?
    private static var prozess: Process?
    private static let schluessel = "waechterNeustarts"
    private static let grenze = 3
    private static let zeitraum: TimeInterval = 600

    /// Beim Start (nicht im Probelauf): ältere Nische beenden, dann den Wächter aufstellen
    static func start() {
        andereBeenden()
        let d = UserDefaults.standard
        guard CommandLine.arguments.contains("--neustart") else {
            // Von Hand gestartet: Die Zählung beginnt von vorn
            d.removeObject(forKey: schluessel)
            aufstellen()
            return
        }
        let jetzt = Date()
        var neustarts = (d.array(forKey: schluessel) as? [Date] ?? []).filter { jetzt.timeIntervalSince($0) < zeitraum }
        neustarts.append(jetzt)
        d.set(neustarts, forKey: schluessel)
        Diagnose.notiz("app", "Neu gestartet vom Wächter (\(neustarts.count). Mal in 10 Minuten)")
        if neustarts.count >= grenze {
            Diagnose.notiz("app", "Wächter aus: \(grenze) Neustarts in 10 Minuten")
            return
        }
        aufstellen()
    }

    /// Beim bewussten Beenden: Der Wächter soll Nische nicht wieder öffnen
    static func abmelden() {
        guard let l = leitung else { return }
        try? l.write(contentsOf: Data("q\n".utf8))
        try? l.close()
        leitung = nil
    }

    private static func aufstellen() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", skript, "sh", Bundle.main.bundlePath, String(getpid())]
        p.environment = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        let rohr = Pipe()
        p.standardInput = rohr
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            // Das Leseende gehört jetzt dem Wächter; hielte Nische es offen, wäre das harmlos, aber unnötig
            try? rohr.fileHandleForReading.close()
            leitung = rohr.fileHandleForWriting
            prozess = p
        } catch {
            Diagnose.notiz("app", "Wächter nicht gestartet: \(error.localizedDescription)")
        }
    }

    // $1 = Pfad der App, $2 = Prozessnummer von Nische. `read` kehrt mit „q“ zurück oder, wenn die Leitung
    // ohne „q“ endet, leer: dann ist Nische weg oder gerade am Sterben.
    private static let skript = """
    read -r wort
    [ "$wort" = q ] && exit 0
    while kill -0 "$2" 2>/dev/null; do sleep 0.2; done
    sleep 2
    exec /usr/bin/open "$1" --args --neustart
    """

    /// Läuft schon eine ältere Nische (etwa die aus der DMG in /Applications neben einer selbst gebauten in
    /// ~/Applications), beendet sie sich: Zwei Notches übereinander fingen beide dieselben Tasten ab. Nur
    /// ältere, damit sich zwei gleichzeitig gestartete nicht gegenseitig beenden. Ordentlich beenden (kein
    /// SIGKILL), sonst öffnete ihr Wächter sie gleich wieder.
    private static func andereBeenden() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        let ich = NSRunningApplication.current
        let meinStart = ich.launchDate ?? Date()
        for a in NSRunningApplication.runningApplications(withBundleIdentifier: id) where a.processIdentifier != ich.processIdentifier {
            let start = a.launchDate ?? .distantPast
            guard start < meinStart || (start == meinStart && a.processIdentifier < ich.processIdentifier) else { continue }
            Diagnose.notiz("app", "Ältere Nische beendet: \(a.bundleURL?.path ?? "?")")
            a.terminate()
        }
    }
}
