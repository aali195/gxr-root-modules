# Lifecycle and restore

## Entry points

| Stage | Script | Blocking | Use |
| --- | --- | --- | --- |
| Install | `customize.sh` | yes | Installer checks. Strict modules abort the install. |
| Late-load / early boot | `late-load.sh` or `post-fs-data.sh` | yes | Properties, mounts, configfs |
| Late-start service | `service.sh` | no | Start workers, daemons and supervisors |
| Boot complete | `boot-completed.sh` | no | One-shot work after Android is usable |
| User action | `action.sh` | no | Status, recovery, explicit on/off |
| Installer verbs | `auto.sh` | no | `resume`, `enable`, `disable`, `status` |
| Removal | `uninstall.sh` | yes | Restore that needs no Android services |

On this headset, root is late-loaded:

- `post-fs-data.sh` and `post-fs-data.d/` are replaced by the late-load stage.
- `initrc/` injection is unavailable.
- `service.sh`, `boot-completed.sh`, `system.prop` and mounts still work.
- `KSU_LATE_LOAD=1` is set.
- A full reboot or the Manager soft restart is usually the trigger. Root may not
  be available during a normal boot.

Use a coordinated restart only when the change must exist while Android is
stopped.

## Lifetime

| Class | Survives | Rollback |
| --- | --- | --- |
| Volatile / runtime | Target process lifetime | Restore, process exit, reboot |
| Boot-scoped | Until reboot, reapplied while enabled | Unmount/restore, disable, reboot |
| On-disk persistent | Reboot and usually disable | Explicit `action.sh off` / restore |
| On-demand | Only the action taken | Reverse action or reboot |
| Coordinated | Prepared between Android stop/start | Started/abort hook |

`disable` is a preference, not a rollback command. An enabled module reapplies
after a reboot. Persistent changes need an explicit restore path.

## Action contract

```text
action.sh              report only
action.sh status       report only
action.sh on           clear disable and start/retry
action.sh off          stop, restore, verify stock
```

- The last line is `ENABLED`, `DISABLED - Waiting` or `DISABLED - Error: ...`.
- Print `GXR_UPDATE_STATE=STOCK` only after verifying that nothing of the module
  is left running or applied.
- `status` must not write the `disable` marker or toggle anything.
- `on` must fail closed if the worker did not start.
- `off` must stop processes, remove volatile state and prove stock.

## State layout

```text
/dev/<id>/                  volatile: locks, live status, logs, leases
/data/adb/modules/<id>/     persistent: config, failure markers, guards
/data/adb/<id>/             optional state outside the module directory
/sdcard/Download/           user-visible exports only
```

Do not put live locks or high-frequency logs in the module directory.

## Ownership and failure handling

Record the original value before writing, and restore only what the module owns.

```text
identify target and version
  -> record original bytes/value
  -> lock or stop the target
  -> write
  -> read back
  -> keep a health check running
  -> restore on disable, error or owner death
```

- Verify exact firmware, library hashes, process identity and mapping first.
- Never write original APKs, libraries, partitions or firmware.
- If another module owns the same resource, report it. Do not silently take over.
- On an unrecoverable error, write `disable` and stop retrying in the same boot.
- Do not auto-retry an interrupted transaction without inspecting the pending
  marker.
- A cold boot clears stale volatile guards. A soft restart does not.

## Soft restart vs full reboot

| Action | RAM patch | Bind mount | Property | Settings/package |
| --- | --- | --- | --- | --- |
| Soft restart | Lost, may reapply | Recreated | Reset and reapplied | Unchanged |
| Full reboot | Lost, may reapply | Lost | Lost | Unchanged |
| Disable checkbox | Worker must restore | Worker must unmount | No automatic undo | No automatic undo |
| `action.sh off` | Explicit restore | Explicit unmount | Explicit restore | Explicit restore |

"Reboot is rollback" is only true for volatile changes.

## Recovery

- `action.sh off` is the first recovery step while Android is running.
- `uninstall.sh` restores what it can before Android services start.
- Keep a recovery path that does not depend on Android services: uninstall, or
  a full power cycle for volatile state.
- Do not delete the module directory before stopping its processes.
