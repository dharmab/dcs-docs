"""Tests for mission_check.checks.files."""

from __future__ import annotations

from pathlib import Path

import pytest

from mission_check.cli import run_checks
from tests.builders import write_mission_dir


def test_missing_file(tmp_path: Path, capsys: pytest.CaptureFixture[str]) -> None:
    mission_dir = write_mission_dir(tmp_path)
    (mission_dir / "warehouses").unlink()
    assert run_checks(mission_dir) == 1
    assert "warehouses: required file is missing" in capsys.readouterr().out


@pytest.mark.parametrize("name", ["options", "theatre"])
def test_optional_file_may_be_missing(
    tmp_path: Path, capsys: pytest.CaptureFixture[str], name: str
) -> None:
    mission_dir = write_mission_dir(tmp_path)
    (mission_dir / name).unlink()
    assert run_checks(mission_dir) == 0, capsys.readouterr().out


@pytest.mark.parametrize(
    "text", ["options = { [ }", 'options = { ["a"] = 1 ["b"] = 2 }']
)
def test_unparseable_lua(
    tmp_path: Path, capsys: pytest.CaptureFixture[str], text: str
) -> None:
    mission_dir = write_mission_dir(tmp_path)
    (mission_dir / "options").write_text(text, encoding="utf-8")
    assert run_checks(mission_dir) == 1
    assert "options: failed to parse Lua" in capsys.readouterr().out
