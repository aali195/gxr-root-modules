# GXR Module Development Reference

Short reference for KernelSU GXR modules on the Samsung Galaxy XR (SM-I610).
The working example is `modules/questlhsync`; copy it instead of starting from
scratch.

Read in this order:

1. [packaging.md](packaging.md) - files, metadata, checksums and release.
2. [lifecycle.md](lifecycle.md) - stages, Action, restore and state.
3. [checklist.md](checklist.md) - build, deploy, release and recovery.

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
Record exactly what you validated.

## Scope

- Galaxy XR and KernelSU GXR only; no Magisk, standard KernelSU or other devices.
- **Strict** means the reviewed-installer package contract used by Sources.
- **Loose** means a normal KernelSU module without that contract.
- This tree is documentation only; it is not an installable module.

## Pick the mechanism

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
- Do not add a WebUI until the headless behavior and restore path are proven.
- If a feature seems to need a kernel hook, check userspace first.

## Reference repositories

- [4uva4ek/galaxyxr-modules](https://github.com/4uva4ek/galaxyxr-modules) - strict modules, ptrace, properties and updates.
- [BlueScorpioVR/galaxyxr-modules](https://github.com/BlueScorpioVR/galaxyxr-modules) - Frida, USB, input and event daemons.
- [BreadDoesStuff/galaxy-xr-modules](https://github.com/BreadDoesStuff/galaxy-xr-modules) - simple modules, hardware control and WebUI.
- [compdoge/gxr-ksu-modules](https://github.com/compdoge/gxr-ksu-modules) - catalogue layout, WebUI and debugfs control.
- [4uva4ek/KernelSU-GXR](https://github.com/4uva4ek/KernelSU-GXR) - Manager, `ksud` and restart coordination.
