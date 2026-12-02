"""The warehouses file."""

from __future__ import annotations

from ..diagnostics import DiagnosticCollector
from ..lua import LuaKey, LuaValue, contains, is_integer, is_key
from ..schema import OneOf, Spec, Table, check_fields, suggest_field
from ..walk import index_map, iter_groups, iter_items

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


WAREHOUSE_COALITIONS = {"BLUE", "RED", "NEUTRAL"}
SUPPLIER_TYPES = frozenset({"airports", "warehouses"})

FUEL = Table({"InitFuel": "number"}, required=("InitFuel",))

AIRCRAFT_STOCK = Table(
    {
        "initialAmount": "number",
        "unlimited": "boolean",
        "linkDynTempl": "number",
        "wsType": "table",
    },
    many=True,
)

WAREHOUSE_SPEC: dict[LuaKey, Spec] = {
    "coalition": "string",
    "unlimitedAircrafts": "boolean",
    "unlimitedFuel": "boolean",
    "unlimitedMunitions": "boolean",
    "OperatingLevel_Air": "number",
    "OperatingLevel_Eqp": "number",
    "OperatingLevel_Fuel": "number",
    "jet_fuel": FUEL,
    "gasoline": FUEL,
    "methanol_mixture": FUEL,
    "diesel": FUEL,
    "speed": "number",
    "periodicity": "number",
    "size": "number",
    "suppliers": Table(
        {"Id": "integer", "type": OneOf("string", SUPPLIER_TYPES)},
        required=("Id", "type"),
        many=True,
    ),
    "aircrafts": Table({"planes": AIRCRAFT_STOCK, "helicopters": AIRCRAFT_STOCK}),
    "weapons": Table(
        # _check_warehouse_values checks wsType
        {"initialAmount": "number"},
        required=("wsType", "initialAmount"),
        many=True,
    ),
    "dynamicSpawn": "boolean",
    "allowHotStart": "boolean",
    "dynamicCargo": "boolean",
    "voip": "boolean",
}


def _ws_type_is_valid(ws: object) -> bool:
    values = list(index_map(ws).values()) if isinstance(ws, dict | list) else []
    return len(values) == 4 and all(is_integer(v) for v in values)


def _check_warehouse_values(
    path: str, entry: dict[LuaKey, LuaValue], diag: DiagnosticCollector
) -> None:
    """Check field types and values of one warehouse entry."""
    check_fields(path, entry, WAREHOUSE_SPEC, diag)

    # The game accepts the coalition in any case
    coalition = entry.get("coalition")
    if isinstance(coalition, str) and coalition.upper() not in WAREHOUSE_COALITIONS:
        # Some shipped missions use "neutrals"
        diag.warn(path, f"coalition '{coalition}' must be BLUE, RED, or NEUTRAL")

    for wi, weapon in iter_items(entry.get("weapons")):
        ws_type = index_map(weapon).get("wsType")
        if ws_type is not None and not _ws_type_is_valid(ws_type):
            wpath = f"{path}.weapons[{wi}]"
            diag.fail(wpath, "'wsType' must be a table of four integers")


def _check_warehouse_entry(
    path: str, entry: dict[LuaKey, LuaValue], diag: DiagnosticCollector
) -> None:
    """Validate one airport or ship warehouse entry."""
    if "coalition" not in entry:
        diag.fail(path, "missing required field 'coalition'")
    _check_warehouse_values(path, entry, diag)

    for field in sorted(entry, key=str):
        if field not in KNOWN_WAREHOUSE_FIELDS:
            suggestion = suggest_field(str(field), KNOWN_WAREHOUSE_FIELDS)
            msg = f"unknown field '{field}'"
            if suggestion:
                msg += f" (did you mean '{suggestion}'?)"
            # The game ignores unknown fields, such as the old 'fuel'
            diag.warn(path, msg)

    aircrafts = entry.get("aircrafts")
    if not isinstance(aircrafts, dict):
        return
    for category in sorted(aircrafts, key=str):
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
            for field in sorted(item, key=str):
                if field not in KNOWN_AIRCRAFT_STOCK_FIELDS:
                    suggestion = suggest_field(str(field), KNOWN_AIRCRAFT_STOCK_FIELDS)
                    msg = f"unknown field '{field}'"
                    if suggestion:
                        msg += f" (did you mean '{suggestion}'?)"
                    diag.warn(f"{path}.aircrafts.{category}[{type_name}]", msg)


def normalize_warehouses(warehouses: dict[LuaKey, LuaValue]) -> None:
    """Key ``airports`` and ``warehouses`` by ID when luadata parsed them as lists.

    luadata parses a Lua table keyed 1..n as a sequence (a Python list). Warehouse
    tables are keyed by airport ID or unit ID, so convert them back.
    """
    for key in ("airports", "warehouses"):
        value = warehouses.get(key)
        if isinstance(value, list):
            warehouses[key] = dict(enumerate(value, start=1))


def check_warehouse_schema(
    warehouses: dict[LuaKey, LuaValue], diag: DiagnosticCollector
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


def _check_suppliers(
    warehouses: dict[LuaKey, LuaValue], diag: DiagnosticCollector
) -> None:
    """Each supplier must name an existing airports or warehouses entry."""
    for table_name in ("airports", "warehouses"):
        for key, entry in iter_items(warehouses.get(table_name)):
            if not isinstance(entry, dict):
                continue
            for si, supplier in iter_items(entry.get("suppliers")):
                if not isinstance(supplier, dict):
                    continue
                supplier_type = supplier.get("type")
                supplier_id = supplier.get("Id")
                targets = (
                    warehouses.get(supplier_type) if is_key(supplier_type) else None
                )
                if not contains(SUPPLIER_TYPES, supplier_type) or supplier_id is None:
                    continue
                target_exists = isinstance(targets, dict) and contains(
                    targets, supplier_id
                )
                if not target_exists:
                    diag.fail(
                        f"warehouses.{table_name}[{key}].suppliers[{si}]",
                        f"supplier {supplier_type}[{supplier_id}] does not exist",
                    )


def check_warehouse_units(
    mission: dict[LuaKey, LuaValue],
    warehouses: dict[LuaKey, LuaValue],
    diag: DiagnosticCollector,
) -> None:
    """warehouses.warehouses is keyed by the unitId of a ship or static unit."""
    host_units: set[LuaKey] = set()
    for _side, category, _ci, _gi, _path, group in iter_groups(mission):
        if category not in ("ship", "static"):
            continue
        for _ui, unit in iter_items(group.get("units")):
            unit_id = unit.get("unitId") if isinstance(unit, dict) else None
            if is_key(unit_id):
                host_units.add(unit_id)
    unit_warehouses = warehouses.get("warehouses")
    if not isinstance(unit_warehouses, dict):
        return
    for uid in unit_warehouses:
        if uid not in host_units:
            # Shipped missions keep warehouses of deleted units; the game ignores them
            diag.warn(
                f"warehouses.warehouses[{uid}]",
                f"unitId {uid} is not a ship or static unit in the mission",
            )
