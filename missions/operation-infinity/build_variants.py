#!/usr/bin/env python3
"""
Build every variant of the mission from src and variants.json.

Usage:
    uv run python build_variants.py OUTPUT_DIR

A variant is a start (the airfield where players spawn) combined with
conditions (time of day and weather). Each combination is written to
OUTPUT_DIR as a mission directory, named with its airfield and the label of its
conditions, for example "Operation Infinity - Vaziani - Dawn Clear". Pack a
directory into a .miz file with tools/pack-mission. A variant that is already
in OUTPUT_DIR is replaced.

src is the variant with the first start and the first conditions. The other
variants change it:

- A start on the other side of the map moves everything around the home
  airfield to the new airfield and turns it 180 degrees, so it faces the enemy
  there. The carrier group stays in the Black Sea behind the enemy, so it is
  removed. The scripts read the side from the coalition of the airfields (see
  Scenarios.lua).
- Conditions set the start time and the clouds.
"""

import argparse
import copy
import json
import math
import shutil
from collections.abc import Iterator
from pathlib import Path
from typing import Any, NotRequired, TypedDict, cast

from mission_check.lua_edit import format_lua_assignment, parse_lua_tree

MISSION_DIR = Path(__file__).resolve().parent
SOURCE_DIR = MISSION_DIR / "src"
VARIANTS_FILE = MISSION_DIR / "variants.json"
DICTIONARY = Path("l10n") / "DEFAULT" / "dictionary"

CARRIER_TEMPLATE_SUFFIX = " Stennis"
RECOVERY_TANKER = "Arco 2"
CARRIER_KNEEBOARD_PAGES = "KNEEBOARD/*/IMAGES/*-carrier.png"

# Parsed Lua tables have no fixed shape
type LuaDict = dict[Any, Any]


class Position(TypedDict):
    """DCS coordinates in meters: x is north, y is east."""

    x: float
    y: float


class Start(TypedDict):
    airfield: str
    airdromeId: int
    position: Position
    elevation: float  # meters
    # Local time (UTC+4) of sunrise at the airfield on the mission date
    sunrise: str
    # Sentence about spawn bases in the briefing
    spawnText: str
    # Other airfields that change from red to blue
    alliedAirdromeIds: NotRequired[list[int]]


class Conditions(TypedDict):
    """Set either startTime or minutesBeforeSunrise."""

    # Time of day and weather, for the mission's name
    label: str
    startTime: NotRequired[str]
    minutesBeforeSunrise: NotRequired[int]
    weatherName: NotRequired[str]
    clearSkies: NotRequired[bool]


class Variants(TypedDict):
    """variants.json"""

    name: str
    starts: list[Start]
    conditions: list[Conditions]


def read_table(path: Path) -> LuaDict:
    table = parse_lua_tree(path.read_text(encoding="utf-8")).data()
    if not isinstance(table, dict):
        raise TypeError(f"{path} is not a table with named keys")
    return cast(LuaDict, table)


def write_table(path: Path, table: LuaDict) -> None:
    text = format_lua_assignment(path.name, table)
    path.write_text(text, encoding="utf-8", newline="\n")


def seconds(clock: str) -> int:
    """Seconds after midnight of an "HH:MM" time."""
    hours, minutes = clock.split(":")
    return int(hours) * 3600 + int(minutes) * 60


def variant_name(variants: Variants, start: Start, conditions: Conditions) -> str:
    return f"{variants['name']} - {start['airfield']} - {conditions['label']}"


def tables_with_position(value: Any) -> Iterator[LuaDict]:
    """Every table inside value that has x and y fields."""
    if isinstance(value, dict):
        if "x" in value and "y" in value:
            yield value
        for child in value.values():
            yield from tables_with_position(child)
    elif isinstance(value, list):
        for child in value:
            yield from tables_with_position(child)


def remove_carrier(mission: LuaDict, warehouses: LuaDict) -> None:
    for country in mission["coalition"]["blue"]["country"]:
        # The carrier and its escorts are the only ships
        country.pop("ship", None)
        planes = country.get("plane")
        if planes:
            planes["group"] = [
                group
                for group in planes["group"]
                if group["name"] != RECOVERY_TANKER
                and not group["name"].endswith(CARRIER_TEMPLATE_SUFFIX)
            ]
    # The carrier's is the only warehouse that is not an airfield's
    warehouses["warehouses"] = {}


def move_home(mission: LuaDict, old: Start, new: Start) -> None:
    """Move the blue groups from the old home airfield to the new one, turned
    180 degrees around the airfield."""
    for country in mission["coalition"]["blue"]["country"]:
        for table in tables_with_position(country):
            for axis in ("x", "y"):
                offset = table[axis] - old["position"][axis]
                table[axis] = round(new["position"][axis] - offset, 2)
        for group in country["vehicle"]["group"]:
            for unit in group["units"]:
                heading = (unit["heading"] + math.pi) % math.tau
                unit["heading"] = round(heading, 4)
        for group in country["plane"]["group"]:
            first_point = group["route"]["points"][0]
            if first_point.get("airdromeId") == old["airdromeId"]:
                first_point["airdromeId"] = new["airdromeId"]
                first_point["alt"] = new["elevation"]
                for unit in group["units"]:
                    unit["alt"] = new["elevation"]


def apply_start(
    mission: LuaDict, warehouses: LuaDict, source: Start, start: Start
) -> None:
    if start is source:
        return
    remove_carrier(mission, warehouses)
    move_home(mission, source, start)
    # The home airfield's entry has the player aircraft. The new home airfield
    # gets it, and the old one gets the new one's red entry.
    airports = warehouses["airports"]
    old_id, new_id = source["airdromeId"], start["airdromeId"]
    airports[old_id], airports[new_id] = airports[new_id], airports[old_id]
    for airdrome_id in start.get("alliedAirdromeIds", []):
        airports[airdrome_id]["coalition"] = "BLUE"


def apply_conditions(mission: LuaDict, start: Start, conditions: Conditions) -> None:
    if "startTime" in conditions:
        mission["start_time"] = seconds(conditions["startTime"])
    else:
        before_sunrise = conditions["minutesBeforeSunrise"] * 60
        mission["start_time"] = seconds(start["sunrise"]) - before_sunrise
    weather = mission["weather"]
    if "weatherName" in conditions:
        weather["name"] = conditions["weatherName"]
    if conditions.get("clearSkies"):
        # Without a preset, DCS draws clouds of this density: none
        del weather["clouds"]["preset"]
        weather["clouds"]["density"] = 0


def apply_briefing(dictionary: LuaDict, name: str, source: Start, start: Start) -> None:
    dictionary["DictKey_sortie_1"] = name
    briefing = dictionary["DictKey_descriptionText_1"]
    if source["spawnText"] not in briefing:
        raise ValueError(f"the briefing does not contain {source['spawnText']!r}")
    dictionary["DictKey_descriptionText_1"] = briefing.replace(
        source["spawnText"], start["spawnText"]
    )


def build_variants(output_dir: Path) -> list[Path]:
    """Write every variant into output_dir and return their directories."""
    variants = cast(Variants, json.loads(VARIANTS_FILE.read_text(encoding="utf-8")))
    source_start = variants["starts"][0]
    source_mission = read_table(SOURCE_DIR / "mission")
    source_warehouses = read_table(SOURCE_DIR / "warehouses")
    source_dictionary = read_table(SOURCE_DIR / DICTIONARY)

    built = []
    for start in variants["starts"]:
        for conditions in variants["conditions"]:
            mission = copy.deepcopy(source_mission)
            warehouses = copy.deepcopy(source_warehouses)
            dictionary = copy.deepcopy(source_dictionary)
            name = variant_name(variants, start, conditions)
            apply_start(mission, warehouses, source_start, start)
            apply_conditions(mission, start, conditions)
            apply_briefing(dictionary, name, source_start, start)

            directory = output_dir / name
            # Otherwise, files that were deleted from src would stay in the variant
            if directory.exists():
                shutil.rmtree(directory)
            shutil.copytree(SOURCE_DIR, directory)
            write_table(directory / "mission", mission)
            write_table(directory / "warehouses", warehouses)
            write_table(directory / DICTIONARY, dictionary)
            if start is not source_start:
                for page in directory.glob(CARRIER_KNEEBOARD_PAGES):
                    page.unlink()
            built.append(directory)
    return built


def main() -> int:
    parser = argparse.ArgumentParser(description="Build every variant of the mission.")
    parser.add_argument(
        "output_dir", type=Path, help="Directory to write the mission directories to"
    )
    args = parser.parse_args()
    for directory in build_variants(args.output_dir):
        print(directory)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
