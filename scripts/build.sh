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
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Helpers" "$APP/Contents/Library/LaunchDaemons"
# Discard only the generated app’s old stapled ticket before rebuilding.
rm -f -- "$APP/Contents/CodeResources"
YERAC_BINARIES=()
YERAC_HELPERS=()
YERAC_FILTERS=()
YERAC_FILTER="$APP/Contents/Library/SystemExtensions/com.kustasoft.yerac.network-filter.systemextension"
mkdir -p "$YERAC_FILTER/Contents/MacOS"
cp Resources/NetworkFilter-Info.plist "$YERAC_FILTER/Contents/Info.plist"
YERAC_SPARKLE_ARTIFACT=""
for YERAC_ARCH in "${YERAC_ARCHES[@]}"; do
    YERAC_FLAGS=(--arch "$YERAC_ARCH" --scratch-path "$PROJECT/.build/release-$YERAC_ARCH" -c release --disable-sandbox --cache-path "$PROJECT/.swiftpm/cache"
        -Xswiftc -file-prefix-map -Xswiftc "$PROJECT=."
        -Xswiftc -debug-prefix-map -Xswiftc "$PROJECT=.")
    swift build "${YERAC_FLAGS[@]}" --skip-update
    YERAC_BIN_DIR="$(swift build "${YERAC_FLAGS[@]}" --show-bin-path)"
    YERAC_BINARIES+=("$YERAC_BIN_DIR/YerAc")
    YERAC_HELPERS+=("$YERAC_BIN_DIR/YerAcFanHelper")
    YERAC_FILTERS+=("$YERAC_BIN_DIR/YerAcNetworkFilter")
    YERAC_SPARKLE_ARTIFACT="$PROJECT/.build/release-$YERAC_ARCH/artifacts/sparkle/Sparkle"
done
if [ "${#YERAC_BINARIES[@]}" -eq 2 ]; then
    /usr/bin/lipo -create "${YERAC_BINARIES[@]}" -output "$APP/Contents/MacOS/YerAc"
    /usr/bin/lipo -create "${YERAC_HELPERS[@]}" -output "$APP/Contents/Helpers/YerAcFanHelper"
    /usr/bin/lipo -create "${YERAC_FILTERS[@]}" -output "$YERAC_FILTER/Contents/MacOS/YerAcNetworkFilter"
else
    cp "${YERAC_BINARIES[0]}" "$APP/Contents/MacOS/YerAc"
    cp "${YERAC_HELPERS[0]}" "$APP/Contents/Helpers/YerAcFanHelper"
    cp "${YERAC_FILTERS[0]}" "$YERAC_FILTER/Contents/MacOS/YerAcNetworkFilter"
fi
/usr/bin/strip -S -x "$APP/Contents/MacOS/YerAc" "$APP/Contents/Helpers/YerAcFanHelper" "$YERAC_FILTER/Contents/MacOS/YerAcNetworkFilter"
mkdir -p "$APP/Contents/Frameworks"
YERAC_SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
# Only replace the generated framework in this output app.
rm -rf -- "$YERAC_SPARKLE"
/usr/bin/ditto "$YERAC_SPARKLE_ARTIFACT/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$YERAC_SPARKLE"
# This distribution is not sandboxed; Sparkle's unused sandbox XPC services are omitted.
rm -rf -- "$YERAC_SPARKLE/Versions/B/XPCServices" "$YERAC_SPARKLE/XPCServices"
cp "$PROJECT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$PROJECT/LICENSE" "$APP/Contents/Resources/LICENSE.txt"
cp "$PROJECT/Resources/SMC-reference-LICENSE.txt" "$APP/Contents/Resources/SMC-reference-LICENSE.txt"
cp "$PROJECT/Resources/com.kustasoft.yerac.fans.plist" "$APP/Contents/Library/LaunchDaemons/"
cp "$YERAC_SPARKLE_ARTIFACT/LICENSE" "$APP/Contents/Resources/Sparkle-LICENSE.txt"
for YERAC_LANGUAGE in en tr; do
    mkdir -p "$APP/Contents/Resources/$YERAC_LANGUAGE.lproj"
    cp "$PROJECT/Resources/$YERAC_LANGUAGE.lproj/InfoPlist.strings" "$APP/Contents/Resources/$YERAC_LANGUAGE.lproj/InfoPlist.strings"
    mkdir -p "$YERAC_FILTER/Contents/Resources/$YERAC_LANGUAGE.lproj"
    cp "$PROJECT/Resources/$YERAC_LANGUAGE.lproj/InfoPlist.strings" "$YERAC_FILTER/Contents/Resources/$YERAC_LANGUAGE.lproj/InfoPlist.strings"
done
swift -module-cache-path "$PROJECT/.build/ModuleCache" "$PROJECT/scripts/CreateIcon.swift" "$DIST/AppIcon.iconset"
/usr/bin/iconutil -c icns "$DIST/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
YERAC_CODE_IDENTITY="${YERAC_SIGN_IDENTITY:--}"
YERAC_SIGN_FLAGS=(--force --sign "$YERAC_CODE_IDENTITY")
if [ "$YERAC_CODE_IDENTITY" != "-" ]; then
    YERAC_SIGN_FLAGS+=(--options runtime --timestamp)
fi
# Generated entitlements contain only the privileges used by this release.
YERAC_APP_ENTITLEMENTS="$DIST/App.entitlements"
YERAC_FILTER_ENTITLEMENTS="$DIST/NetworkFilter.entitlements"
cp Resources/App.entitlements "$YERAC_APP_ENTITLEMENTS"
cp Resources/NetworkFilter.entitlements "$YERAC_FILTER_ENTITLEMENTS"
if [ "$YERAC_CODE_IDENTITY" != "-" ]; then
    export YERAC_APP_PROFILE="${YERAC_APP_PROFILE:-$PROJECT/.local/network/app.provisionprofile}"
    export YERAC_FILTER_PROFILE="${YERAC_FILTER_PROFILE:-$PROJECT/.local/network/filter.provisionprofile}"
    export YERAC_APP_ENTITLEMENTS YERAC_FILTER_ENTITLEMENTS
    python3 scripts/network-profiles.py
    cp "$YERAC_APP_PROFILE" "$APP/Contents/embedded.provisionprofile"
    cp "$YERAC_FILTER_PROFILE" "$YERAC_FILTER/Contents/embedded.provisionprofile"
fi
/usr/bin/codesign "${YERAC_SIGN_FLAGS[@]}" --entitlements "$YERAC_FILTER_ENTITLEMENTS" "$YERAC_FILTER"
# Sign nested code inside-out. Do not use --deep for signing.
/usr/bin/codesign "${YERAC_SIGN_FLAGS[@]}" --identifier com.kustasoft.yerac.fan-helper "$APP/Contents/Helpers/YerAcFanHelper"
/usr/bin/codesign "${YERAC_SIGN_FLAGS[@]}" "$YERAC_SPARKLE/Versions/B/Autoupdate"
/usr/bin/codesign "${YERAC_SIGN_FLAGS[@]}" "$YERAC_SPARKLE/Versions/B/Updater.app"
/usr/bin/codesign "${YERAC_SIGN_FLAGS[@]}" "$YERAC_SPARKLE"
/usr/bin/codesign "${YERAC_SIGN_FLAGS[@]}" --entitlements "$YERAC_APP_ENTITLEMENTS" "$APP"
/usr/bin/codesign --verify --deep --strict "$APP"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP" "$DIST/YerAc-macOS.zip"
/usr/bin/lipo -archs "$APP/Contents/MacOS/YerAc"
/usr/bin/lipo -archs "$APP/Contents/Helpers/YerAcFanHelper"
printf 'App ready: %s\n' "$APP"
