from __future__ import annotations

import json
from pathlib import Path

from tools.gxrlib.repo import Repo

MODULE_PROP = """id=gxr_{slug_underscores}
name={name}
version={version}
versionCode={version_code}
author=aali195
description=Demo module for tests.
updateJson=https://raw.githubusercontent.com/test/repo/main/updates/{slug}.json
"""

ACTION = """#!/system/bin/sh
case "${1:-status}" in
  status) echo DISABLED ;;
  on) echo ENABLED ;;
  off) echo DISABLED; echo GXR_UPDATE_STATE=STOCK ;;
  *) echo "DISABLED - Error: bad verb"; exit 1 ;;
esac
"""

AUTO = """#!/system/bin/sh
case "${1:-status}" in
  resume|enable) exit 0 ;;
  disable) exit 0 ;;
  status) exec sh "${{0%/*}}/action.sh" status ;;
  *) exit 1 ;;
esac
"""

SERVICE = """#!/system/bin/sh
MODDIR=${0%/*}
[ -f "$MODDIR/disable" ] && exit 0
exec sh "$MODDIR/auto.sh" resume
"""


def write_text(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8", newline="\n")


def make_repo(tmp_path: Path, *, with_module: bool = True) -> Repo:
    root = tmp_path / "repo"
    for name in ("modules", "changelogs", "updates"):
        (root / name).mkdir(parents=True, exist_ok=True)
    write_text(root / "repo.json", json.dumps({"owner": "test", "repository": "repo", "branch": "main"}) + "\n")
    write_text(
        root / "README.md",
        "# Test\n\n<!-- modules:start -->\nNo modules published yet.\n<!-- modules:end -->\n",
    )
    if with_module:
        add_module(root)
    return Repo.load(root)


def add_module(
    root: Path,
    *,
    slug: str = "demo",
    name: str = "Demo Module",
    version: str = "0.1.0",
    version_code: int = 1,
    channel: str = "stable",
) -> Path:
    module = root / "modules" / slug
    module_dir = module / "module"
    module_dir.mkdir(parents=True, exist_ok=True)
    write_text(
        module_dir / "module.prop",
        MODULE_PROP.format(
            slug_underscores=slug.replace("-", "_"),
            slug=slug,
            name=name,
            version=version,
            version_code=version_code,
        ),
    )
    for marker in ("disable", "skip_mount"):
        (module_dir / marker).write_bytes(b"")
    write_text(module_dir / "service.sh", SERVICE)
    write_text(module_dir / "action.sh", ACTION)
    write_text(module_dir / "auto.sh", AUTO)
    write_text(module / "catalogue.json", json.dumps({"channel": channel}) + "\n")
    write_text(module / "README.md", f"# {name}\n")
    write_text(root / "changelogs" / f"{slug}.md", f"# {name}\n\n## {version}\n\n- Test release.\n")
    return module
