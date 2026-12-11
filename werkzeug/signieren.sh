#!/bin/bash
# Signiert Nische.app. Mit fester Signatur, wenn ein Zertifikat da ist, sonst ad hoc.
#
#     werkzeug/signieren.sh pfad/Nische.app
#
# Warum: Ad hoc erkennt macOS die App am Fingerabdruck ihres Codes. Jede neue Fassung ist für macOS dann eine
# andere App und fragt Freigaben (Bedienungshilfen, Kalender, Mikrofon) neu ab, zum Beispiel nach jedem Update.
# Mit einem festen Zertifikat erkennt macOS die App an der Unterschrift und behält die Freigaben.
#
# Woher das Zertifikat kommt (der Reihe nach):
# 1. GitHub Actions: Geheimnisse NISCHE_SIGNING_P12 (Base64 der .p12) und NISCHE_SIGNING_PASSWORD. Es wird in
#    einen eigenen Schlüsselbund nur für diesen Lauf geladen. Das Zertifikat heißt „Nische Signatur“.
# 2. Auf dem eigenen Mac mit der Datei der Signatur (Ordner NISCHE_SIGNATUR_ORDNER, sonst
#    ~/Desktop/Ki/Nische-GitHub/Signatur mit Nische-Signatur.p12 und NISCHE_SIGNING_PASSWORD.txt): wie 1, also
#    dieselbe Signatur wie die DMG von GitHub. Sonst bekäme jeder Wechsel zwischen eigenem Bau und GitHub-Fassung
#    für macOS eine andere App, und die Bedienungshilfen müssten jedes Mal neu erlaubt werden (11.12.2026).
# 3. Identität aus dem Schlüsselbund (NISCHE_SIGN_ID, sonst „BarDrop Signatur“).
# 4. Sonst ad hoc.
#
# Der geheime Schlüssel gehört nie ins Repository und nie in den geteilten iCloud-Ordner: Wer ihn hat, könnte Apps
# bauen, die macOS (und das Update von Nische) für Nische hält.
set -euo pipefail

APP_DIR="$1"
IDENTITY="-"
TEMP_KEYCHAIN=""
P12=""

# Als Liste, nicht als Text: Pfade mit Leerzeichen blieben sonst nicht ganz
ORIGINAL_KEYCHAINS=()
while IFS= read -r line; do
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%\"}"; line="${line#\"}"
  if [ -n "$line" ]; then ORIGINAL_KEYCHAINS+=("$line"); fi
done < <(security list-keychains -d user)
cleanup() {
  # Auch wenn der Import scheitert: die entschlüsselte Zertifikatsdatei nicht liegen lassen
  if [ -n "$P12" ]; then rm -f "$P12"; fi
  if [ -n "$TEMP_KEYCHAIN" ]; then
    # Suchliste wie vorher (auf einem Mac bliebe sonst der gelöschte Schlüsselbund darin)
    security list-keychains -d user -s ${ORIGINAL_KEYCHAINS[@]+"${ORIGINAL_KEYCHAINS[@]}"}
    security delete-keychain "$TEMP_KEYCHAIN" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

LOCAL_ID="${NISCHE_SIGN_ID:-BarDrop Signatur}"
ORDNER="${NISCHE_SIGNATUR_ORDNER:-$HOME/Desktop/Ki/Nische-GitHub/Signatur}"
if [ -z "${NISCHE_SIGNING_P12:-}" ] && [ -f "$ORDNER/Nische-Signatur.p12" ] && [ -f "$ORDNER/NISCHE_SIGNING_PASSWORD.txt" ]; then
  NISCHE_SIGNING_P12="$(base64 < "$ORDNER/Nische-Signatur.p12")"
  NISCHE_SIGNING_PASSWORD="$(tr -d '\n' < "$ORDNER/NISCHE_SIGNING_PASSWORD.txt")"
fi
if [ -n "${NISCHE_SIGNING_P12:-}" ] && [ -n "${NISCHE_SIGNING_PASSWORD:-}" ]; then
  TEMP_KEYCHAIN="${RUNNER_TEMP:-$(mktemp -d)}/nische-signing.keychain-db"
  KEYCHAIN_PASSWORD="$(uuidgen)"
  security create-keychain -p "$KEYCHAIN_PASSWORD" "$TEMP_KEYCHAIN"
  security set-keychain-settings -lut 3600 "$TEMP_KEYCHAIN"
  security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$TEMP_KEYCHAIN"
  P12="$(dirname "$TEMP_KEYCHAIN")/signing.p12"
  printf '%s' "$NISCHE_SIGNING_P12" | base64 --decode > "$P12"
  security import "$P12" -k "$TEMP_KEYCHAIN" -P "$NISCHE_SIGNING_PASSWORD" -T /usr/bin/codesign >/dev/null
  rm -f "$P12"
  # codesign darf den Schlüssel ohne Rückfrage benutzen
  security set-key-partition-list -S apple-tool:,apple: -s -k "$KEYCHAIN_PASSWORD" "$TEMP_KEYCHAIN" >/dev/null
  # Schlüsselbund in die Suchliste, damit codesign die Identität findet
  security list-keychains -d user -s "$TEMP_KEYCHAIN" ${ORIGINAL_KEYCHAINS[@]+"${ORIGINAL_KEYCHAINS[@]}"}
  IDENTITY="Nische Signatur"
elif security find-identity -p codesigning | grep -q "$LOCAL_ID"; then
  IDENTITY="$LOCAL_ID"
fi

if [ "$IDENTITY" = "-" ]; then
  echo "==> Signiere (ad hoc, kein Zertifikat)"
else
  echo "==> Signiere mit „${IDENTITY}“"
fi
codesign --force --deep --sign "$IDENTITY" ${TEMP_KEYCHAIN:+--keychain "$TEMP_KEYCHAIN"} "$APP_DIR"
codesign --verify --deep "$APP_DIR"
