# Fan and temperature monitor (1.5)

Open **Monitor → Fans and temperatures**. RPM, factory min/max, speed bars, GPU names and available SMC temperatures refresh every three seconds while Monitor is visible. This uses local IOKit/AppleSMC reads and Metal device names; no network, command-line sensor process, kernel extension or administrator permission is needed for readings. Unsupported measurements remain N/A, never a guessed temperature.

## Sensors and compatibility

The catalog includes Intel CPU core sensors 1–8, CPU PECI/proximity/system agent, integrated/discrete GPU and GPU proximity, battery/management/proximity, bottom/case/top, left/right airflow, ambient virtual, left/right fin stack proximity, platform controller hub and memory proximity. Other readable temperature keys are included by raw key. Labels are model-dependent interpretations of Apple's undocumented SMC keys, not guaranteed physical locations or a core-count/health assessment. CPU/GPU names come from the hardware; not every Mac exposes every sensor. Fanless Macs have no RPM readings. Extra sensor discovery is bounded to 4,096 keys / one second and 160 temperature keys, then cached for the session.

**Fan control is limited to compatible Intel Macs. Apple Silicon gets available readings only in this release.** Intel capability checks require known key formats and plausible factory limits. Runtime writes can still be denied by firmware; commands must pass readback checks or report failure. Unknown formats, firmware test/unlock keys and unsupported hardware are refused.

## Optional control

Install the official signed app in `/Applications` or `~/Applications`. Click **Enable fan control…**, then approve the helper in macOS System Settings → General → Login Items & Extensions if requested. Only this button registers the service; simply opening or updating Yer Aç does not enable it. Reading sensors does not require it. Use **Disable** to restore owned fans and unregister the helper.

- **System:** return fans owned by this helper to macOS automatic control. Does not take over another utility's manual fan mode.
- **Maximum:** use each fan's verified factory maximum. No arbitrary RPM or minimum-speed setting is exposed. More noise and power use are expected.
- **Auto Maximum:** maximum at a readable CPU temperature of at least 80 °C; system management after 30 continuous seconds at or below 70 °C. Missing CPU readings release the override. This is a fixed threshold rule, not a thermal health diagnosis or a substitute for macOS protections.

Overrides are never saved or reapplied on startup. The signed root helper receives a heartbeat every three seconds. A 10-second expired lease, an unexpected timer gap over eight seconds, app disconnection, user switching, sleep/wake and normal app exit request a return to system control. When the panel is closed an active override still requires its heartbeat; it does not require the sensor UI to remain visible. A root-owned journal in `/private/var/run` records affected fan IDs before mutation so a restarted helper can attempt recovery after a crash. Failed resets retain ownership, retry and show a warning. These are software recovery measures, not a hardware guarantee if macOS or firmware is unresponsive.

## Privilege boundary

The bundled `SMAppService.daemon` helper runs as root only after macOS approval. Its XPC protocol exposes heartbeat, an enumerated mode and release, with no shell commands, paths, raw SMC keys or user RPM inputs. Both XPC peers require the other's fixed identifier and the same Apple signing Team. The helper also verifies the active console user, permits one owner and rejects pre-existing manual overrides from other utilities. Only fan target/max-mode keys and the legacy mode bitmask can be written. It never changes minimum RPM, thermal limits or firmware test/unlock state. Another utility can race these checks; use one fan controller at a time.

## Verification

Unit tests use fake SMC transports and clocks for formats, journal ordering, target-before-force writes, partial rollback, readback loss, preserving unrelated mode bits, external-controller refusal, lease expiry, sleep gaps, hysteresis and failed-reset retry. On the development Intel Mac, RPM and CPU/GPU/battery/enclosure/memory readings were verified read-only. Privileged registration and physical fan changes were **not** exercised on that Mac. Apple Silicon write control remains disabled.

```sh
swift test --disable-sandbox --cache-path .swiftpm/cache
"Dist/Yer Aç.app/Contents/MacOS/YerAc" --hardware-status
```

The CLI command only reads hardware; it does not register the helper or write fan settings.

## References and notices

SMC protocol/key conventions were informed by [Stats](https://github.com/exelban/stats), © Serhiy Mytrovtsiy, MIT. Its notice is retained in [Resources/SMC-reference-LICENSE.txt](Resources/SMC-reference-LICENSE.txt) and bundled with Yer Aç. The app uses its own bounded bridge, monitor and control code.

Apple: [SMAppService daemon](https://developer.apple.com/documentation/servicemanagement/smappservice/daemon(plistname:)), [XPC signing requirements](https://developer.apple.com/documentation/foundation/nsxpcconnection/setcodesigningrequirement(_:)).
