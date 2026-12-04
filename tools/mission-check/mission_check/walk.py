"""Walking the groups and other tables of a parsed mission."""

from __future__ import annotations

from collections.abc import Generator

from .lua import LuaKey, LuaValue

UNIT_CATEGORIES = ("plane", "helicopter", "vehicle", "ship", "static")
AIRCRAFT_CATEGORIES = ("plane", "helicopter")


def iter_items(obj: object) -> Generator[tuple[LuaKey, LuaValue]]:
    """Yield (key, value) pairs from a dict or (index, value) from a list."""
    if isinstance(obj, dict):
        yield from obj.items()
    elif isinstance(obj, list):
        yield from enumerate(obj)


def iter_groups(
    mission: dict[LuaKey, LuaValue],
) -> Generator[tuple[str, str, LuaKey, LuaKey, str, dict[LuaKey, LuaValue]]]:
    """Yield (side, category, country_idx, group_idx, path, group) for every group."""
    coalition = mission.get("coalition")
    if not isinstance(coalition, dict):
        return
    for side in ("blue", "red", "neutrals"):
        side_data = coalition.get(side)
        if not isinstance(side_data, dict):
            continue
        countries = side_data.get("country")
        if countries is None:
            continue
        for ci, country in iter_items(countries):
            for category in UNIT_CATEGORIES:
                cat_data = country.get(category) if isinstance(country, dict) else None
                if not isinstance(cat_data, dict):
                    continue
                groups = cat_data.get("group")
                if groups is None:
                    continue
                for gi, group in iter_items(groups):
                    if not isinstance(group, dict):
                        continue
                    path = f"coalition.{side}.country[{ci}].{category}.group[{gi}]"
                    yield side, category, ci, gi, path, group


def index_map(obj: object) -> dict[LuaKey, LuaValue]:
    """Return a Lua table keyed by its Lua keys: lists are keyed from 1."""
    if isinstance(obj, list):
        return dict(enumerate(obj, start=1))
    if isinstance(obj, dict):
        return obj
    return {}
