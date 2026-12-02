"""Tests for mission_check.checks.warehouses."""

from __future__ import annotations

from typing import Any

from mission_check.checks.warehouses import normalize_warehouses
from tests.builders import add_carrier, blue_group, make_mission, make_warehouses


def test_warehouse_unknown_field_with_suggestion(run) -> None:
    warehouses = make_warehouses()
    warehouses["airports"][16]["dynamicSpwn"] = True
    code, out = run(warehouses=warehouses)
    assert code == 1
    assert (
        "warehouses.airports[16]: unknown field 'dynamicSpwn' "
        "(did you mean 'dynamicSpawn'?)"
    ) in out


def test_warehouse_voip_field_passes(run) -> None:
    warehouses = make_warehouses()
    warehouses["airports"][16]["voip"] = False
    warehouses["warehouses"] = {500: {"coalition": "BLUE", "voip": False}}
    mission = make_mission()
    add_carrier(mission, unit_id=500)
    code, out = run(mission, warehouses)
    assert code == 0, out


def test_warehouse_missing_coalition(run) -> None:
    warehouses = make_warehouses()
    del warehouses["airports"][16]["coalition"]
    _, out = run(warehouses=warehouses)
    assert "warehouses.airports[16]: missing required field 'coalition'" in out


def test_warehouse_missing_airports(run) -> None:
    code, out = run(warehouses={"warehouses": {}})
    assert code == 1
    assert "warehouses: missing or invalid 'airports' table" in out


def test_unit_warehouse_unknown_field(run) -> None:
    warehouses = make_warehouses()
    warehouses["warehouses"] = {500: {"coalition": "BLUE", "bogus": 1}}
    _, out = run(warehouses=warehouses)
    assert "warehouses.warehouses[500]: unknown field 'bogus'" in out


def test_warehouse_unknown_aircrafts_category(run) -> None:
    warehouses = make_warehouses()
    warehouses["airports"][16]["aircrafts"] = {"plane": {}}
    _, out = run(warehouses=warehouses)
    assert (
        "warehouses.airports[16].aircrafts: unknown aircrafts category 'plane' "
        "(did you mean 'planes'?)"
    ) in out


def test_warehouse_unknown_stock_field(run) -> None:
    warehouses = make_warehouses()
    warehouses["airports"][16]["aircrafts"] = {
        "planes": {"Su-27": {"initialAmount": 4, "wsType": [1, 1, 1, 3], "amount": 4}}
    }
    _, out = run(warehouses=warehouses)
    assert "warehouses.airports[16].aircrafts.planes[Su-27]: unknown field" in out
    assert "'amount'" in out


def test_warehouse_airports_starting_at_one(run) -> None:
    mission = make_mission()
    blue_group(mission)["route"]["points"][0]["airdromeId"] = 1
    warehouses = {"airports": {1: {"coalition": "BLUE", "dynamicSpawn": True}}}
    code, out = run(mission, warehouses)
    assert code == 0, out


def test_warehouse_airports_sequence_keeps_ids(run) -> None:
    mission = make_mission()
    blue_group(mission)["route"]["points"][0]["airdromeId"] = 3
    airports: dict[int, dict[str, Any]] = {i: {"coalition": "BLUE"} for i in (1, 2, 3)}
    airports[2]["bogus"] = 1
    code, out = run(mission, {"airports": airports})
    assert code == 1
    assert "warehouses.airports[2]: unknown field 'bogus'" in out
    assert "not found in warehouse airports" not in out


def test_warehouse_airport_not_in_sequence(run) -> None:
    mission = make_mission()
    blue_group(mission)["route"]["points"][0]["airdromeId"] = 4
    airports = {i: {"coalition": "BLUE"} for i in (1, 2, 3)}
    _, out = run(mission, {"airports": airports})
    assert "airdromeId 4 not found in warehouse airports" in out


def test_unit_warehouses_starting_at_one(run) -> None:
    warehouses = make_warehouses()
    warehouses["warehouses"] = {1: {"coalition": "BLUE"}, 2: {"bogus": 1}}
    _, out = run(warehouses=warehouses)
    assert "warehouses.warehouses[2]: unknown field 'bogus'" in out
    assert "warehouses.warehouses[2]: missing required field 'coalition'" in out


def test_normalize_warehouses() -> None:
    warehouses: dict[Any, Any] = {
        "airports": [{"a": 1}, {"b": 2}],
        "warehouses": {},
    }
    normalize_warehouses(warehouses)
    assert warehouses == {"airports": {1: {"a": 1}, 2: {"b": 2}}, "warehouses": {}}


def test_warehouse_coalition_value(run) -> None:
    warehouses = make_warehouses()
    warehouses["airports"][16]["coalition"] = "GREEN"
    _, out = run(warehouses=warehouses)
    assert "warehouses.airports[16]: coalition 'GREEN' must be BLUE, RED" in out


def test_warehouse_fuel_needs_init_fuel(run) -> None:
    warehouses = make_warehouses()
    warehouses["airports"][16]["jet_fuel"] = {}
    _, out = run(warehouses=warehouses)
    assert "warehouses.airports[16].jet_fuel: missing required field 'InitFuel'" in out


def test_warehouse_weapon_ws_type(run) -> None:
    warehouses = make_warehouses()
    warehouses["airports"][16]["weapons"] = [{"wsType": [4, 4], "initialAmount": 1}]
    _, out = run(warehouses=warehouses)
    assert "weapons[0]: 'wsType' must be a table of four integers" in out


def test_warehouse_supplier_must_exist(run) -> None:
    warehouses = make_warehouses()
    warehouses["airports"][16]["suppliers"] = [{"Id": 99, "type": "airports"}]
    _, out = run(warehouses=warehouses)
    assert "suppliers[0]: supplier airports[99] does not exist" in out


def test_unit_warehouse_must_be_mission_unit(run) -> None:
    warehouses = make_warehouses()
    warehouses["warehouses"] = {500: {"coalition": "BLUE"}}
    _, out = run(warehouses=warehouses)
    assert "warehouses.warehouses[500]: unitId 500 is not a ship or static" in out
