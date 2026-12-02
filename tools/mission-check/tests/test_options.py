"""Tests for mission_check.checks.options."""

from __future__ import annotations

from pathlib import Path

import pytest

from mission_check.cli import run_checks
from tests.builders import make_mission, write_lua, write_mission_dir


def test_options_file_field_type(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    mission_dir = write_mission_dir(tmp_path)
    write_lua(mission_dir / "options", "options", {"playerName": 5})
    assert run_checks(mission_dir) == 1
    assert "options: 'playerName' must be a string" in capsys.readouterr().out


def test_failure_id_matches_key(run) -> None:
    mission = make_mission()
    mission["failures"] = {"hydro": {"id": "l_engine", "enable": False, "prob": 100}}
    _, out = run(mission)
    assert "mission.failures[hydro]: id 'l_engine' must equal its key" in out


def test_options_view_value(run) -> None:
    mission = make_mission()
    mission["forcedOptions"]["optionsView"] = "optview_enemies"
    _, out = run(mission)
    assert "mission.forcedOptions: 'optionsView' 'optview_enemies' must be one" in out


def test_ground_control_roles(run) -> None:
    mission = make_mission()
    mission["groundControl"]["roles"] = {
        "commander": {},
        "observer": {"blue": 0, "red": 0},
    }
    _, out = run(mission)
    assert "mission.groundControl.roles: unknown role 'commander'" in out
    assert "roles.observer: missing field 'neutrals'" in out


def test_picture_file_name_needs_resource_key(run) -> None:
    mission = make_mission()
    mission["pictureFileNameB"] = ["briefing.png"]
    _, out = run(mission)
    assert "mission.pictureFileNameB[0]: 'briefing.png' must be a mapResource" in out


def test_required_modules_value_repeats_key(run) -> None:
    mission = make_mission()
    mission["requiredModules"] = {"F-14B": "F-14A"}
    _, out = run(mission)
    assert "value 'F-14A' must repeat the key" in out
