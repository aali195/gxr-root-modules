"""Deterministic strict GXR package building and validation."""

from __future__ import annotations

import os
import shutil
import sys
import zipfile
from dataclasses import dataclass
from pathlib import Path, PurePosixPath

from .metadata import Module, parse_prop
from .repo import Repo
from .util import git_commit, is_elf_arm64, lf_only, run, sha256_bytes, sha256_file

ZIP_DATE = (1980, 1, 1, 0, 0, 0)
MAX_ENTRIES = 128
MAX_BYTES = 64 * 1024 * 1024
REQUIRED_FILES = {"module.prop", "disable", "skip_mount", "service.sh", "action.sh", "auto.sh", "SHA256SUMS"}
FORBIDDEN_NAMES = {"post-fs-data.sh", "post-mount.sh", "late-load.sh", "system.prop", "sepolicy.rule"}
ALLOWED_DIRS = {"bin", "webroot"}
TEXT_SUFFIXES = {".sh", ".prop", ".md", ".json", ".html", ".js", ".css", ".txt", ".py", ".yml", ".yaml"}


class BuildError(RuntimeError):
    """A package could not be built or validated."""


@dataclass(frozen=True)
class BuildResult:
    archive: Path
    sidecar: Path
    notes: Path
    sha256: str


def _copy_module_source(module: Module, stage: Path) -> None:
    if stage.exists():
        shutil.rmtree(stage)
    stage.mkdir(parents=True)
    for source in sorted(module.module_dir.rglob("*")):
        if source.is_symlink():
            raise BuildError(f"{module.slug}: symlinks are not supported: {source}")
        if not source.is_file():
            continue
        relative = source.relative_to(module.module_dir)
        if relative.as_posix() == "SHA256SUMS":
            continue
        target = stage / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
        target.chmod(0o755 if relative.suffix == ".sh" or relative.parts[0] == "bin" else 0o644)


def _normalize_modes(stage: Path) -> None:
    for path in stage.rglob("*"):
        if not path.is_file():
            continue
        relative = path.relative_to(stage)
        path.chmod(0o755 if relative.suffix == ".sh" or relative.parts[0] == "bin" else 0o644)


def _run_custom_build(repo: Repo, module: Module, stage: Path) -> None:
    script = module.path / "build.py"
    env = dict(os.environ)
    env.update(
        {
            "GXR_REPO_ROOT": str(repo.root),
            "GXR_MODULE_DIR": str(module.path),
            "GXR_STAGE_DIR": str(stage),
        }
    )
    result = run([sys.executable, str(script)], cwd=module.path, env=env, check=False)
    if result.returncode:
        raise BuildError(f"{module.slug}: build.py failed\n{result.stdout}{result.stderr}")


def _write_checksums(stage: Path) -> None:
    lines = []
    for path in sorted(stage.rglob("*")):
        if not path.is_file():
            continue
        relative = path.relative_to(stage).as_posix()
        if relative in {"disable", "SHA256SUMS"}:
            continue
        lines.append(f"{sha256_file(path)}  {relative}\n")
    (stage / "SHA256SUMS").write_text("".join(lines), encoding="ascii", newline="\n")


def _mode_for(name: str) -> int:
    # ZIP modes are defined by name, not by the host filesystem. Windows cannot
    # represent POSIX execute bits through chmod, so validation uses the same
    # rule as packaging.
    return 0o755 if name.endswith((".sh", ".py")) or name.startswith("bin/") else 0o644


def _load_payload(stage: Path) -> tuple[dict[str, bytes], dict[str, int]]:
    files: dict[str, bytes] = {}
    modes: dict[str, int] = {}
    for path in sorted(stage.rglob("*")):
        if not path.is_file():
            continue
        relative = path.relative_to(stage).as_posix()
        files[relative] = path.read_bytes()
        modes[relative] = _mode_for(relative)
    return files, modes


def _validate_name(name: str) -> str | None:
    if "\\" in name:
        return "backslash path"
    pure = PurePosixPath(name)
    if pure.is_absolute() or not pure.parts or any(part in (".", "..") for part in pure.parts):
        return "unsafe path"
    if pure.parts[0].startswith("."):
        return "hidden path"
    return None


def _validate_payload(files: dict[str, bytes], modes: dict[str, int], module: Module, channel: str) -> list[str]:
    errors: list[str] = []
    names = set(files)
    for name in names:
        problem = _validate_name(name)
        if problem:
            errors.append(f"{module.slug}: {problem}: {name}")
    if len(names) > MAX_ENTRIES:
        errors.append(f"{module.slug}: too many entries ({len(names)} > {MAX_ENTRIES})")
    if sum(len(data) for data in files.values()) > MAX_BYTES:
        errors.append(f"{module.slug}: package exceeds {MAX_BYTES} bytes")
    if channel != "direct":
        for name in REQUIRED_FILES:
            if name not in names:
                errors.append(f"{module.slug}: missing {name}")
        for name in FORBIDDEN_NAMES:
            if name in names:
                errors.append(f"{module.slug}: forbidden early-boot file: {name}")
        for name in names:
            parts = PurePosixPath(name).parts
            if len(parts) > 1 and parts[0] not in ALLOWED_DIRS:
                errors.append(f"{module.slug}: unsupported directory: {parts[0]}/")
    for marker in ("disable", "skip_mount"):
        if marker in files and files[marker] != b"":
            errors.append(f"{module.slug}: {marker} must be empty")
    if "module.prop" not in files:
        errors.append(f"{module.slug}: missing module.prop")
        return errors
    try:
        props = parse_prop(files["module.prop"].decode("utf-8"))
    except (UnicodeDecodeError, ValueError) as exc:
        errors.append(f"{module.slug}: invalid module.prop: {exc}")
        return errors
    for key, value in (("id", module.id), ("version", module.version), ("versionCode", str(module.version_code))):
        if props.get(key) != value:
            errors.append(f"{module.slug}: packaged {key} {props.get(key)!r} != {value!r}")
    if "SHA256SUMS" not in files:
        errors.append(f"{module.slug}: missing SHA256SUMS")
    else:
        expected = {name: sha256_bytes(data) for name, data in files.items() if name not in ("disable", "SHA256SUMS")}
        try:
            listed = {}
            for line in files["SHA256SUMS"].decode("ascii").splitlines():
                digest, name = line.split("  ", 1)
                if name in listed:
                    raise ValueError(f"duplicate checksum entry: {name}")
                listed[name] = digest
        except (UnicodeDecodeError, ValueError) as exc:
            errors.append(f"{module.slug}: invalid SHA256SUMS: {exc}")
        else:
            if listed != expected:
                errors.append(f"{module.slug}: SHA256SUMS does not match payload")
    for name, data in files.items():
        suffix = PurePosixPath(name).suffix
        if suffix in TEXT_SUFFIXES and not lf_only(data):
            errors.append(f"{module.slug}: CRLF line ending: {name}")
        if name == "action.sh" and channel != "direct":
            text = data.decode("utf-8", "replace")
            if "GXR_UPDATE_STATE=STOCK" not in text:
                errors.append(f"{module.slug}: action.sh must report GXR_UPDATE_STATE=STOCK")
        if name.startswith("bin/"):
            if not is_elf_arm64(data):
                errors.append(f"{module.slug}: non-arm64 payload: {name}")
            if modes.get(name, 0) & 0o111 == 0:
                errors.append(f"{module.slug}: binary not executable: {name}")
        if suffix == ".sh" and modes.get(name, 0) & 0o111 == 0:
            errors.append(f"{module.slug}: script not executable: {name}")
    if "webroot" in {PurePosixPath(name).parts[0] for name in names} and "webroot/index.html" not in names:
        errors.append(f"{module.slug}: webroot/ must contain index.html")
    return errors


def validate_stage(stage: Path, module: Module) -> None:
    files, modes = _load_payload(stage)
    errors = _validate_payload(files, modes, module, module.channel)
    if errors:
        raise BuildError("\n".join(errors))


def validate_archive(archive: Path, module: Module) -> None:
    try:
        with zipfile.ZipFile(archive) as handle:
            infos = handle.infolist()
            names = [info.filename for info in infos]
            if len(names) != len(set(names)):
                raise BuildError(f"{module.slug}: duplicate ZIP entries")
            files = {info.filename: handle.read(info) for info in infos}
            modes = {info.filename: (info.external_attr >> 16) & 0o777 for info in infos}
    except zipfile.BadZipFile as exc:
        raise BuildError(f"{module.slug}: invalid ZIP: {exc}") from exc
    errors = _validate_payload(files, modes, module, module.channel)
    if errors:
        raise BuildError("\n".join(errors))


def _make_zip(stage: Path, archive: Path) -> None:
    archive.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED) as handle:
        for path in sorted(stage.rglob("*")):
            if not path.is_file():
                continue
            relative = path.relative_to(stage).as_posix()
            info = zipfile.ZipInfo(relative, date_time=ZIP_DATE)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.create_system = 3
            info.external_attr = (0o100000 | _mode_for(relative)) << 16
            handle.writestr(info, path.read_bytes())


def _release_notes(module: Module, commit: str, digest: str, archive: Path) -> str:
    text = module.changelog_path.read_text(encoding="utf-8")
    marker = f"## {module.version}"
    lines = text.splitlines()
    try:
        start = lines.index(marker) + 1
    except ValueError as exc:
        raise BuildError(f"{module.slug}: changelog has no {marker!r} section") from exc
    end = len(lines)
    for index in range(start, len(lines)):
        if lines[index].startswith("## "):
            end = index
            break
    body = "\n".join(lines[start:end]).strip()
    return (
        f"{body}\n\n"
        "---\n\n"
        f"- Module: `{module.name}` `{module.version}` (`versionCode {module.version_code}`)\n"
        f"- Package: `{archive.name}`\n"
        f"- SHA-256: `{digest}`\n"
        f"- Built from: `{commit}`\n\n"
        "Installed disabled. Enablement and the KernelSU soft restart are separate actions.\n"
    )


def build_module(repo: Repo, module: Module) -> BuildResult:
    output = repo.root / "dist" / module.slug
    if output.exists():
        shutil.rmtree(output)
    stage = output / "stage"
    _copy_module_source(module, stage)
    if (module.path / "build.py").is_file():
        _run_custom_build(repo, module, stage)
    _normalize_modes(stage)
    _write_checksums(stage)
    validate_stage(stage, module)
    archive = output / f"gxr-{module.slug}-{module.version}-auto.zip"
    _make_zip(stage, archive)
    digest = sha256_file(archive)
    sidecar = archive.with_suffix(".zip.sha256")
    sidecar.write_text(f"{digest}  {archive.name}\n", encoding="ascii", newline="\n")
    validate_archive(archive, module)
    notes = output / "release-notes.md"
    commit = git_commit(repo.root)
    notes.write_text(_release_notes(module, commit, digest, archive), encoding="utf-8", newline="\n")
    return BuildResult(archive, sidecar, notes, digest)
