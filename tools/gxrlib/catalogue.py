"""Generate and validate the KernelSU source catalogues and README table."""

from __future__ import annotations

import json
import re
from pathlib import Path

from .metadata import Module, discover_modules
from .repo import Repo
from .util import read_json

MODULES_JSON = "modules.json"
EXPERIMENTAL_JSON = "modules-experimental.json"
README_START = "<!-- modules:start -->"
README_END = "<!-- modules:end -->"


def _feed(repo: Repo, module: Module) -> dict | None:
    path = repo.updates_dir / f"{module.slug}.json"
    if not path.is_file():
        return None
    value = read_json(path)
    if not isinstance(value, dict):
        raise ValueError(f"{path}: feed must be a JSON object")
    return value


def _entry(module: Module) -> dict:
    return {
        "id": module.id,
        "name": module.name,
        "description": module.description,
        "updateJson": module.update_json,
    }


def _catalogue(name: str, entries: list[dict]) -> dict:
    return {"schemaVersion": 1, "name": name, "modules": entries}


def _sort(modules: list[Module]) -> list[Module]:
    return sorted(modules, key=lambda item: (item.name.lower(), item.slug))


def _description(text: str) -> str:
    return " ".join(text.split()).replace("|", "\\|")


def readme_block(repo: Repo) -> str:
    rows: list[str] = []
    for module in _sort(discover_modules(repo)):
        feed = _feed(repo, module)
        if feed is None or module.channel not in {"stable", "experimental"}:
            continue
        rows.append(
            f"| [{module.name}](modules/{module.slug}/README.md) | {module.channel} | "
            f"{feed.get('version', '?')} | {_description(module.description)} |"
        )
    if not rows:
        return "No modules published yet."
    return "\n".join(
        [
            "| Module | Channel | Version | Description |",
            "| --- | --- | --- | --- |",
            *rows,
        ]
    )


def generate(repo: Repo) -> tuple[str, str, str]:
    modules = _sort(discover_modules(repo))
    stable = [_entry(module) for module in modules if module.channel == "stable" and _feed(repo, module)]
    experimental = [_entry(module) for module in modules if module.channel == "experimental" and _feed(repo, module)]
    stable_text = json.dumps(_catalogue("GXR Root Modules", stable), indent=2) + "\n"
    experimental_text = json.dumps(_catalogue("GXR Root Experimental Modules", experimental), indent=2) + "\n"
    return stable_text, experimental_text, readme_block(repo)


def _replace_readme(path: Path, block: str) -> None:
    text = path.read_text(encoding="utf-8")
    pattern = re.compile(re.escape(README_START) + r".*?" + re.escape(README_END), re.DOTALL)
    if pattern.search(text) is None:
        raise ValueError(f"{path}: missing {README_START} / {README_END} markers")
    updated = pattern.sub(f"{README_START}\n{block}\n{README_END}", text)
    path.write_text(updated, encoding="utf-8", newline="\n")


def write(repo: Repo) -> None:
    stable, experimental, block = generate(repo)
    (repo.root / MODULES_JSON).write_text(stable, encoding="utf-8", newline="\n")
    (repo.root / EXPERIMENTAL_JSON).write_text(experimental, encoding="utf-8", newline="\n")
    _replace_readme(repo.root / "README.md", block)


def check(repo: Repo) -> list[str]:
    stable, experimental, block = generate(repo)
    errors: list[str] = []
    for name, expected in ((MODULES_JSON, stable), (EXPERIMENTAL_JSON, experimental)):
        path = repo.root / name
        if not path.is_file():
            errors.append(f"{name}: missing; run python -m tools.catalogue --write")
        elif path.read_text(encoding="utf-8") != expected:
            errors.append(f"{name}: out of date; run python -m tools.catalogue --write")
    readme = repo.root / "README.md"
    text = readme.read_text(encoding="utf-8")
    pattern = re.compile(re.escape(README_START) + r".*?" + re.escape(README_END), re.DOTALL)
    match = pattern.search(text)
    if match is None:
        errors.append("README.md: missing generated module table markers")
    elif match.group(0) != f"{README_START}\n{block}\n{README_END}":
        errors.append("README.md: module table out of date; run python -m tools.catalogue --write")
    return errors
