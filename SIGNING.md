# Developer ID + notarization for website/GitHub releases

The macOS distribution uses the existing Apple Developer Program team. It does not need a Mac App Store app record, App Store review, or a Developer ID Installer certificate for the app/DMG format used here. Developer ID Application signing and Apple's notarization service are separate from Sparkle's Ed25519 update signatures; all three checks are part of the official release pipeline.

## Local configuration

Use an installed **Developer ID Application certificate with its matching private key**. Check with `security find-identity -v -p codesigning`. A certificate without its private key is insufficient. When moving to a new Mac, use your protected existing certificate/key backup or create an appropriate certificate using the account holder's Developer account. Do not revoke certificates used by other projects.

Create a private `.local/signing.env` (mode 0600, ignored by Git). For a team App Store Connect API key:

```sh
export YERAC_SIGN_IDENTITY='YOUR_DEVELOPER_ID_SHA1_FINGERPRINT'
export YERAC_EXPECTED_TEAM_ID='YOUR_TEAM_ID'
export ASC_KEY_PATH='/absolute/private/path/to/existing-api-key.p8'
export ASC_KEY_ID='YOUR_KEY_ID'
export ASC_ISSUER_ID='YOUR_ISSUER_UUID'
```

The existing Fastlane `.p8` can be reused if the account permits notary access. No secret key contents or app-specific password belong in the repository, release assets, logs or chat. The local setup references the existing key file; it does not copy it into the app. Verify credentials with the read-only lane below rather than assuming a key works because an iOS upload worked.

Alternatively, configure a `notarytool` Keychain profile locally and set `YERAC_NOTARY_PROFILE` instead of the API settings. Let the user enter an app-specific password in Apple's secure prompt; do not put it in shell history. Do not provide an issuer for an individual API key; use the authentication supported by the installed Xcode/notarytool and verify it before submission.

Fastlane is locked through Gemfile.lock (currently 2.234.0). `YERAC_BUNDLE_PATH` may point to an existing compatible Fastlane gem directory; otherwise it defaults to `.local/fastlane/gems`. Configuration/cache stay under this project. `bash scripts/fastlane.sh install` installs missing gems when required. It does not load another project's Fastfile.

## Commands

```sh
# Read-only: checks existing Developer ID + notary authentication.
bash scripts/fastlane.sh mac verify

# Build only; requires the configured Developer ID.
bash scripts/fastlane.sh mac signed

# Full local preparation; uploads the generated app/DMG to Apple, not to GitHub.
YERAC_UPDATE_NOTES=Dist/update-notes.md bash scripts/fastlane.sh mac distribute

# Resume notarization/packaging of an existing signed build without rebuilding.
YERAC_UPDATE_NOTES=Dist/update-notes.md bash scripts/fastlane.sh mac notarize_release
```

Preparation signs the fixed-identifier fan helper, Sparkle's nested helpers, framework and main app inside-out with timestamp + Hardened Runtime. The fan helper must have the same Developer ID Team as the app and both CPU architectures. Its launch daemon plist is bundled, but registration is opt-in through the app. Notarization resume fingerprints include the helper and signed resources so a helper-only change cannot reuse a stale archive. It submits the app ZIP to Apple, requires `Accepted`, downloads the notary log, staples/validates the app ticket, and recreates the distributable ZIP. It then creates/signs the DMG, requires its notarization acceptance, staples/validates that ticket, runs Gatekeeper assessment, recomputes checksums, and signs the **final** Sparkle feed/archive. No certificate/keychain access controls, Gatekeeper settings, or quarantine attributes are weakened.

Receipts and logs stay in `Dist/notarization/`. `In Progress`, API failures, or rejection stop preparation before publication. A submission can remain pending for longer than the local wait timeout; keep the existing artifact and resume the notarize_release lane. Do not repeatedly rebuild/re-submit while Apple is processing the same bytes. Always inspect accepted logs for warnings as well.

Release outputs: `Dist/Yer Aç.app`, `YerAc-macOS.zip`, `YerAc-macOS-universal.dmg`, `SHA256SUMS.txt`, `appcast.xml`. The ZIP contains the app ticket; the DMG has its own ticket and includes the stapled app. Do not change/sign/recompress files after the Sparkle feed is signed; regenerate the feed/checksums if bytes change. Follow [UPDATES.md](UPDATES.md) to publish all matching assets together as a new release. Existing public 1.4.0 and older archives are left intact.

## Final verification

```sh
codesign --verify --deep --strict 'Dist/Yer Aç.app'
xcrun stapler validate 'Dist/Yer Aç.app'
xcrun stapler validate Dist/YerAc-macOS-universal.dmg
spctl --assess --type execute --verbose=2 'Dist/Yer Aç.app'
spctl --assess --type open --context context:primary-signature --verbose=2 Dist/YerAc-macOS-universal.dmg
python3 scripts/verify-update.py
python3 -m unittest discover -s Tests/Distribution
```

Gatekeeper should report **Notarized Developer ID**. Test launch on the supported macOS range and verify update discovery. The minimum deployment target remains macOS 14. A future Mac App Store build needs a separate sandbox-compatible distribution without Sparkle or root escalation.

Official references: [Developer ID](https://developer.apple.com/help/account/certificates/create-developer-id-certificates), [notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow), [Fastlane notarize](https://docs.fastlane.tools/actions/notarize/).

## Network extension profiles (1.7+)

The signed distribution now also needs the two MAC_APP_DIRECT profiles described in [NETWORK.md](NETWORK.md). The build validates their app IDs, expiry, Developer ID all-device distribution and content-filter capability. Configure `YERAC_APP_PROFILE` and `YERAC_FILTER_PROFILE` privately. The containing app uses System Extension Install; both app and extension use only the content filter system extension entitlement. No additional entitlement is assigned to the fan helper. The notarization preflight checks all three universal binaries and the network profiles/entitlements.
