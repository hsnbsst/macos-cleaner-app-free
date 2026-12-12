# Optional outbound network filter (1.7)

Yer Aç uses Apple's Network Extension content filter system extension. It does not install a VPN, modify `/etc/hosts`, run `pf` commands, decrypt TLS, or collect packet contents. This is a basic outbound app firewall, not a complete replacement for Little Snitch.

## Enable and disable

Install the signed app in the system `/Applications` folder. The network extension cannot activate from `~/Applications` or a build/Downloads directory. Open **Network → Enable**. macOS may require approval for the KustaSoft system extension in **System Settings → General → Login Items & Extensions**, followed by permission to filter network content. These are explicit user approvals; installing or updating Yer Aç does not silently enable filtering. If an extension update requires a restart, the app reports that status.

The initial policy is monitor-only. Connections opened after activation appear in the list. **Block app**, **Allow app**, **Allow for 10 minutes**, or **Block only this destination** creates a rule and enables enforcement. **Pause rules** keeps monitoring while allowing traffic. **Disable filter** turns off the macOS filter configuration. macOS manages removal of installed system extensions when their containing application is removed; a restart may be required.

Only outbound sockets with a kernel-provided audit token for the current user are considered. Verified app identities support rules; timed-out or unverified identities can appear as read-only PID entries. System accounts and loopback flows bypass the filter. TCP/UDP endpoints and reported inbound/outbound byte counts are shown. Counts describe the retained flows, not all historical traffic. Hostnames are shown only when macOS exposes them; IP addresses are otherwise used. Source apps/helpers are grouped under a verified outer app only when their signing teams match. Apple-signed services, system accounts and Yer Aç itself are protected. Unsigned/unverifiable sources are allowed and not offered for blocking. Identity checks run off the flow callback queue, with eight worker slots and a 250 ms timeout. Saturated or timed-out lookups allow traffic. Late results cannot retroactively block that flow. Code identity checks are offline and skip bundle resource hashing; root XPC authentication retains its separate fixed identifier/team requirements. System DNS resolution can remain visible to DNS servers even when a requesting app's destination socket is blocked.

Rules bind to user ID, canonical executable/app path and code signing designated requirement rather than PID alone. Moving an app, changing its signature or replacing an unsigned build can require a new rule. Permanent destination rules are more specific than app rules; a matching unexpired temporary allowance overrides permanent blocks. The newest rule wins within the same specificity. Tracked open sockets are reevaluated every ten seconds for expired temporary allowances. Limits: 500 rules per user, 1000 across the running provider.

New connections use the current rules. A block is also requested for retained open sockets. Dropped connections require reconnection after an allowance; this does not revive a terminated TCP connection. Only the most recent 2000 flows are retained, so older still-open sockets cannot all be revisited. Other VPNs/content filters, protected system traffic and macOS endpoint attribution can affect visibility; this is not a packet-level security guarantee.

## Privacy and limits

The extension keeps a maximum of 2000 metadata records in memory. The host reads at most 500 recent records per poll and displays the last 200 connections. It merges a maximum of 2000 records for the current user, with a 24-hour retention window and a 1.5 MB serialized limit. While the panel is open, snapshots refresh every three seconds; the host persists dirty history at most every ten seconds. The extension's memory history disappears when it restarts. Expired disk history is pruned at startup or the next poll; the app does not claim secure erasure of backups or filesystem snapshots.

Rules persist in the macOS filter provider configuration and local preferences. History, names and paths remain on the Mac; no analytics server receives them. **Clear history** removes the host and provider records for the connected user without changing rules. No URLs, TLS content, passwords or payload bytes are inspected. The data provider exchanges metadata only, through XPC restricted to the same Apple signing team and fixed host bundle ID; replies are scoped to the connecting user's effective UID. The host verifies the provider signature too. No arbitrary root file operation or root shell API is exposed.

## Building

Use a Developer ID Application certificate and two **Developer ID / MAC_APP_DIRECT** provisioning profiles for:

- Main app: `com.kustasoft.yerac`, Network Extensions, App Groups and System Extension Install capabilities.
- Extension: `com.kustasoft.yerac.network-filter`, Network Extensions and App Groups capabilities.

Configure `YERAC_APP_PROFILE` and `YERAC_FILTER_PROFILE` (default private paths `.local/network/app.provisionprofile` and `.local/network/filter.provisionprofile`), signing identity and expected team as described in [SIGNING.md](SIGNING.md). Profiles must allow `content-filter-provider-systemextension`. Only the content-filter network entitlement is signed into the binaries. Both processes declare the macOS app group `<TEAM>.com.kustasoft.yerac`; the Mach service must be prefixed by that group. The provisioning profiles must authorize the group (the macOS `<TEAM>.*` entry is accepted). Both bundles include `NSSystemExtensionUsageDescription`. The fan helper retains its separate narrow interface and receives no network entitlement. For another team/bundle ID, adjust the extension Info.plist Mach service name and fixed signing identifiers consistently.

Universal main app, fan helper and system extension are signed inside-out, then the entire app and DMG are notarized. Never commit signing keys, API keys or `.local`. Apple's framework documentation: [content filter deployment](https://developer.apple.com/documentation/technotes/tn3134-network-extension-provider-deployment), [Network Extension entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.networking.networkextension).

## Connection continuity and interface

The application provides an always-available Disable action, including while a request is in progress. Stale activation responses cannot re-enable a filter after cancellation. If the provider stops responding, the host disables its own filter; known configuration restarts have a short reconnection grace period. This does not change another product’s filter. These safeguards prioritize connection continuity, so this is not a default-deny firewall or an absolute security boundary for every process.

The [network workspace](NETWORK-UI.md) groups applications and rules, provides search and an inspector, and shows a real interface traffic chart. Interface speed remains available with the optional filter off. The six-minute chart and optional menu bar rates are separate from per-app bytes reported by Network Extension.
