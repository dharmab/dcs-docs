"""Tests for mission_check.checks.mission."""

from __future__ import annotations

import pytest

from tests.builders import make_mission


def test_missing_mission_key(run) -> None:
    mission = make_mission()
    del mission["weather"]
    code, out = run(mission)
    assert code == 1
    assert "mission: missing required key 'weather'" in out


@pytest.mark.parametrize(
    "key",
    ["date", "forcedOptions", "groundControl", "map", "maxDictId", "sortie", "theatre"],
)
def test_optional_mission_key_may_be_missing(run, key: str) -> None:
    mission = make_mission()
    del mission[key]
    code, out = run(mission)
    assert code == 0, out


def test_missing_date_key(run) -> None:
    mission = make_mission()
    del mission["date"]["Day"]
    _, out = run(mission)
    assert "mission.date: missing required key 'Day'" in out


def test_missing_coalitions_key(run) -> None:
    mission = make_mission()
    del mission["coalitions"]["red"]
    _, out = run(mission)
    assert "mission.coalitions: missing required key 'red'" in out


def test_mission_without_neutrals_passes(run) -> None:
    mission = make_mission()
    del mission["descriptionNeutralsTask"]
    del mission["coalitions"]["neutrals"]
    code, out = run(mission)
    assert code == 0, out


def test_unassigned_country_is_neutral(run) -> None:
    mission = make_mission()
    mission["coalition"]["neutrals"]["country"].append({"id": 71})
    code, out = run(mission)
    assert code == 0, out


def test_red_country_placed_under_neutrals(run) -> None:
    mission = make_mission()
    mission["coalition"]["neutrals"]["country"].append({"id": 0})
    _, out = run(mission)
    assert (
        "coalition.neutrals.country[1]: country 0 is not in mission.coalitions.neutrals"
    ) in out


def test_missing_coalition_side(run) -> None:
    mission = make_mission()
    del mission["coalition"]["red"]
    _, out = run(mission)
    assert "mission.coalition.red: missing or not a table" in out


def test_coalition_side_without_country(run) -> None:
    mission = make_mission()
    mission["coalition"]["red"] = {"name": "red"}
    _, out = run(mission)
    assert "mission.coalition.red: missing 'country' table" in out


def test_theatre_mismatch(run) -> None:
    code, out = run(theatre="Syria")
    assert code == 1
    assert "does not match theatre file 'Syria'" in out


@pytest.mark.parametrize("key", ["goals", "result", "trig"])
def test_missing_load_critical_key(run, key: str) -> None:
    mission = make_mission()
    del mission[key]
    _, out = run(mission)
    assert f"mission: missing required key '{key}'" in out


def test_top_level_type(run) -> None:
    mission = make_mission()
    mission["version"] = "23"
    _, out = run(mission)
    assert "mission: 'version' must be a number, got '23'" in out


def test_date_month_out_of_range(run) -> None:
    mission = make_mission()
    mission["date"]["Month"] = 13
    _, out = run(mission)
    assert "mission.date: 'Month' 13 must be 1 to 12" in out


def test_coalitions_country_id_type(run) -> None:
    mission = make_mission()
    mission["coalitions"]["blue"] = ["USA"]
    _, out = run(mission)
    assert "mission.coalitions.blue: '[0]' must be an integer" in out


def test_category_table_has_only_group(run) -> None:
    mission = make_mission()
    mission["coalition"]["blue"]["country"][0]["plane"]["extra"] = 1
    _, out = run(mission)
    assert "coalition.blue.country[0].plane: unknown key 'extra'" in out


def test_bullseye_needs_coordinates(run) -> None:
    mission = make_mission()
    mission["coalition"]["blue"]["bullseye"] = {"x": 0}
    _, out = run(mission)
    assert "mission.coalition.blue.bullseye: missing required field 'y'" in out
