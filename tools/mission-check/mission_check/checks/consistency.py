"""Cross-references between parts of the mission.

IDs, airfields, countries, parking, and TACAN beacons.
"""

from __future__ import annotations

from collections.abc import Generator

from ..diagnostics import DiagnosticCollector
from ..lua import LuaKey, LuaValue, contains, is_key
from ..walk import iter_groups, iter_items

# ---------------------------------------------------------------------------
# ID uniqueness
# ---------------------------------------------------------------------------


def check_id_uniqueness(
    mission: dict[LuaKey, LuaValue], diag: DiagnosticCollector
) -> None:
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
        for ui, unit in iter_items(units):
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
                    # Shipped missions have some; Unit.getByName finds only one
                    diag.warn(
                        upath,
                        f"duplicate unit name '{uname}' "
                        f"(first seen at {unit_names[uname]})",
                    )
                else:
                    unit_names[uname] = upath


# ---------------------------------------------------------------------------
# Airfield ID consistency
# ---------------------------------------------------------------------------


def check_airfield_consistency(
    mission: dict[LuaKey, LuaValue],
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
        for wi, wp in iter_items(points):
            if not isinstance(wp, dict):
                continue
            adrome_id = wp.get("airdromeId")
            if adrome_id is not None and not contains(warehouse_ids, adrome_id):
                diag.warn(
                    f"{path}.route.points[{wi}]",
                    f"airdromeId {adrome_id} not found in warehouse airports",
                )


# ---------------------------------------------------------------------------
# Coalition country assignment
# ---------------------------------------------------------------------------


def check_coalition_countries(
    mission: dict[LuaKey, LuaValue], diag: DiagnosticCollector
) -> None:
    coalitions = mission.get("coalitions")
    coalition = mission.get("coalition")
    if not isinstance(coalitions, dict) or not isinstance(coalition, dict):
        return

    owner: dict[LuaKey, str] = {}
    for side in ("blue", "red", "neutrals"):
        for _, country_id in iter_items(coalitions.get(side) or {}):
            if not is_key(country_id):
                continue  # reported by check_mission_schema
            if country_id in owner:
                diag.warn(
                    f"mission.coalitions.{side}",
                    f"country {country_id} is also assigned to '{owner[country_id]}'",
                )
            else:
                owner[country_id] = side

    for side in ("blue", "red", "neutrals"):
        side_data = coalition.get(side)
        if not isinstance(side_data, dict):
            continue
        for ci, country in iter_items(side_data.get("country") or {}):
            if not isinstance(country, dict):
                continue
            country_id = country.get("id")
            # Countries in neither blue nor red are neutral
            country_side = owner.get(country_id) if is_key(country_id) else None
            if (country_side or "neutrals") != side:
                diag.warn(
                    f"coalition.{side}.country[{ci}]",
                    f"country {country_id} is not in mission.coalitions.{side}",
                )


# ---------------------------------------------------------------------------
# Airfield parking starts
# ---------------------------------------------------------------------------

PARKING_WAYPOINT_TYPES = {"TakeOffParking", "TakeOffParkingHot"}


def check_parking_starts(
    mission: dict[LuaKey, LuaValue], diag: DiagnosticCollector
) -> None:
    """Units starting from airfield parking need parking and a string parking_id.

    The Mission Editor saves parking as a string or an integer and reads it with
    tonumber.
    """
    for _side, _cat, _ci, _gi, path, group in iter_groups(mission):
        route = group.get("route")
        if not isinstance(route, dict):
            continue
        first_wp = next((wp for _, wp in iter_items(route.get("points") or {})), None)
        if not isinstance(first_wp, dict):
            continue
        is_parking_start = contains(PARKING_WAYPOINT_TYPES, first_wp.get("type"))
        is_airfield_start = first_wp.get("airdromeId") is not None
        if not (is_parking_start and is_airfield_start):
            continue
        for ui, unit in iter_items(group.get("units") or {}):
            if not isinstance(unit, dict):
                continue
            upath = f"{path}.units[{ui}]"
            for field in ("parking", "parking_id"):
                value = unit.get(field)
                if value is None:
                    # Shipped missions have some; the game picks a parking spot
                    diag.warn(upath, f"airfield parking start needs '{field}'")
                elif field == "parking":
                    if isinstance(value, bool) or not isinstance(value, int | str):
                        diag.fail(
                            upath,
                            f"'parking' must be a string or integer, got {value!r}",
                        )
                elif not isinstance(value, str):
                    diag.fail(upath, f"'{field}' must be a string, got {value!r}")


# ---------------------------------------------------------------------------
# TACAN beacons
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


def _iter_actions(obj: object, action_id: str) -> Generator[dict[LuaKey, LuaValue]]:
    """Yield every table with the given ``id`` nested anywhere in obj."""
    if isinstance(obj, dict):
        if obj.get("id") == action_id:
            yield obj
        for value in obj.values():
            yield from _iter_actions(value, action_id)
    elif isinstance(obj, list):
        for value in obj:
            yield from _iter_actions(value, action_id)


def check_tacan_beacons(
    mission: dict[LuaKey, LuaValue], diag: DiagnosticCollector
) -> None:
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
            mode_is_valid = isinstance(mode, str) and mode in TACAN_SYSTEMS
            if not channel_is_valid:
                diag.fail(path, f"TACAN channel {channel!r} must be 1 to 126")
            if not mode_is_valid:
                diag.fail(path, f"TACAN modeChannel {mode!r} must be 'X' or 'Y'")
            if not channel_is_valid or not mode_is_valid:
                continue
            assert isinstance(channel, int) and isinstance(mode, str)
            label = f"TACAN {channel}{mode}"

            system = params.get("system")
            # Shipped missions have mismatched beacons; they still load
            if not contains(TACAN_SYSTEMS[mode], system):
                diag.warn(
                    path, f"{label} has system {system!r}, not valid for mode {mode}"
                )

            expected = tacan_frequency_hz(channel, mode, bool(params.get("AA")))
            frequency = params.get("frequency")
            if frequency != expected:
                diag.warn(
                    path,
                    f"{label} frequency {frequency!r} does not match channel, "
                    f"expected {expected}",
                )
