"""Generate or check the KernelSU source catalogues and README module table."""

from __future__ import annotations

import argparse
import sys

from tools.gxrlib import catalogue
from tools.gxrlib.repo import Repo


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--write", action="store_true", help="write catalogues and README table")
    group.add_argument("--check", action="store_true", help="check generated files are current")
    args = parser.parse_args(argv)
    repo = Repo.load()
    if args.write:
        catalogue.write(repo)
        print("Wrote modules.json, modules-experimental.json and README table.")
        return 0
    errors = catalogue.check(repo)
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    print("Catalogues and README table are current.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
