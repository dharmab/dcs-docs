"""Tests for the command line and whole-mission runs."""

from __future__ import annotations

import zipfile
from pathlib import Path

import pytest

from mission_check.cli import run_checks
from tests.builders import make_mission, run_main, write_mission_dir


def test_valid_mission_passes(run) -> None:
    code, out = run()
    assert code == 0
    assert "No errors found" in out


def test_repo_missions_pass(capsys: pytest.CaptureFixture[str]) -> None:
    missions_root = Path(__file__).resolve().parents[3] / "missions"
    mission_dirs = sorted(missions_root.glob("*/src"))
    if not mission_dirs:
        pytest.skip("no missions in repository")
    for mission_dir in mission_dirs:
        code = run_checks(mission_dir, strict=True)
        assert code == 0, f"{mission_dir}: {capsys.readouterr().out}"


def test_error_count_is_reported(run) -> None:
    mission = make_mission()
    del mission["version"]
    del mission["weather"]
    code, out = run(mission)
    assert code == 1
    assert "2 errors found" in out


def test_main_checks_directory(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    write_mission_dir(tmp_path)
    assert run_main(monkeypatch, "check", str(tmp_path)) == 0


def test_main_checks_miz(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    src = write_mission_dir(tmp_path / "src")
    miz = tmp_path / "test.miz"
    with zipfile.ZipFile(miz, "w") as zf:
        for path in src.rglob("*"):
            if path.is_file():
                zf.write(path, path.relative_to(src))
    assert run_main(monkeypatch, "check", str(miz)) == 0


def test_main_reports_failures(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    write_mission_dir(tmp_path, theatre="Syria")
    assert run_main(monkeypatch, "check", str(tmp_path)) == 1


def test_main_missing_path(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    assert run_main(monkeypatch, "check", str(tmp_path / "nope")) == 2


def test_main_rejects_other_files(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    other = tmp_path / "mission.txt"
    other.write_text("", encoding="utf-8")
    assert run_main(monkeypatch, "check", str(other)) == 2


def test_main_without_command(monkeypatch: pytest.MonkeyPatch) -> None:
    assert run_main(monkeypatch) == 2
