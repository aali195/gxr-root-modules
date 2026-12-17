# Auto Wi-Fi Cycle

Cycles the Galaxy XR Wi-Fi off and on once when selected apps open. It is a
workaround for a link that drops to low speed or becomes unstable during PCVR
streaming. It does not diagnose or fix the cause.

## Requirements

- Galaxy XR (SM-I610), Android 14, KernelSU GXR.
- Firmware `I610UEU2AZF3` for the tested path. Other firmware may work, but the
  Action status marks it untested.
- Root access for `cmd wifi set-wifi-enabled`.

## Install

1. Add `https://github.com/aali195/gxr-root-modules` as a source in KernelSU GXR.
2. Install Auto Wi-Fi Cycle. It installs disabled.
3. Enable it and run the Manager's soft restart.
4. Open the WebUI or use the CLI to select apps and the off time.
5. Start a selected app.

Chronolink (`dev.chronolink.client*`) is the default. Add any other package name
or `*` glob in the WebUI custom package field or with the CLI.

## What it changes

The module runs:

```sh
cmd wifi set-wifi-enabled disabled
sleep 3
cmd wifi set-wifi-enabled enabled
```

The module writes nothing to system files, mounts or APKs. It changes the
Wi-Fi enabled state and, when enabled, the `adb_wifi_enabled` setting. It
restores both after the cycle. While Wi-Fi is off, all network traffic on the
headset stops until Wi-Fi reconnects.

With `RESTORE_ADB=1` and wireless debugging enabled before the cycle, the module
waits for Wi-Fi to reconnect and `wlan0` to get an IPv4 address, then runs:

```sh
settings put global adb_wifi_enabled 1
```

If the setting is already `1` but the TLS server is not running, it resets the
setting through `0` and back to `1` so AdbService calls `setAdbEnabled` again.
Android's AdbService listener then starts adbd's TLS server. The module records
the pre-cycle wireless debugging state and restores it only when it was on. It
does not change pairing keys, trusted networks, USB ADB or classic TCP ADB.

The module stores its config in `/data/adb/wifi-cycle/config.conf` and the
ownership marker in `/data/adb/wifi-cycle/owned.state`.

## Behaviour

A filtered `logcat -b events` reader wakes the daemon when a selected app comes
to the foreground. The daemon confirms the foreground package with
`dumpsys activity activities` before cycling Wi-Fi. The cycle is skipped if Wi-Fi
is already off.

A session is tracked per package. Moving an app to the background, opening the
system menu or opening another app does not end its session, so returning to it
does not cycle again. A confirmed finish with the app no longer foreground, task
removal or process death ends that package's session. The next launch cycles
again. Session markers are volatile and reset when the daemon starts. If a
selected app is already in the foreground at startup, its session is recorded
without cycling.

Before disabling Wi-Fi, the module writes the ownership marker. When
`RESTORE_ADB=1` and wireless debugging was on before the cycle, the marker also
records `adb_wifi=1`. Stop, Action off, startup and uninstall restore Wi-Fi only
when that marker exists, and clear it only after `cmd wifi status` and
`settings get global wifi_on` report enabled. When `adb_wifi=1`, the marker is
kept until Android reports wireless debugging enabled again. A failed restore
keeps the marker so the next tick, Action or boot with the module enabled can
retry.

Normal transitions are event-driven. A 60 s safety tick checks worker health,
trims the log, picks up direct config file edits for the app list and off time,
and retries any pending restore. A tick change needs a restart.

## Configuration

The WebUI has a Chronolink preset, a custom package field with installed package
suggestions, the Wi-Fi off time, the safety tick, the optional wireless ADB
restore toggle, status and the log. Press Apply to save. An app, off time or ADB
restore change reloads the daemon. A tick change restarts it. The page refreshes
status every 15 s while visible.

CLI, as root:

```sh
su -c /data/adb/modules/gxr_wifi_cycle/wifi.sh status
su -c /data/adb/modules/gxr_wifi_cycle/wifi.sh apps
su -c /data/adb/modules/gxr_wifi_cycle/wifi.sh set APPS "dev.chronolink.client*"
su -c /data/adb/modules/gxr_wifi_cycle/wifi.sh set OFF_SECONDS 3
su -c /data/adb/modules/gxr_wifi_cycle/wifi.sh set TICK 60
su -c /data/adb/modules/gxr_wifi_cycle/wifi.sh set RESTORE_ADB 1
su -c /data/adb/modules/gxr_wifi_cycle/wifi.sh reload
su -c /data/adb/modules/gxr_wifi_cycle/wifi.sh restart
su -c /data/adb/modules/gxr_wifi_cycle/wifi.sh cycle
```

`set APPS`, `set OFF_SECONDS` and `set RESTORE_ADB` write the config. Use
`reload` for a new app list, off time or ADB restore setting, and `restart` for
a new tick. `cycle` asks the running daemon to cycle Wi-Fi now and is intended
for testing.

The config file is `/data/adb/wifi-cycle/config.conf`:

```ini
APPS="dev.chronolink.client*"
OFF_SECONDS=3
TICK=60
RESTORE_ADB=1
```

`APPS` accepts package names and `*` globs separated by spaces. `OFF_SECONDS`
is an integer from 1 to 15. `TICK` is an integer from 15 to 300. `RESTORE_ADB`
is `1` (on, the default: restore wireless debugging after a cycle when it was
on before) or `0` (off).

## Recovery

- Action `off` stops the daemon, restores Wi-Fi and any recorded wireless ADB
  state, removes the ownership marker and prints `GXR_UPDATE_STATE=STOCK` only
  after the restore verifies.
- `wifi.sh restore` re-enables Wi-Fi and any optional wireless ADB restore from
  the ownership marker now.
- Settings > Wi-Fi in the AndroidXR dashboard can turn Wi-Fi back on manually.
- Wireless debugging can be turned back on from the Quick Settings tile or
  Developer options.
- A cold boot clears the `/dev` state. If the marker remains, startup restores
  Wi-Fi and any recorded wireless ADB state after boot completes while the
  module is enabled.
- A removed module leaves a one-shot restore in
  `/data/adb/boot-completed.d/gxr_wifi_cycle-restore.sh` for the next boot if the
  marker remains. It restores Wi-Fi and any recorded wireless ADB state.

`wifi.sh status` shows the daemon, Wi-Fi state, ownership, foreground target and
active sessions. If `daemon=stopped`, use Action `on` or the WebUI Apply button.
The log is `/dev/.wifi-cycle/service.log`.

## Limits

- This is a workaround only. The Wi-Fi issue is not diagnosed.
- The cycle runs once per app session. It does not cycle on a background timer.
- Wi-Fi stays off for the configured delay after the disable command. The delay
  is not a measurement of radio-off time, and reconnecting adds its own time.
- If Wi-Fi was already off when the app opened, the module leaves it off.
- Optional wireless ADB restore covers Android's wireless debugging TLS mode
  only. It waits for `wlan0` to reconnect and for Android to start adbd's TLS
  server. The PC reconnects after Android advertises the new port, which can
  wait until the headset is awake. The connected Wi-Fi network must already be
  trusted for wireless debugging, or Android may refuse or prompt on it.
- The module does not restart after being killed. Action `on`, the WebUI Apply
  button or a reboot starts it.
- The cycle runs in the supervisor and can take several seconds including the
  restore wait. Events received during the cycle are queued and handled after it
  finishes.

## Cost

The watcher uses the same event-driven layout as Auto Headtracking Mode: one
supervisor shell, one filtered `logcat -b events` reader and one slow ticker
process. There is no continuous polling loop. `dumpsys activity` runs only on
events that mention a configured app, and `cmd wifi` runs only around a cycle.
Log size trimming runs on the tick and reload path, and the ticker sleep child
is stopped with the worker. The optional wireless ADB restore adds checks only
after a cycle, never while idle.

In a 67 s idle sample on the Home screen with light wake activity and Chronolink
alive in the background, the worker tree used 5 CPU ticks (about 50 ms, 0.07%
of one core) including reaped child commands. When the headset is fully
suspended, it drops near zero CPU.
