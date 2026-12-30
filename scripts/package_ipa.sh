#!/bin/bash
# Packs DroidOS.app into an unsigned (ad-hoc signed) IPA, adding the engine when it was built.
# Usage: scripts/package_ipa.sh <DroidOS.app> <slow-mode engine dir or ""> <output.ipa> [JIT engine dir]
# The JIT engine adds only its QEMU frameworks, renamed qemu-<arch>-softmmu-jit, which use the
# same libraries (GLib, pixman and so on) as the slow-mode engine.
set -euo pipefail
APP="$1"
ENGINE="${2:-}"
OUT="$3"
JIT="${4:-}"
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
    if [ -n "$JIT" ] && [ -d "$JIT/Frameworks" ]; then
        echo "Adding the JIT engine"
        # The JIT build has every QEMU target; DroidOS needs only these two.
        for base in qemu-aarch64-softmmu qemu-x86_64-softmmu; do
            src="$JIT/Frameworks/$base.framework"
            [ -d "$src" ] || continue
            name="$base-jit"
            dst="$DEST/Frameworks/$name.framework"
            cp -a "$src" "$dst"
            mv "$dst/$base" "$dst/$name"
            install_name_tool -id "@rpath/$name.framework/$name" "$dst/$name"
            /usr/libexec/PlistBuddy -c "Set :CFBundleExecutable $name" -c "Set :CFBundleIdentifier app.droidos.engine.$name" "$dst/Info.plist"
            echo "  $name"
        done
    else
        echo "No JIT engine found: this IPA has slow mode only"
    fi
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
