# Optional network filter (2.0)

Yer Aç uses Apple's Network Extension content filter system extension. It does not install a VPN, modify `/etc/hosts`, run `pf` commands, decrypt TLS, or collect packet contents. This is a basic app firewall, not a complete network security product.

## Enable and disable

Install the signed app in the system `/Applications` folder. The network extension cannot activate from `~/Applications` or a build/Downloads directory. Open **Network → Enable**. macOS may require approval for the KustaSoft system extension in **System Settings → General → Login Items & Extensions**, followed by permission to filter network content. These are explicit user approvals; installing or updating Yer Aç does not silently enable filtering. If an extension update requires a restart, the app reports that status.

After enabling, the filter starts in **Monitor only** mode: connections are recorded and none are blocked. **Disable filter** turns off the macOS filter configuration. macOS manages removal of installed system extensions when their containing application is removed; a restart may be required.

## Modes

- **Monitor only**: every connection is allowed and recorded. Rules are not applied. This is the initial mode.
- **Silent**: rules apply. A new connection with no matching rule is allowed and added to the Review queue.
- **Ask**: rules apply. For a new outbound connection with no matching rule, the extension holds the connection and the app shows a prompt. The prompt offers Allow or Block, a duration (once, 10 minutes, or always) and a scope (this destination only, or all connections of the app). The connection is **allowed** if the prompt is not answered within 20 seconds, if Yer Aç is not running or not connected to the extension, or if more than 32 flows are already waiting. A "once" answer is remembered for 60 seconds for the same app and host. The prompt window never takes keyboard focus.

Ask mode needs the protocol version 2 extension (see *Updating the extension* below).

## Identity

Socket flows in both directions are considered when macOS supplies a kernel audit token for a current-user process. System accounts (UID below 500) and loopback flows bypass the filter. TCP/UDP endpoints and reported inbound/outbound byte counts are shown. Counts describe the retained flows, not all historical traffic.

Verified app identities support rules. Timed-out, unsigned or otherwise unverifiable sources appear as read-only PID entries and are always allowed. Source apps and helpers are grouped under a verified outer app only when their signing teams match. Apple-signed services, system paths (`/System`, `/usr`), system accounts and Yer Aç itself are protected and always allowed.

Identity checks run off the flow callback queue, with eight worker slots and a 250 ms timeout. Saturated or timed-out lookups allow traffic. Late results cannot retroactively block that flow. Code identity checks are offline and skip bundle resource hashing; root XPC authentication retains its separate fixed identifier/team requirements. System DNS resolution can remain visible to DNS servers even when a requesting app's destination socket is blocked.

Rules bind to user ID, canonical executable/app path and code signing designated requirement rather than PID alone. Moving an app, changing its signature or replacing an unsigned build can require a new rule.

## Hostnames and IP addresses

The host shown for a connection is the remote hostname macOS provides for the socket when it is available; otherwise the IP address is used. Rules match either the hostname or the IP address. Hostname-based rules therefore depend on macOS supplying a name, which is not always the case.

## Rule precedence

1. Protected apps are always allowed.
2. Monitor only mode allows everything.
3. A matching unexpired temporary allowance allows the connection, whatever the scope of the blocking rule it overrides.
4. User rules for the app and direction. The more specific scope wins (host and port, then host, then port, then app-wide). Within the same scope, the newest rule wins.
5. Blocklists (outbound only, and only when no user rule matched).
6. Otherwise the connection is allowed.

Rules are created from the inspector (allow or block an app, or a specific destination and port; outbound or inbound; permanent or ten minutes), from the Review queue, from an Ask prompt, or as a ten-minute allowance from the control panel. Tracked open sockets are reevaluated every ten seconds for expired temporary allowances. Limits: 500 rules per user, 1000 across the running provider.

## Inbound connections

Inbound connections are recorded and shown with their direction. Only explicit inbound rules apply to them. Ask prompts and blocklists are outbound only.

## Connections and rules: what happens to open flows

New connections use the current rules. A block is also requested for retained open sockets. Dropped connections require reconnection after an allowance; this does not revive a terminated TCP connection. Only the most recent 2000 flows are retained, so older still-open sockets cannot all be revisited. Other VPNs/content filters, protected system traffic and macOS endpoint attribution can affect visibility; this is not a packet-level security guarantee.

## Blocklists

Blocklists are optional and off by default. Built-in sources:

- **Spamhaus DROP**: IPv4 CIDR ranges (`https://www.spamhaus.org/drop/drop.txt`).
- **StevenBlack hosts**: ad and tracking domains, MIT licensed (`https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts`).

You can also add a custom `https` URL or import a local text file. Accepted entries are hosts-file lines, plain domains, IPv4 addresses and CIDR ranges, and simple `||domain^` lines. `#` and `;` start comments.

- Update interval: daily, weekly (the default) or manual.
- Downloads must use `https` (a redirect to a non-`https` address is rejected). A file is limited to 12 MB, and each list is parsed up to 300 000 unique entries.
- Downloads connect to the list's host. Downloaded lists are cached under `Application Support/Yer Aç/blocklists` with `0600` permissions.
- A domain entry matches the domain and its subdomains, and only when macOS provides the hostname. IP and CIDR entries always match.
- Lists apply only in Silent and Ask modes, only to outbound flows, and only when no user rule matched the connection.
- The merged list is sent to the extension over the existing XPC connection and kept in the extension's memory. The extension does not write it to disk.

## Review queue

Silent mode records allowed outbound connections that no rule covers. The Review queue groups them by app and lists up to 50 hosts per app. For each app you can allow it (app-wide rule), block it (app-wide rule), or mark it as seen; **Mark all seen** marks everything. Seen markers are kept for 400 days, up to 5000 entries, in local preferences. Rules are created only by these explicit actions.

## Rule explanations

The inspector shows the most recent connections for the selected app with the reason for each decision: protected, monitor only, no rule (allowed), the winning rule, a temporary allowance, or a blocklist name. Explanations reflect the current rules.

## Search, grouping and views

The search field accepts free text (matched against app name, path, host and transport) and these tokens:

| Token | Meaning |
|---|---|
| `uyg:` / `app:` | application name |
| `alan:` / `host:` | hostname or IP |
| `port:` | port number |
| `durum:` / `status:` | `engellendi`/`blocked` or `izinli`/`allowed` |
| `yön:` / `yon:` / `dir:` | `gelen`/`inbound` or `giden`/`outbound` |
| `ülke:` / `ulke:` / `country:` | two-letter country code (needs country data) |

Connections can be grouped by **App**, by **Domain** (an approximate registrable domain; a small table of common two-part suffixes such as `co.uk` and `com.tr` is applied, and IP addresses are kept as-is), or by **Country** (only when country data is loaded). Country is a grouping and search filter only: rules carry no country, and a country filter hides all rules.

## Long-term traffic summary

Per-app daily inbound and outbound totals are kept for 400 days in `Application Support/Yer Aç/network-traffic.json` with `0600` permissions. Totals are computed from the byte counters reported for each connection, so one connection is not counted twice. The inspector shows the last 12 weeks. **Clear traffic summary** in Network settings deletes the saved summary; the connection history is cleared separately.

## Rule export and import

Settings can export permanent rules to a JSON file (format `com.kustasoft.yerac.network-rules`, version 1). Temporary rules are not exported. Import requires the filter to be enabled and connected, accepts files up to 1 MB, validates every rule, skips duplicates and invalid entries, and reports the number added and skipped. A malformed or invalid file leaves existing rules unchanged.

## Profiles

Profiles are named sets of permanent rules. Up to 10 profiles can exist; names are 1 to 40 characters and unique. A new profile can start with a copy of the active profile's permanent rules.

- Activating a profile replaces the permanent rules with the profile's rules. Temporary rules are kept.
- The active profile's rules are updated from the rules the extension reports, so changes made in the app are saved to it.
- The active profile and the last remaining profile cannot be deleted.
- Each Wi-Fi name belongs to one profile (up to 20 names per profile). Adding a name to a profile removes it from the others.
- **Automatic switching** by Wi-Fi name is optional. It reads the current Wi-Fi name (CoreWLAN) about every 30 seconds and switches only when that name changes, so a manual choice on the same network is kept. It requires macOS Location permission, which is used only to read the Wi-Fi name. Location is not stored or sent. The main app carries the `com.apple.security.personal-information.location` entitlement for the hardened runtime, and `NSLocationUsageDescription` explains the use.

Profile switching requires the filter to be enabled and connected.

## Country view

The optional country view uses the DB-IP Country Lite dataset (CC BY 4.0). The download is started by **Download/Update** or by the optional monthly automatic update (off by default, checked every six hours and refreshed when the local copy is older than 35 days). The current month's file is requested first, with the previous month as fallback. Only the download itself connects to `download.db-ip.com`. Lookups are local: each connection's IP address is looked up in the stored table on this Mac. The table is stored as a binary property list in `Application Support/Yer Aç/geo/country.plist` with `0600` permissions and can be deleted. Attribution: "IP Geolocation by DB-IP", https://db-ip.com.

## Detachable control panel

The network menu can open a separate control panel: a small utility window with the mode buttons, a profile menu, current download and upload rates with a six-minute chart, 24-hour blocked and connection counts, the pending review count, the four most recent blocked outbound connections with a ten-minute allow button, and a button to open the network workspace. The panel can stay above other windows (on by default) and reopens at launch if it was open when the app last quit.

## Privacy and limits

The extension keeps a maximum of 2000 metadata records in memory, which disappear when it restarts. For the connected user, the host reads at most 500 records per poll, keeps up to 2000 records from the last 24 hours, and persists history at most every ten seconds, with a serialized limit of 1.5 MB. While the workspace or control panel is open, the host refreshes about every three seconds. Expired disk history is pruned at startup or the next poll. The app does not claim secure erasure of backups or filesystem snapshots.

Rules persist in the macOS filter provider configuration and local preferences. History, names and paths remain on the Mac; no analytics server receives them. **Clear history** removes the host and provider records for the connected user without changing rules. No URLs, TLS content, passwords or payload bytes are inspected. The data provider exchanges metadata only, through XPC restricted to the same Apple signing team and fixed host bundle ID; replies are scoped to the connecting user's effective UID. The host verifies the provider signature too. No arbitrary root file operation or root shell API is exposed.

The only network requests the feature makes on its own initiative are the blocklist and country-data downloads described above, each started by the user or by an option the user turned on.

## Updating the extension

Ask mode, blocklists and profiles require protocol version 2 (`NetworkService.protocolVersion`). When an older extension is running, the app shows a notice in those sections. Turn the filter off and enable it again so the new extension is installed.

## Building

Use a Developer ID Application certificate and two **Developer ID / MAC_APP_DIRECT** provisioning profiles for:

- Main app: `com.kustasoft.yerac`, Network Extensions, App Groups and System Extension Install capabilities.
- Extension: `com.kustasoft.yerac.network-filter`, Network Extensions and App Groups capabilities.

Configure `YERAC_APP_PROFILE` and `YERAC_FILTER_PROFILE` (default private paths `.local/network/app.provisionprofile` and `.local/network/filter.provisionprofile`), signing identity and expected team as described in [SIGNING.md](SIGNING.md). Profiles must allow `content-filter-provider-systemextension`. Only the content-filter network entitlement is signed into the binaries. Both processes declare the macOS app group `<TEAM>.com.kustasoft.yerac`; the Mach service must be prefixed by that group. The provisioning profiles must authorize the group (the macOS `<TEAM>.*` entry is accepted). Both bundles include `NSSystemExtensionUsageDescription`. The main app also carries the location entitlement and usage description used for Wi-Fi name reads. The fan helper retains its separate narrow interface and receives no network entitlement. For another team/bundle ID, adjust the extension Info.plist Mach service name and fixed signing identifiers consistently.

Universal main app, fan helper and system extension are signed inside-out, then the entire app and DMG are notarized. Never commit signing keys, API keys or `.local`. Apple's framework documentation: [content filter deployment](https://developer.apple.com/documentation/technotes/tn3134-network-extension-provider-deployment), [Network Extension entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.networking.networkextension).

## Connection continuity and interface

The application provides an always-available Disable action, including while a request is in progress. Stale activation responses cannot re-enable a filter after cancellation. If the provider stops responding, the host disables its own filter; known configuration restarts have a short reconnection grace period. This does not change another product's filter. In Ask mode, unanswered or unreachable prompts allow the connection. These safeguards prioritize connection continuity, so this is not a default-deny firewall or an absolute security boundary for every process.

The [network workspace](NETWORK-UI.md) provides sidebar sections for connections, review, rules, profiles, blocked connections, temporary rules, blocklists and settings, plus search, grouping and an inspector. A live interface traffic chart shows the Mac's network speed; it remains available with the optional filter off. The six-minute chart and optional menu bar rates are separate from per-app bytes reported by Network Extension.
