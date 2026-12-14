# QuestLHSync for Galaxy XR

KernelSU GXR module for the Galaxy XR (SM-I610). It runs two native helpers.
`lhsight-gxr` is a QVR camera client without Frida. `lhsyncd` serves the tracking
cameras' view of the SteamVR base stations to the QuestLHSync SteamVR driver on
TCP 47280, with discovery on UDP 47281. Based on my fork of the original project.

## Install

Add `https://github.com/aali195/gxr-root-modules` as a source in KernelSU GXR, or
install the current release ZIP from the GitHub Releases page.

The package installs disabled. Remove an older `questlhsync` module first. The
old module's Action cannot report stock, so the reviewed installer cannot
replace it.

1. Enable the module.
2. Run the Manager's soft restart.
3. Check the Action button or `action.sh status`. `lhsyncd` must be running.
   `lhsight-gxr` starts only while a PC client is connected.

Root is late-loaded on this headset, so a normal reboot does not start the
service. If the soft restart does not start it:

```sh
adb shell su -c "sh /data/adb/modules/gxr_questlhsync/action.sh on"
```

## Remove the old module

Uninstall the old module in the Manager. KernelSU can leave its supervisor and
`lhsyncd` running, and they keep TCP 47280 and UDP 47281 bound. Before installing
`gxr_questlhsync`:

```sh
adb shell su -c "pkill -f /data/adb/modules/questlhsync"
adb shell su -c "pkill -x lhsyncd"
adb shell su -c "pkill -x lhsight-gxr"
adb shell su -c "sleep 1"
adb shell su -c "rm -rf /data/adb/modules/questlhsync /data/adb/modules/questlhsync_gxr"
adb shell su -c "rm -rf /dev/.questlhsync /data/local/tmp/questlhsync"
adb shell su -c "pidof lhsyncd"
adb shell su -c "pidof lhsight-gxr"
```

The last two commands should print nothing. If a process survives, reboot once,
then remove the old module directory, `/data/local/tmp/questlhsync` and the old
ZIP after root returns. Do not run these removal lines while
`gxr_questlhsync` is running. It uses the same paths.

## Action

The Action button reports state only:

- firmware and live calibration state
- battery, Battery Saver and thermal status
- PIDs for the supervisor, `lhsyncd` and `lhsight-gxr`
- recent service log and QuestLHSync logcat

`action.sh off` stops the supervisor and both helpers, removes
`/dev/.questlhsync` and `/data/local/tmp/questlhsync`, and prints
`GXR_UPDATE_STATE=STOCK` after verifying that nothing is left. `status` is
read-only. `on` fails closed when `lhsyncd` does not appear. The supervisor backs
off after an early daemon exit instead of respawning it every five seconds.

## Lifetime

- Runtime only. Nothing on disk is patched.
- `off` or disabling the module restores state. The supervisor watches the
  `disable` marker.
- A reboot clears the volatile state and the `/dev` log.

## Firmware

Verified on `I610UEU2AZF3`. Other firmware is allowed. The module logs the build
and the native side falls back to the factory OpenPX profile when the build does
not match. A changed QVR camera client logs
`E lhsight-gxr: ... isn't in libqvrcamera_client.qti.so` in the service log.

## PC driver

The headset module does not install or update the PC driver.

| Driver | Result |
| --- | --- |
| 1.28 / 1.28.1 | Connects with the older Galaxy XR support. It lacks the 1.30 Galaxy XR fixes. |
| 1.30-gxr-oh | Recommended. Includes the Galaxy XR fixes this module is developed against. |

## License

The module scripts and metadata are MIT, Copyright (c) 2026 aali195. The payloads
are built from QuestLHSync and its Galaxy XR port by stearnsbq, MIT, Copyright
(c) 2026 CreoleVR. The package ships the full `LICENSE` text and source links.

## Build

`bin/lhsyncd` and `bin/lhsight-gxr` are checked in. To refresh them:

```sh
QLHS=/path/to/QuestLHSync
GXR=/path/to/gxr-root-modules
cd "$QLHS"
python magisk/build_module.py galaxy_xr
cp magisk/build/lhsyncd magisk/build/lhsight-gxr "$GXR/modules/questlhsync/module/bin/"
cd "$GXR"
python -m tools.build questlhsync
python -m tools.check
```

Bump `version` and `versionCode` in `module/module.prop`, add a changelog
section, then publish the `<slug>/v<version>` tag.
