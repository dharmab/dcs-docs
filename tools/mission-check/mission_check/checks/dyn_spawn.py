"""Dynamic spawn templates."""

from __future__ import annotations

from ..diagnostics import DiagnosticCollector
from ..lua import LuaKey, LuaValue, contains, is_key
from ..walk import iter_groups, iter_items


def _coalition_label(side: str) -> str:
    """Map coalition side name to the label used in warehouse entries."""
    return side.upper()


def check_dyn_spawn_templates(
    mission: dict[LuaKey, LuaValue],
    warehouses: dict[LuaKey, LuaValue],
    diag: DiagnosticCollector,
) -> None:
    """Check dynamic spawn templates and the warehouse stock that uses them.

    A broken template only breaks its dynamic spawn slot, and shipped missions
    have some, so these are warnings.
    """
    diag = diag.lenient()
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
    ship_units: set[LuaKey] = set()
    template_types: dict[LuaKey, LuaValue | None] = {}
    for _side, category, _ci, _gi, _path, group in iter_groups(mission):
        for _ui, unit in iter_items(group.get("units") or {}):
            if not isinstance(unit, dict):
                continue
            is_ship = category == "ship"
            is_farp = category == "static" and unit.get("category") == "Heliports"
            unit_id = unit.get("unitId")
            if (is_ship or is_farp) and is_key(unit_id):
                ship_units.add(unit_id)
            group_id = group.get("groupId")
            if group.get("dynSpawnTemplate") and is_key(group_id):
                template_types.setdefault(group_id, unit.get("type"))

    for side, _category, _ci, _gi, path, group in iter_groups(mission):
        if not group.get("dynSpawnTemplate"):
            continue

        if not group.get("lateActivation"):
            diag.fail(path, "dynSpawnTemplate group must have lateActivation = true")

        units = group.get("units")
        if units is not None:
            for ui, unit in iter_items(units):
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
        first_wp: dict[LuaKey, LuaValue] | None = None
        for _, wp in iter_items(points):
            first_wp = wp if isinstance(wp, dict) else None
            break
        if first_wp is None:
            continue

        adrome_id = first_wp.get("airdromeId")
        link_unit = first_wp.get("linkUnit")
        if adrome_id is not None:
            base = airports.get(adrome_id) if is_key(adrome_id) else None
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
            if not contains(ship_units, link_unit):
                diag.fail(
                    path,
                    f"first waypoint linkUnit {link_unit} is not a ship or FARP "
                    f"unit in the mission",
                )
            base = unit_warehouses.get(link_unit) if is_key(link_unit) else None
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
    bases: list[tuple[str, LuaValue]] = [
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
                template_type = template_types.get(link) if is_key(link) else None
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
