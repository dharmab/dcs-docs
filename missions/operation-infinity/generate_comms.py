#!/usr/bin/env python3
"""
Write the per-aircraft comms cards (comms/*.md) and the SRS channel preset
files (srs-presets/*.txt) from comms.json and the mission's radio presets.

Usage:
    uv run python generate_comms.py          # write the files
    uv run python generate_comms.py --check  # fail if a file is stale

Comms cards: one per player template, from its radio presets. Carrier-capable
types get a shore and a carrier card. Flaming Cliffs aircraft have no presets,
so their card lists the comm plan.

SRS presets: one file per Flaming Cliffs SRS radio in comms.json, of "NAME|MHz"
lines: the comm plan frequencies it can tune (in range and on its modulation),
in comm plan order. The files carry no modulation; SRS uses the radio's. A copy
of a frequency for radios that cannot tune the original (copyOf) is left out
when the radio can tune the original.

SRS loads a preset file into a radio when the file name, reduced to lowercase
letters and digits, is a prefix of the radio name reduced the same way. Files
are named with the reduced radio name, and no file may be a prefix of another
listed radio, or SRS could load it into the wrong radio.
"""

import argparse
import json
import re
import sys
from collections.abc import Iterator
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from mission_check.lua import parse_lua_assignment

MISSION_DIR = Path(__file__).resolve().parent
COMMS_FILE = MISSION_DIR / "comms.json"
MISSION_FILE = MISSION_DIR / "src" / "mission"
CARDS_DIR = MISSION_DIR / "comms"
PRESETS_DIR = MISSION_DIR / "srs-presets"

FREQ_TOLERANCE_MHZ = 0.001
HZ_PER_MHZ = 1_000_000
FM = 1  # DCS modulation enum; AM is 0
STRIKE_MHZ = 255.1  # the main radio has Strike on channel 1
MIN_COLUMN_WIDTH = 3  # the repo's Markdown formatter pads table columns to this
GROUP_CATEGORIES = ("plane", "helicopter", "vehicle", "ship")
CARRIER_TYPE = "Stennis"

type Lua = Any  # a table parsed from the mission file


@dataclass(frozen=True)
class Aircraft:
    """Card details for a player aircraft type.

    radios: card heading for each mission radio, in mission index order.
    first_channel: cockpit number of mission channel 1.
    refuel: "boom", "probe", or "none"; Flaming Cliffs cards list tankers by
    it, and "none" lists no tankers on any card.
    boom: the fastest boom the aircraft can use. Fast-boom aircraft list both
    boom tankers.
    """

    name: str
    file: str
    radios: tuple[str, ...] = ()
    first_channel: int = 1
    refuel: str | None = None
    boom: str = "fast"


AIRCRAFT = {
    "F-4E-45MC": Aircraft("F-4E Phantom II", "f-4e", ("ARC-164 UHF", "Aux receiver")),
    "F-16C_50": Aircraft(
        "F-16C Viper", "f-16c", ("COMM1 ARC-164 UHF", "COMM2 ARC-222 VHF/FM")
    ),
    "F-15ESE": Aircraft(
        "F-15E Strike Eagle", "f-15e", ("Radio 1 UHF", "Radio 2 V/UHF")
    ),
    "F-15C": Aircraft("F-15C Eagle", "f-15c", refuel="boom"),
    "MiG-29A": Aircraft("MiG-29A Fulcrum (FC)", "mig-29a"),
    "MiG-29S": Aircraft("MiG-29S Fulcrum", "mig-29s"),
    "MiG-29G": Aircraft("MiG-29G Fulcrum", "mig-29g"),
    "MiG-29 Fulcrum": Aircraft(
        "MiG-29A Fulcrum",
        "mig-29-fulcrum",
        ("R-862 V/UHF",),
        first_channel=0,
        refuel="none",
    ),
    "Su-27": Aircraft("Su-27 Flanker", "su-27"),
    "Su-33": Aircraft("Su-33 Flanker-D", "su-33", refuel="probe"),
    "FA-18C_hornet": Aircraft(
        "F/A-18C Hornet", "fa-18c", ("COMM1 ARC-210", "COMM2 ARC-210")
    ),
    "A-10C_2": Aircraft(
        "A-10C Warthog",
        "a-10c",
        ("ARC-210 V/UHF", "ARC-164 UHF", "ARC-186 FM"),
        boom="slow",
    ),
    "A-10A": Aircraft("A-10A Warthog", "a-10a", refuel="boom", boom="slow"),
    "AJS37": Aircraft(
        "AJS37 Viggen", "ajs37", ("FR 22 V/UHF",), first_channel=100, refuel="none"
    ),
    "M-2000C": Aircraft("Mirage 2000C", "m-2000c", ("UHF", "V/UHF")),
    "Mirage-F1CE": Aircraft(
        "Mirage F1", "mirage-f1", ("TRAP-136 V/UHF", "TRAP-137B UHF")
    ),
    "F-14A-135-GR": Aircraft(
        "F-14A Tomcat", "f-14a", ("ARC-159 UHF (Pilot)", "ARC-182 V/UHF (RIO)")
    ),
    "F-14B": Aircraft(
        "F-14B Tomcat", "f-14b", ("ARC-159 UHF (Pilot)", "ARC-182 V/UHF (RIO)")
    ),
    "F-14BU": Aircraft(
        "F-14B(U) Tomcat", "f-14bu", ("ARC-159 UHF (Pilot)", "ARC-182 V/UHF (RIO)")
    ),
    "JF-17": Aircraft("JF-17 Thunder", "jf-17", ("COMM1 and COMM2",)),
    "Su-25": Aircraft("Su-25 Frogfoot", "su-25"),
    "Su-25T": Aircraft("Su-25T Frogfoot", "su-25t"),
}


@dataclass(frozen=True)
class Tanker:
    group: str
    type: str
    note: str
    refuel: str
    boom: str | None = None
    carrier_capable_only: bool = False


# Tanker groups in card order. Flaming Cliffs aircraft have no presets, so their
# tankers come from the aircraft's refuel field; others get the tankers on
# their presets. The recovery tanker is listed only for aircraft that can
# recover aboard, on both their shore and carrier cards. Slow-boom aircraft
# do not list the fast boom tanker.
TANKERS = (
    Tanker("Texaco", "KC-135", "Fast boom", "boom", boom="fast"),
    Tanker("Shell", "KC-135", "Slow boom", "boom", boom="slow"),
    Tanker("Arco", "KC-135MPRS", "Basket", "probe"),
    Tanker("Arco 2", "S-3B", "Recovery", "probe", carrier_capable_only=True),
)

ARCO_NOTE = (
    "DCS shows ARCO 1-1 (KC-135MPRS) and ARCO 2-1 (S-3B) both as Arco 1 in the "
    "radio menu."
)


def indexed(table: Lua) -> dict[int, Any]:
    """A Lua sequence or integer-keyed table as {1-based index: value}."""
    if isinstance(table, list):
        return {i + 1: value for i, value in enumerate(table)}
    return {int(key): value for key, value in table.items()}


def mission_groups(mission: Lua) -> Iterator[Lua]:
    for side in mission["coalition"].values():
        for country in side.get("country") or []:
            for category in GROUP_CATEGORIES:
                if category in country:
                    yield from country[category]["group"]


def same_freq(a: float, b: float) -> bool:
    return abs(a - b) < FREQ_TOLERANCE_MHZ


def format_freq(mhz: float, modulation: int | None) -> str:
    return f"{mhz:.1f} {'FM' if modulation == FM else 'AM'}"


def route_actions(group: Lua) -> Iterator[Lua]:
    """Actions of the wrapped tasks on a group's first waypoint."""
    for task in indexed(group["route"]["points"])[1]["task"]["params"]["tasks"]:
        # luadata parses an empty table as a list
        params = task.get("params")
        if isinstance(params, dict) and params.get("action"):
            yield params["action"]


def action_params(group: Lua, action_id: str) -> Lua:
    for action in route_actions(group):
        if action["id"] == action_id:
            return action["params"]
    sys.exit(f"{group['name']} has no {action_id} on its first waypoint")


def tacan(group: Lua) -> str:
    params = action_params(group, "ActivateBeacon")
    return f"{params['channel']}{params['modeChannel']}"


def add_table(out: list[str], header: list[str], rows: list[list[str]]) -> None:
    """Markdown table padded the way the repo formatter pads it."""
    widths = [
        max([MIN_COLUMN_WIDTH, len(cell), *(len(row[i]) for row in rows)])
        for i, cell in enumerate(header)
    ]

    def line(cells: list[str]) -> str:
        padded = [cell.ljust(width) for cell, width in zip(cells, widths, strict=True)]
        return "| " + " | ".join(padded) + " |"

    out.append(line(header))
    out.append(line(["-" * width for width in widths]))
    out.extend(line(row) for row in rows)


class Plan:
    """The comm plan's named frequencies, in comms.json order."""

    def __init__(self, frequencies: list[dict]):
        self.frequencies = frequencies

    def name_of(self, mhz: float) -> str | None:
        for entry in self.frequencies:
            if same_freq(entry["mhz"], mhz):
                return entry["name"].upper()
        return None


def radio_rows(plan: Plan, radio: Lua, first_channel: int) -> list[list[str]]:
    """Rows for a radio's presets. Presets outside the comm plan keep their DCS
    defaults and are not listed."""
    channels = indexed(radio["channels"])
    modulations = indexed(radio.get("modulations") or [])
    rows = []
    for ch in range(1, max(channels, default=0) + 1):
        mhz = channels.get(ch)
        name = None if mhz is None else plan.name_of(mhz)
        if mhz is not None and name is not None:
            channel = str(ch - 1 + first_channel)
            rows.append([channel, format_freq(mhz, modulations.get(ch)), name])
    return rows


def main_radio(unit: Lua) -> dict[int, float] | None:
    for radio in unit.get("Radio") or []:
        channels = indexed(radio["channels"])
        if 1 in channels and same_freq(channels[1], STRIKE_MHZ):
            return channels
    return None


def carrier_line(groups: dict[str, Lua]) -> str:
    carrier = next(g for g in groups.values() if g["units"][0]["type"] == CARRIER_TYPE)
    unit = carrier["units"][0]
    beacon = action_params(carrier, "ActivateBeacon")
    icls = action_params(carrier, "ActivateICLS")
    link4 = action_params(carrier, "ActivateLink4")
    radio = format_freq(unit["frequency"] / HZ_PER_MHZ, unit["modulation"])
    return (
        f"{radio}, TACAN {beacon['channel']}{beacon['modeChannel']} "
        f"{beacon['callsign']}, ICLS {icls['channel']}, "
        f"Link 4 {link4['frequency'] / HZ_PER_MHZ:.1f}, ACLS"
    )


def render_card(
    unit: Lua,
    title: str,
    plan: Plan,
    groups: dict[str, Lua],
    carrier_capable: bool,
) -> str:
    info = AIRCRAFT[unit["type"]]
    out = [f"# {title}", ""]
    preset_freqs: list[float] = []

    if not unit.get("Radio"):
        rows = [
            [
                format_freq(e["mhz"], FM if e["modulation"] == "FM" else 0),
                e["name"].upper(),
            ]
            for e in plan.frequencies
            if "copyOf" not in e
        ]
        add_table(out, ["Freq", "Name"], rows)
        out.append("")
    else:
        for i, radio in enumerate(unit["Radio"]):
            # A radio left on its DCS defaults gets no table
            rows = radio_rows(plan, radio, info.first_channel)
            if rows:
                out += [f"## {info.radios[i]}", ""]
                add_table(out, ["Ch", "Freq", "Name"], rows)
                out.append("")
            preset_freqs += indexed(radio["channels"]).values()

    main = main_radio(unit)
    rows = []
    for tanker in TANKERS:
        group = groups[tanker.group]
        if unit.get("Radio"):
            listed = any(same_freq(f, group["frequency"]) for f in preset_freqs)
        else:
            listed = info.refuel == tanker.refuel
        if tanker.carrier_capable_only and not carrier_capable:
            listed = False
        if info.boom == "slow" and tanker.boom == "fast":
            listed = False
        if info.refuel == "none":
            listed = False
        if not listed:
            continue
        row = [
            plan.name_of(group["frequency"]) or "",
            tanker.type,
            tanker.note,
            format_freq(group["frequency"], group["modulation"]),
            tacan(group),
        ]
        if main is not None:
            channel = min(
                (ch for ch, f in main.items() if same_freq(f, group["frequency"])),
                default=None,
            )
            if channel is None:
                sys.exit(f"{tanker.group} not on the {info.name} main radio")
            row.append(str(channel - 1 + info.first_channel))
        rows.append(row)

    header = ["Callsign", "Type", "Note", "Freq", "TACAN"]
    if main is not None:
        header.append("Preset")
    if rows:
        out += ["## Tankers", ""]
        add_table(out, header, rows)
        out.append("")
    # The radio menu lists both Arco tankers to every pilot, so every card with
    # a probe tanker needs the note
    if any(row[0].startswith("ARCO") for row in rows):
        out += [ARCO_NOTE, ""]

    # Only types that can recover aboard need the carrier
    if carrier_capable:
        out += ["## CVN-74 Stennis", "", carrier_line(groups)]
    elif out[-1] == "":
        out.pop()
    return "\n".join(out) + "\n"


def render_cards(comms: dict, mission: Lua) -> dict[str, str]:
    """Map of file name to Markdown for every player template."""
    plan = Plan(comms["frequencies"])
    groups = {g["name"]: g for g in mission_groups(mission)}
    templates = []
    for name, group in groups.items():
        if name.endswith(" Stennis Template"):
            templates.append((group, "carrier"))
        elif name.endswith(" Template"):
            templates.append((group, "shore"))
    carrier_types = {
        g["units"][0]["type"] for g, base in templates if base == "carrier"
    }

    cards = {}
    for group, base in templates:
        unit = group["units"][0]
        if unit["type"] not in AIRCRAFT:
            sys.exit(f"no comms card info for {unit['type']}")
        info = AIRCRAFT[unit["type"]]
        file, title = info.file, info.name
        carrier_capable = unit["type"] in carrier_types
        if carrier_capable:
            file += f"-{base}"
            title += " (Carrier)" if base == "carrier" else " (Shore)"
        cards[f"{file}.md"] = render_card(unit, title, plan, groups, carrier_capable)
    return cards


def srs_file_name(radio_name: str) -> str:
    """The name SRS matches a radio's preset file against."""
    return re.sub(r"[^a-zA-Z0-9]", "", radio_name).lower()


def render_presets(comms: dict) -> dict[str, str]:
    """Map of file name to SRS preset file for every SRS radio."""
    frequencies = comms["frequencies"]
    by_name = {entry["name"]: entry for entry in frequencies}
    names = [srs_file_name(radio["name"]) for radio in comms["srsRadios"]]
    for name in names:
        for other in names:
            if other != name and other.startswith(name):
                sys.exit(f"{name}.txt would also load into {other}")

    files = {}
    for radio, name in zip(comms["srsRadios"], names, strict=True):

        def tunes(entry: dict, radio: dict = radio) -> bool:
            low = radio["minMhz"] - FREQ_TOLERANCE_MHZ
            high = radio["maxMhz"] + FREQ_TOLERANCE_MHZ
            in_range = low < entry["mhz"] < high
            return in_range and entry["modulation"] == radio["modulation"]

        lines = []
        for entry in frequencies:
            original = entry.get("copyOf")
            redundant = original is not None and tunes(by_name[original])
            if tunes(entry) and not redundant:
                lines.append(f"{entry['name'].upper()}|{entry['mhz']:.1f}")
        if not lines:
            sys.exit(f"{radio['name']} tunes no comm plan frequency")
        files[f"{name}.txt"] = "\n".join(lines) + "\n"
    return files


def sync(directory: Path, pattern: str, files: dict[str, str], check: bool) -> bool:
    """Write files into directory and delete other files matching pattern.
    With check, change nothing and report differences. Returns whether the
    directory was already up to date."""
    on_disk = {path.name for path in directory.glob(pattern)}
    stale = sorted(
        name
        for name, content in files.items()
        if name not in on_disk
        or (directory / name).read_text(encoding="utf-8") != content
    )
    extra = sorted(on_disk - files.keys())
    if check:
        for name in stale:
            print(f"stale or missing: {directory.name}/{name}", file=sys.stderr)
        for name in extra:
            print(f"not generated: {directory.name}/{name}", file=sys.stderr)
        return not stale and not extra
    directory.mkdir(exist_ok=True)
    for name in extra:
        (directory / name).unlink()
        print(f"removed {directory.name}/{name}")
    for name in stale:
        (directory / name).write_text(files[name], encoding="utf-8", newline="\n")
        print(f"{directory.name}/{name}")
    return True


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[1])
    parser.add_argument("--check", action="store_true", help="fail if a file is stale")
    args = parser.parse_args()

    comms = json.loads(COMMS_FILE.read_text(encoding="utf-8"))
    mission = parse_lua_assignment(MISSION_FILE.read_text(encoding="utf-8"))
    cards_ok = sync(CARDS_DIR, "*.md", render_cards(comms, mission), args.check)
    presets_ok = sync(PRESETS_DIR, "*.txt", render_presets(comms), args.check)
    if not (cards_ok and presets_ok):
        print("Run: uv run python generate_comms.py", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
