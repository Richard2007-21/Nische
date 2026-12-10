#!/bin/zsh
# Baut Nische.app nach ~/Applications (privat, nicht notarisiert).
set -e
cd "${0:A:h}"
CACHE=~/Library/Caches/Claude/alcove-nachbau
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
# Katalog der Sprachmodelle für das Diktat (aus der App Handy)
cp Resources/diktat-katalog.json $APP/Contents/Resources/diktat-katalog.json
# Mitgelieferte Beispiel-Plugins (in den Einstellungen anfangs aus)
cp -R Plugins $APP/Contents/Resources/Plugins

# Für „Über Nische“: aus welchem Commit gebaut („+“ = mit nicht committeten Änderungen) und woher.
# Baut man aus einer Kopie ohne .git (z. B. Spiegel außerhalb von iCloud), NISCHE_QUELLE auf das Git-Projekt setzen,
# sonst findet „Aktualisieren“ das Projekt nicht.
QUELLE="${NISCHE_QUELLE:-$PWD}"
COMMIT=$(git -C "$QUELLE" rev-parse --short HEAD 2>/dev/null || true)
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
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>NischeCommit</key><string>$COMMIT</string>
<key>NischeQuelle</key><string>$QUELLE</string>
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

# Eigene lokale Signatur (Zertifikat „BarDrop Signatur“ aus dem Schlüsselbund): Die Freigaben
# für Bedienungshilfen bleiben dann auch nach dem Neubauen gültig. Fehlt es, ad hoc.
ID="${NISCHE_SIGN_ID:-BarDrop Signatur}"
if security find-identity -p codesigning | grep -q "$ID"; then
  codesign --force --deep --sign "$ID" $APP
else
  codesign --force --deep --sign - $APP
fi

mkdir -p ~/Applications
rm -rf ~/Applications/Nische.app
cp -R $APP ~/Applications/Nische.app
echo "Fertig: ~/Applications/Nische.app"
