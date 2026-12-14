# Modules

Each module is a directory under `modules/<slug>/`. Its installable files live in
`modules/<slug>/module/`.

Copy an example and rename it:

```sh
cp -r modules/headtracking-auto modules/my-feature
```

Then update `module.prop` (`id`, `name`, `updateJson`), `catalogue.json`
(`stable` or `experimental`), `README.md`, `changelogs/my-feature.md`, and any
custom `build.py`.

Read `docs/gxr-root-modules/README.md`, then `packaging.md`, `lifecycle.md` and
`checklist.md` before writing lifecycle scripts.

A module appears in a catalogue only after its first release feed exists.
