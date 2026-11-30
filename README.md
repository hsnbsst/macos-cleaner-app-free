# Yer Aç · KustaSoft

A small native macOS menu bar app to monitor **disk storage** and clean selected caches and recognized project build outputs. Free to download. English and Turkish. macOS 14 or later, Intel and Apple Silicon.

[Türkçe](README.tr.md) · [Download DMG](https://github.com/kustasoft/macos-cleaner-app-free/releases/latest/download/YerAc-macOS-universal.dmg) · [KustaSoft](https://kustasoft.com) · [Support](mailto:info@kustasoft.com)

## Install and use

Open the DMG and drag **Yer Aç.app** into Applications. Open the app, then use **Scan → review and select items → Clean selected**. A final confirmation appears before deletion. The app does not clean automatically.

The menu bar displays available disk storage, refreshed every three seconds. The default red warning appears at 15% or 20 GB free; both thresholds can be changed in Settings. This measures storage, not RAM.

In Settings you can choose **System / Türkçe / English**, add project folders, and optionally enable **launch at login**. Install the app in `/Applications` or `~/Applications` first. If macOS requires approval, use the button to open Login Items settings. Login launch starts the menu bar app without opening its panel or performing cleanup. About contains version details, website, support email, and source links.

## Cleanup scope and safeguards

- Defined caches for npm downloads, Gradle builds, Unity, Arduino staging, Android temporary installs, and selected applications.
- Recognized Flutter and Next.js build outputs inside selected project folders; Desktop is the default project root.
- Optional advanced items: Xcode device support, MySQL `.err` logs unchanged for at least 30 days, and test data from stopped emulators. Advanced items are excluded from recommended selection. Emulator cleanup permanently removes app logins and test records.
- Protected content includes source files, Git-tracked files, nested Git repositories, `.env` files, keys, databases and sidecars, release IPA/APK/AAB files, `.xcarchive`, and `.dSYM` archives.
- Symlink roots and changed file identities are rejected. Internal symlinks are not followed. Scope, identity, protected content, and running tools are checked again before deletion; busy items are skipped.
- Optional administrator authorization applies only to validated, fixed cache locations or eligible old `.err` logs. Passwords are handled by macOS, not stored or read by this app. MySQL is never stopped automatically.
- Browser history, cookies, sessions, installed SDKs/runtimes, Playwright/Rust tool installations, and downloaded Gradle modules are outside the cleanup scope. Empty files are removed only inside allowed temporary locations.

**Deletion is permanent and does not use the Trash.** Review selected paths before confirming. The app does not provide a general document, photo, or system-file deletion feature. Reclaimed space is measured from the change in available disk space; APFS sharing and other apps can make it differ from the scan estimate.

Cleaning runs locally. History is stored in `~/Library/Application Support/YerAc/history.json`. There is no account, analytics, cloud upload, or background automatic deletion.

## Distribution

Public binaries are **ad-hoc signed and not notarized**. They do not have an Apple Developer ID signature. macOS may block the initial launch; verify the download source and consult [Apple’s instructions](https://support.apple.com/guide/mac-help/mh40616/mac). The release includes `SHA256SUMS.txt` for integrity checks. You can also build from source.

## Build and verify

Requires macOS, Xcode command line tools with Swift 5.9 or later, and the macOS SDK. No third-party package dependencies.

```sh
swift test --disable-sandbox --cache-path .swiftpm/cache
python3 scripts/check-localizations.py
bash scripts/build.sh --universal
bash scripts/create-dmg.sh
```

Outputs: `Dist/Yer Aç.app`, `Dist/YerAc-macOS.zip`, `Dist/YerAc-macOS-universal.dmg`, and `Dist/SHA256SUMS.txt`. Omit `--universal` for a native-only development build. DMG packaging requires a universal build. Set `YERAC_SIGN_IDENTITY` to an available signing identity if building a signed distribution; notarization is a separate step.

Tests clean only owned temporary fixtures, never actual user files. Read-only CLI checks:

```sh
"Dist/Yer Aç.app/Contents/MacOS/YerAc" --disk-status
"Dist/Yer Aç.app/Contents/MacOS/YerAc" --scan-summary
```

## Self-hosted landing page

`landing/index.html` is a standalone, responsive, Turkish/English page with inline styles and JavaScript. Upload it to any folder on your own site; no build tools, external assets, or GitHub Pages setup are needed. See [upload instructions](landing/YUKLEME.md). Download links point to the latest GitHub release.

© 2026 KustaSoft · [kustasoft.com](https://kustasoft.com) · [info@kustasoft.com](mailto:info@kustasoft.com)
