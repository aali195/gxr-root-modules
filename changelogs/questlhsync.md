# QuestLHSync for Galaxy XR

## 1.30.1

- Repackaged with the maintained-by author field and an updated module description.
- Documentation cleanup. No runtime behavior changes from 1.30.0.

## 1.30.0

- Validated on SM-I610 firmware I610UEU2AZF3 with the 1.30-gxr-oh driver:
  the Manager soft restart started the service, and `lhsight-gxr` started when
  the PC connected.
- First strict GXR package of the Galaxy XR module: installs disabled, the
  Action button reports state only, and `on`/`off` are explicit.
- `off` stops the supervisor, `lhsyncd` and `lhsight-gxr`, removes the volatile
  state, and proves stock before printing `GXR_UPDATE_STATE=STOCK`.
- `on` fails closed if `lhsyncd` does not appear after boot, rather than
  reporting `ENABLED` with no daemon.
- `status` stays read-only: a non-root or wrong-directory status reports the
  error without writing the `disable` marker.
- The supervisor backs off after an early `lhsyncd` exit, so a broken reader or
  a changed QVR ABI cannot respawn it every five seconds.
- The package build checks `common.sh`'s `CAL_FIRMWARE` against the daemon.
- The package ships `LICENSE` with the MIT text and QuestLHSync /
  questlhsync-galaxy-xr attribution.
- Documented cleanup of a leftover old `questlhsync` service before migration.
- The supervisor watches the `disable` marker and restores on its own.
- Firmware is advisory: an untested build starts and logs that the live
  calibration is off.
- The payloads live in `bin/` and are checked in. `META-INF/` and the Magisk
  installer script are not part of this package.
