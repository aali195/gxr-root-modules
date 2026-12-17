# Auto Headtracking Mode

HMD fallback is a hidden Galaxy XR aiming mode. It aims with head direction,
clicks with the headset touchpad, and stops hand and controller tracking. This
module turns it on while selected apps are in the foreground and restores the
previous input pointer when the app closes.

## The headtracking mode

HMD fallback is part of the headset firmware, not the module. Switch into it with
Volume Down + Volume Up + the headset action button. Use the same gesture to
switch out.

Use it when the headset's own hand and controller tracking is not needed. That is
the usual setup for PCVR over a lighthouse bridge such as QuestLHSync or
SpaceSync, where the controllers come from SteamVR. It lowers heat and CPU load a
little. It also gives a simple pointer when you want the touchpad instead of hand
tracking.

## Requirements

- Galaxy XR (SM-I610), Android 14, KernelSU GXR.
- Firmware `I610UEU2AZF3` for the tested path. Other firmware may work, but the
  Action status marks it untested.
- A lighthouse bridge such as QuestLHSync or SpaceSync for PCVR.

## Install

1. Add `https://github.com/aali195/gxr-root-modules` as a source in KernelSU GXR.
2. Install Auto Headtracking Mode. It installs disabled.
3. Enable it and run the Manager's soft restart.
4. Open the WebUI or use the CLI to select apps.
5. Start a selected app.

Chronolink is the default. Steam Link and Virtual Desktop are presets. Add any
other package name or `*` glob.

## What it changes

The module writes:

```text
settings --user 0 put system input_pointer 7
```

It stores the previous value in `/data/adb/headtracking-auto/owned.state` and
writes it back on exit. The firmware gesture also sets `natural_input_mode`, but
this module only writes `input_pointer`. No APK, mount or system file is changed.

## Behaviour

A filtered `logcat -b events` reader wakes the daemon when a selected app comes to
the foreground. The daemon confirms the app with `dumpsys activity activities`
before applying fallback. It restores when the app finishes, its process dies, or
the app is removed from the list. Pause and stop events do not restore, so the
system menu does not toggle tracking. A 30 s tick checks worker health, catches
a missed event or a dead process, picks up direct config edits and trims the
log. Normal transitions are event-driven.

If you change the pointer yourself during a session, the module leaves that
session alone. Relaunch the app to apply fallback again.

## Configuration

The WebUI has presets, a custom package field, the safety tick, status and the
log. Select apps and press Apply. An app-list change reloads the daemon. A tick
change restarts it. The page refreshes status every 15 s while visible.

CLI, as root:

```sh
su -c /data/adb/modules/gxr_headtracking_auto/headtracking.sh status
su -c /data/adb/modules/gxr_headtracking_auto/headtracking.sh apps
su -c /data/adb/modules/gxr_headtracking_auto/headtracking.sh set APPS "com.valvesoftware.steamlinkvr* virtualdesktop.android*"
su -c /data/adb/modules/gxr_headtracking_auto/headtracking.sh set TICK 30
su -c /data/adb/modules/gxr_headtracking_auto/headtracking.sh reload
su -c /data/adb/modules/gxr_headtracking_auto/headtracking.sh restart
```

`set APPS` and `set TICK` only write the config. Use `reload` for a new app list
and `restart` for a new tick. `headtracking.sh restore` returns the saved pointer.
If a selected app is still in the foreground, the daemon applies fallback again
on the next event or tick.

The config is `/data/adb/headtracking-auto/config.conf`:

```ini
APPS="dev.chronolink.client*"
TICK=30
```

`APPS` accepts package names and `*` globs, separated by spaces. The default
tick is 30 seconds and the tick range is 5 to 300 seconds.

## Recovery

- Action `off` stops the daemon, restores the saved pointer, removes the
  ownership marker, and prints `GXR_UPDATE_STATE=STOCK` after the restore
  verifies.
- Settings > Input > Pointer switches back to a regular aiming mode.
- A reboot clears the `/dev` state. At boot, the service stage restores the
  saved pointer if fallback is still set. A removed module leaves a one-shot
  restore in `/data/adb/boot-completed.d` for the next boot.

`headtracking.sh status` shows the daemon, pointer, ownership and foreground
target. If `daemon=stopped`, use Action `on` or WebUI Apply. The log is
`/dev/.headtracking-auto/service.log`.

## Limits

- HMD fallback stops GXR controller tracking as well as hand tracking. Use it
  when the controllers come from SteamVR or another source.
- The mode is undocumented and firmware-specific.
- The daemon does not restart after being killed. Action `on`, WebUI Apply, or a
  reboot starts it.
- Controller tracking off was not measured separately from hand tracking off.
- A cold boot through `service.sh` has not been tested.
- The uninstall restore script was generated and syntax-checked, not run through
  a real uninstall and reboot.

## Cost

The worker uses one supervisor shell, one filtered `logcat -b events` reader,
one ticker process and its sleep child. There is no polling loop. In a 68.5 s
awake idle sample on the Home screen with light wake activity, the default 30 s
tick and Chronolink not running, the worker tree used 22 CPU ticks (about
0.22 s, 0.32% of one core) including reaped child commands. The sample excludes
the extra tick-time `pgrep` and `dumpsys` work that runs while Chronolink is
alive in the background.

Config and log-size checks run on the tick path, and the ticker sleep child is
stopped with the worker.

Suspending hand tracking removes the hand camera stream, the hand services and
worker threads, the NPU/DSP inference, about 70 MB RSS, roughly 17% of one core,
and about 2 GPU points and 1-2 C on an idle headset.

## Acknowledgements

Thanks to Breadd~ (BreadDoesStuff) for discovering this hidden mode.
