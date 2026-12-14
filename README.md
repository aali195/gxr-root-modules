# GXR Root Modules

KernelSU GXR root modules for the Samsung Galaxy XR (SM-I610).

NOTE: This repository is written based on pre-existing GXR root module
repos (see below) and with help from an LLM.

## Install

Add this repository as a source in KernelSU GXR:

```text
https://github.com/aali195/gxr-root-modules
```

In the Manager: **Modules -> Sources -> Add source**.

Installed modules are disabled. Enable a module, then use the Manager's
documented soft restart to fully enable. Updates are offered per
module from its own `updateJson` feed; the Manager does not install or enable
anything automatically.

## Modules

<!-- modules:start -->
| Module | Channel | Version | Description |
| --- | --- | --- | --- |
| [Auto Headtracking Mode](modules/headtracking-auto/README.md) | stable | 0.1.0 | Switches Galaxy XR to HMD fallback (head direction + touchpad, no hand or controller tracking) for selected apps and restores the previous input pointer when the app closes. For lighthouse PCVR. KernelSU-GXR. SM-I610. Installs disabled. Action reports state. |
| [QuestLHSync for Galaxy XR](modules/questlhsync/README.md) | experimental | 1.30.1 | Galaxy XR tracking cameras to the QuestLHSync SteamVR driver: lhsight-gxr is a QVR camera client of its own (no Frida), with this unit's factory OpenPX calibration, serving bright-spot positions on the local network (TCP 47280, discovery UDP 47281). KernelSU-GXR; SM-I610. Installs disabled; Action reports state. My personal, stricter version of the original module. |
<!-- modules:end -->

## Safety

- Packages install disabled; activation is separate.
- Published packages are strict GXR packages with checksums and verified
  rollback reporting.
- Firmware-specific offsets and hashes are the module's responsibility.
- No original system files, partitions, firmware or boot images are modified.
- Read each module's README before enabling it.

## Development

Requires Python 3.11+.

```sh
python -m pip install -e ".[dev]"
```

To add a module, copy `modules/questlhsync` to `modules/<slug>` and rename the
module ID, `updateJson`, README and changelog. Implement its lifecycle scripts,
then build and validate:

```sh
python -m tools.build <slug>   # or --all for every module
python -m tools.check
```

For module design and safety rules, read `docs/gxr-root-modules/README.md`,
then `packaging.md`, `lifecycle.md` and `checklist.md`. A module appears in a
catalogue only after its first release feed exists.

### Release and updates

The Manager reads `modules.json` / `modules-experimental.json`, then each
module's `updateJson` (`version`, `versionCode`, `zipUrl`, `sha256`). A higher
`versionCode` is offered as an update.

Tagging a module runs the release workflow, which builds and verifies the ZIP,
publishes the GitHub release, writes `updates/<slug>.json`, and regenerates the
catalogues:

```sh
git tag <slug>/v<version>
git push origin <slug>/v<version>
```

Release tags only identify GitHub releases; the Manager uses the feed.

## Repository layout

```text
modules/<slug>/module/     installable files, including bin/ payloads
modules/<slug>/build.py    optional module-specific build validation
changelogs/<slug>.md       release notes per version
updates/<slug>.json        generated update feeds
modules.json               generated stable catalogue
modules-experimental.json  generated experimental catalogue
docs/gxr-root-modules/     module development reference
tools/                     build, check, catalogue and feed tools
```

## Acknowledgements

This repository's module layout, lifecycle scripts and development reference are
based on the work of these Galaxy XR module projects:

- [4uva4ek/galaxyxr-modules](https://github.com/4uva4ek/galaxyxr-modules) —
  strict packaging, lifecycle contracts, runtime and persistent module patterns.
- [BlueScorpioVR/galaxyxr-modules](https://github.com/BlueScorpioVR/galaxyxr-modules) —
  Frida, USB, input and event-daemon patterns.
- [BreadDoesStuff/galaxy-xr-modules](https://github.com/BreadDoesStuff/galaxy-xr-modules) —
  standard module structure, hardware control and WebUI.
- [compdoge/gxr-ksu-modules](https://github.com/compdoge/gxr-ksu-modules) —
  catalogue layout, WebUI and debugfs display control.

The root stack and Manager reference:

- [4uva4ek/KernelSU-GXR](https://github.com/4uva4ek/KernelSU-GXR)

The QuestLHSync payloads come from:

- [CreoleVR/QuestLHSync](https://github.com/CreoleVR/QuestLHSync)
- [stearnsbq/questlhsync-galaxy-xr](https://github.com/stearnsbq/questlhsync-galaxy-xr)

Thank you to the authors and contributors of these projects.

## License

MIT - see [LICENSE](LICENSE).
