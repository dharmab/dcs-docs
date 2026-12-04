"""Group and unit fields."""

from __future__ import annotations

from ..diagnostics import DiagnosticCollector
from ..lua import LuaKey, LuaValue, contains, is_integer, is_key
from ..schema import (
    Lenient,
    OneOf,
    Spec,
    Table,
    check_fields,
    check_table,
    check_type,
    short_repr,
)
from ..walk import AIRCRAFT_CATEGORIES, index_map, iter_groups, iter_items
from .mission import NAV_PROPERTIES_SPEC

REQUIRED_GROUP_FIELDS = {"groupId", "name", "units", "route", "x", "y"}
# Recommended: some shipped aircraft groups have no task. uncontrolled is
# optional: a group without it is not uncontrolled
AIRCRAFT_GROUP_FIELDS = {"task"}

REQUIRED_UNIT_FIELDS = {"unitId", "name", "type", "x", "y", "heading"}
# Recommended: static objects have no skill, and some shipped units have none
SKILLED_UNIT_FIELDS = {"skill"}
AIRCRAFT_UNIT_FIELDS = {"alt", "alt_type", "speed", "psi", "payload"}

VALID_SKILLS = frozenset(
    {"Average", "Good", "High", "Excellent", "Random", "Client", "Player"}
)
ALT_TYPE = OneOf("string", frozenset({"BARO", "RADIO"}))
MODULATION = OneOf("integer", frozenset({0, 1}))

WAYPOINT_SPEC: dict[LuaKey, Spec] = {
    "alt": "number",
    "alt_type": ALT_TYPE,
    "type": "string",
    "action": "string",
    "x": "number",
    "y": "number",
    "speed": "number",
    "speed_locked": "boolean",
    "ETA": "number",
    "ETA_locked": "boolean",
    # Older missions store a number here
    "formation_template": Lenient("string"),
    "task": "table",
    "properties": Table(NAV_PROPERTIES_SPEC),
    "airdromeId": "integer",
    "linkUnit": "integer",
    "helipadId": "integer",
}

ROUTE_SPEC: dict[LuaKey, Spec] = {
    "points": Table(WAYPOINT_SPEC, required=("x", "y"), many=True),
    "spans": "table",
    "routeRelativeTOT": "boolean",
}

GROUP_SPEC: dict[LuaKey, Spec] = {
    "groupId": "integer",
    "name": "string",
    "task": "string",
    "units": "table",
    "route": Table(ROUTE_SPEC),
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
    "modulation": MODULATION,
    "communication": "boolean",
    "radioSet": "boolean",
    "tasks": "table",
}

PAYLOAD_SPEC: dict[LuaKey, Spec] = {
    "pylons": "table",
    "fuel": ("number", "string"),
    "flare": "number",
    "chaff": "number",
    "gun": "number",
    "ammo_type": "number",
}

PYLON_SPEC: dict[LuaKey, Spec] = {"CLSID": "string", "settings": "table"}

UNIT_SPEC: dict[LuaKey, Spec] = {
    "unitId": "integer",
    "name": "string",
    "type": "string",
    "skill": OneOf("string", VALID_SKILLS),
    "x": "number",
    "y": "number",
    "heading": "number",
    "alt": "number",
    "alt_type": ALT_TYPE,
    "speed": "number",
    "psi": "number",
    # Older missions store numbers here
    "livery_id": Lenient("string"),
    "onboard_num": Lenient("string"),
    "payload": Table(PAYLOAD_SPEC),
    "callsign": ("table", "number"),
    "AddPropAircraft": "table",
    "coldAtStart": "boolean",
    "playerCanDrive": "boolean",
    "frequency": "number",
    "modulation": MODULATION,
    "category": "string",
}

TASK_ENTRY_SPEC: dict[LuaKey, Spec] = {
    "number": "integer",
    "id": "string",
    "params": "table",
    "enabled": "boolean",
    "auto": "boolean",
    "key": "string",
    "name": "string",
}


def _check_task_entries(path: str, tasks: object, diag: DiagnosticCollector) -> None:
    """Check an array of task entries, as in ComboTask params.tasks."""
    for position, entry in index_map(tasks).items():
        epath = f"{path}[{position}]"
        if not check_table(epath, entry, diag):
            continue
        entry = index_map(entry)
        check_fields(epath, entry, TASK_ENTRY_SPEC, diag, required=("id",))
        number = entry.get("number")
        number_is_wrong = number is not None and number != position
        if number_is_wrong:
            diag.warn(epath, f"'number' {short_repr(number)} must equal its position")
        _check_task(epath, entry, diag)


def _check_task(
    path: str, task: dict[LuaKey, LuaValue], diag: DiagnosticCollector
) -> None:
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


def _check_route(
    path: str, category: str, group: dict[LuaKey, LuaValue], diag: DiagnosticCollector
) -> None:
    """Check waypoint tasks and route rules. GROUP_SPEC checks the fields."""
    route = group.get("route")
    if not isinstance(route, dict):
        return
    points = index_map(route.get("points"))
    for wi, wp in iter_items(route.get("points")):
        task = wp.get("task") if isinstance(wp, dict) else None
        if isinstance(task, dict):
            tpath = f"{path}.route.points[{wi}].task"
            if task.get("id") != "ComboTask":
                diag.fail(tpath, f"id {short_repr(task.get('id'))} must be ComboTask")
            _check_task(tpath, task, diag)

    if category == "static":
        if len(points) > 1:
            diag.fail(f"{path}.route", "a static group's route has one point")
        return

    waypoints = [wp for wp in points.values() if isinstance(wp, dict)]
    has_locked_eta = any(wp.get("ETA_locked") is True for wp in waypoints)
    if waypoints and not has_locked_eta:
        diag.warn(f"{path}.route", "needs at least one waypoint with ETA_locked = true")


def _check_pylons(path: str, payload: object, diag: DiagnosticCollector) -> None:
    """Pylons are keyed by station number, so paths use Lua keys."""
    if not isinstance(payload, dict):
        return
    for station, pylon in index_map(payload.get("pylons")).items():
        ppath = f"{path}.pylons[{station}]"
        if not is_integer(station):
            diag.fail(ppath, "pylons must be keyed by station number")
        if check_table(ppath, pylon, diag):
            check_fields(ppath, index_map(pylon), PYLON_SPEC, diag, required=("CLSID",))


def _check_callsign(path: str, callsign: object, diag: DiagnosticCollector) -> None:
    if not isinstance(callsign, dict | list):
        return
    callsign = index_map(callsign)
    check_fields(
        path, callsign, {1: "number", 2: "number", 3: "number", "name": "string"}, diag
    )


def _check_unit_values(
    upath: str, unit: dict[LuaKey, LuaValue], diag: DiagnosticCollector
) -> None:
    check_fields(upath, unit, UNIT_SPEC, diag)
    _check_pylons(f"{upath}.payload", unit.get("payload"), diag)
    _check_callsign(f"{upath}.callsign", unit.get("callsign"), diag)


def check_groups_and_units(
    mission: dict[LuaKey, LuaValue], diag: DiagnosticCollector
) -> None:
    unit_ids = {
        unit.get("unitId")
        for *_, group in iter_groups(mission)
        for _, unit in iter_items(group.get("units"))
        if isinstance(unit, dict) and is_key(unit.get("unitId"))
    }
    for _side, category, _ci, _gi, path, group in iter_groups(mission):
        for field in sorted(REQUIRED_GROUP_FIELDS):
            if field not in group:
                diag.fail(path, f"missing required group field '{field}'")
        if category in AIRCRAFT_CATEGORIES:
            for field in sorted(AIRCRAFT_GROUP_FIELDS - group.keys()):
                diag.warn(path, f"missing group field '{field}'")

        check_fields(path, group, GROUP_SPEC, diag)
        if isinstance(group.get("tasks"), dict | list):
            _check_task_entries(f"{path}.tasks", group["tasks"], diag)
        _check_route(path, category, group, diag)

        # A linked static is attached to the unit named by its point's linkUnit
        if category == "static" and group.get("linkOffset") is True:
            route = group.get("route")
            points = index_map(route.get("points") if isinstance(route, dict) else None)
            first = next(iter(points.values()), None)
            link_unit = first.get("linkUnit") if isinstance(first, dict) else None
            if link_unit is None:
                diag.warn(path, "linkOffset group needs route.points[1].linkUnit")
            elif not contains(unit_ids, link_unit):
                diag.warn(path, f"linkUnit {link_unit} is not a unit in the mission")

        units = group.get("units")
        if units is None:
            continue
        for ui, unit in iter_items(units):
            if not isinstance(unit, dict):
                continue
            upath = f"{path}.units[{ui}]"
            _check_unit_values(upath, unit, diag)
            if category == "static" and "skill" in unit:
                diag.fail(upath, "static units have no skill")
            ureq = set(REQUIRED_UNIT_FIELDS)
            if category in AIRCRAFT_CATEGORIES:
                ureq |= AIRCRAFT_UNIT_FIELDS
            for field in sorted(ureq):
                if field not in unit:
                    diag.fail(upath, f"missing required unit field '{field}'")
            if category != "static":
                for field in sorted(SKILLED_UNIT_FIELDS - unit.keys()):
                    diag.warn(upath, f"missing unit field '{field}'")
