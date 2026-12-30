#!/bin/bash
# Packs DroidOS.app into an unsigned (ad-hoc signed) IPA, adding the engine when it was built.
# Usage: scripts/package_ipa.sh <path to DroidOS.app> <engine-sysroot dir or ""> <output.ipa>
set -euo pipefail
APP="$1"
ENGINE="${2:-}"
OUT="$3"
WORK="$(mktemp -d)"
mkdir -p "$WORK/Payload"
cp -a "$APP" "$WORK/Payload/"
DEST="$WORK/Payload/$(basename "$APP")"

if [ -n "$ENGINE" ] && [ -d "$ENGINE/Frameworks" ]; then
    echo "Adding the Android engine"
    mkdir -p "$DEST/Frameworks"
    cp -a "$ENGINE"/Frameworks/*.framework "$DEST/Frameworks/"
    mkdir -p "$DEST/qemu"
    cp -a "$ENGINE"/qemu/. "$DEST/qemu/"
    ls "$DEST/Frameworks"
    ls "$DEST/qemu" | head -50
else
    echo "No engine found: this IPA has the app only"
fi

# Ad-hoc sign so the entitlements travel with the app. Sideload tools re-sign with your Apple ID.
if [ -d "$DEST/Frameworks" ]; then
    find "$DEST/Frameworks" -maxdepth 1 -name "*.framework" -print0 | while IFS= read -r -d '' fw; do
        codesign -f -s - "$fw"
    done
fi
codesign -f -s - --entitlements DroidOS/DroidOS.entitlements "$DEST"

( cd "$WORK" && zip -qry "out.ipa" Payload )
mv "$WORK/out.ipa" "$OUT"
rm -rf "$WORK"
ls -lh "$OUT"
