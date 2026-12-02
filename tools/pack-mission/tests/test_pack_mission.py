"""Tests for pack_mission."""

from __future__ import annotations

import sys
import zipfile
from pathlib import Path

import pytest
from mission_check.cli import run_checks

import pack_mission as pm

MINIMAL_MISSION = Path(__file__).parent / "minimal-mission"


def make_src(root: Path) -> Path:
    src = root / "src"
    (src / "l10n" / "DEFAULT").mkdir(parents=True)
    (src / "mission").write_text("mission = {}")
    (src / "theatre").write_text("Caucasus")
    (src / "l10n" / "DEFAULT" / "Main.lua").write_text("-- main")
    (src / ".DS_Store").write_text("")
    return src


def run_main(monkeypatch: pytest.MonkeyPatch, *args: str) -> int:
    monkeypatch.setattr(sys, "argv", ["pack-mission", *args])
    return pm.main()


def test_packs_all_files_with_relative_paths(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    src = make_src(tmp_path)
    output = tmp_path / "Test.miz"
    assert run_main(monkeypatch, str(src), str(output)) == 0
    with zipfile.ZipFile(output) as miz:
        names = miz.namelist()
        assert miz.read("l10n/DEFAULT/Main.lua") == b"-- main"
    assert names == ["l10n/DEFAULT/Main.lua", "mission", "theatre"]


def test_rejects_directory_without_mission(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    output = tmp_path / "Test.miz"
    assert run_main(monkeypatch, str(tmp_path), str(output)) == 2
    assert not output.exists()


def test_rejects_output_without_miz_suffix(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    src = make_src(tmp_path)
    output = tmp_path / "Test.zip"
    assert run_main(monkeypatch, str(src), str(output)) == 2
    assert not output.exists()


def test_packed_minimal_mission_passes_mission_check(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    output = tmp_path / "Minimal.miz"
    assert run_main(monkeypatch, str(MINIMAL_MISSION), str(output)) == 0
    extracted = tmp_path / "extracted"
    with zipfile.ZipFile(output) as miz:
        miz.extractall(extracted)
    assert run_checks(extracted) == 0
