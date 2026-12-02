"""Build one or all module packages.

Usage:
    python -m tools.build my-feature
    python -m tools.build --all
"""

from __future__ import annotations

import argparse
import sys

from tools.gxrlib.metadata import discover_modules, load_module, validate_module
from tools.gxrlib.package import BuildError, build_module
from tools.gxrlib.repo import Repo


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("module", nargs="?", help="module slug")
    parser.add_argument("--all", action="store_true", help="build every module")
    args = parser.parse_args(argv)
    if bool(args.module) == bool(args.all):
        parser.error("pass exactly one of MODULE or --all")
    repo = Repo.load()
    try:
        modules = discover_modules(repo) if args.all else [load_module(repo, args.module)]
        if not modules:
            print("No modules found.")
            return 0
        for module in modules:
            errors = validate_module(repo, module)
            if errors:
                print("\n".join(errors), file=sys.stderr)
                return 1
            result = build_module(repo, module)
            print(result.archive)
            print(f"SHA256: {result.sha256}")
        return 0
    except (BuildError, ValueError, OSError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
