#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
CDPATH= cd -- "$(dirname "$0")"
export IPHONEOS_DEPLOYMENT_TARGET=26.0
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$PWD/target}"
for target in "${@:-aarch64-apple-ios}"; do
    case "$target" in
        aarch64-apple-ios) sdk=iphoneos ;;
        aarch64-apple-ios-sim) sdk=iphonesimulator ;;
        *) exit 2 ;;
    esac
    cargo build --offline --locked --lib --release --target "$target"
    mkdir -p "../.build/renewal/$sdk"
    cp "$CARGO_TARGET_DIR/$target/release/libandrovia_renewal.a" "../.build/renewal/$sdk/"
done
