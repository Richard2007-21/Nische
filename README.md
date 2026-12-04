# Nische

Private Notch-App für macOS: Now Playing, eigene Lautstärke- und Helligkeitsanzeige, KI-Status.

- Bauen: `./build.sh` (legt `~/Applications/Nische.app` an)
- Bildprüfung ohne Bildschirmaufnahme: `Nische --render <Ordner>`
- Now Playing über `Vendor/mediaremote-adapter` (BSD-3, github.com/ungive/mediaremote-adapter)
- KI-Erkennung aus Threepoint, Einstellungsbausteine aus BarDrop
- Plugins: Schnittstelle in `Plugins.md`, Beispiele in `Plugins/`
- Diktat nach der App Handy: Engine transcribe.cpp (MIT, github.com/handy-computer/transcribe.cpp) als fertig gebaute Bibliotheken in `Vendor/transcribe/lib` (arm64, Metal). Neu bauen nur bei einer neuen Version: `Vendor/transcribe/bauen.sh` (braucht uv). Modell-Katalog: `Resources/diktat-katalog.json`, erzeugt mit `Resources/katalog.py` aus Handys `catalog.json`.
