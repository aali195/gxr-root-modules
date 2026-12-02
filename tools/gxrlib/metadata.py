"""Module discovery and metadata validation."""

from __future__ import annotations

import json
import re
from dataclasses import dataclass
from pathlib import Path

from .repo import Repo

SLUG_RE = re.compile(r"^[a-z0-9][a-z0-9-]*$")
MODULE_ID_RE = re.compile(r"^gxr_[a-z0-9_]+$")
VERSION_RE = re.compile(r"^\d+\.\d+\.\d+$")
CHANNELS = {"stable", "experimental", "direct"}
REQUIRED_PROPS = ("id", "name", "version", "versionCode", "author", "description", "updateJson")
REQUIRED_FILES = ("module.prop", "disable", "skip_mount", "service.sh", "action.sh", "auto.sh")


@dataclass(frozen=True)
class Module:
    slug: str
    path: Path
    module_dir: Path
    props: dict[str, str]
    channel: str

    @property
    def id(self) -> str:
        return self.props["id"]

    @property
    def name(self) -> str:
        return self.props["name"]

    @property
    def version(self) -> str:
        return self.props["version"]

    @property
    def version_code(self) -> int:
        return int(self.props["versionCode"])

    @property
    def description(self) -> str:
        return self.props["description"]

    @property
    def update_json(self) -> str:
        return self.props["updateJson"]

    @property
    def changelog_path(self) -> Path:
        return self.path.parents[1] / "changelogs" / f"{self.slug}.md"


def slug_to_id(slug: str) -> str:
    return "gxr_" + slug.replace("-", "_")


def parse_prop(text: str) -> dict[str, str]:
    props: dict[str, str] = {}
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        key, sep, value = line.partition("=")
        if not sep or not key or not value:
            raise ValueError(f"malformed module.prop line: {raw!r}")
        if key in props:
            raise ValueError(f"duplicate module.prop key: {key}")
        props[key] = value
    return props


def read_channel(path: Path) -> str:
    if not path.is_file():
        return "stable"
    value = json.loads(path.read_text(encoding="utf-8"))
    channel = value.get("channel", "stable")
    if channel not in CHANNELS:
        raise ValueError(f"{path}: channel must be one of {sorted(CHANNELS)}")
    return channel


def load_module(repo: Repo, slug: str) -> Module:
    if not SLUG_RE.fullmatch(slug):
        raise ValueError(f"invalid module slug: {slug!r}")
    module_path = repo.modules_dir / slug
    module_dir = module_path / "module"
    prop_path = module_dir / "module.prop"
    if not prop_path.is_file():
        raise ValueError(f"{slug}: missing {prop_path.relative_to(repo.root)}")
    raw = prop_path.read_bytes()
    if b"\r" in raw:
        raise ValueError(f"{slug}: module.prop must use LF line endings")
    props = parse_prop(raw.decode("utf-8"))
    missing = [key for key in REQUIRED_PROPS if key not in props]
    if missing:
        raise ValueError(f"{slug}: missing module.prop keys: {', '.join(missing)}")
    channel = read_channel(module_path / "catalogue.json")
    return Module(slug=slug, path=module_path, module_dir=module_dir, props=props, channel=channel)


def discover_modules(repo: Repo) -> list[Module]:
    if not repo.modules_dir.is_dir():
        return []
    modules: list[Module] = []
    for module_path in sorted(repo.modules_dir.iterdir()):
        if not module_path.is_dir() or module_path.name.startswith((".", "_")):
            continue
        if not (module_path / "module" / "module.prop").is_file():
            continue
        modules.append(load_module(repo, module_path.name))
    return modules


def validate_module(repo: Repo, module: Module) -> list[str]:
    errors: list[str] = []
    if MODULE_ID_RE.fullmatch(module.id) is None:
        errors.append(f"{module.slug}: id must match gxr_[a-z0-9_]+")
    expected_id = slug_to_id(module.slug)
    if module.id != expected_id:
        errors.append(f"{module.slug}: id must be {expected_id!r}")
    if VERSION_RE.fullmatch(module.version) is None:
        errors.append(f"{module.slug}: version must be MAJOR.MINOR.PATCH")
    try:
        code = module.version_code
    except ValueError:
        errors.append(f"{module.slug}: versionCode must be an integer")
    else:
        if not 0 < code <= 2147483647:
            errors.append(f"{module.slug}: versionCode must be in 1..2147483647")
    if module.update_json != repo.update_json_url(module.slug):
        errors.append(f"{module.slug}: updateJson must be {repo.update_json_url(module.slug)}")
    if not module.name.strip():
        errors.append(f"{module.slug}: name is empty")
    if not module.description.strip():
        errors.append(f"{module.slug}: description is empty")
    if not (module.path / "README.md").is_file():
        errors.append(f"{module.slug}: missing README.md")
    if not (repo.changelogs_dir / f"{module.slug}.md").is_file():
        errors.append(f"{module.slug}: missing changelogs/{module.slug}.md")
    if module.channel != "direct":
        for name in REQUIRED_FILES:
            if not (module.module_dir / name).is_file():
                errors.append(f"{module.slug}: missing module/{name}")
        for marker in ("disable", "skip_mount"):
            marker_path = module.module_dir / marker
            if marker_path.is_file() and marker_path.read_bytes() != b"":
                errors.append(f"{module.slug}: {marker} must be empty")
    return errors
