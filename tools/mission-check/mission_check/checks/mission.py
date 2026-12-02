"""The mission table's top-level schema."""

from __future__ import annotations

from ..diagnostics import DiagnosticCollector
from ..lua import LuaKey, LuaValue, is_number
from ..schema import Lenient, OneOf, Spec, Table, check_fields, check_table, check_type
from ..walk import UNIT_CATEGORIES, index_map, iter_items

MISSION_REQUIRED_KEYS = {
    "coalition",
    "coalitions",
    "currentKey",
    "descriptionBlueTask",
    "descriptionRedTask",
    "descriptionText",
    "goals",
    "result",
    "start_time",
    "trig",
    "version",
    "weather",
}

MISSION_SPEC: dict[LuaKey, Spec] = {
    "coalition": "table",
    "coalitions": "table",
    "currentKey": "number",
    "date": "table",
    "descriptionBlueTask": "string",
    "descriptionNeutralsTask": "string",
    "descriptionRedTask": "string",
    "descriptionText": "string",
    "drawings": "table",
    "failures": "table",
    "forcedOptions": "table",
    "goals": "table",
    "groundControl": "table",
    "map": "table",
    "maxDictId": "number",
    "pictureFileNameB": "table",
    "pictureFileNameN": "table",
    "pictureFileNameR": "table",
    "pictureFileNameServer": "table",
    "requiredModules": "table",
    "result": "table",
    "sortie": "string",
    "start_time": "number",
    "theatre": "string",
    "trig": "table",
    "triggers": "table",
    "trigrules": "table",
    "version": "number",
    "weather": "table",
}

COALITION_SIDES = ("blue", "red", "neutrals")

# An { x, y } map point
POINT_SPEC: dict[LuaKey, Spec] = {"x": "number", "y": "number"}
POINT = Table(POINT_SPEC, required=("x", "y"))
POINTS = Table(POINT_SPEC, required=("x", "y"), many=True)

# Allowed values of the waypoint and nav point navigation properties
NAV_PROPERTIES_SPEC: dict[LuaKey, Spec] = {
    "scale": OneOf("integer", frozenset({0, 1, 2, 3, 4})),
    "steer": OneOf("integer", frozenset({0, 1, 2, 3})),
    "vnav": OneOf("integer", frozenset({0, 1, 3})),
    "vangle": OneOf("integer", frozenset({0, 1})),
    "angle": "number",
    "addopt": "table",
}

COALITION_SIDE_SPEC: dict[LuaKey, Spec] = {
    "bullseye": POINT,
    "nav_points": Table(
        {
            **POINT_SPEC,
            "id": "number",
            "type": "string",
            "comment": "string",
            "callsignStr": "string",
            # Some shipped missions store the callsign name here
            "callsign": Lenient("number"),
            "properties": Table(NAV_PROPERTIES_SPEC),
        },
        required=("x", "y"),
        many=True,
    ),
}


def _check_date(date: dict[LuaKey, LuaValue], diag: DiagnosticCollector) -> None:
    path = "mission.date"
    for dk in ("Year", "Month", "Day"):
        if dk not in date:
            diag.fail(path, f"missing required key '{dk}'")
        else:
            check_type(path, dk, date[dk], "integer", diag)
    ranges = {"Month": (1, 12), "Day": (1, 31)}
    for dk, (low, high) in ranges.items():
        value = date.get(dk)
        is_out_of_range = is_number(value) and not low <= value <= high
        if is_out_of_range:
            # A shipped mission has Day 47 and still loads
            diag.warn(path, f"'{dk}' {value} must be {low} to {high}")


def _check_coalition_side(
    side: str, data: dict[LuaKey, LuaValue], diag: DiagnosticCollector
) -> None:
    check_fields(f"mission.coalition.{side}", data, COALITION_SIDE_SPEC, diag)

    for ci, country in iter_items(data.get("country") or {}):
        cpath = f"coalition.{side}.country[{ci}]"
        if not check_table(cpath, country, diag):
            continue
        country = index_map(country)
        check_fields(
            cpath, country, {"id": "integer", "name": "string"}, diag, required=("id",)
        )
        for category in UNIT_CATEGORIES:
            if category not in country:
                continue
            cat_path = f"{cpath}.{category}"
            cat_data = country[category]
            if not isinstance(cat_data, dict):
                diag.fail(cat_path, "must be a table with a 'group' key")
                continue
            if "group" not in cat_data:
                diag.fail(cat_path, "missing 'group' table")
            else:
                check_type(cat_path, "group", cat_data["group"], "table", diag)
            for key in sorted(set(cat_data) - {"group"}, key=str):
                diag.fail(cat_path, f"unknown key '{key}' (only 'group' is allowed)")


def check_mission_schema(
    mission: dict[LuaKey, LuaValue], theatre_text: str | None, diag: DiagnosticCollector
) -> None:
    for key in sorted(MISSION_REQUIRED_KEYS):
        if key not in mission:
            diag.fail("mission", f"missing required key '{key}'")
    check_fields("mission", mission, MISSION_SPEC, diag)

    start_time = mission.get("start_time")
    if is_number(start_time) and start_time < 0:
        diag.fail("mission", f"'start_time' {start_time} must not be negative")

    date = mission.get("date")
    if isinstance(date, dict):
        _check_date(date, diag)

    coalitions = mission.get("coalitions")
    if isinstance(coalitions, dict):
        # neutrals is optional: countries in neither blue nor red are neutral
        for ck in ("blue", "red"):
            if ck not in coalitions:
                diag.fail("mission.coalitions", f"missing required key '{ck}'")
        for ck in COALITION_SIDES:
            countries = coalitions.get(ck)
            if countries is None:
                continue
            cpath = f"mission.coalitions.{ck}"
            if not check_table(cpath, countries, diag):
                continue
            for i, country_id in iter_items(countries):
                check_type(cpath, f"[{i}]", country_id, "integer", diag)

    coalition = mission.get("coalition")
    if isinstance(coalition, dict):
        for ck in ("blue", "red"):
            side = coalition.get(ck)
            if not isinstance(side, dict):
                diag.fail(f"mission.coalition.{ck}", "missing or not a table")
            elif "country" not in side:
                diag.fail(f"mission.coalition.{ck}", "missing 'country' table")
        for ck in COALITION_SIDES:
            side = coalition.get(ck)
            if isinstance(side, dict):
                _check_coalition_side(ck, side, diag)

    mission_theatre = mission.get("theatre")
    if (
        theatre_text is not None
        and isinstance(mission_theatre, str)
        and mission_theatre != theatre_text
    ):
        diag.fail(
            "mission.theatre",
            f"value '{mission_theatre}' does not match theatre file '{theatre_text}'",
        )
