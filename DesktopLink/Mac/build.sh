#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(sed -n 's/^version = "\([^"]*\)"$/\1/p' Cargo.toml | head -1)
test -n "$version"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
app="$stage/Androvia Link.app"
d="$app/Contents"
mkdir -p "$d/MacOS" "$d/Resources" dist
cargo build --release --locked
cp "${CARGO_TARGET_DIR:-target}/release/androvia-link" "$d/MacOS/androvia-engine"
xcrun swiftc -parse-as-library -O -target arm64-apple-macosx26.0 Mac/Link.swift -o "$d/MacOS/AndroviaLink"
xcrun actool ../Andarium/Andarium/Shared/DuskJade.icon --compile "$d/Resources" --app-icon DuskJade --platform macosx --minimum-deployment-target 26.0 --output-partial-info-plist "$d/Info.plist" --target-device mac
cp LICENSE README.md NOTICES.txt Windows/Light.png Windows/Dark.png "$d/Resources/"
for key in CFBundleName='Androvia Link' CFBundleExecutable=AndroviaLink CFBundleIdentifier=app.orbito.link CFBundleVersion=30 CFBundleShortVersionString="$version" CFBundlePackageType=APPL LSMinimumSystemVersion=26.0; do
    plutil -insert "${key%%=*}" -string "${key#*=}" "$d/Info.plist"
done
codesign --force -s - "$d/MacOS/androvia-engine"
codesign --force -s - "$app"
codesign --verify --strict --deep "$app"
ln -s /Applications "$stage/Applications"
dmg="dist/Androvia-Link-$version-macOS-arm64.dmg"
hdiutil create -ov -format UDZO -volname "Androvia Link $version" -srcfolder "$stage" "$dmg"
hdiutil verify "$dmg"
