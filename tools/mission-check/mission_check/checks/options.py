"""Mission options tables and the options file."""

from __future__ import annotations

from ..diagnostics import DiagnosticCollector
from ..lua import LuaKey, LuaValue, is_number
from ..schema import (
    Kind,
    Lenient,
    OneOf,
    Spec,
    check_fields,
    check_table,
    check_type,
    short_repr,
)
from ..walk import index_map, iter_items
from .mission import COALITION_SIDES

# ---------------------------------------------------------------------------
# Options tables: failures, forcedOptions, groundControl, map, and others
# ---------------------------------------------------------------------------

FAILURE_SPEC: dict[LuaKey, Spec] = {
    "id": "string",
    "enable": "boolean",
    "prob": "number",
    "hh": "number",
    "mm": "number",
    "mmint": "number",
}

OPTIONS_VIEWS = frozenset(
    {
        "optview_onlymap",
        "optview_myaircraft",
        "optview_allies",
        "optview_onlyallies",
        "optview_all",
    }
)

FORCED_OPTIONS_SPEC: dict[LuaKey, Spec] = {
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
    "optionsView": OneOf("string", OPTIONS_VIEWS),
    # A shipped mission stores 0 here
    "civTraffic": Lenient("string"),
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


def check_options_tables(
    mission: dict[LuaKey, LuaValue], diag: DiagnosticCollector
) -> None:
    for key, failure in iter_items(mission.get("failures")):
        fpath = f"mission.failures[{key}]"
        if not check_table(fpath, failure, diag):
            continue
        failure = index_map(failure)
        # Older missions key failures by ID without repeating it
        check_fields(fpath, failure, FAILURE_SPEC, diag, recommended=("id",))
        failure_id = failure.get("id")
        if failure_id is not None and failure_id != key:
            diag.fail(fpath, f"id {short_repr(failure_id)} must equal its key")
        prob = failure.get("prob")
        if is_number(prob) and not 0 <= prob <= 100:
            diag.fail(fpath, f"'prob' {prob} must be 0 to 100")

    forced = mission.get("forcedOptions")
    if isinstance(forced, dict):
        path = "mission.forcedOptions"
        check_fields(path, forced, FORCED_OPTIONS_SPEC, diag)

    ground = mission.get("groundControl")
    if isinstance(ground, dict):
        _check_ground_control(ground, diag)

    map_view = mission.get("map")
    if isinstance(map_view, dict):
        spec: dict[LuaKey, Kind] = dict.fromkeys(
            ("centerX", "centerY", "zoom"), "number"
        )
        check_fields("mission.map", map_view, spec, diag)

    for key in PICTURE_KEYS:
        for i, res_key in iter_items(mission.get(key)):
            is_resource_key = isinstance(res_key, str) and res_key.startswith("ResKey_")
            if not is_resource_key:
                diag.fail(
                    f"mission.{key}[{i}]",
                    f"{short_repr(res_key)} must be a mapResource key (ResKey_...)",
                )

    for module, value in iter_items(mission.get("requiredModules")):
        if value != module:
            diag.fail(
                f"mission.requiredModules[{module!r}]",
                f"value {short_repr(value)} must repeat the key",
            )


def _check_ground_control(
    ground: dict[LuaKey, LuaValue], diag: DiagnosticCollector
) -> None:
    path = "mission.groundControl"
    check_fields(
        path,
        ground,
        {"isPilotControlVehicles": "boolean", "roles": "table", "passwords": "table"},
        diag,
    )
    for role, slots in iter_items(ground.get("roles")):
        rpath = f"{path}.roles.{role}"
        if role not in GROUND_CONTROL_ROLES:
            diag.fail(f"{path}.roles", f"unknown role '{role}'")
        elif check_table(rpath, slots, diag):
            spec: dict[LuaKey, Kind] = dict.fromkeys(COALITION_SIDES, "number")
            # Older missions have no neutrals slots
            check_fields(
                rpath,
                index_map(slots),
                spec,
                diag,
                required=("blue", "red"),
                recommended=("neutrals",),
            )
    for role, hashes in iter_items(ground.get("passwords")):
        ppath = f"{path}.passwords.{role}"
        if role not in GROUND_CONTROL_ROLES:
            diag.fail(f"{path}.passwords", f"unknown role '{role}'")
            continue
        if not check_table(ppath, hashes, diag):
            continue
        for side, password_hash in iter_items(hashes):
            if side not in COALITION_SIDES:
                diag.fail(ppath, f"unknown coalition '{side}'")
            else:
                check_type(ppath, side, password_hash, "string", diag)


# ---------------------------------------------------------------------------
# Options file
# ---------------------------------------------------------------------------

OPTIONS_SPEC: dict[LuaKey, Spec] = {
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


def check_options_file(options: object, diag: DiagnosticCollector) -> None:
    if check_table("options", options, diag):
        check_fields("options", index_map(options), OPTIONS_SPEC, diag)
