"""Tests for mission_check.checks.dyn_spawn."""

from __future__ import annotations

from typing import Any

from tests.builders import (
    add_carrier,
    blue_group,
    make_mission,
    make_warehouses,
    make_waypoint,
)


def make_template_mission(**group_overrides: Any) -> dict[str, Any]:
    mission = make_mission()
    group = blue_group(mission)
    group["dynSpawnTemplate"] = True
    group["lateActivation"] = True
    group.update(group_overrides)
    return mission


def make_stocked_warehouses(**stock: Any) -> dict[str, Any]:
    warehouses = make_warehouses()
    entry: dict[str, Any] = {"initialAmount": 0, "wsType": [1, 1, 1, 3]}
    entry.update(stock)
    warehouses["airports"][15]["aircrafts"] = {"planes": {"F-16C_50": entry}}
    return warehouses


def test_valid_template_passes(run) -> None:
    code, out = run(make_template_mission(), make_stocked_warehouses(linkDynTempl=1))
    assert code == 0, out


def test_template_at_airport_one_passes(run) -> None:
    mission = make_template_mission()
    blue_group(mission)["route"]["points"][0]["airdromeId"] = 1
    warehouses = {"airports": {1: {"coalition": "BLUE", "dynamicSpawn": True}}}
    code, out = run(mission, warehouses)
    assert code == 0, out


def test_template_requires_late_activation(run) -> None:
    _, out = run(make_template_mission(lateActivation=False))
    assert "dynSpawnTemplate group must have lateActivation = true" in out


def test_template_requires_client_skill(run) -> None:
    mission = make_template_mission()
    blue_group(mission)["units"][0]["skill"] = "High"
    _, out = run(mission)
    assert "dynSpawnTemplate unit must have skill = 'Client', got 'High'" in out


def test_template_airport_missing_from_warehouses(run) -> None:
    mission = make_template_mission()
    blue_group(mission)["route"]["points"][0]["airdromeId"] = 99
    _, out = run(mission)
    assert "first waypoint airdromeId 99 not found in warehouses" in out


def test_template_airport_requires_dynamic_spawn(run) -> None:
    warehouses = make_warehouses()
    warehouses["airports"][15]["dynamicSpawn"] = False
    _, out = run(make_template_mission(), warehouses)
    assert "warehouse airport 15 must have dynamicSpawn = true" in out


def test_template_airport_coalition_mismatch(run) -> None:
    warehouses = make_warehouses()
    warehouses["airports"][15]["coalition"] = "RED"
    _, out = run(make_template_mission(), warehouses)
    assert "warehouse airport 15 coalition 'RED' does not match group" in out


def test_template_on_ship_passes(run) -> None:
    mission = make_template_mission()
    add_carrier(mission)
    blue_group(mission)["route"]["points"] = [
        make_waypoint(linkUnit=100, helipadId=100)
    ]
    warehouses = make_warehouses()
    warehouses["warehouses"] = {100: {"coalition": "BLUE", "dynamicSpawn": True}}
    code, out = run(mission, warehouses)
    assert code == 0, out


def test_template_on_farp_passes(run) -> None:
    mission = make_template_mission()
    farp = {
        "unitId": 100,
        "name": "FARP",
        "type": "FARP",
        "category": "Heliports",
        "x": 0,
        "y": 0,
        "heading": 0,
    }
    mission["coalition"]["blue"]["country"][0]["static"] = {
        "group": [
            {
                "groupId": 100,
                "name": "FARP",
                "units": [farp],
                "route": {"points": [make_waypoint()]},
                "x": 0,
                "y": 0,
            }
        ]
    }
    blue_group(mission)["route"]["points"] = [
        make_waypoint(linkUnit=100, helipadId=100)
    ]
    warehouses = make_warehouses()
    warehouses["warehouses"] = {100: {"coalition": "BLUE", "dynamicSpawn": True}}
    code, out = run(mission, warehouses)
    assert code == 0, out


def test_template_helipad_mismatch(run) -> None:
    mission = make_template_mission()
    add_carrier(mission)
    blue_group(mission)["route"]["points"] = [
        make_waypoint(linkUnit=100, helipadId=101)
    ]
    warehouses = make_warehouses()
    warehouses["warehouses"] = {100: {"coalition": "BLUE", "dynamicSpawn": True}}
    _, out = run(mission, warehouses)
    assert "helipadId 101 does not match linkUnit 100" in out


def test_template_link_unit_not_a_ship(run) -> None:
    mission = make_template_mission()
    blue_group(mission)["route"]["points"] = [make_waypoint(linkUnit=100)]
    _, out = run(mission)
    assert "linkUnit 100 is not a ship or FARP unit in the mission" in out
    assert "linkUnit 100 has no entry in warehouses.warehouses" in out


def test_stock_requires_ws_type(run) -> None:
    warehouses = make_stocked_warehouses()
    del warehouses["airports"][15]["aircrafts"]["planes"]["F-16C_50"]["wsType"]
    _, out = run(warehouses=warehouses)
    assert "aircraft stock entry needs wsType" in out


def test_stock_rejects_short_ws_type(run) -> None:
    _, out = run(warehouses=make_stocked_warehouses(wsType=[1, 1, 1]))
    assert "aircraft stock entry needs wsType" in out


def test_link_dyn_templ_unknown_group(run) -> None:
    _, out = run(warehouses=make_stocked_warehouses(linkDynTempl=42))
    assert "linkDynTempl 42 is not a dynSpawnTemplate groupId" in out


def test_link_dyn_templ_type_mismatch(run) -> None:
    mission = make_template_mission()
    blue_group(mission)["units"][0]["type"] = "FA-18C_hornet"
    _, out = run(mission, make_stocked_warehouses(linkDynTempl=1))
    assert "linkDynTempl 1 template is type 'FA-18C_hornet', expected 'F-16C_50'" in out
