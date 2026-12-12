#!/bin/bash
set -euo pipefail
PROJECT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$PROJECT/Dist"
APP="$DIST/Yer Aç.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="$DIST/YerAc-macOS-universal.dmg"
STAGING="$(mktemp -d "$DIST/dmg-staging.XXXXXX")"
trap 'rm -rf -- "$STAGING"' EXIT
/usr/bin/codesign --verify --deep --strict "$APP"
/usr/bin/lipo "$APP/Contents/MacOS/YerAc" -verify_arch x86_64 arm64
/usr/bin/lipo "$APP/Contents/Helpers/YerAcFanHelper" -verify_arch x86_64 arm64
/usr/bin/ditto "$APP" "$STAGING/Yer Aç.app"
ln -s /Applications "$STAGING/Applications"
cp "$PROJECT/Resources/Install.txt" "$STAGING/Install.txt"
cp "$PROJECT/LICENSE" "$STAGING/LICENSE.txt"
/usr/bin/hdiutil create -volname "Yer Aç $VERSION" -srcfolder "$STAGING" -ov -format UDZO "$DMG"
if [ -n "${YERAC_SIGN_IDENTITY:-}" ] && [ "$YERAC_SIGN_IDENTITY" != "-" ]; then
    /usr/bin/codesign --force --sign "$YERAC_SIGN_IDENTITY" --timestamp "$DMG"
    /usr/bin/codesign --verify --strict "$DMG"
fi
/usr/bin/hdiutil verify "$DMG"
cd "$DIST"
/usr/bin/shasum -a 256 YerAc-macOS-universal.dmg YerAc-macOS.zip > SHA256SUMS.txt
printf 'DMG ready: %s\n' "$DMG"
