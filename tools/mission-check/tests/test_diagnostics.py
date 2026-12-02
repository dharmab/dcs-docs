"""Tests for warnings and strict mode."""

from __future__ import annotations

from pathlib import Path

import pytest

from mission_check.cli import run_checks
from tests.builders import (
    GROUP_PATH,
    blue_group,
    make_beacon_mission,
    make_mission,
    make_trigger_mission,
    make_zone,
    run_main,
    write_mission_dir,
)


def test_warning_passes_without_strict(run) -> None:
    code, out = run(make_beacon_mission(frequency=1), strict=False)
    assert code == 0, out
    assert f"  warning: {GROUP_PATH}: TACAN 100X frequency 1 does not match" in out
    assert "No errors, 1 warning found" in out


def test_strict_reports_warnings_as_errors(run) -> None:
    code, out = run(make_beacon_mission(frequency=1))
    assert code == 1
    assert f"  {GROUP_PATH}: TACAN 100X frequency 1 does not match" in out
    assert "1 error found" in out


def test_errors_fail_without_strict(run) -> None:
    mission = make_mission()
    del mission["version"]
    blue_group(mission)["units"][0]["livery_id"] = 5
    code, out = run(mission, strict=False)
    assert code == 1
    assert "1 error, 1 warning found" in out


def test_lenient_field_type_warns(run) -> None:
    mission = make_mission()
    blue_group(mission)["units"][0]["livery_id"] = 5
    code, out = run(mission, strict=False)
    assert code == 0, out
    assert f"warning: {GROUP_PATH}.units[0]: 'livery_id' must be a string" in out


def test_recommended_field_warns(run) -> None:
    mission = make_mission()
    zone = make_zone(1)
    del zone["type"]
    mission["triggers"] = {"zones": [zone]}
    code, out = run(mission, strict=False)
    assert code == 0, out
    assert "warning: mission.triggers.zones[0]: missing field 'type'" in out


def test_missing_dictionary_file_warns(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    mission_dir = write_mission_dir(tmp_path)
    dictionary = Path("l10n", "DEFAULT", "dictionary")
    (mission_dir / dictionary).unlink()
    assert run_checks(mission_dir) == 0
    assert f"warning: {dictionary}: file is missing" in capsys.readouterr().out
    assert run_checks(mission_dir, strict=True) == 1


def test_trigger_field_missing_warns(run) -> None:
    rules = [{"predicate": "c_time_after"}]
    code, out = run(make_trigger_mission(rules, []), strict=False)
    assert code == 0, out
    assert "warning: mission.trigrules[0].rules[0]: c_time_after needs field" in out


def test_main_strict_fails_on_warnings(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    mission = make_mission()
    blue_group(mission)["units"][0]["livery_id"] = 5
    write_mission_dir(tmp_path, mission)
    assert run_main(monkeypatch, "check", str(tmp_path)) == 0
    assert run_main(monkeypatch, "check", "--strict", str(tmp_path)) == 1
