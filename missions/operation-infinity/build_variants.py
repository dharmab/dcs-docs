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

- Another start moves the player and support aircraft to its airfield and the
  Patriot batteries to its sites, or replaces them with NASAMS. The carrier
  group moves to its carrier area, or is removed if the start has none. The
  scripts read the start from the coalition of the airfields (see
  Scenarios.lua).
- Conditions set the date, the start time, the temperature, and the clouds.
- Each variant has its own ATIS recording, from generate_atis.py.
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
# Recordings from generate_atis.py, and the path of a variant's own in its mission
ATIS_DIR = MISSION_DIR / "atis"
ATIS_RECORDING = Path("l10n") / "DEFAULT" / "ATIS.ogg"

CARRIER_TEMPLATE_SUFFIX = " Stennis"
RECOVERY_TANKER = "Arco 2"
CARRIER_KNEEBOARD_PAGES = "KNEEBOARD/*/IMAGES/*-carrier.png"

# Name, type, and meters ahead and to the right of the command post
NASAMS_LAYOUT = (
    ("C2", "NASAMS_Command_Post", 0, 0),
    ("Radar", "NASAMS_Radar_MPQ64F1", 80, -60),
    ("LN1", "NASAMS_LN_C", 150, 120),
    ("LN2", "NASAMS_LN_C", 150, -160),
    ("LN3", "NASAMS_LN_C", -150, 120),
    ("LN4", "NASAMS_LN_C", -150, -160),
    ("Avenger1", "M1097 Avenger", 230, 0),
    ("Avenger2", "M1097 Avenger", -210, -20),
)

# Parsed Lua tables have no fixed shape
type LuaDict = dict[Any, Any]


class Position(TypedDict):
    """DCS coordinates in meters: x is north, y is east."""

    x: float
    y: float


class BatterySite(Position):
    """Position and heading of a battery. The position is the radar of a Patriot
    battery, or the command post of a NASAMS battery."""

    heading: float  # degrees true


class Start(TypedDict):
    airfield: str
    airdromeId: int
    position: Position
    elevation: float  # meters
    # Local time (UTC+4) of sunrise at the airfield on the date in src
    sunrise: str
    # Runways in the ATIS. Batumi has the sea on one side and mountains on the
    # other, so aircraft land from the sea and depart toward it.
    landingRunways: list[str]
    departureRunways: list[str]
    # Degrees east, for the wind in the ATIS
    magneticVariation: float
    # Sentence about spawn bases in the briefing
    spawnText: str
    # Other airfields that change from red to blue
    alliedAirdromeIds: NotRequired[list[int]]
    # Every start except the first, whose batteries are placed in src, has either
    # patriotSites, by group name, or a nasamsSite
    patriotSites: NotRequired[dict[str, BatterySite]]
    # Replaces the Patriots where their range would cover a target area
    nasamsSite: NotRequired[BatterySite]
    # Center of the carrier's operating area, the same as in Scenarios.lua.
    # Without one, the mission has no carrier.
    carrierArea: NotRequired[Position]


class Date(TypedDict):
    Month: int
    Day: int


class Clouds(TypedDict):
    """Fields of the mission's weather.clouds table."""

    # The rain presets rain above 0 degrees and snow below
    preset: str
    # Meters. Config/Effects/clouds.lua in the DCS install has the limits of each
    # preset (presetAltMin and presetAltMax).
    base: int
    # 0 for none, 1 for rain, 3 for snow
    iprecptns: int


class Conditions(TypedDict):
    """Set either startTime or minutesBeforeSunrise. Fields that are not set keep
    the values in src."""

    # Time of day and weather, for the mission's name
    label: str
    # Degrees Celsius at sea level, for the ATIS. DCS has no dew point, so this is
    # a plausible one for the temperature and weather.
    dewPoint: int
    startTime: NotRequired[str]
    # Not with date, because the sunrise of a start is for the date in src
    minutesBeforeSunrise: NotRequired[int]
    # The terrain has snow in winter
    date: NotRequired[Date]
    weatherName: NotRequired[str]
    temperature: NotRequired[int]  # degrees Celsius
    # Set at most one of clearSkies and clouds
    clearSkies: NotRequired[bool]
    clouds: NotRequired[Clouds]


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


def load_variants() -> Variants:
    return cast(Variants, json.loads(VARIANTS_FILE.read_text(encoding="utf-8")))


def seconds(clock: str) -> int:
    """Seconds after midnight of an "HH:MM" time."""
    hours, minutes = clock.split(":")
    return int(hours) * 3600 + int(minutes) * 60


def variant_name(variants: Variants, start: Start, conditions: Conditions) -> str:
    return f"{variants['name']} - {start['airfield']} - {conditions['label']}"


def atis_recording(start: Start, conditions: Conditions) -> Path:
    return ATIS_DIR / f"{start['airfield']} - {conditions['label']}.ogg"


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


def is_carrier_aircraft(group: LuaDict) -> bool:
    name = group["name"]
    return name == RECOVERY_TANKER or name.endswith(CARRIER_TEMPLATE_SUFFIX)


def remove_carrier(mission: LuaDict, warehouses: LuaDict) -> None:
    for country in mission["coalition"]["blue"]["country"]:
        # The carrier and its escorts are the only ships
        country.pop("ship", None)
        planes = country.get("plane")
        if planes:
            planes["group"] = [
                group for group in planes["group"] if not is_carrier_aircraft(group)
            ]
    # The carrier's is the only warehouse that is not an airfield's
    warehouses["warehouses"] = {}


def move_by(tables: Any, dx: float, dy: float) -> None:
    for table in tables_with_position(tables):
        table["x"] = round(table["x"] + dx, 2)
        table["y"] = round(table["y"] + dy, 2)


def move_aircraft(mission: LuaDict, old: Start, new: Start) -> None:
    """Move the shore-based aircraft from the old home airfield to the new one."""
    dx = new["position"]["x"] - old["position"]["x"]
    dy = new["position"]["y"] - old["position"]["y"]
    for country in mission["coalition"]["blue"]["country"]:
        for group in country["plane"]["group"]:
            if is_carrier_aircraft(group):
                continue
            move_by(group, dx, dy)
            first_point = group["route"]["points"][0]
            if first_point.get("airdromeId") == old["airdromeId"]:
                first_point["airdromeId"] = new["airdromeId"]
                first_point["alt"] = new["elevation"]
                for unit in group["units"]:
                    unit["alt"] = new["elevation"]


def move_patriots(mission: LuaDict, sites: dict[str, BatterySite]) -> None:
    """Move each battery to its site, and turn its layout to the site's heading."""
    for country in mission["coalition"]["blue"]["country"]:
        # The batteries are the only vehicles
        for group in country["vehicle"]["group"]:
            site = sites[group["name"]]
            old_x, old_y = group["x"], group["y"]
            heading = math.radians(site["heading"])
            # Every vehicle of a battery has the same heading
            turn = heading - group["units"][0]["heading"]
            for table in tables_with_position(group):
                dx, dy = table["x"] - old_x, table["y"] - old_y
                turned_x = dx * math.cos(turn) - dy * math.sin(turn)
                turned_y = dx * math.sin(turn) + dy * math.cos(turn)
                table["x"] = round(site["x"] + turned_x, 2)
                table["y"] = round(site["y"] + turned_y, 2)
            for unit in group["units"]:
                unit["heading"] = round(heading, 4)


def replace_patriots(mission: LuaDict, site: BatterySite) -> None:
    """Replace the Patriot batteries with one NASAMS battery."""
    heading = math.radians(site["heading"])
    for country in mission["coalition"]["blue"]["country"]:
        # The batteries are the only vehicles
        battery = country["vehicle"]["group"][0]
        country["vehicle"]["group"] = [battery]
        battery["name"] = "NASAMS Alpha"
        for table in (battery, battery["route"]["points"][0]):
            table["x"], table["y"] = site["x"], site["y"]
        # The Patriot battery has more vehicles, so there are enough unit IDs
        battery["units"] = battery["units"][: len(NASAMS_LAYOUT)]
        for unit, layout in zip(battery["units"], NASAMS_LAYOUT, strict=True):
            name, unit_type, ahead, right = layout
            dx = ahead * math.cos(heading) - right * math.sin(heading)
            dy = ahead * math.sin(heading) + right * math.cos(heading)
            unit["name"] = f"{battery['name']} {name}"
            unit["type"] = unit_type
            # The Avenger has no green livery
            unit.pop("livery_id", None)
            if unit_type.startswith("NASAMS"):
                unit["livery_id"] = "summer"
            unit["x"] = round(site["x"] + dx, 2)
            unit["y"] = round(site["y"] + dy, 2)
            unit["heading"] = round(heading, 4)


def move_carrier(mission: LuaDict, old: Position, new: Position) -> None:
    """Move the carrier group and its aircraft from the old operating area to the
    new one."""
    dx, dy = new["x"] - old["x"], new["y"] - old["y"]
    for country in mission["coalition"]["blue"]["country"]:
        move_by(country["ship"], dx, dy)
        for group in country["plane"]["group"]:
            if is_carrier_aircraft(group):
                move_by(group, dx, dy)


def apply_start(
    mission: LuaDict, warehouses: LuaDict, source: Start, start: Start
) -> None:
    if start is source:
        return
    if "carrierArea" in start:
        move_carrier(mission, source["carrierArea"], start["carrierArea"])
    else:
        remove_carrier(mission, warehouses)
    move_aircraft(mission, source, start)
    if "nasamsSite" in start:
        replace_patriots(mission, start["nasamsSite"])
    else:
        move_patriots(mission, start["patriotSites"])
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
    mission["date"].update(conditions.get("date", {}))
    weather = mission["weather"]
    if "weatherName" in conditions:
        weather["name"] = conditions["weatherName"]
    if "temperature" in conditions:
        weather["season"]["temperature"] = conditions["temperature"]
    weather["clouds"].update(conditions.get("clouds", {}))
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
    variants = load_variants()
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
            shutil.copyfile(
                atis_recording(start, conditions), directory / ATIS_RECORDING
            )
            if "carrierArea" not in start:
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
