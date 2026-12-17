# Auto Wi-Fi Cycle

## 0.1.0

- First release for SM-I610 and `I610UEU2AZF3`.
- Cycles Wi-Fi off and on once when a selected app opens. Chronolink
  (`dev.chronolink.client*`) is the default, and custom packages and `*` globs
  can be added.
- The off duration is configurable from 1 to 15 seconds. The default is 3 s.
- Sessions persist across the system menu, home, pause and other apps. A
  confirmed finish, task removal or process death ends the session. Session
  state resets at daemon start, and startup records an already-foreground target
  without cycling.
- Event-driven through `logcat -b events`, with a 60 s safety tick that checks
  worker health, config edits, log size and pending restores. Log trimming runs
  on the tick and reload path. The ticker sleep child is stopped with the worker.
- Optional `RESTORE_ADB` toggle, default on. When wireless debugging was on
  before the cycle, it is re-enabled after Wi-Fi reconnects and `wlan0` has an
  IPv4 address. The ownership marker stays until both Wi-Fi and any recorded ADB
  state verify.
- Ownership marker in `/data/adb/wifi-cycle/owned.state`. Action off, startup,
  `wifi.sh restore` and the uninstall one-shot restore cover Wi-Fi and any
  recorded wireless ADB state.
- Stable channel. WebUI and CLI with Chronolink preset, custom package field,
  off time, tick and ADB restore controls. Applying app, off time or ADB restore
  changes reloads the daemon. A tick change restarts it.
- Strict GXR lifecycle: installs disabled, Action on/off/status and checksum
  verification before writes.
- Live headset testing of the Wi-Fi cycle with Suzerain selected completed on
  2026-12-17. Optional wireless ADB restore and uninstall restore are
  mock-tested and have not been live-tested through a real Wi-Fi cycle.
