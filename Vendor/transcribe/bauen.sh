#!/bin/zsh
# Baut die Sprach-Engine transcribe.cpp (MIT, github.com/handy-computer/transcribe.cpp) neu und legt die
# statischen Bibliotheken nach lib/. Das ist dieselbe Engine, die die App Handy nutzt, sie lädt Handys
# GGUF-Modelle. Nur nötig für eine neue Version: Die fertigen Bibliotheken (arm64, Metal) liegen im Repo,
# build.sh braucht weder cmake noch dieses Skript.
# Voraussetzung: uv (bringt cmake über „uvx cmake“ mit) und die Command Line Tools.
set -e
cd "${0:A:h}"
V=${1:-0.5.0}
T=$(mktemp -d)
curl -sL -A curl "https://crates.io/api/v1/crates/transcribe-cpp-sys/$V/download" | tar xz -C $T
S=$T/transcribe-cpp-sys-$V
uvx cmake -S $S -B $T/bau -DCMAKE_BUILD_TYPE=Release -DTRANSCRIBE_BUILD_TESTS=OFF -DTRANSCRIBE_BUILD_EXAMPLES=OFF \
  -DTRANSCRIBE_METAL=ON -DTRANSCRIBE_BUILD_SHARED=OFF -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 -DCMAKE_OSX_ARCHITECTURES=arm64
uvx cmake --build $T/bau -j 8
rm -rf include lib && mkdir lib
cp -R $S/include include
cp $T/bau/src/libtranscribe.a $T/bau/ggml/src/libggml*.a $T/bau/ggml/src/ggml-metal/libggml-metal.a lib/
cp $S/LICENSE LICENSE; cp $S/THIRD-PARTY-LICENSES.md THIRD-PARTY-LICENSES.md
echo "Fertig: Version $V in $(pwd)/lib"
