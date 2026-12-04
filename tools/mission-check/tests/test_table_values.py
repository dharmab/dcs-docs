"""Tests that Lua tables where a key is expected are reported."""

from __future__ import annotations

from typing import Any

import pytest

from mission_check.checks.drawings import DRAWING_LAYERS
from tests.builders import (
    blue_group,
    make_beacon_mission,
    make_drawing_object,
    make_drawings_mission,
    make_mission,
    make_trigger_mission,
    make_warehouses,
    make_zone,
)

# A Lua table where the checks expect a value usable as a dict key. Python
# raises TypeError for an unhashable key, so these must be reported, not crash.
TABLE_VALUE = {"a": 1}


def _table_value_missions() -> dict[str, tuple[dict[str, Any], dict[str, Any]]]:
    coalitions = make_mission()
    coalitions["coalitions"]["blue"] = [TABLE_VALUE]

    zone = make_mission()
    zone["triggers"] = {"zones": [make_zone(1, zoneId=TABLE_VALUE)]}

    unit_id = make_mission()
    blue_group(unit_id)["units"][0]["unitId"] = TABLE_VALUE

    group_id = make_mission()
    blue_group(group_id)["groupId"] = TABLE_VALUE

    drawing_type = make_drawings_mission(list(DRAWING_LAYERS))
    drawing_type["drawings"]["layers"][0]["objects"] = [
        make_drawing_object(primitiveType=TABLE_VALUE)
    ]

    polygon_mode = make_drawings_mission(list(DRAWING_LAYERS))
    polygon_mode["drawings"]["layers"][0]["objects"] = [
        make_drawing_object(polygonMode=TABLE_VALUE)
    ]

    mixed_keys = make_warehouses()
    mixed_keys["airports"][15][1] = "x"

    airdrome = make_mission()
    blue_group(airdrome)["route"]["points"][0]["airdromeId"] = TABLE_VALUE

    waypoint_type = make_mission()
    blue_group(waypoint_type)["route"]["points"][0]["type"] = TABLE_VALUE

    country_id = make_mission()
    country_id["coalition"]["blue"]["country"][0]["id"] = TABLE_VALUE

    supplier = make_warehouses()
    supplier["airports"][15]["suppliers"] = [{"type": TABLE_VALUE, "Id": 16}]

    return {
        "coalitions country": (coalitions, make_warehouses()),
        "tacan modeChannel": (
            make_beacon_mission(modeChannel=TABLE_VALUE),
            make_warehouses(),
        ),
        "zoneId": (zone, make_warehouses()),
        "unitId": (unit_id, make_warehouses()),
        "groupId": (group_id, make_warehouses()),
        "trigger predicate": (
            make_trigger_mission([{"predicate": TABLE_VALUE}], []),
            make_warehouses(),
        ),
        "drawing primitiveType": (drawing_type, make_warehouses()),
        "drawing polygonMode": (polygon_mode, make_warehouses()),
        "warehouse number and string keys": (make_mission(), mixed_keys),
        "airdromeId": (airdrome, make_warehouses()),
        "waypoint type": (waypoint_type, make_warehouses()),
        "country id": (country_id, make_warehouses()),
        "supplier type": (make_mission(), supplier),
        "tacan system": (make_beacon_mission(system=TABLE_VALUE), make_warehouses()),
    }


@pytest.mark.parametrize("case", list(_table_value_missions()))
def test_table_value_is_reported(run, case: str) -> None:
    mission, warehouses = _table_value_missions()[case]
    code, out = run(mission, warehouses)
    assert code != 0, out
