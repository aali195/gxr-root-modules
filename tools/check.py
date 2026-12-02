"""Validate module metadata, feeds and catalogues."""

from __future__ import annotations

import re
import sys

from tools.gxrlib import catalogue
from tools.gxrlib.feed import check_feed
from tools.gxrlib.metadata import discover_modules, validate_module
from tools.gxrlib.repo import Repo


def main() -> int:
    repo = Repo.load()
    errors: list[str] = []
    modules = discover_modules(repo)
    if not modules:
        print("No modules found; validating catalogues only.")
    for module in modules:
        errors.extend(validate_module(repo, module))
        errors.extend(check_feed(repo, module))
        changelog = repo.changelogs_dir / f"{module.slug}.md"
        if not changelog.is_file():
            errors.append(f"{module.slug}: missing changelog")
        elif (
            re.search(rf"^## {re.escape(module.version)}$", changelog.read_text(encoding="utf-8"), re.MULTILINE) is None
        ):
            errors.append(f"{module.slug}: changelog has no '## {module.version}' section")
    errors.extend(catalogue.check(repo))
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    print(f"OK: {len(modules)} module(s) and catalogues verified")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
