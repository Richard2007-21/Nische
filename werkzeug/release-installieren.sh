#!/bin/bash
# Installiert die aktuelle Nische von GitHub (dieselbe DMG, die alle herunterladen) nach ~/Applications.
#
# Wozu: ./build.sh legt einen lokalen Bau nach ~/Applications. Der ist zum Ausprobieren gedacht, sucht
# Updates über Git und ist anders signiert. Nach dem Push und einem grünen Lauf von „Bauen & Release“
# stellt dieses Skript den Mac wieder auf genau die Fassung von GitHub um. Die aktualisiert sich danach
# selbst (Einstellungen → Über Nische).
#
# Aufruf: ./werkzeug/release-installieren.sh
set -euo pipefail

URL=https://github.com/Richard2007-21/Nische/releases/latest/download/Nische.dmg
ZIEL="$HOME/Applications/Nische.app"
ARBEIT=$(mktemp -d)
PUNKT="$ARBEIT/dmg"
trap 'hdiutil detach "$PUNKT" -quiet 2>/dev/null || true; rm -rf "$ARBEIT"' EXIT

echo "==> Lade $URL"
curl -fsSL -o "$ARBEIT/Nische.dmg" "$URL"
mkdir -p "$PUNKT"
hdiutil attach "$ARBEIT/Nische.dmg" -nobrowse -readonly -noautoopen -mountpoint "$PUNKT" -quiet
NEU="$PUNKT/Nische.app"
[ -d "$NEU" ] || { echo "Keine Nische.app in der DMG" >&2; exit 1; }

INFO="$NEU/Contents/Info.plist"
[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$INFO")" = de.johann.nische ] || { echo "Falsche App in der DMG" >&2; exit 1; }
codesign --verify --deep "$NEU" || { echo "Signatur der App stimmt nicht" >&2; exit 1; }
FASSUNG="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO") (Bau $(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$INFO"), Commit $(/usr/libexec/PlistBuddy -c 'Print :NischeCommit' "$INFO"))"
echo "==> GitHub-Fassung: Nische $FASSUNG"

# Laufende Nische ordentlich beenden (der Wächter öffnet sie dann nicht wieder)
if pgrep -x Nische >/dev/null; then
  osascript -e 'tell application id "de.johann.nische" to quit' >/dev/null 2>&1 || true
  for _ in $(seq 1 50); do pgrep -x Nische >/dev/null || break; sleep 0.2; done
fi

mkdir -p "$HOME/Applications"
rm -rf "$ZIEL"
ditto "$NEU" "$ZIEL"
xattr -dr com.apple.quarantine "$ZIEL" 2>/dev/null || true
echo "==> Installiert: $ZIEL"

# Mit sauberer Umgebung starten (siehe starten.sh)
"$(dirname "$0")/starten.sh" "$ZIEL"
echo "Fertig: Nische $FASSUNG läuft."
