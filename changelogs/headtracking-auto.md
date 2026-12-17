# Auto Headtracking Mode

## 0.1.1

- Changed the default safety tick from 15 to 30 seconds.
- Config mtime and log size checks now run on the tick instead of every logcat
  line.
- The ticker sleep child is tracked and stopped with the worker.
- Updated the WebUI safety tick hint to match the current tick checks.
- Refreshed the cost section with a fresh idle measurement.

## 0.1.0

- First release for SM-I610 and `I610UEU2AZF3`.
- HMD fallback (`input_pointer=7`) while selected apps are in the foreground.
  The previous pointer is restored when the app closes.
- Event-driven through `logcat -b events`, with a 15 s safety tick.
- WebUI and CLI. Chronolink is the default. Steam Link and Virtual Desktop are
  presets, and other packages and `*` globs can be added.
- Applying app changes reloads the daemon. A tick change restarts it.
- WebUI: horizontal presets, manual Apply, a custom package field under the
  selected list, a Back button, and a status refresh only while visible.
- Pauses, stops, and system-menu focus loss do not toggle tracking.
- The supervisor is identified by its module path, stale workers are cleaned up,
  and a restore is verified before `STOCK` is reported.
- Live-tested with Chronolink. Idle cost was 2 to 5 scheduler ticks per 60 s
  depending on the app count.
- Strict GXR lifecycle: installs disabled, Action on/off/status, ownership
  marker, uninstall restore one-shot.
