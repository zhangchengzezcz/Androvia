#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Create a locally sealed container for a sideloading tool to re-sign.
set -euo pipefail
CDPATH= cd -- "$(dirname "$0")/../.."
target="${ORBITO_IPA:-$PWD/Androvia.ipa}"
[[ ! -e "$target" ]] || { echo "Move the previous Androvia.ipa first." >&2; exit 1; }
source_app=${1:-}
if [[ -z "$source_app" ]]; then
    xcodebuild -project Andarium/Andarium.xcodeproj -scheme Andarium -configuration Release \
        -destination 'generic/platform=iOS' -derivedDataPath "$PWD/.build/ios" CODE_SIGNING_ALLOWED=NO build
    source_app="$PWD/.build/ios/Build/Products/Release-iphoneos/Andarium.app"
fi
stage=$(mktemp -d "${TMPDIR:-/tmp}/androvia-ipa.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/Payload"
app="$stage/Payload/Androvia.app"
cp -RX "$source_app" "$app"
[[ $(plutil -extract CFBundleIdentifier raw "$app/Info.plist") == app.orbito.androidvm ]]
xattr -cr "$app"
cmp "$app/AndroviaReader.apk" Andarium/Andarium/Live/AndroviaReader.apk
cmp "$app/致谢.md" Andarium/致谢.md
cmp "$app/Acknowledgements.json" Andarium/Andarium/Shared/Acknowledgements.json
for name in blocks.bin recipe.json; do
    cmp "$app/androvia-recipe/$name" ".build/androvia-recipe/$name"
done
cmp "$app/AndroviaKey.bin" Andarium/Andarium/Shared/AndroviaKey.bin
cmp "$app/andarium-system/guest/system.img" .build/andarium-system/guest/system.img
for name in KRuntime_Android_6_18_4K MesaEGL MesaGallium KosmicKrisp UmlArm64Aot; do
    codesign --force --sign - --timestamp=none "$app/Frameworks/$name.framework"
done
codesign --force --sign - --timestamp=none --entitlements Andarium/Config/Andarium.entitlements "$app"
codesign --verify --deep --strict "$app"
# Mark Unicode resource names as UTF-8 for sideloaders on every platform.
python3 - "$stage" <<'PYTHON'
from pathlib import Path
import sys
import zipfile
stage = Path(sys.argv[1])
with zipfile.ZipFile(stage / "orbito.zip", "w", compression=zipfile.ZIP_DEFLATED, compresslevel=1) as archive:
    for item in sorted((stage / "Payload").rglob("*")):
        if item.is_symlink():
            raise SystemExit("Unexpected symlink in iOS bundle")
        archive.write(item, item.relative_to(stage))
with zipfile.ZipFile(stage / "orbito.zip") as archive:
    if archive.read("Payload/Androvia.app/致谢.md") != Path("Andarium/致谢.md").read_bytes():
        raise SystemExit("Credits missing from IPA")
PYTHON
unzip -tq "$stage/orbito.zip"
mv "$stage/orbito.zip" "$target"
