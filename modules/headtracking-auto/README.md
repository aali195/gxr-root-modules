# Auto Headtracking Mode

HMD fallback is a hidden Galaxy XR aiming mode: aim with head direction, click
with the headset touchpad, and no hand or controller tracking. This module turns
it on while selected apps are in the foreground and puts the previous input
pointer back when the app closes.

The module writes one Android setting, `input_pointer`. The firmware's own
gesture also sets `natural_input_mode`. This module leaves that setting alone.
On `I610UEU2AZF3`, writing `input_pointer=7` was enough to engage fallback while
`natural_input_mode` stayed at 1.

## The headtracking mode

HMD fallback is built into the headset firmware, not added by this module.
Normally you switch into it with the Volume Down + Volume Up + headset
action-button gesture. You can use the same gesture again to toggle out of it.

Use it when the headset's own hand and controller tracking is not needed. That is
the usual setup for PCVR over a lighthouse bridge such as QuestLHSync or
SpaceSync, where the controllers come from SteamVR. Stopping the headset's own
hand and controller tracking lowers heat and CPU load a little.

It also gives a simple pointer when you want to use the touchpad instead of
hand tracking.

## Requirements

- Galaxy XR (SM-I610), Android 14, KernelSU GXR.
- Firmware `I610UEU2AZF3` was used for testing. Other firmware may work, but the
  Action status marks it as untested.
- The intended setup uses a lighthouse bridge such as QuestLHSync or SpaceSync.

## Install

1. Add `https://github.com/aali195/gxr-root-modules` as a source in KernelSU GXR.
2. Install Auto Headtracking Mode. It installs disabled.
3. Enable it and use the Manager's soft restart.
4. Open the WebUI or use the CLI to select apps.
5. Start one of the selected apps.

Chronolink is the only default app. Steam Link and Virtual Desktop are presets.
Any other package name or `*` glob can be added.

## What it changes

The module writes:

```text
settings --user 0 put system input_pointer 7
```

It stores the previous value in `/data/adb/headtracking-auto/owned.state` and
writes it back when the app closes. No APK, mount, or system file is changed.

## Behaviour

A filtered `logcat -b events` reader feeds the daemon through a FIFO. The daemon
applies fallback when a selected app comes to the foreground and `dumpsys
activity activities` confirms it is top-resumed. The events are `am_proc_start`,
`wm_set_resumed_activity`, `wm_on_resume_called`, and
`wm_on_top_resumed_gained_called`.

It restores the pointer when the app finishes (`wm_finish_activity`,
`wm_task_removed`), its process dies (`am_proc_died`), or the app is removed from
the configured list. A pause or stop event alone does not restore, so opening
the system menu does not toggle tracking. A 15 s tick catches a missed event or
a dead process. Normal transitions are event-driven.

If you change the pointer yourself while an app is open, the module leaves that
session alone. Relaunch the app to apply fallback again.

## Configuration

The WebUI has app presets, a field for custom packages or `*` globs, the safety
tick, status, and the recent log. Select apps and press Apply. Applying app
changes reloads the running daemon. A tick change restarts it. The page refreshes
status every 15 s while it is visible.

CLI, as root:

```sh
su -c /data/adb/modules/gxr_headtracking_auto/headtracking.sh status
su -c /data/adb/modules/gxr_headtracking_auto/headtracking.sh apps
su -c /data/adb/modules/gxr_headtracking_auto/headtracking.sh set APPS "com.valvesoftware.steamlinkvr* virtualdesktop.android*"
su -c /data/adb/modules/gxr_headtracking_auto/headtracking.sh set TICK 15
su -c /data/adb/modules/gxr_headtracking_auto/headtracking.sh reload
su -c /data/adb/modules/gxr_headtracking_auto/headtracking.sh restart
```

`set APPS` and `set TICK` only write the config. Use `reload` for a new app list
and `restart` for a new tick. `headtracking.sh restore` returns the saved pointer
immediately. If a selected app is still in the foreground, the daemon applies
fallback again on its next event or tick.

The config is `/data/adb/headtracking-auto/config.conf`:

```ini
APPS="dev.chronolink.client*"
TICK=15
```

`APPS` accepts package names and `*` globs, separated by spaces. The tick range is
5 to 300 seconds.

## Recovery

- Action `off` stops the daemon, restores the saved pointer, removes the
  ownership marker, and reports `GXR_UPDATE_STATE=STOCK` once the restore
  verifies.
- Settings > Input > Pointer can switch back to a regular aiming mode.
- A reboot clears the daemon state under `/dev`. At boot, the service stage
  restores the saved pointer if fallback is still set. A removed module leaves a
  one-shot restore script in `/data/adb/boot-completed.d` for the next boot,
  because `settings` needs the framework and is not available in `uninstall.sh`.

`headtracking.sh status` shows the daemon, pointer, ownership, and foreground
target. If `daemon=stopped`, run Action `on` or the WebUI Apply. The log is
`/dev/.headtracking-auto/service.log`.

## Limits

- HMD fallback stops GXR controller tracking as well as hand tracking. Use it
  when the controllers come from SteamVR or another source.
- The hidden mode is undocumented and firmware-specific.
- The daemon does not restart itself after being killed. Action `on`, WebUI
  Apply, or a reboot starts it.

## Cost

In a 60 s idle sample the long-lived supervisor, logcat reader, and ticker used
2 to 5 scheduler ticks depending on the number of configured apps, or about
0.03 to 0.08% of one core. The 15 s tick's short-lived `pgrep` and `settings`
calls add a few milliseconds each. Each foreground change adds one `dumpsys
activity` query.

The hand-tracking side is larger. From the GXR measurements, suspending it
removes the hand camera stream, the hand perception services and worker threads,
the hand DNN inference on the NPU/DSP, about 70 MB RSS, roughly 17% of one core
of orchestration work, and about 2 GPU points and 1-2 C on an idle headset.

## Acknowledgements

Big thanks to Breadd~ (BreadDoesStuff) For discovering this hidden mode!
