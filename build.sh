#!/bin/zsh
# Baut Nische.app nach ~/Applications (nicht notarisiert).
#
#     ./build.sh                          # für den eigenen Mac: ~/Applications/Nische.app
#     NISCHE_DMG=<Ordner> ./build.sh      # für ein Release: <Ordner>/Nische.app und <Ordner>/Nische.dmg,
#                                         # ohne die installierte App anzufassen (macht GitHub Actions bei jedem Push)
set -e
cd "${0:A:h}"
# Version steht in Resources/VERSION. Die laufende Nummer vergibt GitHub Actions: Sie unterscheidet zwei
# Fassungen derselben Version (danach entscheidet das Update aus der DMG, was neuer ist).
VERSION=$(tr -d '[:space:]' < Resources/VERSION)
BUILD=${GITHUB_RUN_NUMBER:-0}
CACHE=~/Library/Caches/Claude/nische-bau
swift build -c release --scratch-path $CACHE/build
BIN=$(swift build -c release --scratch-path $CACHE/build --show-bin-path)

APP=$CACHE/Nische.app
rm -rf $APP
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources/MediaRemoteAdapter
cp $BIN/Nische $APP/Contents/MacOS/Nische

# MediaRemote-Adapter (Framework wird nur von perl geladen, nicht gelinkt)
V=Vendor/mediaremote-adapter
F=$APP/Contents/Resources/MediaRemoteAdapter/MediaRemoteAdapter.framework
mkdir -p $F/Versions/A/Resources
SRC=(${(f)"$(sed -n '/set(ADAPTER_SOURCES/,/)/p' $V/CMakeLists.txt | tr -d '\r' | grep -o 'src/[^ )]*')"})
clang -arch arm64 -dynamiclib -O2 -fobjc-arc -fvisibility=default -I$V/include -I$V/src \
  ${SRC/#/$V/} -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
  -install_name @rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter \
  -o $F/Versions/A/MediaRemoteAdapter
cat > $F/Versions/A/Resources/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleExecutable</key><string>MediaRemoteAdapter</string><key>CFBundleIdentifier</key><string>com.vandenbe.MediaRemoteAdapter</string><key>CFBundlePackageType</key><string>FMWK</string><key>CFBundleShortVersionString</key><string>0.1</string><key>CFBundleVersion</key><string>0.1.0</string></dict></plist>
P
(cd $F && ln -sfn A Versions/Current && ln -sfn Versions/Current/MediaRemoteAdapter MediaRemoteAdapter && ln -sfn Versions/Current/Resources Resources)
cp $V/bin/mediaremote-adapter.pl $APP/Contents/Resources/MediaRemoteAdapter/

# App-Symbol (gezeichnet mit Resources/logo.py)
cp Resources/AppIcon.icns $APP/Contents/Resources/AppIcon.icns
# Eigene Töne (Sperren, Entsperren, Kalender), selbst erzeugt mit Resources/Toene/toene.py
mkdir -p $APP/Contents/Resources/Toene
cp Resources/Toene/*.caf $APP/Contents/Resources/Toene/
# Katalog der Sprachmodelle für das Diktat
cp Resources/diktat-katalog.json $APP/Contents/Resources/diktat-katalog.json
# Zeichen der KI-Anbieter (Simple Icons, CC0): fest in der App, nicht aus den Apps auf dem Mac
cp -R Resources/KI-Zeichen $APP/Contents/Resources/KI-Zeichen
# Mitgelieferte Beispiel-Plugins (in den Einstellungen anfangs aus)
cp -R Plugins $APP/Contents/Resources/Plugins
# Anleitung für eine KI, Plugins zu bauen (Einstellungen → Plugins → „Anleitung für eine KI“)
mkdir -p $APP/Contents/Resources/Anleitung
cp Plugin-Prompt.md Plugins.md $APP/Contents/Resources/Anleitung/

# Für „Über Nische“: aus welchem Commit gebaut („+“ = mit nicht committeten Änderungen) und woher.
# Baut man aus einer Kopie ohne .git (z. B. Spiegel außerhalb von iCloud), NISCHE_QUELLE auf das Git-Projekt setzen,
# sonst findet „Aktualisieren“ das Projekt nicht.
QUELLE="${NISCHE_QUELLE:-$PWD}"
COMMIT=$(git -C "$QUELLE" rev-parse --short HEAD 2>/dev/null || true)
# Release: Die App kommt aus der DMG, einen Projektordner gibt es beim Nutzer nicht. Updates lädt sie dann als
# fertige DMG von GitHub (NischeKanal „release“, siehe Aktualisieren.swift).
KANAL=lokal
if [[ -n "$NISCHE_DMG" ]]; then KANAL=release; fi
if [[ -n "$COMMIT" ]] && ! git -C "$QUELLE" diff --quiet HEAD -- Sources Package.swift build.sh 2>/dev/null; then COMMIT="$COMMIT+"; fi
cat > $APP/Contents/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Nische</string>
<key>CFBundleDisplayName</key><string>Nische</string>
<key>CFBundleIdentifier</key><string>de.johann.nische</string>
<key>CFBundleExecutable</key><string>Nische</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$BUILD</string>
<key>NischeCommit</key><string>$COMMIT</string>
<key>NischeQuelle</key><string>$([[ $KANAL == release ]] || print -r -- "$QUELLE")</string>
<key>NischeKanal</key><string>$KANAL</string>
<key>NischeGebaut</key><string>$(date "+%d.%m.%Y %H:%M")</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>CFBundleDocumentTypes</key><array><dict>
<key>CFBundleTypeName</key><string>Nische-Plugin</string>
<key>CFBundleTypeRole</key><string>Viewer</string>
<key>LSHandlerRank</key><string>Owner</string>
<key>LSItemContentTypes</key><array><string>de.johann.nische.plugin</string></array>
</dict></array>
<key>UTExportedTypeDeclarations</key><array><dict>
<key>UTTypeIdentifier</key><string>de.johann.nische.plugin</string>
<key>UTTypeDescription</key><string>Nische-Plugin</string>
<key>UTTypeConformsTo</key><array><string>public.data</string></array>
<key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>nische</string></array></dict>
</dict></array>
<key>NSHighResolutionCapable</key><true/>
<key>NSLocationUsageDescription</key><string>Nische zeigt das Wetter an leeren Tagen und meldet, wann du zu einem Termin losmusst.</string>
<key>NSLocationWhenInUseUsageDescription</key><string>Nische zeigt das Wetter an leeren Tagen und meldet, wann du zu einem Termin losmusst.</string>
<key>NSCalendarsFullAccessUsageDescription</key><string>Nische zeigt deine nächsten Termine in der Notch.</string>
<key>NSAudioCaptureUsageDescription</key><string>Nische lässt die Wellenform im Takt der Musik schwingen. Der Ton wird nicht gespeichert.</string>
<key>NSMicrophoneUsageDescription</key><string>Nische nimmt beim Diktat deine Stimme auf und setzt sie auf diesem Mac in Text um.</string>
<key>NSAppleEventsUsageDescription</key><string>Nische liest den laufenden Titel aus Musik und Spotify und setzt den Favoriten-Stern.</string>
<key>NSBluetoothAlwaysUsageDescription</key><string>Nische zeigt den Akkustand verbundener Kopfhörer.</string>
</dict></plist>
P

# Signatur, der Reihe nach: Zertifikat aus den GitHub-Geheimnissen (Release), eigenes lokales Zertifikat aus dem
# Schlüsselbund, sonst ad hoc. Mit festem Zertifikat bleiben die Freigaben (Bedienungshilfen, Kalender, Mikrofon)
# nach dem Neubauen und nach Updates gültig.
werkzeug/signieren.sh $APP

if [[ -n "$NISCHE_DMG" ]]; then
  # Release: App und DMG in den genannten Ordner, die installierte App bleibt, wie sie ist
  mkdir -p "$NISCHE_DMG"
  AUS=${NISCHE_DMG:A}
  rm -rf $AUS/Nische.app $AUS/Nische.dmg
  cp -R $APP $AUS/Nische.app
  # Installationsfenster mit Pfeil und Hinweis zum ersten Start (dmg/). dmgbuild schreibt die Anordnung direkt,
  # ohne den Finder fernzusteuern. Fällt das aus, gibt es die schlichte Variante.
  DMGBUILD=$(command -v dmgbuild || true)
  if [[ -z "$DMGBUILD" ]] && python3 -m venv $CACHE/venv && $CACHE/venv/bin/pip install --quiet dmgbuild; then
    DMGBUILD=$CACHE/venv/bin/dmgbuild
  fi
  if [[ -n "$DMGBUILD" ]]; then
    $DMGBUILD -s dmg/settings.py -D app=$AUS/Nische.app Nische $AUS/Nische.dmg
  else
    echo "::warning::dmgbuild nicht verfügbar, schlichtes DMG"
    STUFE=$CACHE/dmg-stufe
    rm -rf $STUFE; mkdir -p $STUFE
    cp -R $AUS/Nische.app $STUFE/
    ln -s /Applications $STUFE/Applications
    hdiutil create -volname Nische -srcfolder $STUFE -ov -format UDZO $AUS/Nische.dmg
    rm -rf $STUFE
  fi
  echo "Fertig: $AUS/Nische.dmg (Nische $VERSION, Bau $BUILD, Commit $COMMIT)"
  exit 0
fi

mkdir -p ~/Applications
rm -rf ~/Applications/Nische.app
cp -R $APP ~/Applications/Nische.app
echo "Fertig: ~/Applications/Nische.app"
echo "Starten: open ~/Applications/Nische.app   (aus einer KI-Shell: ./Nische/werkzeug/starten.sh, sonst beendet die KI die App wieder)"
