#!/bin/bash
set -euo pipefail
PROJECT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$PROJECT/Dist"
APP="$DIST/Yer Aç.app"
KEY_FILE="${YERAC_ED_KEY_FILE:-$PROJECT/.update-signing/ed25519.key}"
if [ ! -f "$KEY_FILE" ]; then
    printf 'Missing private update key. Set YERAC_ED_KEY_FILE; never generate a replacement for an existing published key.\n' >&2
    exit 1
fi
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
case "$VERSION" in *[!0-9.]*|'') printf 'Invalid release version\n' >&2; exit 1 ;; esac
YERAC_TOOLS=""
for YERAC_ARTIFACT in "$PROJECT/.build/release-arm64/artifacts/sparkle/Sparkle" "$PROJECT/.build/release-x86_64/artifacts/sparkle/Sparkle" "$PROJECT/.build/artifacts/sparkle/Sparkle"; do
    if [ -x "$YERAC_ARTIFACT/bin/generate_appcast" ]; then YERAC_TOOLS="$YERAC_ARTIFACT/bin"; break; fi
done
if [ -z "$YERAC_TOOLS" ]; then printf 'Build the app first to resolve Sparkle tools.\n' >&2; exit 1; fi
# Compare public keys without ever printing the private seed.
YERAC_PUBLIC="$(swift -module-cache-path "$PROJECT/.build/ModuleCache" "$PROJECT/scripts/GenerateUpdateKey.swift" "$KEY_FILE")"
YERAC_EMBEDDED="$(/usr/libexec/PlistBuddy -c 'Print SUPublicEDKey' "$APP/Contents/Info.plist")"
if [ "$YERAC_PUBLIC" != "$YERAC_EMBEDDED" ]; then printf 'Signing key does not match this app.\n' >&2; exit 1; fi
/usr/bin/codesign --verify --deep --strict "$APP"
YERAC_STAGE="$DIST/update-feed-$VERSION"
mkdir -p "$YERAC_STAGE"
cp "$DIST/YerAc-macOS.zip" "$YERAC_STAGE/YerAc-macOS.zip"
if [ -n "${YERAC_UPDATE_NOTES:-}" ]; then
    cp "$YERAC_UPDATE_NOTES" "$YERAC_STAGE/YerAc-macOS.md"
fi
"$YERAC_TOOLS/generate_appcast" --ed-key-file "$KEY_FILE" --maximum-deltas 0 --maximum-versions 1 \
    --download-url-prefix "https://github.com/kustasoft/macos-cleaner-app-free/releases/download/v$VERSION/" \
    --embed-release-notes -o "$DIST/appcast.xml" "$YERAC_STAGE"
"$YERAC_TOOLS/sign_update" --verify --ed-key-file "$KEY_FILE" "$DIST/appcast.xml"
printf 'Signed update feed ready: %s\n' "$DIST/appcast.xml"
