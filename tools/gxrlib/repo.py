"""Repository identity and URL helpers."""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
from urllib.parse import quote

from .util import read_json


def find_root(start: Path | None = None) -> Path:
    current = (start or Path.cwd()).resolve()
    for candidate in (current, *current.parents):
        if (candidate / "repo.json").is_file():
            return candidate
    raise ValueError(f"repo.json not found from {current}")


@dataclass(frozen=True)
class Repo:
    root: Path
    owner: str
    repository: str
    branch: str = "main"

    @classmethod
    def load(cls, root: Path | None = None) -> Repo:
        base = find_root(root)
        config = read_json(base / "repo.json")
        for key in ("owner", "repository", "branch"):
            if not isinstance(config.get(key), str) or not config[key].strip():
                raise ValueError(f"repo.json: missing or invalid {key!r}")
        return cls(
            root=base,
            owner=config["owner"].strip(),
            repository=config["repository"].strip(),
            branch=config["branch"].strip(),
        )

    @property
    def full_name(self) -> str:
        return f"{self.owner}/{self.repository}"

    def raw_url(self, path: str) -> str:
        return f"https://raw.githubusercontent.com/{self.full_name}/{self.branch}/{path.lstrip('/')}"

    def update_json_url(self, slug: str) -> str:
        return self.raw_url(f"updates/{slug}.json")

    def changelog_url(self, slug: str) -> str:
        return self.raw_url(f"changelogs/{slug}.md")

    def release_url(self, tag: str, asset_name: str) -> str:
        return f"https://github.com/{self.full_name}/releases/download/{quote(tag, safe='/')}/{asset_name}"

    @property
    def modules_dir(self) -> Path:
        return self.root / "modules"

    @property
    def updates_dir(self) -> Path:
        return self.root / "updates"

    @property
    def changelogs_dir(self) -> Path:
        return self.root / "changelogs"
