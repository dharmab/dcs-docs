"""Builders for test missions shared by the test files."""

from __future__ import annotations

import sys
from pathlib import Path
from typing import Any

import pytest

from mission_check.cli import main
from mission_check.lua_edit import format_lua_assignment


def make_aircraft_unit(unit_id: int, name: str, **overrides: Any) -> dict[str, Any]:
    unit: dict[str, Any] = {
        "unitId": unit_id,
        "name": name,
        "type": "F-16C_50",
        "skill": "Client",
        "x": 0,
        "y": 0,
        "heading": 0,
        "alt": 100,
        "alt_type": "BARO",
        "speed": 0,
        "psi": 0,
        "payload": {"fuel": 3249},
    }
    unit.update(overrides)
    return unit


def make_waypoint(**fields: Any) -> dict[str, Any]:
    waypoint: dict[str, Any] = {"x": 0, "y": 0, "ETA_locked": True}
    waypoint.update(fields)
    return waypoint


def make_aircraft_group(
    group_id: int, name: str, units: list[dict[str, Any]], **overrides: Any
) -> dict[str, Any]:
    group: dict[str, Any] = {
        "groupId": group_id,
        "name": name,
        "units": units,
        "route": {"points": [make_waypoint(airdromeId=15)]},
        "x": 0,
        "y": 0,
        "task": "CAP",
        "uncontrolled": False,
    }
    group.update(overrides)
    return group


def make_mission() -> dict[Any, Any]:
    group = make_aircraft_group(1, "Viper", [make_aircraft_unit(1, "Viper-1")])
    return {
        "theatre": "Caucasus",
        "version": 23,
        "currentKey": 0,
        "maxDictId": 0,
        "start_time": 28800,
        "date": {"Year": 2026, "Month": 6, "Day": 1},
        "sortie": "DictKey_sortie",
        "descriptionText": "DictKey_descriptionText",
        "descriptionBlueTask": "DictKey_descriptionBlueTask",
        "descriptionRedTask": "DictKey_descriptionRedTask",
        "descriptionNeutralsTask": "DictKey_descriptionNeutralsTask",
        "map": {"centerX": 0, "centerY": 0, "zoom": 1},
        "coalitions": {"blue": [2], "red": [0], "neutrals": [70]},
        "weather": {"atmosphere_type": 0},
        "forcedOptions": {"labels": 0},
        "groundControl": {"isPilotControlVehicles": False},
        "goals": {},
        "result": {
            "total": 0,
            **{
                side: {"conditions": {}, "actions": {}, "func": {}}
                for side in ("offline", "blue", "red")
            },
        },
        "trig": {"funcStartup": {}},
        "coalition": {
            "blue": {"country": [{"id": 2, "plane": {"group": [group]}}]},
            "red": {"country": [{"id": 0}]},
            "neutrals": {"country": [{"id": 70}]},
        },
    }


def make_warehouses() -> dict[str, Any]:
    return {
        "airports": {
            15: {"coalition": "BLUE", "dynamicSpawn": True},
            16: {"coalition": "RED", "dynamicSpawn": False},
        },
        "warehouses": {},
    }


def make_dictionary() -> dict[str, str]:
    keys = [
        "sortie",
        "descriptionText",
        "descriptionBlueTask",
        "descriptionRedTask",
        "descriptionNeutralsTask",
    ]
    return {f"DictKey_{key}": "" for key in keys}


def write_lua(path: Path, name: str, data: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(format_lua_assignment(name, data), encoding="utf-8")


def write_mission_dir(
    root: Path,
    mission: dict[str, Any] | None = None,
    warehouses: dict[str, Any] | None = None,
    theatre: str = "Caucasus",
) -> Path:
    write_lua(root / "mission", "mission", mission or make_mission())
    write_lua(root / "warehouses", "warehouses", warehouses or make_warehouses())
    write_lua(root / "options", "options", {"difficulty": {}})
    (root / "theatre").write_text(theatre, encoding="utf-8")
    l10n = root / "l10n" / "DEFAULT"
    write_lua(l10n / "dictionary", "dictionary", make_dictionary())
    write_lua(l10n / "mapResource", "mapResource", {"ResKey_Script": "Script.lua"})
    (l10n / "Script.lua").write_text("", encoding="utf-8")
    return root


def blue_group(mission: dict[str, Any]) -> dict[str, Any]:
    return mission["coalition"]["blue"]["country"][0]["plane"]["group"][0]


GROUP_PATH = "coalition.blue.country[0].plane.group[0]"


def add_carrier(mission: dict[str, Any], unit_id: int = 100) -> None:
    unit = {
        "unitId": unit_id,
        "name": "Carrier",
        "type": "CVN_71",
        "skill": "Average",
        "x": 0,
        "y": 0,
        "heading": 0,
    }
    group = {
        "groupId": 100,
        "name": "CSG",
        "units": [unit],
        "route": {"points": [make_waypoint()]},
        "x": 0,
        "y": 0,
    }
    mission["coalition"]["blue"]["country"][0]["ship"] = {"group": [group]}


def make_beacon_mission(**params: Any) -> dict[str, Any]:
    beacon: dict[str, Any] = {
        "type": 4,
        "system": 4,
        "channel": 100,
        "modeChannel": "X",
        "AA": False,
        "frequency": 1187000000,
    }
    beacon.update(params)
    task = {
        "id": "ComboTask",
        "params": {
            "tasks": [
                {
                    "id": "WrappedAction",
                    "params": {"action": {"id": "ActivateBeacon", "params": beacon}},
                }
            ]
        },
    }
    mission = make_mission()
    blue_group(mission)["route"]["points"][0]["task"] = task
    return mission


def make_drawings_mission(layer_names: list[str] | None) -> dict[str, Any]:
    mission = make_mission()
    drawings: dict[str, Any] = {"options": {"hiddenOnF10Map": {}}}
    if layer_names is not None:
        drawings["layers"] = [
            {"visible": True, "name": name, "objects": []} for name in layer_names
        ]
    mission["drawings"] = drawings
    return mission


def make_drawing_object(**overrides: Any) -> dict[str, Any]:
    obj: dict[str, Any] = {
        "primitiveType": "Polygon",
        "polygonMode": "circle",
        "name": "Circle-1",
        "colorString": "0xff0000ff",
        "fillColorString": "0xff000080",
        "mapX": 0,
        "mapY": 0,
        "visible": True,
        "layerName": "Red",
        "style": "solid",
        "thickness": 8,
        "radius": 1000,
    }
    obj.update(overrides)
    return obj


def make_zone(zone_id: int, **overrides: Any) -> dict[str, Any]:
    zone: dict[str, Any] = {
        "zoneId": zone_id,
        "name": f"Zone {zone_id}",
        "type": 0,
        "x": 0,
        "y": 0,
        "radius": 1000,
    }
    zone.update(overrides)
    return zone


def make_trigger_mission(
    rules: list[dict[str, Any]], actions: list[dict[str, Any]]
) -> dict[str, Any]:
    mission = make_mission()
    mission["triggers"] = {"zones": [make_zone(1)]}
    mission["trigrules"] = [
        {
            "predicate": "triggerOnce",
            "eventlist": "",
            "comment": "Trigger",
            "rules": rules,
            "actions": actions,
        }
    ]
    mission["trig"] = {
        "conditions": ["return(true)"],
        "actions": ["a_set_flag(1); mission.trig.func[1]=nil;"],
        "func": ["if mission.trig.conditions[1]() then mission.trig.actions[1]() end"],
        "funcStartup": [],
        "events": {},
        "flag": [True],
    }
    return mission


def run_main(monkeypatch: pytest.MonkeyPatch, *args: str) -> int:
    monkeypatch.setattr(sys, "argv", ["check-mission", *args])
    return main()
