from __future__ import annotations

import json

from tools.gxrlib import catalogue

from .helpers import make_repo


def test_empty_catalogues_and_readme(tmp_path) -> None:
    repo = make_repo(tmp_path, with_module=False)
    catalogue.write(repo)
    stable = json.loads((repo.root / "modules.json").read_text(encoding="utf-8", newline="\n"))
    experimental = json.loads((repo.root / "modules-experimental.json").read_text(encoding="utf-8", newline="\n"))
    assert stable["modules"] == []
    assert experimental["modules"] == []
    assert catalogue.check(repo) == []
    assert "No modules published yet." in (repo.root / "README.md").read_text(encoding="utf-8", newline="\n")


def test_published_feed_enters_stable_catalogue(tmp_path) -> None:
    repo = make_repo(tmp_path)
    feed = {
        "version": "0.1.0",
        "versionCode": 1,
        "zipUrl": repo.release_url("demo/v0.1.0", "gxr-demo-0.1.0-auto.zip"),
        "changelog": repo.changelog_url("demo"),
        "sha256": "a" * 64,
    }
    (repo.updates_dir / "demo.json").write_text(json.dumps(feed), encoding="utf-8", newline="\n")
    catalogue.write(repo)
    stable = json.loads((repo.root / "modules.json").read_text(encoding="utf-8", newline="\n"))
    assert stable["modules"] == [
        {
            "id": "gxr_demo",
            "name": "Demo Module",
            "description": "Demo module for tests.",
            "updateJson": repo.update_json_url("demo"),
        }
    ]
    readme = (repo.root / "README.md").read_text(encoding="utf-8", newline="\n")
    assert "| [Demo Module](modules/demo/README.md) | stable | 0.1.0 |" in readme
    assert catalogue.check(repo) == []


def test_experimental_channel_is_separate(tmp_path) -> None:
    repo = make_repo(tmp_path)
    meta = repo.modules_dir / "demo" / "catalogue.json"
    meta.write_text(json.dumps({"channel": "experimental"}), encoding="utf-8", newline="\n")
    feed = {
        "version": "0.1.0",
        "versionCode": 1,
        "zipUrl": repo.release_url("demo/v0.1.0", "gxr-demo-0.1.0-auto.zip"),
        "changelog": repo.changelog_url("demo"),
        "sha256": "b" * 64,
    }
    (repo.updates_dir / "demo.json").write_text(json.dumps(feed), encoding="utf-8", newline="\n")
    catalogue.write(repo)
    assert json.loads((repo.root / "modules.json").read_text(encoding="utf-8", newline="\n"))["modules"] == []
    experimental = json.loads((repo.root / "modules-experimental.json").read_text(encoding="utf-8", newline="\n"))
    assert [entry["id"] for entry in experimental["modules"]] == ["gxr_demo"]
