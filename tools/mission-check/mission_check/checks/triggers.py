"""Trigger zones, trigger rules, goals, and their compiled forms."""

from __future__ import annotations

from ..diagnostics import DiagnosticCollector
from ..lua import LuaKey, LuaValue, contains, is_key, is_number
from ..schema import (
    OneOf,
    Spec,
    Table,
    check_fields,
    check_table,
    check_type,
    short_repr,
    suggest_field,
)
from ..walk import index_map, iter_groups, iter_items
from .mission import POINTS
from .trigger_fields import (
    ACTION_FIELDS,
    CONDITION_FIELDS,
    DICT_TEXT_FIELDS,
    GROUP_REF_FIELDS,
    UNIT_REF_FIELDS,
    ZONE_REF_FIELDS,
)

ZONE_TYPE_CIRCLE = 0
ZONE_TYPE_POLYGON = 2
ZONE_SPEC: dict[LuaKey, Spec] = {
    "zoneId": "integer",
    "name": "string",
    "type": OneOf("integer", frozenset({ZONE_TYPE_CIRCLE, ZONE_TYPE_POLYGON})),
    "x": "number",
    "y": "number",
    "radius": "number",
    "verticies": POINTS,
    "color": "table",
    "hidden": "boolean",
    "heading": "number",
    "properties": Table(
        {"key": "string", "value": "string"}, required=("key", "value"), many=True
    ),
}

TRIGGER_TYPES = frozenset(
    {"triggerStart", "triggerOnce", "triggerContinious", "triggerFront"}
)
TRIGGER_RULE_SPEC: dict[LuaKey, Spec] = {
    "rules": "table",
    "eventlist": "string",
    "comment": "string",
    "predicate": OneOf("string", TRIGGER_TYPES),
    "actions": "table",
    "colorItem": "string",
}

GOAL_SIDES = frozenset({"OFFLINE", "BLUE", "RED"})
GOAL_SPEC: dict[LuaKey, Spec] = {
    "rules": "table",
    "side": OneOf("string", GOAL_SIDES),
    "score": "number",
    "predicate": OneOf("string", frozenset({"score"})),
    "comment": "string",
}


class MissionIndex:
    """IDs that trigger predicates can refer to."""

    def __init__(self, mission: dict[LuaKey, LuaValue]) -> None:
        self.unit_ids: set[LuaKey] = set()
        # groupId -> the group's triggered actions (tasks), keyed by number
        self.group_tasks: dict[LuaKey, dict[LuaKey, LuaValue]] = {}
        for *_, group in iter_groups(mission):
            group_id = group.get("groupId")
            if is_key(group_id):
                self.group_tasks[group_id] = index_map(group.get("tasks"))
            for _, unit in iter_items(group.get("units")):
                unit_id = unit.get("unitId") if isinstance(unit, dict) else None
                if is_key(unit_id):
                    self.unit_ids.add(unit_id)
        triggers = mission.get("triggers")
        zones = triggers.get("zones") if isinstance(triggers, dict) else None
        self.zone_ids: set[LuaKey] = set()
        for _, zone in iter_items(zones):
            zone_id = zone.get("zoneId") if isinstance(zone, dict) else None
            if is_key(zone_id):
                self.zone_ids.add(zone_id)


def check_trigger_zones(
    mission: dict[LuaKey, LuaValue], diag: DiagnosticCollector
) -> None:
    triggers = mission.get("triggers")
    if not isinstance(triggers, dict):
        return
    zones = triggers.get("zones")
    if zones is None:
        return
    if not check_table("mission.triggers.zones", zones, diag):
        return
    seen: dict[LuaKey, str] = {}
    for zi, zone in iter_items(zones):
        zpath = f"mission.triggers.zones[{zi}]"
        if not check_table(zpath, zone, diag):
            continue
        zone = index_map(zone)
        check_fields(
            zpath,
            zone,
            ZONE_SPEC,
            diag,
            required=("zoneId", "name", "x", "y"),
            # Older missions have only circle zones and no type
            recommended=("type",),
        )
        # check_fields reports a zoneId of the wrong type
        zone_id = zone.get("zoneId")
        if is_key(zone_id) and zone_id in seen:
            diag.fail(
                zpath, f"duplicate zoneId {zone_id} (first seen at {seen[zone_id]})"
            )
        elif is_key(zone_id):
            seen[zone_id] = zpath

        zone_type = zone.get("type")
        if zone_type == ZONE_TYPE_CIRCLE and "radius" not in zone:
            diag.fail(zpath, "circle zone needs 'radius'")
        if zone_type == ZONE_TYPE_POLYGON:
            vertices = index_map(zone.get("verticies"))
            if len(vertices) < 3:
                diag.fail(zpath, "polygon zone needs at least 3 'verticies'")

        color = zone.get("color")
        if isinstance(color, dict | list):
            values = list(index_map(color).values())
            color_is_valid = len(values) == 4 and all(
                is_number(v) and 0 <= v <= 1 for v in values
            )
            if not color_is_valid:
                diag.fail(zpath, "'color' must be four numbers from 0 to 1")


def _check_predicate(
    path: str,
    entry: dict[LuaKey, LuaValue],
    known: dict[str, tuple[str, ...]],
    index: MissionIndex,
    diag: DiagnosticCollector,
) -> None:
    """Check a condition or action: a known predicate with its fields."""
    predicate = entry.get("predicate")
    if predicate is None:
        diag.fail(path, "missing required field 'predicate'")
        return
    if not isinstance(predicate, str) or predicate not in known:
        msg = f"unknown predicate {short_repr(predicate)}"
        suggestion = suggest_field(str(predicate), set(known))
        if suggestion:
            msg += f" (did you mean '{suggestion}'?)"
        diag.fail(path, msg)
        return

    # The game runs the compiled mission.trig, not these fields: older missions
    # lack fields newer Mission Editors write, and some refer to deleted units
    lenient = diag.lenient()
    for field in known[predicate]:
        has_dict_form = field in DICT_TEXT_FIELDS and f"KeyDict_{field}" in entry
        if field not in entry and not has_dict_form:
            lenient.fail(path, f"{predicate} needs field '{field}'")
            continue
        value = entry.get(field)
        if field in UNIT_REF_FIELDS and not contains(index.unit_ids, value):
            lenient.fail(
                path, f"'{field}' {short_repr(value)} is not a unitId in the mission"
            )
        elif field in GROUP_REF_FIELDS and not contains(index.group_tasks, value):
            lenient.fail(
                path, f"'{field}' {short_repr(value)} is not a groupId in the mission"
            )
        elif field in ZONE_REF_FIELDS and not contains(index.zone_ids, value):
            lenient.fail(
                path, f"'{field}' {short_repr(value)} is not a zoneId in the mission"
            )
        elif field in ("ai_task", "set_ai_task"):
            _check_ai_task_ref(path, field, value, index, lenient)


def _check_ai_task_ref(
    path: str, field: str, value: object, index: MissionIndex, diag: DiagnosticCollector
) -> None:
    """ai_task is { groupId, taskNumber }, an entry in the group's tasks."""
    values = list(index_map(value).values())
    if len(values) != 2:
        diag.fail(path, f"'{field}' must be {{ groupId, taskNumber }}")
        return
    group_id, task_number = values
    tasks = index.group_tasks.get(group_id) if is_key(group_id) else None
    if tasks is None:
        diag.fail(path, f"'{field}' group {short_repr(group_id)} is not in the mission")
    elif task_number not in tasks:
        diag.fail(
            path,
            f"'{field}' task {short_repr(task_number)}"
            f" is not in group {group_id}'s tasks",
        )


def _check_conditions(
    path: str, rules: object, index: MissionIndex, diag: DiagnosticCollector
) -> None:
    for ri, rule in iter_items(rules):
        rpath = f"{path}[{ri}]"
        if not check_table(rpath, rule, diag):
            continue
        rule = index_map(rule)
        if rule.get("predicate") == "or":
            continue
        _check_predicate(rpath, rule, CONDITION_FIELDS, index, diag)


def check_trigrules(mission: dict[LuaKey, LuaValue], diag: DiagnosticCollector) -> None:
    index = MissionIndex(mission)
    for ti, trigger in iter_items(mission.get("trigrules")):
        tpath = f"mission.trigrules[{ti}]"
        if not check_table(tpath, trigger, diag):
            continue
        trigger = index_map(trigger)
        check_fields(
            tpath,
            trigger,
            TRIGGER_RULE_SPEC,
            diag,
            required=("predicate", "rules", "actions"),
        )
        _check_conditions(f"{tpath}.rules", trigger.get("rules"), index, diag)
        for ai, action in iter_items(trigger.get("actions")):
            apath = f"{tpath}.actions[{ai}]"
            if check_table(apath, action, diag):
                _check_predicate(apath, index_map(action), ACTION_FIELDS, index, diag)

    for gi, goal in iter_items(mission.get("goals")):
        gpath = f"mission.goals[{gi}]"
        if not check_table(gpath, goal, diag):
            continue
        goal = index_map(goal)
        check_fields(
            gpath,
            goal,
            GOAL_SPEC,
            diag,
            required=("rules", "side", "score", "predicate"),
        )
        score = goal.get("score")
        if is_number(score) and not -100 <= score <= 100:
            diag.fail(gpath, f"'score' {score} must be -100 to 100")
        _check_conditions(f"{gpath}.rules", goal.get("rules"), index, diag)


def _check_source_table(
    path: str, table: object, keys: set[LuaKey] | None, diag: DiagnosticCollector
) -> None:
    """Check a table of compiled Lua source strings, optionally against its keys."""
    if not check_table(path, table, diag):
        return
    entries = index_map(table)
    for key, source in entries.items():
        check_type(path, f"[{key}]", source, "string", diag)
    if keys is not None and set(entries) != keys:
        expected = ", ".join(str(k) for k in sorted(keys)) or "none"
        actual = ", ".join(str(k) for k in sorted(entries, key=str)) or "none"
        diag.fail(path, f"has entries [{actual}], expected [{expected}]")


def _trigger_check_source(index: object) -> str:
    return (
        f"if mission.trig.conditions[{index}]() then "
        f"mission.trig.actions[{index}]() end"
    )


def _front_trigger_check_source(index: object) -> str:
    return (
        f"if mission.trig.conditions[{index}]() then "
        f"if not mission.trig.flag[{index}] then mission.trig.actions[{index}](); "
        f"mission.trig.flag[{index}] = true;end; "
        f"else mission.trig.flag[{index}] = false; end;"
    )


def check_trigger_dispatch(
    trig: dict[LuaKey, LuaValue],
    trigrules: dict[LuaKey, LuaValue],
    diag: DiagnosticCollector,
) -> None:
    """Each trigger has one check in func, funcStartup, or events, as the ME saves.

    A trigger with an eventlist is checked on that event, a triggerStart trigger
    at startup, and any other trigger repeatedly. A triggerOnce trigger's actions
    end by clearing its own check.
    """
    tables: dict[str, dict[LuaKey, LuaValue]] = {
        "func": index_map(trig.get("func")),
        "funcStartup": index_map(trig.get("funcStartup")),
    }
    for event, checks in index_map(trig.get("events")).items():
        tables[f"events[{event!r}]"] = index_map(checks)
    actions = index_map(trig.get("actions"))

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


def check_compiled_triggers(
    mission: dict[LuaKey, LuaValue], diag: DiagnosticCollector
) -> None:
    """trig and result must match trigrules and goals, entry for entry."""
    trig = mission.get("trig")
    trigrules = mission.get("trigrules")
    if isinstance(trig, dict):
        trigger_keys = set(index_map(trigrules)) if "trigrules" in mission else None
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
            flags = index_map(flag)
            for key, value in flags.items():
                check_type("mission.trig.flag", f"[{key}]", value, "boolean", diag)
            if trigger_keys is not None and set(flags) != trigger_keys:
                diag.fail("mission.trig.flag", "must have one entry per trigger")
        for event, checks in iter_items(trig.get("events")):
            _check_source_table(f"mission.trig.events[{event!r}]", checks, None, diag)
        if trigger_keys is not None:
            check_trigger_dispatch(trig, index_map(trigrules), diag)

    result = mission.get("result")
    goals = index_map(mission.get("goals"))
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
            diag.fail(spath, f"must be a table, got {short_repr(side_table)}")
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
                # Shipped missions have stale compiled goals; only scoring breaks
                _check_source_table(
                    f"{spath}.{field}", side_table[field], goal_keys, diag.lenient()
                )
