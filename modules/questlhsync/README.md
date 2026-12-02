# QuestLHSync for Galaxy XR

Strict GXR KernelSU module for the Samsung Galaxy XR (SM-I610). It runs
`lhsight-gxr`, a QVR camera client of its own (no Frida), and `lhsyncd`, which
serves the tracking cameras' view of the SteamVR base stations' laser flashes
on the local network (TCP 47280, discovery UDP 47281) to the QuestLHSync
SteamVR driver. Includes personal changes from my fork of the original
project.

## Install

Add `https://github.com/aali195/gxr-root-modules` as a source in KernelSU GXR,
or install `gxr-questlhsync-1.30.0-auto.zip` from the release.

The package installs disabled. Remove an older `questlhsync` module first: its
Action cannot report stock, so the reviewed installer cannot replace it.

1. Enable the module.
2. Use the Manager's soft restart to dispatch the service stage.
3. Check the Action button (or `action.sh status`): `lhsyncd` must be running.
   `lhsight-gxr` starts only while a PC client is connected.

On this headset root is established after boot, so a normal reboot does not
start the service. If the soft restart does not start it, run:

```sh
adb shell su -c "sh /data/adb/modules/gxr_questlhsync/action.sh on"
```

## Upgrading from the old `questlhsync` module

Uninstall the old module in the Manager first. KernelSU can leave its
supervisor and `lhsyncd` running; they keep TCP 47280 and UDP 47281 bound.
Before installing `gxr_questlhsync`:

```sh
adb shell su -c "pkill -f /data/adb/modules/questlhsync"
adb shell su -c "pkill -x lhsyncd; pkill -x lhsight-gxr; sleep 1"
adb shell su -c "rm -rf /data/adb/modules/questlhsync /data/adb/modules/questlhsync_gxr"
adb shell su -c "rm -rf /dev/.questlhsync /data/local/tmp/questlhsync"
adb shell su -c "pidof lhsyncd; pidof lhsight-gxr"
```

The last command should print nothing. If a process survives, reboot once and
remove the old module directory, `/data/local/tmp/questlhsync`, and the old ZIP
after root is back. Do not run the process or state-removal lines while
`gxr_questlhsync` is running: it uses the same paths.

## Action

The Manager's Action button reports only; it never starts or stops anything:

- firmware and whether the live calibration is on
- battery, Battery Saver and thermal status
- supervisor, `lhsyncd` and `lhsight-gxr` PIDs
- the recent service log and QuestLHSync logcat

`action.sh off` stops the supervisor and both processes, removes
`/dev/.questlhsync` and `/data/local/tmp/questlhsync`, and prints
`GXR_UPDATE_STATE=STOCK` only after verifying that nothing of ours is left.
`status` is read-only. `on` fails closed if `lhsyncd` does not appear, and the
supervisor backs off after an early daemon exit instead of respawning it every
five seconds.

## Lifetime

- Runtime only: nothing on disk is patched.
- Restore: `off`, or disabling the module. The supervisor watches the `disable`
  marker and restores on its own.
- Reboot: the volatile state is gone; only the log under `/dev` is lost with it.

## Firmware

The reader was verified on `I610UEU2AZF3`. Other firmware is allowed: the
module starts, logs `firmware <build>`, and the native side skips the live
head-transform query when the build does not match, falling back to the unit's
factory OpenPX profile. A changed QVR camera client shows up as
`E lhsight-gxr: ... isn't in libqvrcamera_client.qti.so` in the service log.

## PC driver

The module is only the headset side; the PC needs the QuestLHSync SteamVR
driver.

- **Minimum, 1.28/1.28.1:** the initial Galaxy XR support is in 1.28. It
  understands the `galaxy_xr_sensor` calibration and ignores the newer
  discovery/hello fields, so it connects. It does not name the Galaxy XR
  family, use the `peers=` selection, or carry the 35 ms Galaxy XR pose
  timing, head-travel scale, rotor-led lit-room acquisition, steady-light
  rejection, layout checks, or OpenHouse/tipped-space fixes.
- **Recommended, this fork's 1.30-gxr-oh:** those Galaxy XR fixes are what the
  module is developed against.

The module does not install or update the PC driver. With 1.28, expect the
older experimental Galaxy XR behavior, not the 1.30 quality.

## License

The module scripts and metadata are MIT, Copyright (c) 2026 aali195. The
payloads (`bin/lhsyncd`, `bin/lhsight-gxr`) are built from QuestLHSync and its
Galaxy XR port by stearnsbq, MIT, Copyright (c) 2026 CreoleVR. The package
ships `LICENSE` with the full text and links to both sources.

## Build

`bin/lhsyncd` and `bin/lhsight-gxr` are built from QuestLHSync and checked in.
To refresh them:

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

Bump `version` and `versionCode` in `module/module.prop`, add a
`changelogs/questlhsync.md` section, then publish the `<slug>/v<version>` tag.
