"""Verify a released module archive and write its update feed."""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from tools.gxrlib import catalogue
from tools.gxrlib.feed import FeedError, publish
from tools.gxrlib.metadata import load_module
from tools.gxrlib.repo import Repo


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--module", required=True, help="module slug")
    parser.add_argument("--tag", required=True, help="release tag, e.g. my-feature/v0.1.0")
    parser.add_argument("--zip", required=True, type=Path, help="built module ZIP")
    args = parser.parse_args(argv)
    repo = Repo.load()
    try:
        module = load_module(repo, args.module)
        feed, changed = publish(repo, module, args.tag, args.zip)
        catalogue.write(repo)
    except (FeedError, ValueError, OSError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1
    state = "updated" if changed else "already current"
    print(f"{module.slug}: {feed['version']} ({feed['versionCode']}) feed {state}")
    print(f"SHA256: {feed['sha256']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
