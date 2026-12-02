"""Tests for mission_check.checks.units."""

from __future__ import annotations

from typing import Any

import pytest

from tests.builders import GROUP_PATH, blue_group, make_mission, make_waypoint


def test_missing_group_field(run) -> None:
    mission = make_mission()
    del blue_group(mission)["route"]
    _, out = run(mission)
    assert f"{GROUP_PATH}: missing required group field 'route'" in out


def test_missing_aircraft_group_field(run) -> None:
    mission = make_mission()
    del blue_group(mission)["task"]
    _, out = run(mission)
    assert f"{GROUP_PATH}: missing group field 'task'" in out


def test_aircraft_group_without_uncontrolled_passes(run) -> None:
    mission = make_mission()
    del blue_group(mission)["uncontrolled"]
    code, out = run(mission)
    assert code == 0, out


def test_missing_unit_field(run) -> None:
    mission = make_mission()
    del blue_group(mission)["units"][0]["skill"]
    _, out = run(mission)
    assert f"{GROUP_PATH}.units[0]: missing unit field 'skill'" in out


def make_static_mission(**unit_overrides: Any) -> dict[str, Any]:
    mission = make_mission()
    unit: dict[str, Any] = {
        "unitId": 20,
        "name": "Hangar-1",
        "type": "Hangar A",
        "category": "Fortifications",
        "x": 0,
        "y": 0,
        "heading": 0,
    }
    unit.update(unit_overrides)
    group = {
        "groupId": 20,
        "name": "Hangar",
        "units": [unit],
        "route": {"points": [make_waypoint()]},
        "x": 0,
        "y": 0,
    }
    mission["coalition"]["red"]["country"][0]["static"] = {"group": [group]}
    return mission


def test_static_unit_does_not_need_skill(run) -> None:
    code, out = run(make_static_mission())
    assert code == 0, out


def test_static_unit_still_needs_other_fields(run) -> None:
    mission = make_static_mission()
    del mission["coalition"]["red"]["country"][0]["static"]["group"][0]["units"][0][
        "type"
    ]
    _, out = run(mission)
    assert (
        "coalition.red.country[0].static.group[0].units[0]: "
        "missing required unit field 'type'"
    ) in out
    assert "'skill'" not in out


@pytest.mark.parametrize("skill", ["Average", "Expert"])
def test_static_unit_with_skill(run, skill: str) -> None:
    code, out = run(make_static_mission(skill=skill))
    assert code == 1
    assert (
        "coalition.red.country[0].static.group[0].units[0]: static units have no skill"
    ) in out
    assert "unknown skill" not in out


@pytest.mark.parametrize("category", ["vehicle", "ship"])
def test_non_static_unit_needs_skill(run, category: str) -> None:
    mission = make_static_mission()
    country = mission["coalition"]["red"]["country"][0]
    country[category] = country.pop("static")
    _, out = run(mission)
    assert (
        f"coalition.red.country[0].{category}.group[0].units[0]: "
        "missing unit field 'skill'"
    ) in out


def test_missing_aircraft_unit_field(run) -> None:
    mission = make_mission()
    del blue_group(mission)["units"][0]["payload"]
    _, out = run(mission)
    assert f"{GROUP_PATH}.units[0]: missing required unit field 'payload'" in out


def test_ground_unit_does_not_need_aircraft_fields(run) -> None:
    mission = make_mission()
    unit = {
        "unitId": 10,
        "name": "Tank-1",
        "type": "T-72B",
        "skill": "Average",
        "x": 0,
        "y": 0,
        "heading": 0,
    }
    group = {
        "groupId": 10,
        "name": "Tanks",
        "units": [unit],
        "route": {"points": [make_waypoint()]},
        "x": 0,
        "y": 0,
    }
    mission["coalition"]["red"]["country"][0]["vehicle"] = {"group": [group]}
    code, out = run(mission)
    assert code == 0, out


def test_unknown_skill(run) -> None:
    mission = make_mission()
    blue_group(mission)["units"][0]["skill"] = "Veteran"
    _, out = run(mission)
    assert f"{GROUP_PATH}.units[0]: 'skill' 'Veteran' must be one of" in out


def test_unit_alt_type(run) -> None:
    mission = make_mission()
    blue_group(mission)["units"][0]["alt_type"] = "AGL"
    _, out = run(mission)
    expected = "'alt_type' 'AGL' must be one of 'BARO', 'RADIO'"
    assert f"{GROUP_PATH}.units[0]: {expected}" in out


def test_waypoint_alt_type(run) -> None:
    mission = make_mission()
    blue_group(mission)["route"]["points"][0]["alt_type"] = "baro"
    _, out = run(mission)
    assert f"{GROUP_PATH}.route.points[0]: 'alt_type' 'baro' must be one of" in out


def test_group_field_type(run) -> None:
    mission = make_mission()
    blue_group(mission)["lateActivation"] = 1
    _, out = run(mission)
    assert f"{GROUP_PATH}: 'lateActivation' must be a boolean, got 1" in out


def test_group_modulation(run) -> None:
    mission = make_mission()
    blue_group(mission)["modulation"] = 2
    _, out = run(mission)
    assert f"{GROUP_PATH}: 'modulation' 2 must be one of 0, 1" in out


def test_unit_field_type(run) -> None:
    mission = make_mission()
    blue_group(mission)["units"][0]["heading"] = "north"
    _, out = run(mission)
    assert f"{GROUP_PATH}.units[0]: 'heading' must be a number" in out


def test_pylon_needs_clsid(run) -> None:
    mission = make_mission()
    blue_group(mission)["units"][0]["payload"]["pylons"] = {3: {"settings": {}}}
    _, out = run(mission)
    assert (
        f"{GROUP_PATH}.units[0].payload.pylons[3]: missing required field 'CLSID'"
    ) in out


def test_waypoint_needs_coordinates(run) -> None:
    mission = make_mission()
    del blue_group(mission)["route"]["points"][0]["x"]
    _, out = run(mission)
    assert f"{GROUP_PATH}.route.points[0]: missing required field 'x'" in out


def test_route_needs_locked_eta(run) -> None:
    mission = make_mission()
    blue_group(mission)["route"]["points"][0]["ETA_locked"] = False
    _, out = run(mission)
    assert f"{GROUP_PATH}.route: needs at least one waypoint with ETA_locked" in out


def test_static_route_has_one_point(run) -> None:
    mission = make_static_mission()
    group = mission["coalition"]["red"]["country"][0]["static"]["group"][0]
    group["route"]["points"].append(make_waypoint())
    _, out = run(mission)
    assert "static.group[0].route: a static group's route has one point" in out


def test_linked_static_needs_link_unit(run) -> None:
    mission = make_static_mission()
    group = mission["coalition"]["red"]["country"][0]["static"]["group"][0]
    group["linkOffset"] = True
    _, out = run(mission)
    assert "linkOffset group needs route.points[1].linkUnit" in out


def test_linked_static_unknown_unit(run) -> None:
    mission = make_static_mission()
    group = mission["coalition"]["red"]["country"][0]["static"]["group"][0]
    group["linkOffset"] = True
    group["route"]["points"][0]["linkUnit"] = 999
    _, out = run(mission)
    assert "linkUnit 999 is not a unit in the mission" in out


def test_nav_property_value(run) -> None:
    mission = make_mission()
    blue_group(mission)["route"]["points"][0]["properties"] = {"scale": 7}
    _, out = run(mission)
    assert "route.points[0].properties: 'scale' 7 must be one of" in out


def test_waypoint_task_must_be_combo_task(run) -> None:
    mission = make_mission()
    blue_group(mission)["route"]["points"][0]["task"] = {"id": "Orbit", "params": {}}
    _, out = run(mission)
    assert "route.points[0].task: id 'Orbit' must be ComboTask" in out


def test_task_entry_number_matches_position(run) -> None:
    mission = make_mission()
    blue_group(mission)["route"]["points"][0]["task"] = {
        "id": "ComboTask",
        "params": {"tasks": [{"number": 2, "id": "Orbit", "params": {}}]},
    }
    _, out = run(mission)
    assert "task.params.tasks[1]: 'number' 2 must equal its position" in out


def test_wrapped_action_needs_action(run) -> None:
    mission = make_mission()
    blue_group(mission)["tasks"] = [{"number": 1, "id": "WrappedAction"}]
    _, out = run(mission)
    assert f"{GROUP_PATH}.tasks[1]: WrappedAction needs a 'params.action' table" in out
