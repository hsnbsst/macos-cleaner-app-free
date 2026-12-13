# Network interface design

Yer Aç keeps its compact menu bar panel and adds a separate resizable network workspace (1100 × 760, minimum 940 × 640). It uses native macOS titlebar controls, keyboard accessible lists and forms, and system light/dark appearances. Reference screenshots informed the navigation and information hierarchy; no third-party artwork or interface assets are bundled.

## Workspace

The 200-point sidebar lists these sections, each with a count where relevant:

- **Connections**: applications with connection counts and retained byte counters, or destinations when grouped by domain or country.
- **Review**: allowed connections that no rule covers, grouped by app, with Allow, Block and Mark seen actions.
- **Rules**: all rules, with a remove action.
- **Profiles**: named rule sets, Wi-Fi name assignment and automatic switching.
- **Blocked**: blocked connections only.
- **Temporary**: rules that expire.
- **Blocklists**: built-in and custom lists, update interval and file import.
- **Settings**: filter status and mode, rule export/import, country data, and storage and clearing options.

The sidebar footer shows the current mode and the note that data stays on this Mac. The search field accepts `uyg:`, `alan:`, `port:`, `durum:`, `yön:` and `ülke:` tokens (see [NETWORK.md](NETWORK.md)).

The connections list has an App / Domain / Country grouping picker; Country appears only when country data is loaded. The list area is flexible and a 280-point inspector shows a summary or the selected app's destinations, counters, recent decisions and actions. The rule editor sets app-wide or exact destination/port rules, allow or block, outbound or inbound, and permanent or ten-minute lifetime.

## Prompt window and control panel

The Ask prompt is a small floating panel at the top-right of the screen. It shows the app, destination, a category label, a countdown to the automatic allow, and the duration and scope choices. It never takes keyboard focus. Further pending requests are counted in the panel.

The control panel is a separate utility window (340 × 520, minimum 300 × 420) with mode buttons, a profile menu when more than one profile exists, live rates, a six-minute chart, 24-hour counts, a link to Review and the most recent blocked connections. It can be set to stay on top.

## Visual system

Design tokens are defined in `Sources/YerAc/NetworkTheme.swift`: system backgrounds and text, an adaptive green accent (light #1A6E52, dark #80E3BD), a solid dark green primary action with white text, adaptive teal download and blue upload lines. Small colored labels use darker tones in light appearance and lighter tones in dark appearance; the primary action keeps a dark green background and white text. Spacing uses 4/8/12/16/24/32 points; cards use a 12-point radius. SF system typography uses 11/13/17/22/24-point roles, semantic caption/body styles and monospaced counters. Native desktop controls, focus rings, labels, icons and text supplement all status colors. App icons are rendered into bounded 32-point images and cached for at most 128 applications. No animation is needed for understanding the graph or actions.

## Traffic and status

The live mirrored traffic chart is based on the Mac's physical network interface counters, sampled every three seconds, retaining at most 120 samples / six minutes. It works with the optional filter disabled. It is separate from per-app counters reported by macOS; missing data is displayed as missing, not synthesized. App and endpoint records require the optional content filter. Optional menu bar download/upload rates are controlled in Settings.

Menu bar settings independently control free disk space, CPU temperature, fan RPM and download/upload speed. Only enabled columns occupy space. With all four disabled, a single clickable application icon remains; background app functions continue. CPU/fan sampling is skipped when neither hardware indicator is shown, unless a monitoring panel needs it. Preferences persist across launches.

## Failure and default behaviour

The filter's disable action remains available during in-flight operations. Missing extension responses cause the host to disable only its own filter. The default mode is Monitor only, which allows everything. There is no default-deny mode. System accounts, loopback flows, protected apps and unverified identities are allowed. Expensive identity verification runs off the flow callback queue, with at most eight workers and a 250 ms deadline; late responses cannot retroactively deny a timed-out connection. Running code checks are offline, without bundle resource hashing; root XPC authentication still uses the fixed bundle identifiers and Apple signing team requirements.
