#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
cd "$(dirname "$0")/.."
stage=$(mktemp -d)
app="$stage/Androvia Link.app"
d="$app/Contents"
mkdir -p "$d/MacOS" "$d/Resources" dist
cargo build --release --locked
cp "${CARGO_TARGET_DIR:-target}/release/orbito-link" "$d/MacOS/orbito-engine"
xcrun swiftc -parse-as-library -O -target arm64-apple-macosx26.0 Mac/Link.swift -o "$d/MacOS/AndroviaLink"
xcrun actool ../Andarium/Andarium/Shared/DuskJade.icon --compile "$d/Resources" --app-icon DuskJade --platform macosx --minimum-deployment-target 26.0 --output-partial-info-plist "$d/Info.plist" --target-device mac
cp LICENSE README.md NOTICES.txt Windows/Light.png Windows/Dark.png "$d/Resources/"
for key in CFBundleName='Androvia Link' CFBundleExecutable=AndroviaLink CFBundleIdentifier=app.orbito.link CFBundleVersion=5 CFBundleShortVersionString=0.1.3 CFBundlePackageType=APPL LSMinimumSystemVersion=26.0; do
    plutil -insert "${key%%=*}" -string "${key#*=}" "$d/Info.plist"
done
codesign --force -s - "$d/MacOS/orbito-engine"
codesign --force -s - "$app"
codesign --verify --strict --deep "$app"
ditto -c -k --keepParent "$app" dist/Androvia-Link-macOS-arm64.zip
