#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
CDPATH= cd -- "$(dirname "$0")/../.."
export JAVA_HOME="${JAVA_HOME:-/Applications/Android Studio.app/Contents/jbr/Contents/Home}"
sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export PATH="$JAVA_HOME/bin:$sdk/build-tools/36.0.0:$PATH"
jar="$sdk/platforms/android-37.0/android.jar"
src="$PWD/Andarium/GSFReader"
out="$PWD/Andarium/Andarium/Live/AndroviaReader.apk"
mkdir -p .build/gsf-reader
CDPATH= cd -- .build/gsf-reader
umask 077
if [[ ! -f reader.p12 ]]; then
    openssl rand -hex 32 > reader.pass
    keytool -genkeypair -keystore reader.p12 -storetype PKCS12 -alias orbito -keyalg RSA -keysize 3072 \
        -validity 10000 -dname 'CN=Orbito GSF Reader' -storepass:file reader.pass
fi
javac --release 11 -cp "$jar" -d . "$src/GsfReader.java"
d8 --min-api 30 --lib "$jar" --output . app/orbito/gsfreader/GsfReader.class
aapt2 link -I "$jar" --manifest "$src/AndroidManifest.xml" -o raw.apk
zip -q -0 raw.apk classes.dex
zipalign -f 4 raw.apk aligned.apk
apksigner sign --ks reader.p12 --ks-pass file:reader.pass --v4-signing-enabled false --out reader.apk aligned.apk
apksigner verify --verbose reader.apk
cp reader.apk "$out"
chmod 644 "$out"
