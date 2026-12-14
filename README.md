<p align="center">
  <img src="docs/bilder/symbol.png" width="128" alt="Nische">
</p>

<h1 align="center">Nische</h1>

<p align="center">
  Macht aus der Notch deines MacBooks eine Anzeige.<br>
  Musik, Lautstärke, Termine, Diktat und mehr, genau dort, wo du ohnehin hinsiehst.
</p>

<p align="center">
  <b>Deutsch</b> · <a href="docs/README.en.md">English</a>
</p>

<p align="center">
  <a href="https://github.com/Richard2007-21/Nische/releases/latest/download/Nische.dmg"><b>Download</b></a>
  &nbsp;·&nbsp;
  <a href="https://github.com/Richard2007-21/Nische/releases/latest">Was ist neu</a>
  &nbsp;·&nbsp;
  <a href="Plugins.md">Plugins schreiben</a>
</p>

<p align="center">
  <a href="https://github.com/Richard2007-21/Nische/releases/latest"><img src="https://img.shields.io/github/v/release/Richard2007-21/Nische?label=Version&labelColor=0A84FF&color=2E3543" alt="Version"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-2E3543?labelColor=5E5CE6" alt="macOS 26 oder neuer">
  <img src="https://img.shields.io/badge/Apple%20Silicon-D97706" alt="Apple Silicon">
</p>

<p align="center">
  <img src="docs/animationen/musik.gif" width="720" alt="Musik startet: links das Cover, rechts die Wellenform, darunter kurz der Titel. Unter dem Zeiger öffnet sich die Notch zum Player">
</p>

---

## So funktioniert es

Nische legt ein schwarzes Fenster genau über die Notch. Solange nichts passiert, siehst du davon nichts. Läuft Musik, steht links das Cover und rechts eine kleine Wellenform. Fahr mit dem Zeiger auf die Notch oder wisch mit zwei Fingern nach unten, und sie öffnet sich zum Player.

Drückst du die Lautstärke- oder Helligkeitstasten, wächst die Notch kurz in die Breite und zeigt den Stand, statt der großen Anzeige von macOS mitten im Bild. Genauso melden sich Termine, der Ladestand, Kopfhörer und der Fokus.

## Was es kann

Nische zeigt den laufenden Titel mit Player, ersetzt die Anzeigen für Lautstärke und Helligkeit, kündigt Termine an und zeigt geöffnet deinen Tag, stellt einen Timer, meldet Akku, Kopfhörer, Fokus und Downloads und setzt Sprache in Text um (ganz auf deinem Mac). Dazu kommen der Status deiner KI-Chats und Plugins, mit denen du die Notch selbst erweiterst. Es gibt kein Konto und kein Tracking.

## Installation

1. [**Nische.dmg laden**](https://github.com/Richard2007-21/Nische/releases/latest/download/Nische.dmg) und öffnen.
2. Nische im Fenster auf den Ordner **Programme** ziehen.
3. Nische aus dem Ordner Programme öffnen.

Nische braucht macOS 26 oder neuer und einen Mac mit Apple Silicon. Hat der Bildschirm keine Notch, zeichnet Nische eine an die Menüleiste.

> [!NOTE]
> **Eine Warnung beim ersten Start?** macOS zeigt sie bei jeder App, die nicht über Apples bezahltes Entwicklerprogramm notarisiert ist. Sie heißt nicht, dass etwas Schädliches gefunden wurde. Die DMG baut [GitHub Actions](https://github.com/Richard2007-21/Nische/actions) direkt aus diesem Quelltext.
>
> Einmal erlauben: Meldung schließen, dann **Systemeinstellungen → Datenschutz & Sicherheit → Dennoch öffnen**.

Beim ersten Start fragt Nische nach den Freigaben, die es für die jeweilige Funktion braucht (Bedienungshilfen für die Tasten, Kalender, Mikrofon für das Diktat). Danach hält sich Nische selbst aktuell: Es sucht alle paar Stunden nach einer neuen Version und installiert sie, wenn der Mac gerade nicht benutzt wird. Abschalten kannst du das in Einstellungen → Über Nische.

## Funktionen

Alle Animationen sind echte Bildschirmaufnahmen; aufgenommen wurden nur das Hintergrundbild und Nische, ohne Menüleiste.

### Kalender

Kurz vor einem Termin meldet sich die Notch, und solange er läuft, zeigt sie, wie viel Zeit noch bleibt. Was links und rechts steht, wählst du selbst: Name, Uhrzeit, Restzeit oder ein Ring. Geöffnet siehst du deinen Tag mit den nächsten Terminen, an freien Tagen das Wetter. Auf Wunsch sagt Nische dir auch, wann du losmusst, mit Fahrzeit und Puffer.

<p align="center">
  <img src="docs/animationen/kalender.gif" width="720" alt="Die Notch zeigt einen Termin mit Restzeit und öffnet sich zur Tagesübersicht">
</p>

### KI-Status

Arbeitet deine KI in T3 Code oder Claude Code, zeigen drei Punkte in der Notch, ob sie gerade denkt, ein Werkzeug benutzt, auf dich wartet oder fertig ist. Geöffnet stehen alle Chats mit Modell und Zustand, dazu dein Sitzungs- und Wochenlimit. Läuft nebenbei Musik oder ein Timer, zeigt die Notch beides gleichzeitig.

<p align="center">
  <img src="docs/animationen/ki.gif" width="720" alt="Die Notch zeigt, dass eine KI arbeitet und fertig ist, und öffnet sich zur Liste der Chats mit Sitzungs- und Wochenlimit">
</p>

### Timer

Die Dauer stellst du am Lineal ein, dann zählt die Notch herunter: links eine Uhr, die zeigt, wie weit der Timer ist, rechts die Restzeit, auf Wunsch nur in Minuten. Am Ende klingelt sie mit einem Ton deiner Wahl oder hält stattdessen die Musik an. Für längeres Arbeiten gibt es einen Pomodoro-Timer mit Pausen und Sitzungen.

<p align="center">
  <img src="docs/animationen/timer.gif" width="720" alt="Am Lineal wird ein Timer gestellt und gestartet, die Notch zählt herunter und klingelt am Ende">
</p>

### Und noch vieles mehr

<p align="center">
  <img src="docs/animationen/meldungen.gif" width="720" alt="Die Notch beim Diktat mit Mikrofon und Pegel, danach meldet sie den Fokus und einen Download mit Ring und Haken">
</p>

* **Diktat:** Taste drücken, sprechen, der Text steht am Cursor. Die Erkennung läuft ganz auf deinem Mac, auf Wunsch geht der Text direkt an deine KI.
* **Lautstärke und Helligkeit:** eine schlanke Anzeige in der Notch statt der großen von macOS mitten im Bild.
* **Akku und Kopfhörer:** Laden, schwacher Akku und Stromsparmodus, verbundene AirPods mit ihrem Akkustand.
* **Fokus:** Symbol und Name, sobald du einen Fokus ein- oder ausschaltest.
* **Downloads:** ein Ring, der sich füllt, wie bei AirDrop auf dem iPhone; ein Klick zeigt die Datei im Finder.
* **Ablage:** Dateien auf die Notch ziehen, dort sammeln, teilen, per AirDrop senden oder in Ordner legen.
* **Zwei Funktionen nebeneinander:** Laufen zwei Dinge gleichzeitig, zeigt die Notch beide, klein wie geöffnet.
* **Sperrbildschirm und Zwischenablage:** Töne beim Sperren, kurzer Hinweis beim Kopieren.
* **Plugins:** Erweitere die Notch selbst, zum Beispiel mit Spielständen oder einer Stundenuhr. Eine Anleitung für eine KI liegt bei.

Alles lässt sich in den Einstellungen an- und ausschalten und anpassen.

<p align="center">
  <img src="docs/bilder/einstellungen.jpg" width="70%" alt="Das Einstellungsfenster auf der Seite „Allgemein“">
</p>

## Alle Funktionen

<details>
<summary><b>Jede Funktion anzeigen</b></summary>


**Notch**
* Öffnet sich beim Darüberfahren (Verzögerung einstellbar) oder mit einem Wisch nach unten; ein Wisch nach oben blendet die laufende Anzeige aus
* Blendet sich im Vollbild und in Mission Control aus, auf Wunsch auch in Bildschirmaufnahmen
* Heller Rand vor dunklem Hintergrund: automatisch, immer oder nie
* Leichtes Klopfen im Trackpad beim Öffnen und an den Enden der Regler
* Auf dem eingebauten Bildschirm oder dem Hauptbildschirm; ohne echte Notch zeichnet Nische eine an die Menüleiste

**Jetzt läuft**
* Cover, Titel und Wellenform, geöffnet ein Player mit Fortschritt, Zurück, Pause, Weiter und Favoriten-Stern für Apple Music
* Quelle wählbar: was macOS gerade meldet, Apple Music, Spotify oder eine bestimmte App
* Farbe von Wellenform und Fortschrittsbalken einzeln: monochrom, farbig oder als Verlauf aus dem Cover
* Neuer Titel erscheint kurz unter der Notch; zur Seite wischen wechselt den Titel
* Auf Wunsch eine Wellenform, die im Takt des Tons schwingt

**Ton und Display**
* Eigene Anzeige für Lautstärke und Helligkeit statt der von macOS, mit Balken in Weiß, Akzentfarbe oder Leuchten, Prozentzahl und Name
* Bei der Lautstärke auf Wunsch das Symbol des Geräts (AirPods, Kopfhörer, Lautsprecher)

**Kalender**
* Kündigt Termine vorher an und zeigt sie, während sie laufen; was links und rechts steht, wählst du selbst (Name, Uhrzeit, Restzeit, Ring)
* Geöffnet: dein Tag mit den nächsten Terminen, Monatsansicht, Wetter an leeren Tagen; ein Klick öffnet den Termin im Kalender
* „Zeit zu gehen“ mit Fahrzeit, Puffer und Ton; stündlicher Gong
* Kalender einzeln ein- und ausschaltbar

**Timer**
* Dauer am Lineal einstellen, Rest läuft in der Notch
* Klingelton wählbar, auch ein eigener, oder stattdessen die Wiedergabe anhalten

**Mitteilungen**
* Akku: Laden, schwacher Akku (Schwelle und Ton wählbar), Stromsparmodus
* Kopfhörer: Verbinden mit passendem Symbol je Gerät und Akkustand
* Fokus: Symbol und Name beim Ein- und Ausschalten
* Downloads aus dem Browser mit Ring, der sich füllt; geöffnet eine Liste mit Stopp, Klick zeigt die Datei im Finder
* Töne beim Sperren und Entsperren

**Diktat**
* Kürzel drücken, sprechen, der Text landet am Cursor (Voreinstellung: Fn halten oder antippen)
* Die Erkennung läuft ganz auf dem Mac; Sprachmodelle lädst du in den Einstellungen, auch ein eigenes per Link
* Sprache automatisch oder fest, Verlauf der Texte, Ton des Macs während der Aufnahme stumm
* Mit der KI sprechen: eigenes Kürzel, der Text geht in den offenen Chat

**KI-Status**
* Zeigt, ob deine KI gerade denkt, ein Werkzeug benutzt, wartet oder fertig ist, als drei Punkte in der Notch
* Liest dafür die Protokolle von T3 Code und Claude Code auf deinem Mac
* Linke und rechte Seite einzeln einstellbar: Symbol, Modell, Animation, Limits, Arbeitszeit
* Töne für Wartet, Fertig, Fehler und Limit

**Plugins**
* Kleine Erweiterungen in JavaScript mit festen Bereichen: links, rechts, eine Zeile darunter und eine geöffnete Ansicht
* Installieren per Doppelklick auf eine `.nische`-Datei; Rechte (Netz, Programme, Zwischenablage) werden vorher gezeigt
* Zwei Beispiele liegen bei (Kurzzeitwecker, Systemlast). Wie du eigene schreibst: [Plugins.md](Plugins.md)

</details>

## Bedienung

<details>
<summary><b>Gesten und Tasten anzeigen</b></summary>


| Eingabe | Wirkung |
|---|---|
| Zeiger auf die Notch | Öffnet sie (Verzögerung in Einstellungen → Allgemein) |
| Mit zwei Fingern nach unten wischen | Öffnet die Notch |
| Mit zwei Fingern nach oben wischen | Blendet die laufende Anzeige aus |
| Zur Seite wischen | Nächster oder voriger Titel; im Timer verstellt es die Dauer |
| Rechtsklick auf die Notch | Menü mit Einstellungen und Beenden |
| Lautstärke- und Helligkeitstasten | Zeigen den Stand in der Notch |
| `Fn` | Diktat starten und beenden (in Einstellungen → Diktat änderbar) |
| `⌃⌥` | Mit der KI sprechen (in Einstellungen → KI-Status änderbar) |
| `↩`, `esc` | Während der Aufnahme: umsetzen, verwerfen |
| `⌘,` | Einstellungen |

</details>

## Datenschutz

Nische sammelt keine Daten und sendet nichts über dich. Einstellungen, Diktat-Verlauf, Sprachmodelle und Plugins liegen nur auf deinem Mac in `~/Library/Application Support/Nische`. Das Diktat setzt deine Stimme auf dem Mac um, der Ton verlässt ihn nicht.

Ins Netz geht Nische nur dafür: zu GitHub für Updates (abschaltbar), zu Open-Meteo für das Wetter an leeren Tagen (mit deinem ungefähren Standort, wenn du das einschaltest), zu Apple Karten für die Fahrzeit zu einem Termin, zu Hugging Face, wenn du ein Sprachmodell lädst, und wohin ein Plugin will, dem du das Netz erlaubt hast.

<details>
<summary><b>Diagnoseprotokoll (standardmäßig aus)</b></summary>

In Einstellungen → Über Nische kannst du ein Diagnoseprotokoll einschalten, nach einem Hinweis, was es festhält. Es bleibt in `~/Library/Logs/Nische` auf deinem Mac und wird nie gesendet. Nur „Protokoll sichern“ legt eine Textdatei an, die du selbst weitergeben kannst. Ausschalten löscht das Protokoll.

</details>

## Für Entwickler

<details>
<summary><b>Selbst bauen und Aufbau des Projekts</b></summary>

### Selbst bauen

```bash
git clone https://github.com/Richard2007-21/Nische.git
cd Nische
./build.sh                       # baut nach ~/Applications/Nische.app
NISCHE_DMG=build ./build.sh      # baut build/Nische.app und build/Nische.dmg
```

Zum Bauen braucht es Xcode 26 oder neuer. Jeder Push auf `main` baut die App, startet sie zur Probe und legt die DMG ins Release der Version aus [`Resources/VERSION`](Resources/VERSION). Mit den Geheimnissen `NISCHE_SIGNING_P12` und `NISCHE_SIGNING_PASSWORD` im Repository werden Releases mit einem festen Zertifikat signiert, damit macOS Freigaben wie die Bedienungshilfen über Updates behält; ohne sie ad hoc ([`werkzeug/signieren.sh`](werkzeug/signieren.sh)).

Eine selbst gebaute App aktualisiert sich aus dem Projektordner (git pull und neu bauen), eine aus der DMG lädt das neueste Release. Beides steckt in [`Aktualisieren.swift`](Sources/Nische/Aktualisieren.swift).

### Aufbau

* `Sources/Nische`: die App (Swift, SwiftUI und AppKit), mit den Ordnern `Diktat`, `KI`, `Plugins` und `Timer`
* `Plugins`: Beispiel-Plugins, die in die App kopiert werden; die Schnittstelle steht in [Plugins.md](Plugins.md)
* `Vendor/mediaremote-adapter`: liest „Jetzt läuft“ von macOS
* `Vendor/transcribe`: Sprach-Engine für das Diktat als fertig gebaute Bibliotheken; neu bauen mit `Vendor/transcribe/bauen.sh` (braucht uv)
* `dmg`: Installationsfenster der DMG
* Bildprüfung ohne Bildschirmaufnahme: `Nische --render <Ordner>`

</details>

## Dank

Nische nutzt diese Projekte:

* [**transcribe.cpp**](https://github.com/handy-computer/transcribe.cpp) (MIT): Engine für das Diktat.
* [**mediaremote-adapter**](https://github.com/ungive/mediaremote-adapter) (BSD-3): „Jetzt läuft“ von macOS.
* [**Open-Meteo**](https://open-meteo.com): Wetterdaten.

Die Lizenzen des mitgelieferten fremden Codes liegen in [`Vendor/mediaremote-adapter/LICENSE`](Vendor/mediaremote-adapter/LICENSE), [`Vendor/transcribe/LICENSE`](Vendor/transcribe/LICENSE) und [`Vendor/transcribe/THIRD-PARTY-LICENSES.md`](Vendor/transcribe/THIRD-PARTY-LICENSES.md). Nische ist ein eigenständiges Projekt und mit keinem dieser Projekte verbunden.
