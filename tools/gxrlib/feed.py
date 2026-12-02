"""Per-module update feed validation and promotion."""

from __future__ import annotations

import re
import zipfile
from pathlib import Path

from .metadata import Module, parse_prop
from .package import validate_archive
from .repo import Repo
from .util import read_json, sha256_file, write_json

SHA256_RE = re.compile(r"^[0-9a-f]{64}$")


class FeedError(RuntimeError):
    """A feed could not be validated or promoted."""


def load_feed(repo: Repo, module: Module) -> dict | None:
    path = repo.updates_dir / f"{module.slug}.json"
    if not path.is_file():
        return None
    value = read_json(path)
    if not isinstance(value, dict):
        raise FeedError(f"{path}: feed must be an object")
    return value


def check_feed(repo: Repo, module: Module) -> list[str]:
    feed = load_feed(repo, module)
    if feed is None:
        return []
    errors: list[str] = []
    required = ("version", "versionCode", "zipUrl", "sha256")
    for key in required:
        if key not in feed:
            errors.append(f"{module.slug}: feed missing {key}")
    if errors:
        return errors
    version = feed.get("version")
    code = feed.get("versionCode")
    if not isinstance(version, str) or re.fullmatch(r"\d+\.\d+\.\d+", version) is None:
        errors.append(f"{module.slug}: feed version must be MAJOR.MINOR.PATCH")
    if not isinstance(code, int) or isinstance(code, bool) or code <= 0:
        errors.append(f"{module.slug}: feed versionCode must be a positive integer")
    elif code > module.version_code:
        errors.append(f"{module.slug}: feed versionCode is newer than module.prop")
    elif code == module.version_code and version != module.version:
        errors.append(f"{module.slug}: feed/module version mismatch")
    if not isinstance(feed.get("sha256"), str) or SHA256_RE.fullmatch(feed["sha256"]) is None:
        errors.append(f"{module.slug}: feed sha256 is invalid")
    asset = f"gxr-{module.slug}-{version}-auto.zip"
    expected = repo.release_url(f"{module.slug}/v{version}", asset)
    if feed.get("zipUrl") != expected:
        errors.append(f"{module.slug}: feed zipUrl must be {expected}")
    if feed.get("changelog") != repo.changelog_url(module.slug):
        errors.append(f"{module.slug}: feed changelog URL is not canonical")
    return errors


def publish(repo: Repo, module: Module, tag: str, archive: Path) -> tuple[dict, bool]:
    if module.channel == "direct":
        raise FeedError(f"{module.slug}: direct modules are not published in a catalogue")
    expected_tag = f"{module.slug}/v{module.version}"
    if tag != expected_tag:
        raise FeedError(f"{module.slug}: tag must be {expected_tag}")
    if archive.name != f"gxr-{module.slug}-{module.version}-auto.zip":
        raise FeedError(f"{module.slug}: unexpected archive name {archive.name}")
    if not archive.is_file():
        raise FeedError(f"{module.slug}: archive not found: {archive}")
    validate_archive(archive, module)
    with zipfile.ZipFile(archive) as handle:
        props = parse_prop(handle.read("module.prop").decode("utf-8"))
    if props.get("id") != module.id or props.get("version") != module.version:
        raise FeedError(f"{module.slug}: archive identity does not match module.prop")
    if props.get("versionCode") != str(module.version_code):
        raise FeedError(f"{module.slug}: archive versionCode does not match module.prop")
    digest = sha256_file(archive)
    sidecar = archive.with_suffix(".zip.sha256")
    if not sidecar.is_file():
        raise FeedError(f"{module.slug}: missing {sidecar.name}")
    if sidecar.read_text(encoding="ascii").strip() != f"{digest}  {archive.name}":
        raise FeedError(f"{module.slug}: sidecar checksum mismatch")

    feed = {
        "version": module.version,
        "versionCode": module.version_code,
        "zipUrl": repo.release_url(tag, archive.name),
        "changelog": repo.changelog_url(module.slug),
        "sha256": digest,
    }
    old = load_feed(repo, module)
    if old is not None:
        old_code = old.get("versionCode")
        if not isinstance(old_code, int):
            raise FeedError(f"{module.slug}: existing feed has invalid versionCode")
        if old_code > module.version_code:
            raise FeedError(f"{module.slug}: refusing to downgrade feed")
        if old_code == module.version_code:
            if old.get("sha256") == digest and old.get("version") == module.version:
                return feed, False
            raise FeedError(f"{module.slug}: versionCode already published with a different asset")
    write_json(repo.updates_dir / f"{module.slug}.json", feed)
    return feed, True
