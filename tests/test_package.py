from __future__ import annotations

import zipfile

import pytest

from tools.gxrlib.metadata import load_module
from tools.gxrlib.package import BuildError, build_module, validate_archive

from .helpers import make_repo


def test_builds_deterministic_strict_zip(tmp_path) -> None:
    repo = make_repo(tmp_path)
    module = load_module(repo, "demo")
    result = build_module(repo, module)
    assert result.archive.is_file()
    assert result.sidecar.is_file()
    assert result.notes.is_file()
    validate_archive(result.archive, module)
    first = result.archive.read_bytes()
    assert build_module(repo, module).archive.read_bytes() == first
    with zipfile.ZipFile(result.archive) as archive:
        names = set(archive.namelist())
        assert {
            "module.prop",
            "disable",
            "skip_mount",
            "service.sh",
            "action.sh",
            "auto.sh",
            "SHA256SUMS",
        } <= names
        assert archive.read("disable") == b""
        assert archive.read("skip_mount") == b""


def test_rejects_early_boot_file(tmp_path) -> None:
    repo = make_repo(tmp_path)
    (repo.modules_dir / "demo" / "module" / "post-fs-data.sh").write_text(
        "#!/system/bin/sh\n", encoding="utf-8", newline="\n"
    )
    module = load_module(repo, "demo")
    with pytest.raises(BuildError, match="forbidden early-boot"):
        build_module(repo, module)


def test_rejects_crlf_script(tmp_path) -> None:
    repo = make_repo(tmp_path)
    path = repo.modules_dir / "demo" / "module" / "service.sh"
    path.write_bytes(b"#!/system/bin/sh\r\nexit 0\r\n")
    module = load_module(repo, "demo")
    with pytest.raises(BuildError, match="CRLF"):
        build_module(repo, module)


def test_rejects_missing_off_contract(tmp_path) -> None:
    repo = make_repo(tmp_path)
    path = repo.modules_dir / "demo" / "module" / "action.sh"
    path.write_text("#!/system/bin/sh\necho hi\n", encoding="utf-8", newline="\n")
    module = load_module(repo, "demo")
    with pytest.raises(BuildError, match="GXR_UPDATE_STATE=STOCK"):
        build_module(repo, module)
