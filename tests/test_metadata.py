from __future__ import annotations

from tools.gxrlib.metadata import load_module, validate_module

from .helpers import make_repo


def test_module_metadata_and_canonical_url(tmp_path) -> None:
    repo = make_repo(tmp_path)
    module = load_module(repo, "demo")
    assert module.id == "gxr_demo"
    assert module.version == "0.1.0"
    assert module.version_code == 1
    assert module.update_json == repo.update_json_url("demo")
    assert validate_module(repo, module) == []


def test_bad_identity_is_rejected(tmp_path) -> None:
    repo = make_repo(tmp_path)
    prop = repo.modules_dir / "demo" / "module" / "module.prop"
    text = prop.read_text(encoding="utf-8").replace("id=gxr_demo", "id=gxr_wrong")
    prop.write_text(text, encoding="utf-8", newline="\n")
    module = load_module(repo, "demo")
    errors = validate_module(repo, module)
    assert any("id must be" in error for error in errors)


def test_bad_update_url_is_rejected(tmp_path) -> None:
    repo = make_repo(tmp_path)
    prop = repo.modules_dir / "demo" / "module" / "module.prop"
    text = prop.read_text(encoding="utf-8").replace("/main/updates/demo.json", "/main/updates/other.json")
    prop.write_text(text, encoding="utf-8", newline="\n")
    module = load_module(repo, "demo")
    errors = validate_module(repo, module)
    assert any("updateJson must be" in error for error in errors)
