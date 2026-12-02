# Modules

Each module lives in `modules/<slug>/`, with the installable files under
`modules/<slug>/module/`.

To add a module, copy the existing module and rename it:

```sh
cp -r modules/questlhsync modules/my-feature
```

Then update `module.prop` (`id`, `name`, `updateJson`), `README.md`,
`changelogs/my-feature.md`, and any module-specific paths in `build.py`.

Before writing new lifecycle scripts, read
`docs/gxr-root-modules/README.md`, `packaging.md`, `lifecycle.md` and
`checklist.md`.

A module is only listed in a catalogue after its first release feed exists.
