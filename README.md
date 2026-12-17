# GXR Root Modules

KernelSU GXR modules for the Samsung Galaxy XR (SM-I610). The repository is
based on the projects under Acknowledgements, with help from an LLM.

## Install

Add this repository as a source in KernelSU GXR:

```text
https://github.com/aali195/gxr-root-modules
```

In the Manager: **Modules -> Sources -> Add source**.

Modules install disabled. Enable one, then run the Manager's soft restart.
Updates come from each module's `updateJson` feed. The Manager does not install
or enable anything automatically.

## Modules

<!-- modules:start -->
| Module | Channel | Version | Description |
| --- | --- | --- | --- |
| [Auto Headtracking Mode](modules/headtracking-auto/README.md) | stable | 0.1.1 | Switches Galaxy XR to HMD fallback (head direction + touchpad, no hand or controller tracking) for selected apps and restores the previous input pointer when the app closes. For lighthouse PCVR. KernelSU-GXR. SM-I610. Installs disabled. Action reports state. |
| [Auto Wi-Fi Cycle](modules/wifi-cycle/README.md) | stable | 0.1.0 | Cycles Galaxy XR Wi-Fi off and on once when selected apps open, to recover from a low-speed or unstable link. Keeps the session when an app moves to the background. SM-I610. Installs disabled. Action reports state. |
| [QuestLHSync for Galaxy XR](modules/questlhsync/README.md) | experimental | 1.30.1 | Galaxy XR tracking cameras to the QuestLHSync SteamVR driver: lhsight-gxr is a QVR camera client of its own (no Frida), with this unit's factory OpenPX calibration, serving bright-spot positions on the local network (TCP 47280, discovery UDP 47281). KernelSU-GXR. SM-I610. Installs disabled. Action reports state. My personal, stricter version of the original module. |
<!-- modules:end -->

## Safety

- Packages use the strict GXR layout, checksums and rollback checks.
- Firmware-specific offsets and hashes are the module's responsibility.
- No system file, partition, firmware image or boot image is modified.
- Read a module's README before enabling it.

## Development

Requires Python 3.11+.

```sh
python -m pip install -e ".[dev]"
```

Read `modules/README.md` to add a module. The design rules are in
`docs/gxr-root-modules/README.md`, followed by `packaging.md`, `lifecycle.md`
and `checklist.md`.

```sh
python -m tools.build <slug>
python -m tools.build --all
python -m tools.check
```

### Release

Tag a module to run the release workflow. It builds the ZIP, verifies the
uploaded asset, publishes the GitHub release, writes `updates/<slug>.json` and
regenerates the catalogues and README table.

```sh
git tag <slug>/v<version>
git push origin <slug>/v<version>
```

The workflow writes the feed from the verified asset. Do not commit a feed
before its release. The Manager uses the feed, not the tag.

## Repository layout

```text
modules/<slug>/module/     installable files
modules/<slug>/build.py    optional build validation
changelogs/<slug>.md       release notes
updates/<slug>.json        generated update feed
modules.json               stable catalogue
modules-experimental.json  experimental catalogue
docs/gxr-root-modules/     development reference
tools/                     build, check, catalogue and feed tools
```

## Acknowledgements

The module layout, lifecycle scripts and development reference are based on
these projects:

- [4uva4ek/galaxyxr-modules](https://github.com/4uva4ek/galaxyxr-modules):
  strict packaging, lifecycle contracts and module patterns.
- [BlueScorpioVR/galaxyxr-modules](https://github.com/BlueScorpioVR/galaxyxr-modules):
  Frida, USB, input and event daemons.
- [BreadDoesStuff/galaxy-xr-modules](https://github.com/BreadDoesStuff/galaxy-xr-modules):
  module structure, hardware control and WebUI.
- [compdoge/gxr-ksu-modules](https://github.com/compdoge/gxr-ksu-modules):
  catalogues, WebUI and display control.
- [4uva4ek/KernelSU-GXR](https://github.com/4uva4ek/KernelSU-GXR):
  Manager, `ksud` and restart coordination.

QuestLHSync payloads come from
[CreoleVR/QuestLHSync](https://github.com/CreoleVR/QuestLHSync) and
[stearnsbq/questlhsync-galaxy-xr](https://github.com/stearnsbq/questlhsync-galaxy-xr).

## License

MIT. See [LICENSE](LICENSE).
