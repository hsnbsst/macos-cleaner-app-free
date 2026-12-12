#!/bin/bash
set -euo pipefail
PROJECT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT"
if [ -f "$PROJECT/.local/signing.env" ]; then source "$PROJECT/.local/signing.env"; fi
DIST="$PROJECT/Dist"
APP="$DIST/Yer Aç.app"
STATE="$DIST/notarization"
mkdir -p "$STATE"
python3 scripts/apple-distribution.py check --identity-only
# Preserve the exact submitted pre-staple archive so pending submissions can resume.
# Include helper, Info.plist and signed resources; a helper-only change needs a fresh submission.
YERAC_BINARY_SHA="$(shasum -a 256 "$APP/Contents/MacOS/YerAc" "$APP/Contents/Helpers/YerAcFanHelper" "$APP/Contents/Library/SystemExtensions/com.kustasoft.yerac.network-filter.systemextension/Contents/MacOS/YerAcNetworkFilter" "$APP/Contents/Info.plist" "$APP/Contents/_CodeSignature/CodeResources" | shasum -a 256 | cut -d ' ' -f 1)"
if [ ! -f "$STATE/app-upload.zip" ] || [ ! -f "$STATE/app-input.sha256" ] || [ "$(cat "$STATE/app-input.sha256")" != "$YERAC_BINARY_SHA" ]; then
    rm -f -- "$STATE/app-upload.zip"
    /usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP" "$STATE/app-upload.zip"
    printf '%s\n' "$YERAC_BINARY_SHA" > "$STATE/app-input.sha256"
fi
python3 scripts/apple-distribution.py notarize "$STATE/app-upload.zip" --label app
if ! /usr/bin/xcrun stapler validate "$APP" >/dev/null 2>&1; then /usr/bin/xcrun stapler staple "$APP"; fi
/usr/bin/xcrun stapler validate "$APP"
/usr/bin/codesign --verify --deep --strict "$APP"
# The distributable ZIP must contain the app's ticket before Sparkle signs its bytes.
if [ ! -f "$DIST/YerAc-macOS.zip" ] || [ ! -f "$STATE/final-zip-input.sha256" ] || [ "$(cat "$STATE/final-zip-input.sha256")" != "$YERAC_BINARY_SHA" ]; then
    rm -f -- "$DIST/YerAc-macOS.zip"
    /usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP" "$DIST/YerAc-macOS.zip"
    printf '%s\n' "$YERAC_BINARY_SHA" > "$STATE/final-zip-input.sha256"
fi
# Reuse the exact signed DMG when resuming a pending request for unchanged app/input files.
YERAC_PACKAGE_SHA="$(shasum -a 256 "$DIST/YerAc-macOS.zip" Resources/Install.txt LICENSE scripts/create-dmg.sh | shasum -a 256 | cut -d ' ' -f 1)"
if [ ! -f "$DIST/YerAc-macOS-universal.dmg" ] || [ ! -f "$STATE/dmg-input.sha256" ] || [ "$(cat "$STATE/dmg-input.sha256")" != "$YERAC_PACKAGE_SHA" ]; then
    bash scripts/create-dmg.sh
    printf '%s\n' "$YERAC_PACKAGE_SHA" > "$STATE/dmg-input.sha256"
fi
python3 scripts/apple-distribution.py notarize "$DIST/YerAc-macOS-universal.dmg" --label dmg
/usr/bin/xcrun stapler staple "$DIST/YerAc-macOS-universal.dmg"
/usr/bin/xcrun stapler validate "$DIST/YerAc-macOS-universal.dmg"
YERAC_APP_ASSESSMENT="$(/usr/sbin/spctl --assess --type execute --verbose=2 "$APP" 2>&1)"
YERAC_DMG_ASSESSMENT="$(/usr/sbin/spctl --assess --type open --context context:primary-signature --verbose=2 "$DIST/YerAc-macOS-universal.dmg" 2>&1)"
printf '%s\n%s\n' "$YERAC_APP_ASSESSMENT" "$YERAC_DMG_ASSESSMENT"
case "$YERAC_APP_ASSESSMENT" in *source=Notarized\ Developer\ ID*) ;; *) printf 'App is not assessed as Notarized Developer ID\n' >&2; exit 1 ;; esac
case "$YERAC_DMG_ASSESSMENT" in *source=Notarized\ Developer\ ID*) ;; *) printf 'DMG is not assessed as Notarized Developer ID\n' >&2; exit 1 ;; esac
(cd "$DIST" && /usr/bin/shasum -a 256 YerAc-macOS-universal.dmg YerAc-macOS.zip > SHA256SUMS.txt)
bash scripts/create-update.sh
python3 scripts/verify-update.py
printf 'Developer ID signed, notarized and stapled release prepared; no GitHub publication performed.\n'
