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
YERAC_SPARKLE_ARTIFACT=""
for YERAC_ARCH in "${YERAC_ARCHES[@]}"; do
    YERAC_FLAGS=(--arch "$YERAC_ARCH" --scratch-path "$PROJECT/.build/release-$YERAC_ARCH" -c release --disable-sandbox --cache-path "$PROJECT/.swiftpm/cache"
        -Xswiftc -file-prefix-map -Xswiftc "$PROJECT=."
        -Xswiftc -debug-prefix-map -Xswiftc "$PROJECT=.")
    swift build "${YERAC_FLAGS[@]}"
    YERAC_BIN_DIR="$(swift build "${YERAC_FLAGS[@]}" --show-bin-path)"
    YERAC_BINARIES+=("$YERAC_BIN_DIR/YerAc")
    YERAC_SPARKLE_ARTIFACT="$PROJECT/.build/release-$YERAC_ARCH/artifacts/sparkle/Sparkle"
done
if [ "${#YERAC_BINARIES[@]}" -eq 2 ]; then
    /usr/bin/lipo -create "${YERAC_BINARIES[@]}" -output "$APP/Contents/MacOS/YerAc"
else
    cp "${YERAC_BINARIES[0]}" "$APP/Contents/MacOS/YerAc"
fi
/usr/bin/strip -S -x "$APP/Contents/MacOS/YerAc"
mkdir -p "$APP/Contents/Frameworks"
YERAC_SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
# Only replace the generated framework in this output app.
rm -rf -- "$YERAC_SPARKLE"
/usr/bin/ditto "$YERAC_SPARKLE_ARTIFACT/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$YERAC_SPARKLE"
# This distribution is not sandboxed; Sparkle's unused sandbox XPC services are omitted.
rm -rf -- "$YERAC_SPARKLE/Versions/B/XPCServices" "$YERAC_SPARKLE/XPCServices"
cp "$PROJECT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$PROJECT/LICENSE" "$APP/Contents/Resources/LICENSE.txt"
cp "$YERAC_SPARKLE_ARTIFACT/LICENSE" "$APP/Contents/Resources/Sparkle-LICENSE.txt"
for YERAC_LANGUAGE in en tr; do
    mkdir -p "$APP/Contents/Resources/$YERAC_LANGUAGE.lproj"
    cp "$PROJECT/Resources/$YERAC_LANGUAGE.lproj/InfoPlist.strings" "$APP/Contents/Resources/$YERAC_LANGUAGE.lproj/InfoPlist.strings"
done
swift -module-cache-path "$PROJECT/.build/ModuleCache" "$PROJECT/scripts/CreateIcon.swift" "$DIST/AppIcon.iconset"
/usr/bin/iconutil -c icns "$DIST/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
YERAC_CODE_IDENTITY="${YERAC_SIGN_IDENTITY:--}"
YERAC_SIGN_FLAGS=(--force --sign "$YERAC_CODE_IDENTITY")
if [ "$YERAC_CODE_IDENTITY" != "-" ]; then
    YERAC_SIGN_FLAGS+=(--options runtime --timestamp)
fi
# Sign nested code inside-out. Do not use --deep to sign Sparkle.
/usr/bin/codesign "${YERAC_SIGN_FLAGS[@]}" "$YERAC_SPARKLE/Versions/B/Autoupdate"
/usr/bin/codesign "${YERAC_SIGN_FLAGS[@]}" "$YERAC_SPARKLE/Versions/B/Updater.app"
/usr/bin/codesign "${YERAC_SIGN_FLAGS[@]}" "$YERAC_SPARKLE"
/usr/bin/codesign "${YERAC_SIGN_FLAGS[@]}" "$APP"
/usr/bin/codesign --verify --deep --strict "$APP"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP" "$DIST/YerAc-macOS.zip"
/usr/bin/lipo -archs "$APP/Contents/MacOS/YerAc"
printf 'App ready: %s\n' "$APP"
