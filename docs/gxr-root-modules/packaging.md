# Packaging

## Strict package layout

A strict GXR package is installable from Sources and can be replaced safely.

```text
module.prop              metadata; required
disable                  empty; ships disabled
skip_mount               empty; no system/ overlay
service.sh               boot worker entry point
action.sh                Manager Action button / CLI
auto.sh                  resume, enable, disable, status
uninstall.sh             removal-time restore (optional)
common.sh                shared paths and helpers (optional)
supervisor.sh            long-running worker (optional)
bin/<helper>             arm64 payloads (optional)
webroot/index.html       WebUI entry (optional)
SHA256SUMS               generated at build time
```

Do not include `system/`, `payload/`, arbitrary directories, symlinks,
early-boot scripts (`post-fs-data.sh`, `late-load.sh`), `system.prop`,
`sepolicy.rule`, build output, device dumps, logs or keys.

## `module.prop`

```ini
id=gxr_myfeature
name=Galaxy XR My Feature
version=0.1.0
versionCode=1
author=YourName
description=What it does and does not do. Ships disabled; Action reports state.
updateJson=https://raw.githubusercontent.com/YOU/REPO/main/updates/myfeature.json
```

- Keep `id` stable and use the repository convention `gxr_<slug>`.
- Increment `versionCode` for every release; the installer refuses a downgrade.
- Use UTF-8 without BOM and LF line endings.
- Make `description` honest about limits, firmware and rollback.
- `updateJson` is required for Sources updates.

## Markers

| File | Meaning |
| --- | --- |
| `disable` | Module disabled; scripts do not run |
| `skip_mount` | Do not mount `system/`; required by strict packages |
| `remove` | Remove on the next boot |

Both `disable` and `skip_mount` must be empty files.

## `SHA256SUMS`

Generate it from the staged module directory. Include every payload and asset,
including `action.sh`, `auto.sh`, `module.prop`, `bin/*`, `webroot/*` and
`common.sh`. Exclude `disable` and `SHA256SUMS` itself.

`action.sh` must run `sha256sum -c SHA256SUMS` before any write. This is an
integrity check, not a publisher signature.

## ZIP rules

- `module.prop` at the ZIP root.
- Forward slashes only; never backslash entry names.
- Scripts and `bin/*` executable (0755); other files 0644.
- LF line endings for all text files.
- Deterministic where practical: sorted entries and fixed timestamps.
- Do not use `Compress-Archive` for WebUI packages; use Python `zipfile`.

## Install and replacement contract

The GXR reviewed installer:

1. Validates entries, identity and checksums.
2. Rejects unsafe paths and non-increasing `versionCode`.
3. Installs the package disabled.
4. Calls `action.sh off`.
5. Requires `action.sh status` to prove stock.
6. Preserves extra config and guard files.
7. Retains the old module directory under `/data/adb/gxr-updates/` on failure.

Your module must cooperate with step 5. If `status` cannot prove stock, the
replacement is refused.

## Build and release

```sh
python -m pip install -e ".[dev]"
python -m tools.build <slug>        # or --all
python -m tools.check
```

The build writes `dist/<slug>/` with the ZIP, SHA-256 sidecar and release notes.
It also validates the strict package, regenerates `SHA256SUMS` and verifies the
archive.

Payloads live under `module/bin/` and are checked in. Refresh them by rebuilding
the source project and copying the new binaries into place.

Release with a tag:

```sh
git tag <slug>/v<version>
git push origin <slug>/v<version>
```

The workflow builds the tagged module, publishes the GitHub release, verifies
the downloaded asset, writes `updates/<slug>.json` and regenerates the
catalogues and README table. A module appears in a catalogue only after its
first release feed exists.

## Native and WebUI payloads

- Build native helpers for `arm64-v8a`; keep them under `bin/`.
- Do not ship vendor libraries or APKs; generate patched copies on-device.
- WebUI entry is `webroot/index.html`; HTML must call one root helper.
- Keep `webroot/` assets forward-slash and checksummed.
