"""Validate a DCS mission directory or .miz file."""

from __future__ import annotations

import argparse
import os
import re
import sys
import tempfile
import zipfile
from collections.abc import Generator
from decimal import Decimal
from pathlib import Path
from typing import Any, TypeIs

import luadata
import structlog

log = structlog.get_logger()

# ---------------------------------------------------------------------------
# Diagnostic collector
# ---------------------------------------------------------------------------


class DiagnosticCollector:
    """Accumulates validation failures with logical path context."""

    def __init__(self) -> None:
        self.issues: list[tuple[str, str]] = []

    def fail(self, path: str, message: str) -> None:
        self.issues.append((path, message))

    def has_failures(self) -> bool:
        return len(self.issues) > 0

    def print_report(self) -> None:
        for path, message in self.issues:
            print(f"  {path}: {message}")
        count = len(self.issues)
        if count:
            print(f"\n{count} error{'s' if count != 1 else ''} found")
        else:
            print("No errors found")


# ---------------------------------------------------------------------------
# Lua parsing helpers
# ---------------------------------------------------------------------------


# A Lua string literal, or a number with an exponent outside one
_LUA_STRING_OR_EXPONENT_RE = re.compile(
    r"""(?P<string>"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')"""
    r"|(?<![\w.])(?P<number>(?:\d+\.?\d*|\.\d+)[eE][+-]?\d+)(?![\w.])",
    re.DOTALL,
)


def _expand_exponent(match: re.Match[str]) -> str:
    number = match.group("number")
    if number is None:
        return match.group(0)
    # Fixed-point text parses to the same float as the exponent form
    text = format(Decimal(number), "f")
    return text if "." in text else text + ".0"


def expand_exponents(content: str) -> str:
    """Rewrite numbers like ``1.5e-11`` in fixed-point form, which luadata accepts.

    luadata rejects exponents, but Lua accepts them and the Mission Editor writes
    them. String literals are left unchanged.
    """
    return _LUA_STRING_OR_EXPONENT_RE.sub(_expand_exponent, content)


def parse_lua_assignment(content: str) -> dict[str, Any] | list[Any]:
    """Parse a DCS Lua file that uses assignment format (e.g. ``mission = { ... }``)."""
    idx = content.index("{")
    raw = expand_exponents(content[idx:])
    return luadata.unserialize(raw)


# ---------------------------------------------------------------------------
# Edit-distance / suggestion helpers
# ---------------------------------------------------------------------------


def edit_distance(a: str, b: str) -> int:
    """Compute Levenshtein distance between two strings."""
    if len(a) < len(b):
        return edit_distance(b, a)
    if not b:
        return len(a)
    prev = list(range(len(b) + 1))
    for i, ca in enumerate(a):
        curr = [i + 1]
        for j, cb in enumerate(b):
            cost = 0 if ca == cb else 1
            curr.append(min(curr[j] + 1, prev[j + 1] + 1, prev[j] + cost))
        prev = curr
    return prev[-1]


def suggest_field(unknown: str, known: set[str]) -> str | None:
    """Return the closest known field name if edit distance is small enough."""
    best: str | None = None
    best_dist = float("inf")
    for k in sorted(known):
        d = edit_distance(unknown.lower(), k.lower())
        if d < best_dist:
            best_dist = d
            best = k
    threshold = max(3, len(unknown) // 3 + 1)
    if best is not None and best_dist <= threshold:
        return best
    return None


# ---------------------------------------------------------------------------
# Type helpers
# ---------------------------------------------------------------------------


def _is_number(value: Any) -> TypeIs[int | float]:
    return isinstance(value, int | float) and not isinstance(value, bool)


def _is_integer(value: Any) -> bool:
    is_whole_float = isinstance(value, float) and value.is_integer()
    return (isinstance(value, int) and not isinstance(value, bool)) or is_whole_float


_TYPE_TESTS = {
    "number": _is_number,
    "integer": _is_integer,
    "string": lambda v: isinstance(v, str),
    "boolean": lambda v: isinstance(v, bool),
    # luadata parses a table keyed 1..n (or empty) as a list, others as a dict
    "table": lambda v: isinstance(v, dict | list),
}

_TYPE_LABELS = {
    "number": "a number",
    "integer": "an integer",
    "string": "a string",
    "boolean": "a boolean",
    "table": "a table",
}

# A field type: one kind, or a tuple of accepted kinds
Kind = str | tuple[str, ...]


def _type_ok(value: Any, kind: Kind) -> bool:
    kinds = (kind,) if isinstance(kind, str) else kind
    return any(_TYPE_TESTS[k](value) for k in kinds)


def _short(value: Any) -> str:
    text = repr(value)
    return text if len(text) <= 60 else text[:57] + "..."


def check_type(
    path: str, field: str, value: Any, kind: Kind, diag: DiagnosticCollector
) -> bool:
    """Fail unless value has the given kind. Returns whether it does."""
    if _type_ok(value, kind):
        return True
    kinds = (kind,) if isinstance(kind, str) else kind
    expected = " or ".join(_TYPE_LABELS[k] for k in kinds)
    diag.fail(path, f"'{field}' must be {expected}, got {_short(value)}")
    return False


def check_fields(
    path: str,
    table: dict[str, Any],
    spec: dict[Any, Kind],
    diag: DiagnosticCollector,
    required: tuple[str, ...] | set[str] = (),
) -> None:
    """Check the required fields are present and every field in spec has its type."""
    for field in sorted(required):
        if field not in table:
            diag.fail(path, f"missing required field '{field}'")
    for field, kind in spec.items():
        if field in table:
            check_type(path, field, table[field], kind, diag)


def check_table(path: str, value: Any, diag: DiagnosticCollector) -> bool:
    """Fail unless value is a table. Returns whether it is."""
    if isinstance(value, dict | list):
        return True
    diag.fail(path, f"must be a table, got {_short(value)}")
    return False


def check_one_of(
    path: str, field: str, value: Any, allowed: Any, diag: DiagnosticCollector
) -> None:
    if value not in allowed:
        choices = ", ".join(repr(a) for a in sorted(allowed, key=str))
        diag.fail(path, f"'{field}' {_short(value)} must be one of {choices}")


def _index_map(obj: Any) -> dict[Any, Any]:
    """Return a Lua table keyed by its Lua keys: lists are keyed from 1."""
    if isinstance(obj, list):
        return dict(enumerate(obj, start=1))
    if isinstance(obj, dict):
        return obj
    return {}


# ---------------------------------------------------------------------------
# Iteration helpers
# ---------------------------------------------------------------------------

UNIT_CATEGORIES = ("plane", "helicopter", "vehicle", "ship", "static")
AIRCRAFT_CATEGORIES = ("plane", "helicopter")


def _items(obj: Any) -> Generator[tuple[Any, Any]]:
    """Yield (key, value) pairs from a dict or (index, value) from a list."""
    if isinstance(obj, dict):
        yield from obj.items()
    elif isinstance(obj, list):
        yield from enumerate(obj)


def iter_groups(
    mission: dict[str, Any],
) -> Generator[tuple[str, str, int, int, str, dict[str, Any]]]:
    """Yield (side, category, country_idx, group_idx, path, group) for every group."""
    coalition = mission.get("coalition", {})
    for side in ("blue", "red", "neutrals"):
        side_data = coalition.get(side)
        if not isinstance(side_data, dict):
            continue
        countries = side_data.get("country")
        if countries is None:
            continue
        for ci, country in _items(countries):
            for category in UNIT_CATEGORIES:
                cat_data = country.get(category) if isinstance(country, dict) else None
                if not isinstance(cat_data, dict):
                    continue
                groups = cat_data.get("group")
                if groups is None:
                    continue
                for gi, group in _items(groups):
                    if not isinstance(group, dict):
                        continue
                    path = f"coalition.{side}.country[{ci}].{category}.group[{gi}]"
                    yield side, category, ci, gi, path, group


# ---------------------------------------------------------------------------
# 1. File existence and parseability
# ---------------------------------------------------------------------------

REQUIRED_FILES = [
    "mission",
    "warehouses",
    os.path.join("l10n", "DEFAULT", "dictionary"),
    os.path.join("l10n", "DEFAULT", "mapResource"),
]
# Checked when present. The terrain comes from mission.theatre.
OPTIONAL_FILES = ["options", "theatre"]


def check_files(mission_dir: Path, diag: DiagnosticCollector) -> dict[str, Any]:
    """Check mission files exist and parse, returning parsed data keyed by filename."""
    parsed: dict[str, Any] = {}
    for rel in REQUIRED_FILES + OPTIONAL_FILES:
        fpath = mission_dir / rel
        if not fpath.is_file():
            if rel in REQUIRED_FILES:
                diag.fail(rel, "required file is missing")
            continue
        content = fpath.read_text(encoding="utf-8", errors="replace")
        if rel == "theatre":
            parsed[rel] = content.strip()
            continue
        try:
            parsed[rel] = parse_lua_assignment(content)
        except Exception as exc:
            diag.fail(rel, f"failed to parse Lua: {exc}")
    return parsed


# ---------------------------------------------------------------------------
# 2. Mission top-level schema
# ---------------------------------------------------------------------------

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

MISSION_KEY_TYPES: dict[str, Kind] = {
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


def _check_date(date: dict[str, Any], diag: DiagnosticCollector) -> None:
    path = "mission.date"
    for dk in ("Year", "Month", "Day"):
        if dk not in date:
            diag.fail(path, f"missing required key '{dk}'")
        else:
            check_type(path, dk, date[dk], "integer", diag)
    ranges = {"Month": (1, 12), "Day": (1, 31)}
    for dk, (low, high) in ranges.items():
        value = date.get(dk)
        is_out_of_range = _is_number(value) and not low <= value <= high
        if is_out_of_range:
            diag.fail(path, f"'{dk}' {value} must be {low} to {high}")


def _check_coalition_side(
    side: str, data: dict[str, Any], diag: DiagnosticCollector
) -> None:
    path = f"mission.coalition.{side}"
    bullseye = data.get("bullseye")
    if bullseye is not None and check_table(f"{path}.bullseye", bullseye, diag):
        check_fields(
            f"{path}.bullseye",
            _index_map(bullseye),
            {"x": "number", "y": "number"},
            diag,
            required=("x", "y"),
        )

    nav_points = data.get("nav_points")
    if nav_points is not None and check_table(f"{path}.nav_points", nav_points, diag):
        for ni, point in _items(nav_points):
            npath = f"{path}.nav_points[{ni}]"
            if not check_table(npath, point, diag):
                continue
            point = _index_map(point)
            check_fields(
                npath,
                point,
                {
                    "x": "number",
                    "y": "number",
                    "id": "number",
                    "type": "string",
                    "comment": "string",
                    "callsignStr": "string",
                    "callsign": "number",
                    "properties": "table",
                },
                diag,
                required=("x", "y"),
            )
            _check_nav_properties(f"{npath}.properties", point.get("properties"), diag)

    for ci, country in _items(data.get("country") or {}):
        cpath = f"coalition.{side}.country[{ci}]"
        if not check_table(cpath, country, diag):
            continue
        country = _index_map(country)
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
    mission: dict[str, Any], theatre_text: str | None, diag: DiagnosticCollector
) -> None:
    for key in sorted(MISSION_REQUIRED_KEYS):
        if key not in mission:
            diag.fail("mission", f"missing required key '{key}'")
    for key, kind in MISSION_KEY_TYPES.items():
        if key in mission:
            check_type("mission", key, mission[key], kind, diag)

    start_time = mission.get("start_time")
    if _is_number(start_time) and start_time < 0:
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
            for i, country_id in _items(countries):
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


# ---------------------------------------------------------------------------
# 3. Warehouse schema
# ---------------------------------------------------------------------------

KNOWN_WAREHOUSE_FIELDS: set[str] = {
    "coalition",
    "dynamicSpawn",
    "allowHotStart",
    "supplier",
    "unlimitedAircrafts",
    "unlimitedFuel",
    "unlimitedMunitions",
    "OperatingLevel_Air",
    "OperatingLevel_Eqp",
    "OperatingLevel_Fuel",
    "speed",
    "periodicity",
    "size",
    "suppliers",
    "dynamicCargo",
    "voip",
    "aircrafts",
    "weapons",
    "gasoline",
    "methanol_mixture",
    "diesel",
    "jet_fuel",
}


KNOWN_AIRCRAFT_STOCK_FIELDS: set[str] = {
    "initialAmount",
    "unlimited",
    "linkDynTempl",
    "wsType",
}


WAREHOUSE_FIELD_TYPES: dict[str, Kind] = {
    "coalition": "string",
    "unlimitedAircrafts": "boolean",
    "unlimitedFuel": "boolean",
    "unlimitedMunitions": "boolean",
    "OperatingLevel_Air": "number",
    "OperatingLevel_Eqp": "number",
    "OperatingLevel_Fuel": "number",
    "jet_fuel": "table",
    "gasoline": "table",
    "methanol_mixture": "table",
    "diesel": "table",
    "speed": "number",
    "periodicity": "number",
    "size": "number",
    "suppliers": "table",
    "aircrafts": "table",
    "weapons": "table",
    "dynamicSpawn": "boolean",
    "allowHotStart": "boolean",
    "dynamicCargo": "boolean",
    "voip": "boolean",
}

WAREHOUSE_COALITIONS = {"BLUE", "RED", "NEUTRAL"}
FUEL_FIELDS = ("jet_fuel", "gasoline", "methanol_mixture", "diesel")
SUPPLIER_TYPES = {"airports", "warehouses"}

AIRCRAFT_STOCK_TYPES: dict[str, Kind] = {
    "initialAmount": "number",
    "unlimited": "boolean",
    "linkDynTempl": "number",
    "wsType": "table",
}


def _ws_type_is_valid(ws: Any) -> bool:
    values = list(_index_map(ws).values()) if isinstance(ws, dict | list) else []
    return len(values) == 4 and all(_is_integer(v) for v in values)


def _check_warehouse_values(
    path: str, entry: dict[str, Any], diag: DiagnosticCollector
) -> None:
    """Check field types and values of one warehouse entry."""
    check_fields(path, entry, WAREHOUSE_FIELD_TYPES, diag)

    coalition = entry.get("coalition")
    if isinstance(coalition, str) and coalition.upper() not in WAREHOUSE_COALITIONS:
        diag.fail(path, f"coalition '{coalition}' must be BLUE, RED, or NEUTRAL")

    for field in FUEL_FIELDS:
        fuel = entry.get(field)
        if isinstance(fuel, dict | list):
            check_fields(
                f"{path}.{field}",
                _index_map(fuel),
                {"InitFuel": "number"},
                diag,
                required=("InitFuel",),
            )

    for si, supplier in _items(entry.get("suppliers")):
        spath = f"{path}.suppliers[{si}]"
        if not check_table(spath, supplier, diag):
            continue
        supplier = _index_map(supplier)
        check_fields(spath, supplier, {"Id": "integer"}, diag, required=("Id", "type"))
        if "type" in supplier:
            check_one_of(spath, "type", supplier["type"], SUPPLIER_TYPES, diag)

    for wi, weapon in _items(entry.get("weapons")):
        wpath = f"{path}.weapons[{wi}]"
        if not check_table(wpath, weapon, diag):
            continue
        weapon = _index_map(weapon)
        check_fields(
            wpath,
            weapon,
            {"initialAmount": "number"},
            diag,
            required=("wsType", "initialAmount"),
        )
        if "wsType" in weapon and not _ws_type_is_valid(weapon["wsType"]):
            diag.fail(wpath, "'wsType' must be a table of four integers")

    aircrafts = entry.get("aircrafts")
    for category in ("planes", "helicopters"):
        stock = aircrafts.get(category) if isinstance(aircrafts, dict) else None
        for type_name, item in _items(stock):
            ipath = f"{path}.aircrafts.{category}[{type_name}]"
            if check_table(ipath, item, diag):
                check_fields(ipath, _index_map(item), AIRCRAFT_STOCK_TYPES, diag)


def _check_warehouse_entry(
    path: str, entry: dict[str, Any], diag: DiagnosticCollector
) -> None:
    """Validate one airport or ship warehouse entry."""
    if "coalition" not in entry:
        diag.fail(path, "missing required field 'coalition'")
    _check_warehouse_values(path, entry, diag)

    for field in sorted(entry.keys()):
        if field not in KNOWN_WAREHOUSE_FIELDS:
            suggestion = suggest_field(field, KNOWN_WAREHOUSE_FIELDS)
            msg = f"unknown field '{field}'"
            if suggestion:
                msg += f" (did you mean '{suggestion}'?)"
            diag.fail(path, msg)

    aircrafts = entry.get("aircrafts")
    if not isinstance(aircrafts, dict):
        return
    for category in sorted(aircrafts.keys()):
        if category not in ("planes", "helicopters"):
            suggestion = suggest_field(str(category), {"planes", "helicopters"})
            msg = f"unknown aircrafts category '{category}'"
            if suggestion:
                msg += f" (did you mean '{suggestion}'?)"
            diag.fail(f"{path}.aircrafts", msg)
            continue
        stock = aircrafts[category]
        if not isinstance(stock, dict):
            continue
        for type_name, item in stock.items():
            if not isinstance(item, dict):
                continue
            for field in sorted(item.keys()):
                if field not in KNOWN_AIRCRAFT_STOCK_FIELDS:
                    suggestion = suggest_field(field, KNOWN_AIRCRAFT_STOCK_FIELDS)
                    msg = f"unknown field '{field}'"
                    if suggestion:
                        msg += f" (did you mean '{suggestion}'?)"
                    diag.fail(f"{path}.aircrafts.{category}[{type_name}]", msg)


def normalize_warehouses(warehouses: dict[str, Any]) -> None:
    """Key ``airports`` and ``warehouses`` by ID when luadata parsed them as lists.

    luadata parses a Lua table keyed 1..n as a sequence (a Python list). Warehouse
    tables are keyed by airport ID or unit ID, so convert them back.
    """
    for key in ("airports", "warehouses"):
        value = warehouses.get(key)
        if isinstance(value, list):
            warehouses[key] = dict(enumerate(value, start=1))


def check_warehouse_schema(
    warehouses: dict[str, Any], diag: DiagnosticCollector
) -> set[int]:
    """Validate warehouse airports and ship/FARP warehouses.

    Returns the set of known airport IDs.
    """
    airport_ids: set[int] = set()
    airports = warehouses.get("airports") if isinstance(warehouses, dict) else None
    if not isinstance(airports, dict):
        diag.fail("warehouses", "missing or invalid 'airports' table")
        return airport_ids

    for aid, airport in airports.items():
        if isinstance(aid, int):
            airport_ids.add(aid)
        path = f"warehouses.airports[{aid}]"
        if not isinstance(airport, dict):
            diag.fail(path, "airport entry is not a table")
            continue
        _check_warehouse_entry(path, airport, diag)

    # Ship and FARP warehouses, keyed by the owning unit's unitId
    unit_warehouses = warehouses.get("warehouses")
    if isinstance(unit_warehouses, dict):
        for uid, entry in unit_warehouses.items():
            path = f"warehouses.warehouses[{uid}]"
            if not isinstance(entry, dict):
                diag.fail(path, "warehouse entry is not a table")
                continue
            _check_warehouse_entry(path, entry, diag)

    _check_suppliers(warehouses, diag)
    return airport_ids


def _check_suppliers(warehouses: dict[str, Any], diag: DiagnosticCollector) -> None:
    """Each supplier must name an existing airports or warehouses entry."""
    for table_name in ("airports", "warehouses"):
        for key, entry in _items(warehouses.get(table_name)):
            if not isinstance(entry, dict):
                continue
            for si, supplier in _items(entry.get("suppliers")):
                if not isinstance(supplier, dict):
                    continue
                supplier_type = supplier.get("type")
                supplier_id = supplier.get("Id")
                targets = warehouses.get(supplier_type)
                if supplier_type not in SUPPLIER_TYPES or supplier_id is None:
                    continue
                target_exists = isinstance(targets, dict) and supplier_id in targets
                if not target_exists:
                    diag.fail(
                        f"warehouses.{table_name}[{key}].suppliers[{si}]",
                        f"supplier {supplier_type}[{supplier_id}] does not exist",
                    )


def check_warehouse_units(
    mission: dict[str, Any], warehouses: dict[str, Any], diag: DiagnosticCollector
) -> None:
    """warehouses.warehouses is keyed by the unitId of a ship or static unit."""
    host_units: set[Any] = set()
    for _side, category, _ci, _gi, _path, group in iter_groups(mission):
        if category not in ("ship", "static"):
            continue
        for _ui, unit in _items(group.get("units")):
            if isinstance(unit, dict):
                host_units.add(unit.get("unitId"))
    unit_warehouses = warehouses.get("warehouses")
    if not isinstance(unit_warehouses, dict):
        return
    for uid in unit_warehouses:
        if uid not in host_units:
            diag.fail(
                f"warehouses.warehouses[{uid}]",
                f"unitId {uid} is not a ship or static unit in the mission",
            )


# ---------------------------------------------------------------------------
# 4. Group and unit field validation
# ---------------------------------------------------------------------------

REQUIRED_GROUP_FIELDS = {"groupId", "name", "units", "route", "x", "y"}
# uncontrolled is optional: a group without it is not uncontrolled
AIRCRAFT_GROUP_FIELDS = {"task"}

REQUIRED_UNIT_FIELDS = {"unitId", "name", "type", "x", "y", "heading"}
# Static objects have no skill
SKILLED_UNIT_FIELDS = {"skill"}
AIRCRAFT_UNIT_FIELDS = {"alt", "alt_type", "speed", "psi", "payload"}

VALID_SKILLS = {"Average", "Good", "High", "Excellent", "Random", "Client", "Player"}
VALID_ALT_TYPES = {"BARO", "RADIO"}


def _check_alt_type(
    path: str, table: dict[str, Any], diag: DiagnosticCollector
) -> None:
    alt_type = table.get("alt_type")
    if alt_type is not None and alt_type not in VALID_ALT_TYPES:
        diag.fail(path, f"alt_type '{alt_type}' must be 'BARO' or 'RADIO'")


GROUP_FIELD_TYPES: dict[str, Kind] = {
    "groupId": "integer",
    "name": "string",
    "task": "string",
    "units": "table",
    "route": "table",
    "x": "number",
    "y": "number",
    "heading": "number",
    "hidden": "boolean",
    "hiddenOnPlanner": "boolean",
    "hiddenOnMFD": "boolean",
    "lateActivation": "boolean",
    "uncontrolled": "boolean",
    "uncontrollable": "boolean",
    "visible": "boolean",
    "dead": "boolean",
    "linkOffset": "boolean",
    "start_time": "number",
    "frequency": "number",
    "modulation": "integer",
    "communication": "boolean",
    "radioSet": "boolean",
    "tasks": "table",
}

UNIT_FIELD_TYPES: dict[str, Kind] = {
    "unitId": "integer",
    "name": "string",
    "type": "string",
    "skill": "string",
    "x": "number",
    "y": "number",
    "heading": "number",
    "alt": "number",
    "alt_type": "string",
    "speed": "number",
    "psi": "number",
    "livery_id": "string",
    "onboard_num": "string",
    "payload": "table",
    "callsign": ("table", "number"),
    "AddPropAircraft": "table",
    "coldAtStart": "boolean",
    "playerCanDrive": "boolean",
    "frequency": "number",
    "modulation": "integer",
    "category": "string",
}

PAYLOAD_FIELD_TYPES: dict[str, Kind] = {
    "pylons": "table",
    "fuel": ("number", "string"),
    "flare": "number",
    "chaff": "number",
    "gun": "number",
    "ammo_type": "number",
}

WAYPOINT_FIELD_TYPES: dict[str, Kind] = {
    "alt": "number",
    "alt_type": "string",
    "type": "string",
    "action": "string",
    "x": "number",
    "y": "number",
    "speed": "number",
    "speed_locked": "boolean",
    "ETA": "number",
    "ETA_locked": "boolean",
    "formation_template": "string",
    "task": "table",
    "properties": "table",
    "airdromeId": "integer",
    "linkUnit": "integer",
    "helipadId": "integer",
}

TASK_ENTRY_FIELD_TYPES: dict[str, Kind] = {
    "number": "integer",
    "id": "string",
    "params": "table",
    "enabled": "boolean",
    "auto": "boolean",
    "key": "string",
    "name": "string",
}

# Allowed values of the waypoint navigation properties
NAV_PROPERTY_VALUES = {
    "scale": {0, 1, 2, 3, 4},
    "steer": {0, 1, 2, 3},
    "vnav": {0, 1, 3},
    "vangle": {0, 1},
}

VALID_MODULATIONS = {0, 1}


def _check_nav_properties(path: str, props: Any, diag: DiagnosticCollector) -> None:
    if props is None or not check_table(path, props, diag):
        return
    props = _index_map(props)
    for field, allowed in NAV_PROPERTY_VALUES.items():
        value = props.get(field)
        if value is not None:
            check_one_of(path, field, value, allowed, diag)
    angle = props.get("angle")
    if angle is not None:
        check_type(path, "angle", angle, "number", diag)
    addopt = props.get("addopt")
    if addopt is not None:
        check_type(path, "addopt", addopt, "table", diag)


def _check_task_entries(path: str, tasks: Any, diag: DiagnosticCollector) -> None:
    """Check an array of task entries, as in ComboTask params.tasks."""
    for position, entry in _index_map(tasks).items():
        epath = f"{path}[{position}]"
        if not check_table(epath, entry, diag):
            continue
        entry = _index_map(entry)
        check_fields(epath, entry, TASK_ENTRY_FIELD_TYPES, diag, required=("id",))
        number = entry.get("number")
        number_is_wrong = number is not None and number != position
        if number_is_wrong:
            diag.fail(epath, f"'number' {_short(number)} must equal its position")
        _check_task(epath, entry, diag)


def _check_task(path: str, task: dict[str, Any], diag: DiagnosticCollector) -> None:
    """Check the params of ComboTask and WrappedAction tasks."""
    task_id = task.get("id")
    params = task.get("params")
    if task_id == "ComboTask":
        if not isinstance(params, dict):
            diag.fail(path, "ComboTask needs a 'params' table")
            return
        tasks = params.get("tasks")
        if tasks is None:
            diag.fail(f"{path}.params", "ComboTask needs a 'tasks' table")
        elif check_type(f"{path}.params", "tasks", tasks, "table", diag):
            _check_task_entries(f"{path}.params.tasks", tasks, diag)
    elif task_id == "WrappedAction":
        action = params.get("action") if isinstance(params, dict) else None
        if not isinstance(action, dict):
            diag.fail(path, "WrappedAction needs a 'params.action' table")
            return
        check_fields(
            f"{path}.params.action",
            action,
            {"id": "string", "params": "table"},
            diag,
            required=("id",),
        )


def _check_waypoint(path: str, wp: dict[str, Any], diag: DiagnosticCollector) -> None:
    check_fields(path, wp, WAYPOINT_FIELD_TYPES, diag, required=("x", "y"))
    _check_alt_type(path, wp, diag)
    _check_nav_properties(f"{path}.properties", wp.get("properties"), diag)
    task = wp.get("task")
    if isinstance(task, dict):
        if task.get("id") != "ComboTask":
            diag.fail(f"{path}.task", f"id {_short(task.get('id'))} must be ComboTask")
        _check_task(f"{path}.task", task, diag)


def _check_route(
    path: str, category: str, group: dict[str, Any], diag: DiagnosticCollector
) -> None:
    route = group.get("route")
    if not isinstance(route, dict):
        return
    check_fields(
        f"{path}.route",
        route,
        {"points": "table", "spans": "table", "routeRelativeTOT": "boolean"},
        diag,
    )
    points = _index_map(route.get("points"))
    for wi, wp in _items(route.get("points")):
        wpath = f"{path}.route.points[{wi}]"
        if check_table(wpath, wp, diag):
            _check_waypoint(wpath, _index_map(wp), diag)

    if category == "static":
        if len(points) > 1:
            diag.fail(f"{path}.route", "a static group's route has one point")
        return

    waypoints = [wp for wp in points.values() if isinstance(wp, dict)]
    has_locked_eta = any(wp.get("ETA_locked") is True for wp in waypoints)
    if waypoints and not has_locked_eta:
        diag.fail(f"{path}.route", "needs at least one waypoint with ETA_locked = true")


def _check_payload(path: str, payload: Any, diag: DiagnosticCollector) -> None:
    if not isinstance(payload, dict):
        return
    check_fields(path, payload, PAYLOAD_FIELD_TYPES, diag)
    pylons = payload.get("pylons")
    for station, pylon in _index_map(pylons).items():
        ppath = f"{path}.pylons[{station}]"
        if not _is_integer(station):
            diag.fail(ppath, "pylons must be keyed by station number")
        if check_table(ppath, pylon, diag):
            check_fields(
                ppath,
                _index_map(pylon),
                {"CLSID": "string", "settings": "table"},
                diag,
                required=("CLSID",),
            )


def _check_callsign(path: str, callsign: Any, diag: DiagnosticCollector) -> None:
    if not isinstance(callsign, dict | list):
        return
    callsign = _index_map(callsign)
    check_fields(
        path, callsign, {1: "number", 2: "number", 3: "number", "name": "string"}, diag
    )


def _check_unit_values(
    upath: str, unit: dict[str, Any], diag: DiagnosticCollector
) -> None:
    check_fields(upath, unit, UNIT_FIELD_TYPES, diag)
    modulation = unit.get("modulation")
    if _is_integer(modulation):
        check_one_of(upath, "modulation", modulation, VALID_MODULATIONS, diag)
    _check_payload(f"{upath}.payload", unit.get("payload"), diag)
    _check_callsign(f"{upath}.callsign", unit.get("callsign"), diag)


def check_groups_and_units(mission: dict[str, Any], diag: DiagnosticCollector) -> None:
    unit_ids = {
        unit.get("unitId")
        for *_, group in iter_groups(mission)
        for _, unit in _items(group.get("units"))
        if isinstance(unit, dict)
    }
    for _side, category, _ci, _gi, path, group in iter_groups(mission):
        required = set(REQUIRED_GROUP_FIELDS)
        if category in AIRCRAFT_CATEGORIES:
            required |= AIRCRAFT_GROUP_FIELDS
        for field in sorted(required):
            if field not in group:
                diag.fail(path, f"missing required group field '{field}'")

        check_fields(path, group, GROUP_FIELD_TYPES, diag)
        modulation = group.get("modulation")
        if _is_integer(modulation):
            check_one_of(path, "modulation", modulation, VALID_MODULATIONS, diag)
        if isinstance(group.get("tasks"), dict | list):
            _check_task_entries(f"{path}.tasks", group["tasks"], diag)
        _check_route(path, category, group, diag)

        # A linked static is attached to the unit named by its point's linkUnit
        if category == "static" and group.get("linkOffset") is True:
            route = group.get("route")
            points = _index_map(
                route.get("points") if isinstance(route, dict) else None
            )
            first = next(iter(points.values()), None)
            link_unit = first.get("linkUnit") if isinstance(first, dict) else None
            if link_unit is None:
                diag.fail(path, "linkOffset group needs route.points[1].linkUnit")
            elif link_unit not in unit_ids:
                diag.fail(path, f"linkUnit {link_unit} is not a unit in the mission")

        units = group.get("units")
        if units is None:
            continue
        for ui, unit in _items(units):
            if not isinstance(unit, dict):
                continue
            upath = f"{path}.units[{ui}]"
            _check_alt_type(upath, unit, diag)
            _check_unit_values(upath, unit, diag)
            skill = unit.get("skill")
            if category == "static":
                if skill is not None:
                    diag.fail(upath, "static units have no skill")
            elif skill is not None and skill not in VALID_SKILLS:
                diag.fail(upath, f"unknown skill '{skill}'")
            ureq = set(REQUIRED_UNIT_FIELDS)
            if category != "static":
                ureq |= SKILLED_UNIT_FIELDS
            if category in AIRCRAFT_CATEGORIES:
                ureq |= AIRCRAFT_UNIT_FIELDS
            for field in sorted(ureq):
                if field not in unit:
                    diag.fail(upath, f"missing required unit field '{field}'")


# ---------------------------------------------------------------------------
# 5. DynSpawnTemplate checks
# ---------------------------------------------------------------------------


def _coalition_label(side: str) -> str:
    """Map coalition side name to the label used in warehouse entries."""
    return side.upper()


def check_dyn_spawn_templates(
    mission: dict[str, Any],
    warehouses: dict[str, Any],
    diag: DiagnosticCollector,
) -> None:
    airports = warehouses.get("airports") if isinstance(warehouses, dict) else None
    if not isinstance(airports, dict):
        airports = {}
    unit_warehouses = (
        warehouses.get("warehouses") if isinstance(warehouses, dict) else None
    )
    if not isinstance(unit_warehouses, dict):
        unit_warehouses = {}

    # Ship and FARP unit IDs (valid linkUnit targets) and template groupId ->
    # unit type. FARPs are static units in the Heliports category.
    ship_units: set[Any] = set()
    template_types: dict[Any, Any] = {}
    for _side, category, _ci, _gi, _path, group in iter_groups(mission):
        for _ui, unit in _items(group.get("units") or {}):
            if not isinstance(unit, dict):
                continue
            is_ship = category == "ship"
            is_farp = category == "static" and unit.get("category") == "Heliports"
            if is_ship or is_farp:
                ship_units.add(unit.get("unitId"))
            if group.get("dynSpawnTemplate") and group.get("groupId") is not None:
                template_types.setdefault(group["groupId"], unit.get("type"))

    for side, _category, _ci, _gi, path, group in iter_groups(mission):
        if not group.get("dynSpawnTemplate"):
            continue

        if not group.get("lateActivation"):
            diag.fail(path, "dynSpawnTemplate group must have lateActivation = true")

        units = group.get("units")
        if units is not None:
            for ui, unit in _items(units):
                if not isinstance(unit, dict):
                    continue
                if unit.get("skill") != "Client":
                    diag.fail(
                        f"{path}.units[{ui}]",
                        f"dynSpawnTemplate unit must have skill = 'Client', "
                        f"got '{unit.get('skill')}'",
                    )

        route = group.get("route")
        if not isinstance(route, dict):
            continue
        points = route.get("points")
        if not points:
            continue
        first_wp: dict[str, Any] | None = None
        for _, wp in _items(points):
            first_wp = wp if isinstance(wp, dict) else None
            break
        if first_wp is None:
            continue

        adrome_id = first_wp.get("airdromeId")
        link_unit = first_wp.get("linkUnit")
        if adrome_id is not None:
            base = airports.get(adrome_id)
            label = f"warehouse airport {adrome_id}"
            if base is None:
                diag.fail(
                    path,
                    f"first waypoint airdromeId {adrome_id} not found in warehouses",
                )
                continue
        elif link_unit is not None:
            # Ship/FARP template: linkUnit and helipadId name the host unit
            helipad = first_wp.get("helipadId")
            if helipad is not None and helipad != link_unit:
                diag.fail(
                    path,
                    f"first waypoint helipadId {helipad} does not match "
                    f"linkUnit {link_unit}",
                )
            if link_unit not in ship_units:
                diag.fail(
                    path,
                    f"first waypoint linkUnit {link_unit} is not a ship or FARP "
                    f"unit in the mission",
                )
            base = unit_warehouses.get(link_unit)
            label = f"unit warehouse {link_unit}"
            if base is None:
                diag.fail(
                    path,
                    f"first waypoint linkUnit {link_unit} has no entry in "
                    f"warehouses.warehouses",
                )
                continue
        else:
            continue

        if not isinstance(base, dict):
            continue

        if not base.get("dynamicSpawn"):
            diag.fail(
                path,
                f"{label} must have dynamicSpawn = true for dynSpawnTemplate group",
            )

        ap_coalition = base.get("coalition", "")
        expected = _coalition_label(side)
        if isinstance(ap_coalition, str) and ap_coalition.upper() != expected:
            diag.fail(
                path,
                f"{label} coalition '{ap_coalition}' "
                f"does not match group coalition '{side}'",
            )

    # Each linkDynTempl must point at a template group of the same aircraft type
    bases: list[tuple[str, Any]] = [
        (f"warehouses.airports[{k}]", v) for k, v in airports.items()
    ] + [(f"warehouses.warehouses[{k}]", v) for k, v in unit_warehouses.items()]
    for base_path, base_entry in bases:
        if not isinstance(base_entry, dict):
            continue
        aircrafts = base_entry.get("aircrafts")
        if not isinstance(aircrafts, dict):
            continue
        for category in ("planes", "helicopters"):
            stock = aircrafts.get(category)
            if not isinstance(stock, dict):
                continue
            for type_name, item in stock.items():
                if not isinstance(item, dict):
                    continue
                ipath = f"{base_path}.aircrafts.{category}[{type_name}]"
                # The sim matches stock to aircraft types by wsType; an entry
                # without it counts as zero and the type is greyed out in the
                # dynamic spawn dialog.
                ws = item.get("wsType")
                if isinstance(ws, dict):
                    ws_values = [ws.get(i) for i in range(1, 5)] if len(ws) == 4 else []
                elif isinstance(ws, list):
                    ws_values = ws if len(ws) == 4 else []
                else:
                    ws_values = []
                if not ws_values or not all(isinstance(v, int) for v in ws_values):
                    diag.fail(
                        ipath,
                        "aircraft stock entry needs wsType = { a, b, c, d } "
                        "(copy it from an ME-saved warehouses file)",
                    )
                link = item.get("linkDynTempl")
                if link is None or link == 0:
                    continue
                template_type = template_types.get(link)
                if template_type is None:
                    diag.fail(
                        ipath,
                        f"linkDynTempl {link} is not a dynSpawnTemplate groupId",
                    )
                elif template_type != type_name:
                    diag.fail(
                        ipath,
                        f"linkDynTempl {link} template is type "
                        f"'{template_type}', expected '{type_name}'",
                    )


# ---------------------------------------------------------------------------
# 6. ID uniqueness
# ---------------------------------------------------------------------------


def check_id_uniqueness(mission: dict[str, Any], diag: DiagnosticCollector) -> None:
    group_ids: dict[int, str] = {}
    unit_ids: dict[int, str] = {}
    group_names: dict[str, str] = {}
    unit_names: dict[str, str] = {}

    for _side, _cat, _ci, _gi, path, group in iter_groups(mission):
        gid = group.get("groupId")
        if isinstance(gid, int):
            if gid in group_ids:
                diag.fail(
                    path,
                    f"duplicate groupId {gid} (first seen at {group_ids[gid]})",
                )
            else:
                group_ids[gid] = path

        gname = group.get("name")
        if isinstance(gname, str):
            if gname in group_names:
                diag.fail(
                    path,
                    f"duplicate group name '{gname}' "
                    f"(first seen at {group_names[gname]})",
                )
            else:
                group_names[gname] = path

        units = group.get("units")
        if units is None:
            continue
        for ui, unit in _items(units):
            if not isinstance(unit, dict):
                continue
            upath = f"{path}.units[{ui}]"

            uid = unit.get("unitId")
            if isinstance(uid, int):
                if uid in unit_ids:
                    diag.fail(
                        upath,
                        f"duplicate unitId {uid} (first seen at {unit_ids[uid]})",
                    )
                else:
                    unit_ids[uid] = upath

            uname = unit.get("name")
            if isinstance(uname, str):
                if uname in unit_names:
                    diag.fail(
                        upath,
                        f"duplicate unit name '{uname}' "
                        f"(first seen at {unit_names[uname]})",
                    )
                else:
                    unit_names[uname] = upath


# ---------------------------------------------------------------------------
# 7. Airfield ID consistency
# ---------------------------------------------------------------------------


def check_airfield_consistency(
    mission: dict[str, Any],
    warehouse_ids: set[int],
    diag: DiagnosticCollector,
) -> None:
    for _side, _cat, _ci, _gi, path, group in iter_groups(mission):
        route = group.get("route")
        if not isinstance(route, dict):
            continue
        points = route.get("points")
        if not points:
            continue
        for wi, wp in _items(points):
            if not isinstance(wp, dict):
                continue
            adrome_id = wp.get("airdromeId")
            if adrome_id is not None and adrome_id not in warehouse_ids:
                diag.fail(
                    f"{path}.route.points[{wi}]",
                    f"airdromeId {adrome_id} not found in warehouse airports",
                )


# ---------------------------------------------------------------------------
# 8. Coalition country assignment
# ---------------------------------------------------------------------------


def check_coalition_countries(
    mission: dict[str, Any], diag: DiagnosticCollector
) -> None:
    coalitions = mission.get("coalitions")
    coalition = mission.get("coalition")
    if not isinstance(coalitions, dict) or not isinstance(coalition, dict):
        return

    owner: dict[Any, str] = {}
    for side in ("blue", "red", "neutrals"):
        for _, country_id in _items(coalitions.get(side) or {}):
            if country_id in owner:
                diag.fail(
                    f"mission.coalitions.{side}",
                    f"country {country_id} is also assigned to '{owner[country_id]}'",
                )
            else:
                owner[country_id] = side

    for side in ("blue", "red", "neutrals"):
        side_data = coalition.get(side)
        if not isinstance(side_data, dict):
            continue
        for ci, country in _items(side_data.get("country") or {}):
            if not isinstance(country, dict):
                continue
            country_id = country.get("id")
            # Countries in neither blue nor red are neutral
            if owner.get(country_id, "neutrals") != side:
                diag.fail(
                    f"coalition.{side}.country[{ci}]",
                    f"country {country_id} is not in mission.coalitions.{side}",
                )


# ---------------------------------------------------------------------------
# 9. Airfield parking starts
# ---------------------------------------------------------------------------

PARKING_WAYPOINT_TYPES = {"TakeOffParking", "TakeOffParkingHot"}


def check_parking_starts(mission: dict[str, Any], diag: DiagnosticCollector) -> None:
    """Units starting from airfield parking need parking and a string parking_id.

    The Mission Editor saves parking as a string or an integer and reads it with
    tonumber.
    """
    for _side, _cat, _ci, _gi, path, group in iter_groups(mission):
        route = group.get("route")
        if not isinstance(route, dict):
            continue
        first_wp = next((wp for _, wp in _items(route.get("points") or {})), None)
        if not isinstance(first_wp, dict):
            continue
        is_parking_start = first_wp.get("type") in PARKING_WAYPOINT_TYPES
        is_airfield_start = first_wp.get("airdromeId") is not None
        if not (is_parking_start and is_airfield_start):
            continue
        for ui, unit in _items(group.get("units") or {}):
            if not isinstance(unit, dict):
                continue
            upath = f"{path}.units[{ui}]"
            for field in ("parking", "parking_id"):
                value = unit.get(field)
                if value is None:
                    diag.fail(upath, f"airfield parking start needs '{field}'")
                elif field == "parking":
                    if isinstance(value, bool) or not isinstance(value, int | str):
                        diag.fail(
                            upath,
                            f"'parking' must be a string or integer, got {value!r}",
                        )
                elif not isinstance(value, str):
                    diag.fail(upath, f"'{field}' must be a string, got {value!r}")


# ---------------------------------------------------------------------------
# 10. TACAN beacons
# ---------------------------------------------------------------------------

BEACON_TYPE_TACAN = 4
# system values by channel mode: ship (3), tanker (4, 5), air-to-air (13, 14),
# ground vehicle (18, 19)
TACAN_SYSTEMS = {"X": {3, 4, 13, 18}, "Y": {3, 5, 14, 19}}


def tacan_frequency_hz(channel: int, mode: str, aa: bool) -> int:
    """Return the ActivateBeacon frequency for a TACAN channel."""
    if mode == "X" and not aa:
        mhz = 962 + channel - 1 if channel < 64 else 1151 + channel - 64
    else:
        mhz = 1088 + channel - 1 if channel < 64 else 1025 + channel - 64
    return mhz * 1_000_000


def _iter_actions(obj: Any, action_id: str) -> Generator[dict[str, Any]]:
    """Yield every table with the given ``id`` nested anywhere in obj."""
    if isinstance(obj, dict):
        if obj.get("id") == action_id:
            yield obj
        for value in obj.values():
            yield from _iter_actions(value, action_id)
    elif isinstance(obj, list):
        for value in obj:
            yield from _iter_actions(value, action_id)


def check_tacan_beacons(mission: dict[str, Any], diag: DiagnosticCollector) -> None:
    for _side, _cat, _ci, _gi, path, group in iter_groups(mission):
        for action in _iter_actions(group.get("route"), "ActivateBeacon"):
            params = action.get("params")
            if not isinstance(params, dict):
                continue
            if params.get("type") != BEACON_TYPE_TACAN:
                continue
            channel = params.get("channel")
            mode = params.get("modeChannel")
            channel_is_valid = isinstance(channel, int) and 1 <= channel <= 126
            if not channel_is_valid:
                diag.fail(path, f"TACAN channel {channel!r} must be 1 to 126")
            if mode not in TACAN_SYSTEMS:
                diag.fail(path, f"TACAN modeChannel {mode!r} must be 'X' or 'Y'")
            if not channel_is_valid or mode not in TACAN_SYSTEMS:
                continue
            assert isinstance(channel, int)
            label = f"TACAN {channel}{mode}"

            system = params.get("system")
            if system not in TACAN_SYSTEMS[mode]:
                diag.fail(
                    path, f"{label} has system {system!r}, not valid for mode {mode}"
                )

            expected = tacan_frequency_hz(channel, mode, bool(params.get("AA")))
            frequency = params.get("frequency")
            if frequency != expected:
                diag.fail(
                    path,
                    f"{label} frequency {frequency!r} does not match channel, "
                    f"expected {expected}",
                )


# ---------------------------------------------------------------------------
# 11. Drawing layers
# ---------------------------------------------------------------------------

DRAWING_LAYERS = ("Red", "Blue", "Neutral", "Common", "Author")


def check_drawing_layers(mission: dict[str, Any], diag: DiagnosticCollector) -> None:
    """With drawings.options present, the Mission Editor needs all five layers.

    It sorts its built-in layers by their index in drawings.layers, so a missing
    layer fails the sort, and a layer with an unknown name is looked up as nil.
    """
    drawings = mission.get("drawings")
    if not isinstance(drawings, dict) or "options" not in drawings:
        return
    layers = drawings.get("layers")
    path = "mission.drawings.layers"
    if not isinstance(layers, (dict, list)):
        diag.fail(path, "required when drawings.options is present")
        return

    seen: dict[str, str] = {}
    for li, layer in _items(layers):
        lpath = f"{path}[{li}]"
        name = layer.get("name") if isinstance(layer, dict) else None
        if name not in DRAWING_LAYERS:
            diag.fail(
                lpath,
                f"layer name {name!r} must be one of {', '.join(DRAWING_LAYERS)}",
            )
        elif name in seen:
            diag.fail(lpath, f"duplicate layer '{name}' (first seen at {seen[name]})")
        else:
            seen[name] = lpath

    for name in DRAWING_LAYERS:
        if name not in seen:
            diag.fail(path, f"missing layer '{name}'")


# ---------------------------------------------------------------------------
# 12. Dictionary and resource references
# ---------------------------------------------------------------------------

DICT_KEY_RE = re.compile(r"DictKey_\w+")
RES_KEY_RE = re.compile(r"ResKey_\w+")
DICT_ID_RE = re.compile(r"^DictKey_.*_(\d+)$")


def _iter_strings(obj: Any) -> Generator[str]:
    if isinstance(obj, str):
        yield obj
    elif isinstance(obj, dict):
        for value in obj.values():
            yield from _iter_strings(value)
    elif isinstance(obj, list):
        for value in obj:
            yield from _iter_strings(value)


def check_references(
    mission_dir: Path,
    mission: dict[str, Any],
    dictionary: Any,
    map_resource: Any,
    diag: DiagnosticCollector,
) -> None:
    dict_keys = set(dictionary) if isinstance(dictionary, dict) else set()
    res_keys = set(map_resource) if isinstance(map_resource, dict) else set()

    used_dict_keys: set[str] = set()
    used_res_keys: set[str] = set()
    for text in _iter_strings(mission):
        used_dict_keys.update(DICT_KEY_RE.findall(text))
        used_res_keys.update(RES_KEY_RE.findall(text))

    for key in sorted(used_dict_keys - dict_keys):
        diag.fail("mission", f"'{key}' is not in l10n/DEFAULT/dictionary")
    for key in sorted(used_res_keys - res_keys):
        diag.fail("mission", f"'{key}' is not in l10n/DEFAULT/mapResource")

    if isinstance(map_resource, dict):
        l10n = mission_dir / "l10n" / "DEFAULT"
        for key, filename in sorted(map_resource.items()):
            if not isinstance(filename, str) or not (l10n / filename).is_file():
                diag.fail(
                    f"mapResource.{key}",
                    f"file '{filename}' is missing from l10n/DEFAULT",
                )

    max_dict_id = mission.get("maxDictId")
    if isinstance(max_dict_id, int):
        for key in sorted(dict_keys):
            match = DICT_ID_RE.match(str(key))
            if match and int(match.group(1)) > max_dict_id:
                diag.fail(
                    f"dictionary.{key}",
                    f"ID {match.group(1)} is greater than maxDictId {max_dict_id}",
                )


# ---------------------------------------------------------------------------
# 13. Drawing options and objects
# ---------------------------------------------------------------------------

DRAWING_ROLES = {
    "Observer",
    "Instructor",
    "ForwardObserver",
    "ArtilleryCommander",
    "Spectrator",
    "Pilot",
}
DRAWING_ROLE_SIDES = {"Neutral", "Blue", "Red"}

DRAWING_OBJECT_FIELD_TYPES: dict[Any, Kind] = {
    "primitiveType": "string",
    "name": "string",
    "colorString": "string",
    "fillColorString": "string",
    "mapX": "number",
    "mapY": "number",
    "visible": "boolean",
    "layerName": "string",
    "hiddenOnPlanner": "boolean",
    "lineMode": "string",
    "polygonMode": "string",
    "style": "string",
    "closed": "boolean",
    "thickness": "number",
    "points": "table",
    "radius": "number",
    "r1": "number",
    "r2": "number",
    "width": "number",
    "height": "number",
    "angle": "number",
    "length": "number",
    "text": "string",
    "font": "string",
    "fontSize": "number",
    "borderThickness": "number",
    "file": "string",
    "scale": "number",
}
DRAWING_OBJECT_REQUIRED = (
    "primitiveType",
    "name",
    "colorString",
    "mapX",
    "mapY",
    "visible",
    "layerName",
)
# Fields required by primitiveType, or by (primitiveType, polygonMode)
DRAWING_TYPE_FIELDS: dict[Any, tuple[str, ...]] = {
    "Line": ("lineMode", "style", "closed", "thickness", "points"),
    ("Polygon", "circle"): ("style", "thickness", "radius", "fillColorString"),
    ("Polygon", "oval"): (
        "style",
        "thickness",
        "r1",
        "r2",
        "angle",
        "fillColorString",
    ),
    ("Polygon", "rect"): (
        "style",
        "thickness",
        "width",
        "height",
        "angle",
        "fillColorString",
    ),
    ("Polygon", "free"): ("style", "thickness", "points", "fillColorString"),
    ("Polygon", "arrow"): (
        "style",
        "thickness",
        "points",
        "angle",
        "length",
        "fillColorString",
    ),
    "TextBox": (
        "text",
        "font",
        "fontSize",
        "borderThickness",
        "angle",
        "fillColorString",
    ),
    "Icon": ("file", "scale", "angle"),
}
LINE_MODES = {"segments", "segment", "free"}
POLYGON_MODES = {"circle", "oval", "rect", "free", "arrow"}
LINE_STYLES = {
    "solid",
    "solid2",
    "dash",
    "dot",
    "dot2",
    "dotdash",
    "cross",
    "square",
    "triangle",
    "strongpoint",
    "wirefence",
    "boundry1",
    "boundry2",
    "boundry3",
    "boundry4",
    "boundry5",
}
COLOR_STRING_RE = re.compile(r"^0x[0-9a-fA-F]{8}$")


def _check_points(path: str, points: Any, diag: DiagnosticCollector) -> None:
    """Check an array of { x, y } points."""
    for pi, point in _items(points):
        ppath = f"{path}[{pi}]"
        if check_table(ppath, point, diag):
            check_fields(
                ppath,
                _index_map(point),
                {"x": "number", "y": "number"},
                diag,
                required=("x", "y"),
            )


def _check_drawing_object(
    path: str, obj: dict[str, Any], layer_name: Any, diag: DiagnosticCollector
) -> None:
    check_fields(
        path, obj, DRAWING_OBJECT_FIELD_TYPES, diag, required=DRAWING_OBJECT_REQUIRED
    )
    primitive = obj.get("primitiveType")
    if primitive == "Polygon":
        mode = obj.get("polygonMode")
        check_one_of(path, "polygonMode", mode, POLYGON_MODES, diag)
        type_key: Any = (primitive, mode)
    else:
        if primitive is not None:
            check_one_of(
                path,
                "primitiveType",
                primitive,
                {"Line", "Polygon", "TextBox", "Icon"},
                diag,
            )
        type_key = primitive
    for field in DRAWING_TYPE_FIELDS.get(type_key, ()):
        if field not in obj:
            diag.fail(path, f"missing required field '{field}' for {primitive}")

    if primitive == "Line" and "lineMode" in obj:
        check_one_of(path, "lineMode", obj["lineMode"], LINE_MODES, diag)
    if "style" in obj:
        check_one_of(path, "style", obj["style"], LINE_STYLES, diag)
    for field in ("colorString", "fillColorString"):
        color = obj.get(field)
        if isinstance(color, str) and not COLOR_STRING_RE.match(color):
            diag.fail(path, f"'{field}' {color!r} must be an RGBA hex string")
    if "points" in obj:
        _check_points(f"{path}.points", obj["points"], diag)

    object_layer = obj.get("layerName")
    if object_layer is not None and object_layer != layer_name:
        diag.fail(
            path,
            f"layerName {object_layer!r} does not match its layer {layer_name!r}",
        )


def check_drawings(mission: dict[str, Any], diag: DiagnosticCollector) -> None:
    """Check drawing options and objects. Drawings are ignored without options."""
    drawings = mission.get("drawings")
    if not isinstance(drawings, dict) or "options" not in drawings:
        return
    options = drawings["options"]
    opath = "mission.drawings.options"
    if not check_table(opath, options, diag):
        return
    hidden = _index_map(options).get("hiddenOnF10Map")
    hpath = f"{opath}.hiddenOnF10Map"
    if hidden is not None and check_table(hpath, hidden, diag):
        for role, sides in _index_map(hidden).items():
            rpath = f"{hpath}.{role}"
            if role not in DRAWING_ROLES:
                diag.fail(hpath, f"unknown role '{role}'")
            elif check_table(rpath, sides, diag):
                spec: dict[Any, Kind] = dict.fromkeys(DRAWING_ROLE_SIDES, "boolean")
                check_fields(rpath, _index_map(sides), spec, diag)

    for li, layer in _items(drawings.get("layers")):
        if not isinstance(layer, dict):
            continue
        lpath = f"mission.drawings.layers[{li}]"
        check_fields(
            lpath,
            layer,
            {"visible": "boolean", "name": "string", "objects": "table"},
            diag,
        )
        for oi, obj in _items(layer.get("objects")):
            obj_path = f"{lpath}.objects[{oi}]"
            if check_table(obj_path, obj, diag):
                _check_drawing_object(
                    obj_path, _index_map(obj), layer.get("name"), diag
                )


# ---------------------------------------------------------------------------
# 14. Options tables: failures, forcedOptions, groundControl, map, and others
# ---------------------------------------------------------------------------

FAILURE_FIELD_TYPES: dict[Any, Kind] = {
    "id": "string",
    "enable": "boolean",
    "prob": "number",
    "hh": "number",
    "mm": "number",
    "mmint": "number",
}

FORCED_OPTION_TYPES: dict[Any, Kind] = {
    **dict.fromkeys(
        (
            "fuel",
            "weapons",
            "immortal",
            "easyFlight",
            "easyRadar",
            "easyCommunication",
            "radio",
            "externalViews",
            "userMarks",
            "accidental_failures",
            "wakeTurbulence",
            "unrestrictedSATNAV",
        ),
        "boolean",
    ),
    "geffect": "string",
    "optionsView": "string",
    "civTraffic": "string",
}
OPTIONS_VIEWS = {
    "optview_onlymap",
    "optview_myaircraft",
    "optview_allies",
    "optview_onlyallies",
    "optview_all",
}

GROUND_CONTROL_ROLES = {
    "artillery_commander",
    "instructor",
    "observer",
    "forward_observer",
}

PICTURE_KEYS = (
    "pictureFileNameB",
    "pictureFileNameN",
    "pictureFileNameR",
    "pictureFileNameServer",
)


def check_options_tables(mission: dict[str, Any], diag: DiagnosticCollector) -> None:
    for key, failure in _items(mission.get("failures")):
        fpath = f"mission.failures[{key}]"
        if not check_table(fpath, failure, diag):
            continue
        failure = _index_map(failure)
        check_fields(fpath, failure, FAILURE_FIELD_TYPES, diag, required=("id",))
        failure_id = failure.get("id")
        if failure_id is not None and failure_id != key:
            diag.fail(fpath, f"id {_short(failure_id)} must equal its key")
        prob = failure.get("prob")
        if _is_number(prob) and not 0 <= prob <= 100:
            diag.fail(fpath, f"'prob' {prob} must be 0 to 100")

    forced = mission.get("forcedOptions")
    if isinstance(forced, dict):
        path = "mission.forcedOptions"
        check_fields(path, forced, FORCED_OPTION_TYPES, diag)
        if isinstance(forced.get("optionsView"), str):
            check_one_of(
                path, "optionsView", forced["optionsView"], OPTIONS_VIEWS, diag
            )

    ground = mission.get("groundControl")
    if isinstance(ground, dict):
        _check_ground_control(ground, diag)

    map_view = mission.get("map")
    if isinstance(map_view, dict):
        spec: dict[Any, Kind] = dict.fromkeys(("centerX", "centerY", "zoom"), "number")
        check_fields("mission.map", map_view, spec, diag)

    for key in PICTURE_KEYS:
        for i, res_key in _items(mission.get(key)):
            is_resource_key = isinstance(res_key, str) and res_key.startswith("ResKey_")
            if not is_resource_key:
                diag.fail(
                    f"mission.{key}[{i}]",
                    f"{_short(res_key)} must be a mapResource key (ResKey_...)",
                )

    for module, value in _items(mission.get("requiredModules")):
        if value != module:
            diag.fail(
                f"mission.requiredModules[{module!r}]",
                f"value {_short(value)} must repeat the key",
            )


def _check_ground_control(ground: dict[str, Any], diag: DiagnosticCollector) -> None:
    path = "mission.groundControl"
    check_fields(
        path,
        ground,
        {"isPilotControlVehicles": "boolean", "roles": "table", "passwords": "table"},
        diag,
    )
    for role, slots in _items(ground.get("roles")):
        rpath = f"{path}.roles.{role}"
        if role not in GROUND_CONTROL_ROLES:
            diag.fail(f"{path}.roles", f"unknown role '{role}'")
        elif check_table(rpath, slots, diag):
            spec: dict[Any, Kind] = dict.fromkeys(COALITION_SIDES, "number")
            check_fields(rpath, _index_map(slots), spec, diag, required=COALITION_SIDES)
    for role, hashes in _items(ground.get("passwords")):
        ppath = f"{path}.passwords.{role}"
        if role not in GROUND_CONTROL_ROLES:
            diag.fail(f"{path}.passwords", f"unknown role '{role}'")
            continue
        if not check_table(ppath, hashes, diag):
            continue
        for side, password_hash in _items(hashes):
            if side not in COALITION_SIDES:
                diag.fail(ppath, f"unknown coalition '{side}'")
            else:
                check_type(ppath, side, password_hash, "string", diag)


# ---------------------------------------------------------------------------
# 15. Weather
# ---------------------------------------------------------------------------

WEATHER_FIELD_TYPES: dict[Any, Kind] = {
    "atmosphere_type": "number",
    "type_weather": "number",
    "name": "string",
    "modifiedTime": "boolean",
    "wind": "table",
    "clouds": "table",
    "fog": "table",
    "visibility": "table",
    "season": "table",
    "groundTurbulence": "number",
    "halo": "table",
    "enable_fog": "boolean",
    "enable_dust": "boolean",
    "dust_density": "number",
    "qnh": "number",
    "cyclones": "table",
}
WEATHER_SUBTABLE_TYPES: dict[str, dict[Any, Kind]] = {
    "clouds": {
        "preset": "string",
        "base": "number",
        "thickness": "number",
        "density": "number",
        "iprecptns": "number",
    },
    "fog": {"thickness": "number", "visibility": "number"},
    "visibility": {"distance": "number"},
    "season": {"temperature": "number"},
    "halo": {"preset": "string"},
}
WIND_LEVELS = ("atGround", "at2000", "at8000")
CYCLONE_FIELDS = (
    "centerX",
    "centerZ",
    "pressure_excess",
    "pressure_spread",
    "ellipticity",
    "rotation",
)


def check_weather(mission: dict[str, Any], diag: DiagnosticCollector) -> None:
    weather = mission.get("weather")
    if not isinstance(weather, dict):
        return
    path = "mission.weather"
    check_fields(path, weather, WEATHER_FIELD_TYPES, diag)
    for key, spec in WEATHER_SUBTABLE_TYPES.items():
        sub = weather.get(key)
        if isinstance(sub, dict):
            check_fields(f"{path}.{key}", sub, spec, diag)

    wind = weather.get("wind")
    if isinstance(wind, dict):
        for level in WIND_LEVELS:
            layer = wind.get(level)
            if layer is not None and check_table(f"{path}.wind.{level}", layer, diag):
                check_fields(
                    f"{path}.wind.{level}",
                    _index_map(layer),
                    {"speed": "number", "dir": "number"},
                    diag,
                    required=("speed", "dir"),
                )

    for ci, cyclone in _items(weather.get("cyclones")):
        cpath = f"{path}.cyclones[{ci}]"
        if check_table(cpath, cyclone, diag):
            spec: dict[Any, Kind] = dict.fromkeys(CYCLONE_FIELDS, "number")
            check_fields(cpath, _index_map(cyclone), spec, diag)


# ---------------------------------------------------------------------------
# 16. Trigger zones, trigger rules, goals, and their compiled forms
# ---------------------------------------------------------------------------

ZONE_FIELD_TYPES: dict[Any, Kind] = {
    "zoneId": "integer",
    "name": "string",
    "type": "integer",
    "x": "number",
    "y": "number",
    "radius": "number",
    "verticies": "table",
    "color": "table",
    "hidden": "boolean",
    "heading": "number",
    "properties": "table",
}
ZONE_TYPE_CIRCLE = 0
ZONE_TYPE_POLYGON = 2

TRIGGER_TYPES = {"triggerStart", "triggerOnce", "triggerContinious", "triggerFront"}
TRIGGER_RULE_FIELD_TYPES: dict[Any, Kind] = {
    "rules": "table",
    "eventlist": "string",
    "comment": "string",
    "predicate": "string",
    "actions": "table",
    "colorItem": "string",
}

GOAL_SIDES = {"OFFLINE", "BLUE", "RED"}
GOAL_FIELD_TYPES: dict[Any, Kind] = {
    "rules": "table",
    "side": "string",
    "score": "number",
    "predicate": "string",
    "comment": "string",
}

# Text fields may be given as their KeyDict_ form instead
DICT_TEXT_FIELDS = {"text", "radiotext", "comment"}

# Predicate fields that name a unit, group, or zone by ID
UNIT_REF_FIELDS = {"unit", "zoneunit"}
GROUP_REF_FIELDS = {"group"}
ZONE_REF_FIELDS = {"zone"}

CONDITION_FIELDS: dict[str, tuple[str, ...]] = {
    "c_unit_damaged": ("unit",),
    "c_unit_alive": ("unit",),
    "c_unit_dead": ("unit",),
    "c_group_alive": ("group",),
    "c_group_dead": ("group",),
    "c_time_after": ("seconds",),
    "c_time_before": ("seconds",),
    "c_absolute_time_after": ("seconds",),
    "c_absolute_time_before": ("seconds",),
    "c_flag_is_true": ("flag",),
    "c_flag_is_false": ("flag",),
    "c_flag_more": ("flag", "value"),
    "c_flag_less": ("flag", "value"),
    "c_flag_less_flag": ("flag", "flag2"),
    "c_flag_equals": ("flag", "value"),
    "c_flag_equals_flag": ("flag", "flag2"),
    "c_time_since_flag": ("flag", "seconds"),
    "c_bomb_in_zone": ("typebomb", "numbombs", "zone"),
    "c_dead_zone": ("zone",),
    "c_missile_in_zone": ("typemissile", "nummissiles", "zone"),
    "c_mlrs_in_zone": ("typemlrs", "nummissiles", "zone"),
    "c_unit_in_zone": ("unit", "zone"),
    "c_unit_out_zone": ("unit", "zone"),
    "c_unit_in_zone_unit": ("unit", "zone", "zoneunit"),
    "c_unit_out_zone_unit": ("unit", "zone", "zoneunit"),
    "c_random_less": ("percent",),
    "c_unit_altitude_higher": ("unit", "altitude"),
    "c_unit_altitude_lower": ("unit", "altitude"),
    "c_unit_altitude_higher_AGL": ("unit", "altitude"),
    "c_unit_altitude_lower_AGL": ("unit", "altitude"),
    "c_unit_speed_higher": ("unit", "speedU"),
    "c_unit_speed_lower": ("unit", "speedU"),
    "c_unit_heading": ("unit", "min_unit_heading", "max_unit_heading"),
    "c_unit_pitch": ("unit", "min_unit_pitch", "max_unit_pitch"),
    "c_unit_bank": ("unit", "min_unit_bank", "max_unit_bank"),
    "c_unit_vertical_speed": (
        "unit",
        "min_unit_vertical_speed",
        "max_unit_vertical_speed",
    ),
    "c_mission_score_higher": ("coalitionlist", "score"),
    "c_mission_score_lower": ("coalitionlist", "score"),
    "c_coalition_has_airdrome": ("coalitionlist", "airdromelist"),
    "c_coalition_has_helipad": ("coalitionlist", "helipadlist"),
    "c_cockpit_highlight_visible": ("highlight_id",),
    "c_argument_in_range": ("argument", "_min", "_max", "COCKPIT_ADDITIONAL_PLUGIN"),
    "c_cockpit_param_in_range": ("cockpit_param", "_min2", "_max2"),
    "c_cockpit_param_equal_to": ("cockpit_param", "value_text"),
    "c_cockpit_param_is_equal_to_another": ("cockpit_param", "cockpit_param2"),
    "c_indication_txt_equal_to": ("indicator_id", "element_name", "element_value"),
    "c_all_of_group_in_zone": ("group", "zone"),
    "c_all_of_group_out_zone": ("group", "zone"),
    "c_part_of_group_in_zone": ("group", "zone"),
    "c_cargo_unhooked_in_zone": ("cargo", "zone"),
    "c_part_of_group_out_zone": ("group", "zone"),
    "c_all_of_coalition_in_zone": ("coalitionlist", "zone", "unitType"),
    "c_all_of_coalition_out_zone": ("coalitionlist", "zone", "unitType"),
    "c_part_of_coalition_in_zone": ("coalitionlist", "zone", "unitType"),
    "c_part_of_coalition_out_zone": ("coalitionlist", "zone", "unitType"),
    "c_player_score_more": ("scores",),
    "c_player_score_less": ("scores",),
    "c_group_life_less": ("group", "percent"),
    "c_unit_life_less": ("unit", "percent"),
    "c_unit_argument_in_range": ("unit", "argument", "_min", "_max"),
    "c_player_unit_argument_in_range": ("argument", "_min", "_max"),
    "c_predicate": ("text",),
    "c_signal_flare_in_zone": ("flare_color", "numflares", "zone"),
    "c_unit_hit": ("unit", "numhits"),
    "c_unit_fuel_less": ("unit", "fuel_percent"),
    "c_unit_fuel_higher": ("unit", "fuel_percent"),
    "c_group_member_fuel_less": ("group", "fuel_percent", "members_number"),
    "c_group_member_fuel_higher": ("group", "fuel_percent", "members_number"),
}

_PICTURE_FIELDS = (
    "file",
    "seconds",
    "clearview",
    "start_delay",
    "horzAlignment",
    "vertAlignment",
    "size",
    "size_units",
    "picture_effect",
)

ACTION_FIELDS: dict[str, tuple[str, ...]] = {
    "a_out_text_delay": ("text", "seconds", "clearview", "start_delay"),
    "a_out_text_delay_s": (
        "coalitionlist",
        "text",
        "seconds",
        "clearview",
        "start_delay",
    ),
    "a_out_text_delay_g": ("group", "text", "seconds", "clearview", "start_delay"),
    "a_out_text_delay_u": ("unit", "text", "seconds", "clearview", "start_delay"),
    "a_out_text_delay_c": (
        "countrylist",
        "text",
        "seconds",
        "clearview",
        "start_delay",
    ),
    "a_set_carrier_illumination_mode": ("unit", "lightsMode"),
    "a_mark_to_all": ("value", "text", "zone", "readonly", "comment"),
    "a_mark_to_coalition": (
        "value",
        "text",
        "zone",
        "coalitionlist",
        "readonly",
        "comment",
    ),
    "a_mark_to_group": ("value", "text", "zone", "group", "readonly", "comment"),
    "a_remove_mark": ("value",),
    "a_set_flag": ("flag",),
    "a_clear_flag": ("flag",),
    "a_set_flag_value": ("flag", "value"),
    "a_set_flag_random": ("flag", "min_value", "max_value"),
    "a_inc_flag": ("flag", "value"),
    "a_dec_flag": ("flag", "value"),
    "a_user_draw_show": ("coalitionlist", "rolelist"),
    "a_user_draw_hide": ("coalitionlist", "rolelist"),
    "a_out_picture": _PICTURE_FIELDS,
    "a_out_picture_stop": (),
    "a_out_picture_s": (*_PICTURE_FIELDS, "coalitionlist"),
    "a_out_picture_g": (*_PICTURE_FIELDS, "group"),
    "a_out_picture_u": (*_PICTURE_FIELDS, "unit"),
    "a_out_picture_c": (*_PICTURE_FIELDS, "countrylist"),
    "a_out_sound": ("file", "start_delay"),
    "a_out_sound_stop": (),
    "a_out_sound_s": ("coalitionlist", "file", "start_delay"),
    "a_out_sound_g": ("group", "file", "start_delay"),
    "a_out_sound_u": ("unit", "file", "start_delay"),
    "a_out_sound_c": ("countrylist", "file", "start_delay"),
    "a_activate_group": ("group",),
    "a_activate_static": ("group",),
    "a_fall_in_template": ("group", "template"),
    "a_deactivate_group": ("group",),
    "a_end_mission": ("winner", "text", "start_delay"),
    "a_qmg_end_mission": ("winner", "start_delay"),
    "a_set_failure": ("failure", "probability", "random_pause"),
    "a_set_ATC_silent_mode": ("object", "silent"),
    "a_set_internal_cargo": ("cargo_mass",),
    "a_set_internal_cargo_unit": ("unit", "cargo_mass"),
    "a_explosion": ("zone", "altitude", "volume"),
    "a_explosion_unit": ("unit", "volume"),
    "a_explosion_marker": ("zone", "altitude", "color", "name"),
    "a_explosion_marker_unit": ("unit", "color", "name"),
    "a_aircraft_ctf_color_tag": ("unit", "color"),
    "a_effect_smoke": ("zone", "preset", "density", "name"),
    "a_effect_smoke_stop": ("name",),
    "a_illumination_bomb": ("zone", "altitude"),
    "a_signal_flare": ("zone", "altitude", "color", "bearing"),
    "a_signal_flare_unit": ("unit", "color", "bearing"),
    "a_play_argument": ("object", "argument", "start", "stop", "speed"),
    "a_load_mission": ("file",),
    "a_mission_restart": (),
    "a_mission_pause": (),
    "a_mission_resume": (),
    "a_cockpit_highlight": (
        "highlight_id",
        "element_name",
        "size_of_box",
        "COCKPIT_ADDITIONAL_PLUGIN",
    ),
    "a_cockpit_highlight_position": (
        "highlight_id",
        "in_cockpit_position_x",
        "in_cockpit_position_y",
        "in_cockpit_position_z",
        "size_of_box_x",
        "size_of_box_y",
        "size_of_box_z",
    ),
    "a_cockpit_highlight_indication": (
        "highlight_id",
        "indicator_id",
        "element_name",
        "size_of_box",
        "COCKPIT_ADDITIONAL_PLUGIN",
    ),
    "a_cockpit_remove_highlight": ("highlight_id",),
    "c_start_wait_for_user": ("flag", "flag_back"),
    "c_stop_wait_for_user": (),
    "a_set_command": ("command",),
    "a_set_command_with_value": ("command", "value"),
    "a_start_listen_command": (
        "command",
        "flag",
        "hit_count",
        "min_value",
        "max_value",
        "cockpit_device",
    ),
    "a_start_listen_event": ("event", "flag"),
    "a_cockpit_perform_clickable_action": (
        "cockpit_device",
        "command",
        "value",
        "COCKPIT_ADDITIONAL_PLUGIN",
    ),
    "a_cockpit_param_save_as": ("source", "destination"),
    "a_add_radio_item": ("radiotext", "flag", "value"),
    "a_remove_radio_item": ("radiotext",),
    "a_add_radio_item_for_coalition": ("coalitionlist", "radiotext", "flag", "value"),
    "a_remove_radio_item_for_coalition": ("coalitionlist", "radiotext"),
    "a_add_radio_item_for_group": ("group", "radiotext", "flag", "value"),
    "a_remove_radio_item_for_group": ("group", "radiotext"),
    "a_group_stop": ("group",),
    "a_group_resume": ("group",),
    "a_group_on": ("group",),
    "a_group_off": ("group",),
    "a_group_controllable_on": ("group",),
    "a_group_controllable_off": ("group",),
    "a_unit_on": ("unit",),
    "a_unit_off": ("unit",),
    "a_unit_set_life_percentage": ("unit", "life_percents"),
    "a_unit_emission_on": ("unit",),
    "a_unit_emission_off": ("unit",),
    "a_set_ai_task": ("set_ai_task",),
    "a_ai_task": ("ai_task",),
    "a_prevent_controls_synchronization": ("value",),
    "a_radio_transmission": (
        "file",
        "zone",
        "modulation",
        "loop",
        "frequency",
        "power",
        "name",
        "start_delay",
        "mic_effects",
        "squelch_effects",
        "text",
        "subtitles_duration",
    ),
    "a_stop_radio_transmission": ("name",),
    "a_show_helper_gate": ("x", "z", "y", "course"),
    "a_show_route_gates_for_unit": ("unit", "flag"),
    "a_route_gates_set_current_point": ("unit", "number"),
    "a_set_briefing": ("coalitionlist", "file", "text"),
    "a_do_script": ("text",),
    "a_do_script_file": ("file",),
    "a_cockpit_push_actor": ("number",),
    "a_cockpit_pop_actor": (),
    "a_cockpit_lock_player_seat": ("number",),
    "a_cockpit_unlock_player_seat": (),
    "a_shelling_zone": ("zone", "TNT", "shells_count"),
    "a_scenery_destruction_zone": ("zone", "destruction_level"),
    "a_remove_scene_objects": ("zone", "objects_mask"),
    "a_zone_increment_resize": ("zone", "meters"),
    "a_unit_highlight": ("unit", "value"),
    "a_set_visible_draw": ("drawObject", "value"),
}


class MissionIndex:
    """IDs that trigger predicates can refer to."""

    def __init__(self, mission: dict[str, Any]) -> None:
        self.unit_ids: set[Any] = set()
        # groupId -> the group's triggered actions (tasks), keyed by number
        self.group_tasks: dict[Any, dict[Any, Any]] = {}
        for *_, group in iter_groups(mission):
            self.group_tasks[group.get("groupId")] = _index_map(group.get("tasks"))
            for _, unit in _items(group.get("units")):
                if isinstance(unit, dict):
                    self.unit_ids.add(unit.get("unitId"))
        triggers = mission.get("triggers")
        zones = triggers.get("zones") if isinstance(triggers, dict) else None
        self.zone_ids = {
            zone.get("zoneId") for _, zone in _items(zones) if isinstance(zone, dict)
        }


def check_trigger_zones(mission: dict[str, Any], diag: DiagnosticCollector) -> None:
    triggers = mission.get("triggers")
    if not isinstance(triggers, dict):
        return
    zones = triggers.get("zones")
    if zones is None:
        return
    if not check_table("mission.triggers.zones", zones, diag):
        return
    seen: dict[Any, str] = {}
    for zi, zone in _items(zones):
        zpath = f"mission.triggers.zones[{zi}]"
        if not check_table(zpath, zone, diag):
            continue
        zone = _index_map(zone)
        check_fields(
            zpath,
            zone,
            ZONE_FIELD_TYPES,
            diag,
            required=("zoneId", "name", "type", "x", "y"),
        )
        zone_id = zone.get("zoneId")
        if zone_id in seen:
            diag.fail(
                zpath, f"duplicate zoneId {zone_id} (first seen at {seen[zone_id]})"
            )
        elif zone_id is not None:
            seen[zone_id] = zpath

        zone_type = zone.get("type")
        if zone_type is not None:
            check_one_of(
                zpath, "type", zone_type, {ZONE_TYPE_CIRCLE, ZONE_TYPE_POLYGON}, diag
            )
        if zone_type == ZONE_TYPE_CIRCLE and "radius" not in zone:
            diag.fail(zpath, "circle zone needs 'radius'")
        if zone_type == ZONE_TYPE_POLYGON:
            vertices = _index_map(zone.get("verticies"))
            if len(vertices) < 3:
                diag.fail(zpath, "polygon zone needs at least 3 'verticies'")
            _check_points(f"{zpath}.verticies", zone.get("verticies"), diag)

        color = zone.get("color")
        if isinstance(color, dict | list):
            values = list(_index_map(color).values())
            color_is_valid = len(values) == 4 and all(
                _is_number(v) and 0 <= v <= 1 for v in values
            )
            if not color_is_valid:
                diag.fail(zpath, "'color' must be four numbers from 0 to 1")

        for pi, prop in _items(zone.get("properties")):
            ppath = f"{zpath}.properties[{pi}]"
            if check_table(ppath, prop, diag):
                spec: dict[Any, Kind] = {"key": "string", "value": "string"}
                check_fields(
                    ppath, _index_map(prop), spec, diag, required=("key", "value")
                )


def _check_predicate(
    path: str,
    entry: dict[str, Any],
    known: dict[str, tuple[str, ...]],
    index: MissionIndex,
    diag: DiagnosticCollector,
) -> None:
    """Check a condition or action: a known predicate with its fields."""
    predicate = entry.get("predicate")
    if predicate is None:
        diag.fail(path, "missing required field 'predicate'")
        return
    if predicate not in known:
        msg = f"unknown predicate {_short(predicate)}"
        suggestion = suggest_field(str(predicate), set(known))
        if suggestion:
            msg += f" (did you mean '{suggestion}'?)"
        diag.fail(path, msg)
        return

    for field in known[predicate]:
        has_dict_form = field in DICT_TEXT_FIELDS and f"KeyDict_{field}" in entry
        if field not in entry and not has_dict_form:
            diag.fail(path, f"{predicate} needs field '{field}'")
            continue
        value = entry.get(field)
        if field in UNIT_REF_FIELDS and value not in index.unit_ids:
            diag.fail(path, f"'{field}' {_short(value)} is not a unitId in the mission")
        elif field in GROUP_REF_FIELDS and value not in index.group_tasks:
            diag.fail(
                path, f"'{field}' {_short(value)} is not a groupId in the mission"
            )
        elif field in ZONE_REF_FIELDS and value not in index.zone_ids:
            diag.fail(path, f"'{field}' {_short(value)} is not a zoneId in the mission")
        elif field in ("ai_task", "set_ai_task"):
            _check_ai_task_ref(path, field, value, index, diag)


def _check_ai_task_ref(
    path: str, field: str, value: Any, index: MissionIndex, diag: DiagnosticCollector
) -> None:
    """ai_task is { groupId, taskNumber }, an entry in the group's tasks."""
    values = list(_index_map(value).values())
    if len(values) != 2:
        diag.fail(path, f"'{field}' must be {{ groupId, taskNumber }}")
        return
    group_id, task_number = values
    tasks = index.group_tasks.get(group_id)
    if tasks is None:
        diag.fail(path, f"'{field}' group {_short(group_id)} is not in the mission")
    elif task_number not in tasks:
        diag.fail(
            path,
            f"'{field}' task {_short(task_number)} is not in group {group_id}'s tasks",
        )


def _check_conditions(
    path: str, rules: Any, index: MissionIndex, diag: DiagnosticCollector
) -> None:
    for ri, rule in _items(rules):
        rpath = f"{path}[{ri}]"
        if not check_table(rpath, rule, diag):
            continue
        rule = _index_map(rule)
        if rule.get("predicate") == "or":
            continue
        _check_predicate(rpath, rule, CONDITION_FIELDS, index, diag)


def check_trigrules(mission: dict[str, Any], diag: DiagnosticCollector) -> None:
    index = MissionIndex(mission)
    for ti, trigger in _items(mission.get("trigrules")):
        tpath = f"mission.trigrules[{ti}]"
        if not check_table(tpath, trigger, diag):
            continue
        trigger = _index_map(trigger)
        check_fields(
            tpath,
            trigger,
            TRIGGER_RULE_FIELD_TYPES,
            diag,
            required=("predicate", "rules", "actions"),
        )
        if "predicate" in trigger:
            check_one_of(tpath, "predicate", trigger["predicate"], TRIGGER_TYPES, diag)
        _check_conditions(f"{tpath}.rules", trigger.get("rules"), index, diag)
        for ai, action in _items(trigger.get("actions")):
            apath = f"{tpath}.actions[{ai}]"
            if check_table(apath, action, diag):
                _check_predicate(apath, _index_map(action), ACTION_FIELDS, index, diag)

    for gi, goal in _items(mission.get("goals")):
        gpath = f"mission.goals[{gi}]"
        if not check_table(gpath, goal, diag):
            continue
        goal = _index_map(goal)
        check_fields(
            gpath,
            goal,
            GOAL_FIELD_TYPES,
            diag,
            required=("rules", "side", "score", "predicate"),
        )
        if "side" in goal:
            check_one_of(gpath, "side", goal["side"], GOAL_SIDES, diag)
        if "predicate" in goal and goal["predicate"] != "score":
            diag.fail(gpath, f"'predicate' {_short(goal['predicate'])} must be 'score'")
        score = goal.get("score")
        if _is_number(score) and not -100 <= score <= 100:
            diag.fail(gpath, f"'score' {score} must be -100 to 100")
        _check_conditions(f"{gpath}.rules", goal.get("rules"), index, diag)


def _check_source_table(
    path: str, table: Any, keys: set[Any] | None, diag: DiagnosticCollector
) -> None:
    """Check a table of compiled Lua source strings, optionally against its keys."""
    if not check_table(path, table, diag):
        return
    entries = _index_map(table)
    for key, source in entries.items():
        check_type(path, f"[{key}]", source, "string", diag)
    if keys is not None and set(entries) != keys:
        expected = ", ".join(str(k) for k in sorted(keys)) or "none"
        actual = ", ".join(str(k) for k in sorted(entries, key=str)) or "none"
        diag.fail(path, f"has entries [{actual}], expected [{expected}]")


def _trigger_check_source(index: Any) -> str:
    return (
        f"if mission.trig.conditions[{index}]() then "
        f"mission.trig.actions[{index}]() end"
    )


def _front_trigger_check_source(index: Any) -> str:
    return (
        f"if mission.trig.conditions[{index}]() then "
        f"if not mission.trig.flag[{index}] then mission.trig.actions[{index}](); "
        f"mission.trig.flag[{index}] = true;end; "
        f"else mission.trig.flag[{index}] = false; end;"
    )


def check_trigger_dispatch(
    trig: dict[str, Any], trigrules: dict[Any, Any], diag: DiagnosticCollector
) -> None:
    """Each trigger has one check in func, funcStartup, or events, as the ME saves.

    A trigger with an eventlist is checked on that event, a triggerStart trigger
    at startup, and any other trigger repeatedly. A triggerOnce trigger's actions
    end by clearing its own check.
    """
    tables: dict[str, dict[Any, Any]] = {
        "func": _index_map(trig.get("func")),
        "funcStartup": _index_map(trig.get("funcStartup")),
    }
    for event, checks in _index_map(trig.get("events")).items():
        tables[f"events[{event!r}]"] = _index_map(checks)
    actions = _index_map(trig.get("actions"))

    for index, trigger in trigrules.items():
        if not isinstance(trigger, dict):
            continue
        predicate = trigger.get("predicate")
        event = trigger.get("eventlist") or ""
        if event:
            expected_table = f"events[{event!r}]"
            clear = f'mission.trig.events["{event}"][{index}]=nil;'
        elif predicate == "triggerStart":
            expected_table = "funcStartup"
            clear = None
        else:
            expected_table = "func"
            clear = f"mission.trig.func[{index}]=nil;"
        if predicate == "triggerFront" and not event:
            expected_source = _front_trigger_check_source(index)
        else:
            expected_source = _trigger_check_source(index)

        tpath = f"mission.trig.{expected_table}[{index}]"
        for name, table in tables.items():
            if name != expected_table and index in table:
                diag.fail(
                    f"mission.trig.{name}[{index}]",
                    f"trigger {index} ({predicate}) belongs in "
                    f"mission.trig.{expected_table}",
                )
        source = tables.get(expected_table, {}).get(index)
        if source is None:
            diag.fail(tpath, f"missing the check for trigger {index} ({predicate})")
        elif isinstance(source, str) and source != expected_source:
            diag.fail(tpath, f"must be {expected_source!r}")

        action = actions.get(index)
        clears_itself = not isinstance(action, str) or action.rstrip().endswith(
            clear or ""
        )
        if predicate == "triggerOnce" and not clears_itself:
            diag.fail(f"mission.trig.actions[{index}]", f"must end with {clear!r}")


def check_compiled_triggers(mission: dict[str, Any], diag: DiagnosticCollector) -> None:
    """trig and result must match trigrules and goals, entry for entry."""
    trig = mission.get("trig")
    trigrules = mission.get("trigrules")
    if isinstance(trig, dict):
        trigger_keys = set(_index_map(trigrules)) if "trigrules" in mission else None
        for field in ("conditions", "actions"):
            if field in trig:
                _check_source_table(
                    f"mission.trig.{field}", trig[field], trigger_keys, diag
                )
            elif trigger_keys:
                diag.fail("mission.trig", f"missing '{field}'")
        for field in ("func", "funcStartup", "custom", "customStartup"):
            if field in trig:
                _check_source_table(f"mission.trig.{field}", trig[field], None, diag)
        flag = trig.get("flag")
        if flag is not None and check_table("mission.trig.flag", flag, diag):
            flags = _index_map(flag)
            for key, value in flags.items():
                check_type("mission.trig.flag", f"[{key}]", value, "boolean", diag)
            if trigger_keys is not None and set(flags) != trigger_keys:
                diag.fail("mission.trig.flag", "must have one entry per trigger")
        for event, checks in _items(trig.get("events")):
            _check_source_table(f"mission.trig.events[{event!r}]", checks, None, diag)
        if trigger_keys is not None:
            check_trigger_dispatch(trig, _index_map(trigrules), diag)

    result = mission.get("result")
    goals = _index_map(mission.get("goals"))
    if not isinstance(result, dict):
        return
    total = result.get("total")
    if total is None:
        diag.fail("mission.result", "missing required field 'total'")
    elif check_type("mission.result", "total", total, "integer", diag):
        total_matches_goals = total == len(goals)
        if not total_matches_goals:
            diag.fail(
                "mission.result",
                f"'total' {total} must equal the number of goals ({len(goals)})",
            )
    for side in ("offline", "blue", "red"):
        spath = f"mission.result.{side}"
        side_table = result.get(side)
        if side_table is None:
            diag.fail("mission.result", f"missing required field '{side}'")
            continue
        if not isinstance(side_table, dict):
            diag.fail(spath, f"must be a table, got {_short(side_table)}")
            continue
        goal_keys = {
            gi
            for gi, goal in goals.items()
            if isinstance(goal, dict) and str(goal.get("side", "")).lower() == side
        }
        for field in ("conditions", "actions", "func"):
            if field not in side_table:
                diag.fail(spath, f"missing required field '{field}'")
            else:
                _check_source_table(
                    f"{spath}.{field}", side_table[field], goal_keys, diag
                )


# ---------------------------------------------------------------------------
# 17. Options file
# ---------------------------------------------------------------------------

OPTIONS_FIELD_TYPES: dict[Any, Kind] = {
    "playerName": "string",
    "difficulty": "table",
    "graphics": "table",
    "miscellaneous": "table",
    "sound": "table",
    "views": "table",
    "VR": "table",
    "plugins": "table",
    "format": "number",
}


def check_options_file(options: Any, diag: DiagnosticCollector) -> None:
    if check_table("options", options, diag):
        check_fields("options", _index_map(options), OPTIONS_FIELD_TYPES, diag)


# ---------------------------------------------------------------------------
# CLI entry point
# ---------------------------------------------------------------------------


def run_checks(mission_dir: Path) -> int:
    """Run all validation checks on the given mission directory. Returns exit code."""
    diag = DiagnosticCollector()
    log.info("checking mission", path=str(mission_dir))

    parsed = check_files(mission_dir, diag)

    mission_data = parsed.get("mission")
    warehouses_data = parsed.get("warehouses")
    theatre_text = parsed.get("theatre")

    if isinstance(mission_data, dict):
        check_mission_schema(mission_data, theatre_text, diag)
    if "options" in parsed:
        check_options_file(parsed["options"], diag)

    warehouse_ids: set[int] = set()
    if isinstance(warehouses_data, dict):
        normalize_warehouses(warehouses_data)
        warehouse_ids = check_warehouse_schema(warehouses_data, diag)

    if isinstance(mission_data, dict):
        check_groups_and_units(mission_data, diag)
        if isinstance(warehouses_data, dict):
            check_dyn_spawn_templates(mission_data, warehouses_data, diag)
        check_id_uniqueness(mission_data, diag)
        check_airfield_consistency(mission_data, warehouse_ids, diag)
        check_coalition_countries(mission_data, diag)
        check_parking_starts(mission_data, diag)
        check_tacan_beacons(mission_data, diag)
        check_drawing_layers(mission_data, diag)
        check_drawings(mission_data, diag)
        check_options_tables(mission_data, diag)
        check_weather(mission_data, diag)
        check_trigger_zones(mission_data, diag)
        check_trigrules(mission_data, diag)
        check_compiled_triggers(mission_data, diag)
        if isinstance(warehouses_data, dict):
            check_warehouse_units(mission_data, warehouses_data, diag)
        check_references(
            mission_dir,
            mission_data,
            parsed.get(os.path.join("l10n", "DEFAULT", "dictionary")),
            parsed.get(os.path.join("l10n", "DEFAULT", "mapResource")),
            diag,
        )

    diag.print_report()
    return 1 if diag.has_failures() else 0


def main() -> int:
    parser = argparse.ArgumentParser(
        prog="check-mission",
        description="Validate a DCS mission directory or .miz file",
    )
    sub = parser.add_subparsers(dest="command")
    check_parser = sub.add_parser("check", help="Run validation checks")
    check_parser.add_argument(
        "path",
        type=Path,
        help="Path to a mission directory or .miz file",
    )
    args = parser.parse_args()
    structlog.configure(logger_factory=structlog.PrintLoggerFactory(sys.stderr))

    if args.command != "check":
        parser.print_help()
        return 2

    target: Path = args.path
    if not target.exists():
        log.error("path does not exist", path=str(target))
        return 2

    if target.is_file() and target.suffix == ".miz":
        with tempfile.TemporaryDirectory() as tmpdir:
            log.info("extracting mission", path=str(target))
            with zipfile.ZipFile(target, "r") as zf:
                zf.extractall(tmpdir)
            return run_checks(Path(tmpdir))
    elif target.is_dir():
        return run_checks(target)
    else:
        log.error("path must be a directory or .miz file", path=str(target))
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
