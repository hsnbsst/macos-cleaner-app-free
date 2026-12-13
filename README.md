# Yer Aç · KustaSoft

A small native macOS menu bar app to monitor disk space and system activity, clean selected caches and recognized project builds, and review the user Trash. Free to download. English and Turkish. macOS 14 or later, Intel and Apple Silicon.

[Türkçe](README.tr.md) · [Download DMG](https://github.com/hsnbsst/macos-cleaner-app-free/releases/latest/download/YerAc-macOS-universal.dmg) · [KustaSoft](https://kustasoft.com) · [Support](mailto:info@kustasoft.com)

## New in 1.7

- [Disk map, folder growth comparisons and duplicate review](ANALYSIS.md). Selected duplicates go to Trash, with a retained copy.
- Folder exclusions, optional cleanup reminder notifications and named fan presets.
- [Optional app firewall](NETWORK.md): Monitor only, Silent and Ask modes; app and destination rules, temporary allowances, inbound rules, optional blocklists, profiles with optional Wi-Fi switching, a review queue and a country view. Connection metadata stays on this Mac; no packet payloads are inspected. Requires explicit macOS system extension/filter approval. Delayed identity checks allow traffic; an unresponsive extension causes Yer Aç to disable its own filter. The [network workspace](NETWORK-UI.md) includes search, grouping, a live speed chart that works with the filter off, and a detachable control panel.

## Install and use

Open the DMG and drag **Yer Aç.app** into Applications. Open the app, then use **Scan → review and select items → Clean selected**. A final confirmation appears before deletion. The app does not clean automatically.

The menu bar displays available disk storage, refreshed every three seconds. The default red warning appears at 15% or 20 GB free; both thresholds can be changed in Settings. This measures storage, not RAM.

In Settings you can choose **System / Türkçe / English**, add project folders, and optionally enable **launch at login**. Install the app in `/Applications` or `~/Applications` first. If macOS requires approval, use the button to open Login Items settings. Login launch starts the menu bar app without opening its panel or performing cleanup. About contains version details, website, support email, and source links.

## Scan resource protection (1.3.1)

The Clean scan is metadata-first and bounded: 45 seconds overall between filesystem calls, 100,000 inspected entries overall, 50,000 entries / 20 seconds per cleanup tree, 4,096 direct directory children and protected paths. An incompletely verified cleanup tree is skipped rather than offered for deletion. Filesystem/permission calls may remain blocked longer; Cancel releases the read-only UI and ignores the eventual result. Another scan is prevented while that worker remains pending.

The scan stops if free space falls below 5 GB, decreases by more than 256 MB from its starting value, or app RSS exceeds 512 MiB / increases by more than 256 MiB. Checks run during traversal and a 0.5-second UI watchdog. These are protective thresholds, not a reservation of disk space or proof that the app caused a change; other apps can use disk and RAM concurrently. No hard memory or disk quota is imposed by macOS.

Each directory iteration releases temporary Cocoa objects. Project manifests and helper output have size limits checked before consumption. Known cloud paths and dataless placeholders are skipped. The scan reads existing simulator records without starting `xcrun` or CoreSimulator. Only locally recorded stopped devices can appear; unavailable simulator discovery is no longer performed during scanning. Simulator state is checked live only after explicit cleanup confirmation.

**Settings → Copy last scan report** copies aggregate before/after free-disk, app RSS, global swap, peak RSS, traversal counts, elapsed time and stop reason. One small JSON report overwrites `~/Library/Application Support/YerAc/scan-diagnostics.json`; no filenames or file contents are stored, and nothing is uploaded. Global swap or free-space changes alone do not establish a cause. For a disk-growth issue, quit 1.3.0 and update before scanning again; this release does not automatically delete swap or recover space already consumed.

## In-app updates (1.4)

**Settings or About → Check for updates** opens Sparkle's update interface. Optional automatic daily checks and automatic download/installation are both **off by default**. The install setting depends on automatic checking. Enabling it permits installation when appropriate or on app quit; manual mode presents Sparkle's install/relaunch choice. Scanning, cleaning and pending read workers block new update checks, and relaunch is deferred until they finish. The app blocks new cleanup work during an active update session.

Updates use the public GitHub release feed over HTTPS. Both the feed and ZIP must have valid Ed25519 signatures; the archive is verified before extraction. Failed verification or a failed download leaves the installed app in place. Sparkle system profiling is disabled. Checking/downloading contacts GitHub (normal network metadata such as IP and app/version headers is visible to the server), but no files or cleaning reports are uploaded.

**1.3.1 and earlier need one manual DMG install to acquire the updater.** New GitHub releases must include the signed `appcast.xml` and its matching archive; creating a release record alone is insufficient. See [release/update instructions](UPDATES.md). This mechanism is for the website/GitHub distribution. A future Mac App Store build must omit Sparkle and use the store's update system.

## Compact menu bar (1.6)

Free space, CPU temperature and highest fan RPM appear in small colored columns. Hover for exact per-fan readings. Low storage turns red; CPU temperature uses green/orange/red. Settings can restore the disk-only indicator. Enabling these metrics samples only CPU sensors and fan RPM every three seconds even with the panel closed, without process lists or full sensor discovery. Stale/unavailable readings show a dash.

## System monitor

The Monitor tab samples CPU usage, physical RAM, available memory, wired/compressed memory, swap, OS-reported memory pressure, battery charge/power status, network traffic, uptime, thermal state, and the largest resident-memory processes. CPU and network charts retain up to 40 samples in memory. Sampling runs while the Monitor panel is visible, every three seconds. Activity Monitor can be opened for further process management; the app does not force-quit processes or purge RAM.

Metrics use native macOS APIs. Battery condition and temperature appear only if published by the power-source API. Missing data is shown as unavailable. Thermal state is not a CPU temperature or a disk-health percentage. Network values are counter deltas on active `en*` interfaces, not an internet speed test; loopback and virtual VPN interfaces are excluded. RSS process values include shared memory and should not be summed as total RAM usage.

## Fans and temperatures (1.6)

**Monitor → Fans and temperatures** adds left/right RPM bars, factory fan limits, GPU names and available CPU, GPU, battery, enclosure, airflow/cooling and memory temperatures. Other readable temperature keys are included. Unsupported readings stay N/A; labels and available sensors vary by Mac model. Reads run locally while Monitor is visible.

Compatible Intel Macs can optionally use **System / Manual / Maximum / Auto Maximum** fan modes after enabling the signed helper and approving it in macOS. Auto Maximum switches at CPU 80 °C and returns to system management after 30 seconds at or below 70 °C. Overrides are not saved; connection loss, sleep and expired heartbeats request system control. Manual sliders and numeric RPM fields apply only after pressing Apply and are restricted to factory limits. CPU/GPU 90 °C or OS serious thermal pressure can raise a manual target to maximum; lost CPU readings return control to the system. **Apple Silicon fan control is disabled in this release; available readings remain supported.** Automated mutation tests use fake hardware; see [release validation](VERIFICATION-1.6.md) for live verification. See [FANS.md](FANS.md) for compatibility, permissions and recovery limits.

## Trash

The separate **Trash** tab scans only the current user's `~/.Trash` on this Mac. External-volume Trash is outside this release's scope. Review names and sizes, explicitly select entries, acknowledge permanent deletion, then confirm. Nothing is selected automatically. Trash entries may contain personal documents and photos; the cache/source protection rules below do not prevent deletion of Trash entries you explicitly select.

The engine rechecks a full manifest, file identities, and descriptor-relative paths. Changed entries, symlink roots, mount boundaries, and unreadable items are rejected. Symlink entries can be deleted, but their targets are never followed. New unselected top-level entries are preserved. Trash cleanup never invokes the administrator helper. If macOS denies access, the app reports the issue; you may need to enable Full Disk Access manually and reopen the app.

Deletion is permanent, without Trash recovery. Keep backups and inspect selected entries before confirming.

## Review files, logs, and applications

The separate **Review** tab offers three manual workflows. Nothing is selected automatically, and selected items move to the macOS Trash after confirmation. **Moving to Trash does not reclaim disk space until the Trash is emptied separately.** History labels these operations as “In Trash”, without reporting reclaimed space.

- **Files:** default scope is Downloads; you can choose a local folder inside your home directory. Lists DMG/PKG installers unchanged for at least 14 days, files of 100 MB or more, and files unchanged for at least 180 days. Size and modification age are review signals, not proof that a file is unused. Reveal in Finder and path search help you inspect each entry.
- **Logs:** only regular `.log`, `.crash`, and `.ips` files unchanged for at least 30 days under your own `Library/Logs`. Open or unverifiable files are skipped.
- **Applications:** validated native third-party app bundles directly inside `/Applications` and `~/Applications`. Apple apps, Yer Aç, symlink/script launchers, and running apps/helpers are excluded or blocked. Bundle metadata is checked again before the move. Settings, licenses, containers, and support data outside the bundle stay in place; this is not an automatic app-leftover purge.

Review excludes system/Library/tool roots, detected Git/source projects and SDKs, known secret/database/configuration formats, hidden content, packages in file scans, detected iCloud items, and common Dropbox/OneDrive/Google Drive paths. Symlink roots and changed items are rejected. File/log scans have a 20-second traversal budget plus item/depth limits. Individual macOS filesystem or permission requests can still take longer. Cancel immediately releases the read-only Review UI, discards the eventual result, and prevents duplicate workers while a request is pending. Restart the app if a macOS access request remains unanswered. App scans inspect metadata and a four-byte native executable header without executing the target. The app tree metadata digest is rechecked before a move. No administrator helper or permanent-delete fallback is used by Review.

Browser profiles, mail attachments, phone backups, document versions, user accounts, app language resources, and universal executable slices are not added to automatic cleanup. Compiler caches now include two fixed Clang module-cache locations, skipped while compiler tools are running.

## Cleanup scope and safeguards

- Defined caches for npm downloads, Gradle builds, Unity, Arduino staging, Android temporary installs, and selected applications.
- Recognized Flutter and Next.js build outputs inside selected project folders; Desktop is the default project root.
- Optional advanced items: Xcode device support, MySQL `.err` logs unchanged for at least 30 days, and test data from stopped emulators. Advanced items are excluded from recommended selection. Emulator cleanup permanently removes app logins and test records.
- Protected content includes source files, Git-tracked files, nested Git repositories, `.env` files, keys, databases and sidecars, release IPA/APK/AAB files, `.xcarchive`, and `.dSYM` archives.
- Symlink roots and changed file identities are rejected. Internal symlinks are not followed. Scope, identity, protected content, and running tools are checked again before deletion; busy items are skipped.
- Optional administrator authorization applies only to validated, fixed cache locations or eligible old `.err` logs. Passwords are handled by macOS, not stored or read by this app. MySQL is never stopped automatically.
- Browser history, cookies, sessions, installed SDKs/runtimes, Playwright/Rust tool installations, and downloaded Gradle modules are outside the cleanup scope. Empty files are removed only inside allowed temporary locations.

**Deletion is permanent and does not use the Trash.** Review selected paths before confirming. Personal files can be explicitly moved to Trash in Review, then permanently deleted only through the separate Trash workflow. The cache cleaner does not provide a general document, photo, or system-file deletion feature. Reclaimed space is measured from the change in available disk space; APFS sharing and other apps can make it differ from the scan estimate.

Cleaning runs locally. History is stored in `~/Library/Application Support/YerAc/history.json`. There is no account, analytics, cloud upload, or background automatic deletion. Optional update checks/downloads contact GitHub as described above.

## Distribution

Official **1.4.1 and later releases are Developer ID signed and Apple-notarized**. Tickets are stapled to both the app and DMG, and Gatekeeper assessment must report `Notarized Developer ID` before release. `SHA256SUMS.txt` and the signed Sparkle feed are included. Earlier 1.4.0-and-older archives remain ad-hoc signed. A local source build defaults to ad-hoc signing unless a Developer ID identity is configured. See [SIGNING.md](SIGNING.md) for the Fastlane preparation workflow.

## Build and verify

Requires macOS, Xcode command line tools with Swift 5.9 or later, and the macOS SDK. Sparkle 2.10.1 is pinned through Swift Package Manager; its upstream license is bundled. The SMC reference notice from Stats (MIT) is bundled too.

```sh
swift test --disable-sandbox --cache-path .swiftpm/cache
python3 scripts/check-localizations.py
bash scripts/build.sh --universal
bash scripts/create-dmg.sh
```

Outputs: `Dist/Yer Aç.app`, `Dist/YerAc-macOS.zip`, `Dist/YerAc-macOS-universal.dmg`, and `Dist/SHA256SUMS.txt`. Omit `--universal` for a native-only development build. DMG packaging requires a universal build. Set `YERAC_SIGN_IDENTITY` to an available signing identity if building a signed distribution; notarization is a separate step.

Tests clean only owned temporary fixtures, never actual user files. Read-only CLI checks:

```sh
"Dist/Yer Aç.app/Contents/MacOS/YerAc" --hardware-status
"Dist/Yer Aç.app/Contents/MacOS/YerAc" --system-status
"Dist/Yer Aç.app/Contents/MacOS/YerAc" --disk-status
"Dist/Yer Aç.app/Contents/MacOS/YerAc" --scan-summary
```

## Self-hosted landing page

`landing/index.html` is a standalone, responsive, Turkish/English page with inline styles and JavaScript. Upload it to any folder on your own site; no build tools, external assets, or GitHub Pages setup are needed. See [upload instructions](landing/YUKLEME.md). Download links point to the latest GitHub release.

## License

Yer Aç is distributed under the [MIT License](LICENSE). Copyright © 2026 KustaSoft.

You may use, modify, and redistribute the software, including commercially, provided the copyright and license notices are retained. The software is provided without warranty; see the full license for the terms and limitations of liability.

© 2026 KustaSoft · [kustasoft.com](https://kustasoft.com) · [info@kustasoft.com](mailto:info@kustasoft.com)
