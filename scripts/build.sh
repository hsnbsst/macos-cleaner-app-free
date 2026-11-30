#!/bin/bash
set -euo pipefail
PROJECT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT"
export CLANG_MODULE_CACHE_PATH="$PROJECT/.build/ModuleCache"
export SWIFTPM_MODULECACHE_OVERRIDE="$PROJECT/.build/ModuleCache"
MODE="${1:---native}"
case "$MODE" in
    --native) YERAC_ARCHES=("$(uname -m)") ;;
    --universal) YERAC_ARCHES=(x86_64 arm64) ;;
    *) printf 'Usage: bash scripts/build.sh [--native|--universal]\n' >&2; exit 2 ;;
esac
DIST="$PROJECT/Dist"
APP="$DIST/Yer Aç.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
YERAC_BINARIES=()
for YERAC_ARCH in "${YERAC_ARCHES[@]}"; do
    YERAC_FLAGS=(--arch "$YERAC_ARCH" --scratch-path "$PROJECT/.build/release-$YERAC_ARCH" -c release --disable-sandbox --cache-path "$PROJECT/.swiftpm/cache"
        -Xswiftc -file-prefix-map -Xswiftc "$PROJECT=."
        -Xswiftc -debug-prefix-map -Xswiftc "$PROJECT=.")
    swift build "${YERAC_FLAGS[@]}"
    YERAC_BIN_DIR="$(swift build "${YERAC_FLAGS[@]}" --show-bin-path)"
    YERAC_BINARIES+=("$YERAC_BIN_DIR/YerAc")
done
if [ "${#YERAC_BINARIES[@]}" -eq 2 ]; then
    /usr/bin/lipo -create "${YERAC_BINARIES[@]}" -output "$APP/Contents/MacOS/YerAc"
else
    cp "${YERAC_BINARIES[0]}" "$APP/Contents/MacOS/YerAc"
fi
/usr/bin/strip -S -x "$APP/Contents/MacOS/YerAc"
cp "$PROJECT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$PROJECT/LICENSE" "$APP/Contents/Resources/LICENSE.txt"
for YERAC_LANGUAGE in en tr; do
    mkdir -p "$APP/Contents/Resources/$YERAC_LANGUAGE.lproj"
    cp "$PROJECT/Resources/$YERAC_LANGUAGE.lproj/InfoPlist.strings" "$APP/Contents/Resources/$YERAC_LANGUAGE.lproj/InfoPlist.strings"
done
swift -module-cache-path "$PROJECT/.build/ModuleCache" "$PROJECT/scripts/CreateIcon.swift" "$DIST/AppIcon.iconset"
/usr/bin/iconutil -c icns "$DIST/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
if [ -n "${YERAC_SIGN_IDENTITY:-}" ]; then
    /usr/bin/codesign --force --deep --options runtime --timestamp --sign "$YERAC_SIGN_IDENTITY" "$APP"
else
    /usr/bin/codesign --force --deep --sign - "$APP"
fi
/usr/bin/codesign --verify --deep --strict "$APP"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP" "$DIST/YerAc-macOS.zip"
/usr/bin/lipo -archs "$APP/Contents/MacOS/YerAc"
printf 'App ready: %s\n' "$APP"
