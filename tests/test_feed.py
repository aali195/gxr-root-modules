from __future__ import annotations

import json

import pytest

from tools.gxrlib.feed import FeedError, check_feed, load_feed, publish
from tools.gxrlib.metadata import load_module
from tools.gxrlib.package import build_module

from .helpers import make_repo


def test_publish_writes_feed_and_is_idempotent(tmp_path) -> None:
    repo = make_repo(tmp_path)
    module = load_module(repo, "demo")
    result = build_module(repo, module)
    feed, changed = publish(repo, module, "demo/v0.1.0", result.archive)
    assert changed is True
    assert feed["version"] == "0.1.0"
    assert feed["versionCode"] == 1
    assert feed["zipUrl"].endswith("/demo/v0.1.0/gxr-demo-0.1.0-auto.zip")
    assert load_feed(repo, module) == feed
    assert check_feed(repo, module) == []
    again, changed = publish(repo, module, "demo/v0.1.0", result.archive)
    assert changed is False
    assert again["sha256"] == feed["sha256"]


def test_refuses_wrong_tag(tmp_path) -> None:
    repo = make_repo(tmp_path)
    module = load_module(repo, "demo")
    result = build_module(repo, module)
    with pytest.raises(FeedError, match="tag must be"):
        publish(repo, module, "demo/v9.9.9", result.archive)


def test_refuses_downgrade(tmp_path) -> None:
    repo = make_repo(tmp_path)
    module = load_module(repo, "demo")
    (repo.updates_dir / "demo.json").write_text(
        json.dumps(
            {
                "version": "0.2.0",
                "versionCode": 2,
                "zipUrl": repo.release_url("demo/v0.2.0", "gxr-demo-0.2.0-auto.zip"),
                "changelog": repo.changelog_url("demo"),
                "sha256": "c" * 64,
            }
        ),
        encoding="utf-8",
        newline="\n",
    )
    result = build_module(repo, module)
    with pytest.raises(FeedError, match="downgrade"):
        publish(repo, module, "demo/v0.1.0", result.archive)
