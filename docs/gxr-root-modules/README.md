# GXR Module Development Reference

Reference for KernelSU GXR modules on the Galaxy XR (SM-I610). Working examples:

- `modules/headtracking-auto`: a settings change with a WebUI.
- `modules/questlhsync`: native payloads and a long-running daemon.

Read these in order:

1. [packaging.md](packaging.md): files, metadata, checksums and release.
2. [lifecycle.md](lifecycle.md): stages, Action contract, restore and state.
3. [checklist.md](checklist.md): build, device test, release and recovery.

## Baseline

| Item | Value |
| --- | --- |
| Device | SM-I610, `xrvst2` / `xrvst2ue`, `anorak` |
| Android | 14 / SDK 34 |
| Firmware | `I610UEU2AZF3` |
| Kernel | `5.10.240-android12-9-perf-33775878-abI610UEU2AZF3` |
| ABI | `arm64-v8a` |
| Root | KernelSU GXR, late-load |
| SELinux | Enforcing |

Firmware-specific offsets, library hashes and ABI assumptions do not transfer.
Record what you validated.

## Scope

- Galaxy XR and KernelSU GXR only.
- **Strict** means the reviewed-installer package contract used by Sources.
  **Loose** means a normal KernelSU module without it.
- This tree is documentation only.

## Choose the mechanism

| Change | Use |
| --- | --- |
| Toggle a hidden feature | property or `settings` |
| Change a framework decision | Binder/reflection or property |
| Fix a vendor library | bind-mounted patched copy |
| Fix one instruction | ptrace |
| Change a data value | `/proc/PID/mem` |
| Control hardware | sysfs or debugfs |
| React to an event | logcat or Binder callback |
| Serve local or camera data | native daemon + HTTP |
| Add a settings screen | `webroot/` + one root helper |
| Apply before zygote | property, mount or configfs (loose/direct) |
| Block OTA | `pm` + `settings` |
| Change code while Android is stopped | coordinated restart |

Rules of thumb:

- Prefer a property or setting over a code patch.
- Prefer a bind-mounted patched copy over editing a stock library.
- Prefer `service.sh` over `post-fs-data` unless timing requires otherwise.
- Prefer events over polling.
- Add a WebUI only after the headless behavior and restore path work.
- If a feature seems to need a kernel hook, check userspace first.

## Reference projects

See [Acknowledgements](../../README.md#acknowledgements) in the root README.
