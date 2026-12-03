# Website / GitHub update releases

Yer Aç 1.4 uses Sparkle 2.10.1. Older installations need one manual DMG upgrade. Defaults for both scheduled checking and automatic downloading/installation are off. Users can change them in Settings. Manual checking is in Settings and About. The daily schedule follows Sparkle's scheduler; it is not immediate GitHub push delivery.

Feed: `https://github.com/hsnbsst/macos-cleaner-app-free/releases/latest/download/appcast.xml`

The feed and archive are Ed25519 signed. Only the public key belongs in `Resources/Info.plist`. The private seed is **not included in source, app, DMG, landing ZIP or release assets**. The local default path is `.update-signing/ed25519.key` (ignored by Git, mode 0600). Keep an encrypted backup outside build output. Do not regenerate it for every release. Losing it can require a manual reinstall for existing users, especially while builds have no Developer ID signature. Do not put it in GitHub, issues, logs or release notes.

## Publish the next version

1. Increase both `CFBundleShortVersionString` and the monotonically increasing `CFBundleVersion` in `Resources/Info.plist`. Keep the existing `SUPublicEDKey`. Update the diagnostic report version/fallback About version, notes and tests when appropriate.
2. Run the core tests and localization check. Build/package the app:

   ```sh
   bash scripts/build.sh --universal
   bash scripts/create-dmg.sh
   YERAC_UPDATE_NOTES=Dist/update-notes.md bash scripts/create-update.sh
   ```

   To use a protected key elsewhere, set `YERAC_ED_KEY_FILE` to its file path. Never pass the seed as a command-line argument. `create-update.sh` checks that this key matches the app, signs the exact ZIP and emits a signed `Dist/appcast.xml`. The upstream generator may use its normal local extraction cache. Optional update notes are embedded and signed; do not edit a signed feed afterwards.
3. Commit/push the intended source revision. Create the GitHub release with that exact revision, including **all** of `YerAc-macOS.zip`, `YerAc-macOS-universal.dmg`, `SHA256SUMS.txt`, and `appcast.xml`. The feed points to the ZIP at that immutable version's release URL. Add LICENSE and the landing ZIP as desired. Mark it as the latest production release only when every required asset is uploaded. For example, upload as a draft, then publish the draft:

   ```sh
   gh release create vVERSION --draft --target FULL_COMMIT_SHA --notes-file Dist/release-notes.md \
       Dist/YerAc-macOS.zip Dist/YerAc-macOS-universal.dmg Dist/SHA256SUMS.txt Dist/appcast.xml LICENSE
   gh release edit vVERSION --draft=false --latest
   ```

4. Verify the anonymous `releases/latest/download/appcast.xml` endpoint and archive checksum, then test update discovery from an older owned test installation. A GitHub release without the matching signed feed will not be offered through the updater. Do not overwrite a published archive without regenerating its feed/signature/checksums.

## Developer ID / Mac App Store

Sparkle's Ed25519 archive/feed signatures verify the update publisher; they are **not** Apple Developer ID signing or notarization. Official releases from 1.4.1 use Developer ID signing and notarization; 1.4.0 and earlier archives remain ad-hoc signed. See [SIGNING.md](SIGNING.md) for the local Fastlane preparation workflow.

For website distribution set `YERAC_SIGN_IDENTITY` to the Developer ID Application identity when building. Nested Sparkle code is signed inside-out. Notarize and staple the finished app using Apple's tools before making the final ZIP/DMG and update feed; changing the archive later invalidates its update signature. Check Gatekeeper and notarization results before publishing. Apple account authentication is configured locally, never embedded in source.

A future Mac App Store target must remove Sparkle entirely and use App Store updates. That target also needs sandbox/file access changes and removal of root escalation; signing the current binary alone is insufficient.

Sparkle license: https://github.com/sparkle-project/Sparkle/blob/2.10.1/LICENSE
