# Fan and temperature monitor (1.6)

Open **Monitor → Fans and temperatures**. RPM, factory min/max, speed bars, GPU names and available SMC temperatures refresh every three seconds while Monitor is visible. The optional compact colored menu bar also samples CPU sensors and fan RPM while the panel is closed, without process enumeration or full sensor discovery. It is on by default and can be disabled in Settings. Its three columns show rounded free storage, peak readable CPU temperature and highest current fan speed (k RPM); hover for per-fan details. Readings older than 12 seconds show a dash. This uses local IOKit/AppleSMC reads and Metal device names; no network, command-line sensor process, kernel extension or administrator permission is needed for readings. Unsupported measurements remain N/A, never a guessed temperature.

## Sensors and compatibility

The catalog includes Intel CPU core sensors 1–8, CPU PECI/proximity/system agent, integrated/discrete GPU and GPU proximity, battery/management/proximity, bottom/case/top, left/right airflow, ambient virtual, left/right fin stack proximity, platform controller hub and memory proximity. Other readable temperature keys are included by raw key. Labels are model-dependent interpretations of Apple's undocumented SMC keys, not guaranteed physical locations or a core-count/health assessment. CPU/GPU names come from the hardware; not every Mac exposes every sensor. Fanless Macs have no RPM readings. Extra sensor discovery is bounded to 4,096 keys / one second and 160 temperature keys, then cached for the session.

**Fan control is limited to compatible Intel Macs. Apple Silicon gets available readings only in this release.** Intel capability checks require known key formats and plausible factory limits. Runtime writes can still be denied by firmware; commands must pass readback checks or report failure. Unknown formats, firmware test/unlock keys and unsupported hardware are refused.

## Optional control

Install the official signed app in `/Applications` or `~/Applications`. Click **Enable fan control…**, then approve the helper in macOS System Settings → General → Login Items & Extensions if requested. Only this button registers the service; simply opening or updating Yer Aç does not enable it. Reading sensors does not require it. Use **Disable** to restore owned fans and unregister the helper.

- **System:** return fans owned by this helper to macOS automatic control. Does not take over another utility's manual fan mode.
- **Maximum:** use each fan's verified factory maximum. Intel/T2 mode is forced before setting its target because automatic mode can reject/overwrite the target. The previous target must be within factory limits before this transition. Mode/target readback is retried for at most one second; actual fan RPM is not expected to change instantly. Rejected writes report the key and error code; failed readback reports the key.
- **Manual:** choose a separate RPM per fan with a slider or numeric field, then press **Apply RPM targets**. The root helper validates complete unique fan IDs, finite numbers and each factory min/max again. Zero RPM is rejected even on a device reporting a zero minimum. Targets stay in memory, not launch settings. CPU at 90 °C, readable GPU at 90 °C or OS serious/critical thermal state forces maximum; CPU at or below 80 °C and clear GPU/OS guards restores manual targets. Lost CPU readings end the override. Thermal rules are software measures, not a hardware guarantee. More noise and power use are expected at higher speeds.
- **Auto Maximum:** maximum at a readable CPU temperature of at least 80 °C; system management after 30 continuous seconds at or below 70 °C. Missing CPU readings release the override. This is a fixed threshold rule, not a thermal health diagnosis or a substitute for macOS protections.

Overrides are never saved or reapplied on startup. The signed root helper receives a heartbeat every three seconds. A 10-second expired lease, an unexpected timer gap over eight seconds, app disconnection, user switching, sleep/wake and normal app exit request a return to system control. When the panel is closed an active override still requires its heartbeat; it does not require the sensor UI to remain visible. A root-owned journal in `/private/var/run` records affected fan IDs before mutation so a restarted helper can attempt recovery after a crash. Failed resets retain ownership, retry and show a warning. These are software recovery measures, not a hardware guarantee if macOS or firmware is unresponsive.

## Privilege boundary

The bundled `SMAppService.daemon` helper runs as root only after macOS approval. Its XPC protocol exposes heartbeat, an enumerated mode, bounded manual targets and release, with no shell commands, paths or raw SMC key input. Manual request data is capped at 2 KiB and six fan IDs. Both XPC peers require the other's fixed identifier and the same Apple signing Team. The helper also verifies the active console user, permits one owner and rejects pre-existing manual overrides from other utilities. Only fan target/max-mode keys and the legacy mode bitmask can be written. It never changes minimum RPM, thermal limits or firmware test/unlock state. Another utility can race these checks; use one fan controller at a time.

## Verification

Unit tests use fake SMC transports and clocks for formats, journal ordering, mode-before-target writes with a validated previous target, manual bounds, initial/running thermal boosts, legacy-helper detection, delayed readback, partial rollback, readback loss, preserving unrelated mode bits, external-controller refusal, lease expiry, sleep gaps, hysteresis and failed-reset retry. On the development Intel Mac, RPM and CPU/GPU/battery/enclosure/memory readings were verified read-only. The 1.5 release did not exercise privileged registration or physical fan changes. The 1.6 maximum/manual/system transition was subsequently exercised on that Intel Mac; see [validation](VERIFICATION-1.6.md) for results and remaining limits. Apple Silicon write control remains disabled.

```sh
swift test --disable-sandbox --cache-path .swiftpm/cache
"Dist/Yer Aç.app/Contents/MacOS/YerAc" --hardware-status
```

The CLI command only reads hardware; it does not register the helper or write fan settings.

## References and notices

SMC protocol/key conventions were informed by [Stats](https://github.com/exelban/stats), © Serhiy Mytrovtsiy, MIT. Its notice is retained in [Resources/SMC-reference-LICENSE.txt](Resources/SMC-reference-LICENSE.txt) and bundled with Yer Aç. The app uses its own bounded bridge, monitor and control code.

Apple: [SMAppService daemon](https://developer.apple.com/documentation/servicemanagement/smappservice/daemon(plistname:)), [XPC signing requirements](https://developer.apple.com/documentation/foundation/nsxpcconnection/setcodesigningrequirement(_:)).

## Helper upgrade

A connection probes the helper protocol before enabling controls. If an old helper is still running, **Refresh fan helper** first releases owned fan overrides, unregisters that service, and registers the bundled helper again. macOS may request approval. Missing or incompatible helper replies keep controls disabled; the app does not send manual payloads to a 1.5 helper.
