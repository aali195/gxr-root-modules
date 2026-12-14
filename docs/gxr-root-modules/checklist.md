# Build and release checklist

## Before writing code

- [ ] The mechanism is the smallest one that can express the change.
- [ ] The target firmware, process or library is identified by hash/version.
- [ ] The lifetime is stated: volatile, boot-scoped, persistent, on-demand or coordinated.
- [ ] The restore path works without Android services.
- [ ] No existing module owns the same patch or resource.

## Package

- [ ] `module.prop` has a stable `id`, increasing `versionCode` and canonical `updateJson`.
- [ ] `disable` and `skip_mount` are empty.
- [ ] `service.sh`, `action.sh` and `auto.sh` hand off cleanly and do not block boot.
- [ ] `action.sh status` is read-only and proves stock.
- [ ] `action.sh off` stops processes, removes volatile state and prints `GXR_UPDATE_STATE=STOCK` only after verification.
- [ ] All scripts use `MODDIR=${0%/*}`, LF line endings and absolute Android tool paths where needed.
- [ ] `SHA256SUMS` covers every shipped file except `disable` and itself.
- [ ] No `system/`, `payload/`, early-boot scripts, symlinks, secrets or build output.
- [ ] `bin/*` is arm64 and executable. `webroot/index.html` exists if `webroot/` is used.
- [ ] `python -m tools.build <slug>` and `python -m tools.check` pass.

## Device test

- [ ] Package installs disabled.
- [ ] Enabling and soft restart start the expected service.
- [ ] Action reports the real running state rather than the enable checkbox alone.
- [ ] `action.sh off` restores stock and leaves no process or state behind.
- [ ] A reboot behaves as documented.
- [ ] An apply failure fails closed and records the cause.

## Release

- [ ] `version` matches the changelog heading and `versionCode` is incremented.
- [ ] `changelogs/<slug>.md` has a `## <version>` section.
- [ ] Create and push the release tag:
      `git tag <slug>/v<version>`, then `git push origin <slug>/v<version>`.
- [ ] A new version's feed is not committed before its release. The workflow
      writes it from the verified asset.
- [ ] The workflow builds, verifies and publishes the release and writes the feed.
- [ ] The module appears in the expected catalogue after the first release.

## Recovery

- [ ] `action.sh off` is documented and tested.
- [ ] `uninstall.sh` restores what it can before Android services start.
- [ ] The module README states lifetime, restore command and last resort.
