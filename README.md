# Yer Aç · KustaSoft

A small native macOS menu bar app to monitor disk space and system activity, clean selected caches and recognized project builds, and review the user Trash. Free to download. English and Turkish. macOS 14 or later, Intel and Apple Silicon.

[Türkçe](README.tr.md) · [Download DMG](https://github.com/kustasoft/macos-cleaner-app-free/releases/latest/download/YerAc-macOS-universal.dmg) · [KustaSoft](https://kustasoft.com) · [Support](mailto:info@kustasoft.com)

## Install and use

Open the DMG and drag **Yer Aç.app** into Applications. Open the app, then use **Scan → review and select items → Clean selected**. A final confirmation appears before deletion. The app does not clean automatically.

The menu bar displays available disk storage, refreshed every three seconds. The default red warning appears at 15% or 20 GB free; both thresholds can be changed in Settings. This measures storage, not RAM.

In Settings you can choose **System / Türkçe / English**, add project folders, and optionally enable **launch at login**. Install the app in `/Applications` or `~/Applications` first. If macOS requires approval, use the button to open Login Items settings. Login launch starts the menu bar app without opening its panel or performing cleanup. About contains version details, website, support email, and source links.

## System monitor

The Monitor tab samples CPU usage, physical RAM, available memory, wired/compressed memory, swap, OS-reported memory pressure, battery charge/power status, network traffic, uptime, thermal state, and the largest resident-memory processes. CPU and network charts retain up to 40 samples in memory. Sampling runs while the Monitor panel is visible, every three seconds. Activity Monitor can be opened for further process management; the app does not force-quit processes or purge RAM.

Metrics use native macOS APIs. Battery condition and temperature appear only if published by the power-source API. Missing data is shown as unavailable. Thermal state is not a CPU temperature or a disk-health percentage. Network values are counter deltas on active `en*` interfaces, not an internet speed test; loopback and virtual VPN interfaces are excluded. RSS process values include shared memory and should not be summed as total RAM usage.

## Trash

The separate **Trash** tab scans only the current user's `~/.Trash` on this Mac. External-volume Trash is outside this release's scope. Review names and sizes, explicitly select entries, acknowledge permanent deletion, then confirm. Nothing is selected automatically. Trash entries may contain personal documents and photos; the cache/source protection rules below do not prevent deletion of Trash entries you explicitly select.

The engine rechecks a full manifest, file identities, and descriptor-relative paths. Changed entries, symlink roots, mount boundaries, and unreadable items are rejected. Symlink entries can be deleted, but their targets are never followed. New unselected top-level entries are preserved. Trash cleanup never invokes the administrator helper. If macOS denies access, the app reports the issue; you may need to enable Full Disk Access manually and reopen the app.

Deletion is permanent, without Trash recovery. Keep backups and inspect selected entries before confirming.

## Cleanup scope and safeguards

- Defined caches for npm downloads, Gradle builds, Unity, Arduino staging, Android temporary installs, and selected applications.
- Recognized Flutter and Next.js build outputs inside selected project folders; Desktop is the default project root.
- Optional advanced items: Xcode device support, MySQL `.err` logs unchanged for at least 30 days, and test data from stopped emulators. Advanced items are excluded from recommended selection. Emulator cleanup permanently removes app logins and test records.
- Protected content includes source files, Git-tracked files, nested Git repositories, `.env` files, keys, databases and sidecars, release IPA/APK/AAB files, `.xcarchive`, and `.dSYM` archives.
- Symlink roots and changed file identities are rejected. Internal symlinks are not followed. Scope, identity, protected content, and running tools are checked again before deletion; busy items are skipped.
- Optional administrator authorization applies only to validated, fixed cache locations or eligible old `.err` logs. Passwords are handled by macOS, not stored or read by this app. MySQL is never stopped automatically.
- Browser history, cookies, sessions, installed SDKs/runtimes, Playwright/Rust tool installations, and downloaded Gradle modules are outside the cleanup scope. Empty files are removed only inside allowed temporary locations.

**Deletion is permanent and does not use the Trash.** Review selected paths before confirming. Outside the explicitly selected Trash workflow, the app does not provide a general document, photo, or system-file deletion feature. Reclaimed space is measured from the change in available disk space; APFS sharing and other apps can make it differ from the scan estimate.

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
"Dist/Yer Aç.app/Contents/MacOS/YerAc" --system-status
"Dist/Yer Aç.app/Contents/MacOS/YerAc" --disk-status
"Dist/Yer Aç.app/Contents/MacOS/YerAc" --scan-summary
```

## Self-hosted landing page

`landing/index.html` is a standalone, responsive, Turkish/English page with inline styles and JavaScript. Upload it to any folder on your own site; no build tools, external assets, or GitHub Pages setup are needed. See [upload instructions](landing/YUKLEME.md). Download links point to the latest GitHub release.

© 2026 KustaSoft · [kustasoft.com](https://kustasoft.com) · [info@kustasoft.com](mailto:info@kustasoft.com)
