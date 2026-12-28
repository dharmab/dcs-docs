#!/usr/bin/env python3
"""
Write the comm plan in comms.json into the mission, the preset cards, and the
SRS presets.

Usage:
    uv run python generate_comms.py          # write the files
    uv run python generate_comms.py --check  # fail if a file is stale

Outputs:

- src/mission: radio presets of every player template, frequency and TACAN of
  the tanker groups, and the Stennis radio, TACAN, ICLS, and Link 4. Only
  these values change; the rest of the file is left as it is.
- comms/*.md: one preset card per player template. Carrier-capable types get
  a shore and a carrier card. Flaming Cliffs aircraft have no presets, so
  their card lists the comm plan.
- srs-presets/*.txt: one file per SRS radio in srsRadios, of "NAME|MHz"
  lines. A radio with a channels list gets those frequencies in that order.
  Other radios get every comm plan frequency they can tune (in range and on
  their modulation), in comm plan order, except a copy of a frequency for
  radios that cannot tune the original (copyOf) when they can tune the
  original. The files carry no modulation; SRS uses the radio's.
  cockpitOnly frequencies are not in SRS, so these radios and the cards of
  Flaming Cliffs aircraft leave them out.
- srs-presets/awacs-radios-custom.json: the SRS External AWACS Mode (EAM)
  radios. Radio 0 is the intercom; radios 1-10 are the eam radios, each
  starting on its frequency, with the range and modulation of its srsRadio
  and the eam guard frequency as its guard if the srsRadio tunes it. SRS
  loads the srsRadio's preset file into it by name prefix.

Channel lists in comms.json name frequencies. An item "@name" inserts the
channel list of that name, and "@home" inserts the home block of the
template's base: "carrier" for templates named "... Stennis",
"shore" for other templates. Presets after the end of a list keep their
values in the mission.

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
from typing import Literal, NoReturn, NotRequired, TypedDict, cast

from mission_check.lua_edit import LuaEditor, ScalarNode, TableNode

MISSION_DIR = Path(__file__).resolve().parent
COMMS_FILE = MISSION_DIR / "comms.json"
MISSION_FILE = MISSION_DIR / "src" / "mission"
CARDS_DIR = MISSION_DIR / "comms"
PRESETS_DIR = MISSION_DIR / "srs-presets"
EAM_FILE = PRESETS_DIR / "awacs-radios-custom.json"

# SRS requires exactly this many EAM radios, the intercom included
# (Constants.MAX_RADIOS in the SRS source)
EAM_RADIO_COUNT = 11
SRS_INTERCOM = 2  # SRS Modulation enum; AM and FM match MODULATIONS
# SRS DCSRadio FreqMode, VolumeMode, EncryptionMode, and RetransmitMode values
# used by its default awacs-radios.json
SRS_OVERLAY = 1
SRS_RETRANSMIT_DISABLED = 2

FREQ_TOLERANCE_MHZ = 0.001
HZ_PER_MHZ = 1_000_000
MODULATIONS = {"AM": 0, "FM": 1}  # DCS modulation enum
MIN_COLUMN_WIDTH = 3  # the repo's Markdown formatter pads table columns to this
GROUP_CATEGORIES = ("plane", "helicopter", "vehicle", "ship")
TEMPLATE_PREFIX = "SELECT DYNAMIC ABOVE - "
CARRIER_SUFFIX = " Stennis"
PRIMARY_FIRST = "Strike"  # the primary radio is the one with Strike on channel 1
# TACAN X channels 1-63 start at 962 MHz, 64-126 at 1151 MHz
TACAN_X_LOW_BASE_MHZ = 962
TACAN_X_HIGH_BASE_MHZ = 1151
TACAN_HIGH_CHANNEL_START = 64

type Modulation = Literal["AM", "FM"]


class Frequency(TypedDict):
    name: str
    mhz: float
    modulation: Modulation
    # A copy of another frequency for radios that cannot tune it
    copyOf: NotRequired[str]
    # A DCS radio transmission, which SRS does not play
    cockpitOnly: NotRequired[bool]
    # ARC-210 preset name, if not the upper-case name
    presetName: NotRequired[str]


class RadioSpec(TypedDict):
    label: str
    # Without channels, the radio keeps its presets in the mission
    channels: NotRequired[list[str]]
    presetNames: NotRequired[bool]
    # Overrides the aircraft's firstChannel for this radio
    firstChannel: NotRequired[int]


class AircraftSpec(TypedDict):
    """A player aircraft type. firstChannel is the cockpit number of mission
    channel 1, unless a radio sets its own. refuel ("boom", "probe", or
    "none") lists the tankers on Flaming Cliffs cards; "none" lists no tankers
    on any card. boom is the
    fastest boom the aircraft can use; fast-boom aircraft list both boom
    tankers."""

    name: str
    file: str
    radios: NotRequired[list[RadioSpec]]
    firstChannel: NotRequired[int]
    refuel: NotRequired[Literal["boom", "probe", "none"]]
    boom: NotRequired[Literal["fast", "slow"]]


class Tacan(TypedDict):
    channel: int
    mode: str
    callsign: str


class TankerSpec(TypedDict):
    group: str
    frequency: str
    tacan: Tacan
    type: str
    note: str
    refuel: Literal["boom", "probe"]
    boom: NotRequired[Literal["fast", "slow"]]
    carrierCapableOnly: NotRequired[bool]


class CarrierSpec(TypedDict):
    group: str
    name: str
    frequency: str
    tacan: Tacan
    icls: int
    link4Mhz: float


class SrsRadio(TypedDict):
    name: str
    aircraft: list[str]
    minMhz: float
    maxMhz: float
    modulation: Modulation
    # Preset order; without it, every frequency the radio tunes
    channels: NotRequired[list[str]]


class EamRadio(TypedDict):
    name: str
    srsRadio: str
    frequency: str


class Eam(TypedDict):
    guard: str
    radios: list[EamRadio]


class Comms(TypedDict):
    """comms.json"""

    frequencies: list[Frequency]
    home: dict[str, list[str]]
    channelLists: dict[str, list[str]]
    aircraft: dict[str, AircraftSpec]
    tankers: list[TankerSpec]
    carrier: CarrierSpec
    srsRadios: list[SrsRadio]
    eam: Eam


def fail(message: str) -> NoReturn:
    sys.exit(message)


@dataclass(frozen=True)
class Radio:
    """A template radio. channels is None for a radio left on its mission
    presets. first_channel is the cockpit number of mission channel 1."""

    label: str
    channels: list[str] | None
    preset_names: bool
    first_channel: int


@dataclass(frozen=True)
class Template:
    """A player template group: its unit type and spawn base."""

    group: str
    type: str
    base: str


class Plan:
    """The comm plan in comms.json."""

    def __init__(self, comms: Comms):
        self.comms = comms
        self.frequencies: dict[str, Frequency] = {}
        for entry in comms["frequencies"]:
            if entry["modulation"] not in MODULATIONS:
                fail(f"{entry['name']}: unknown modulation {entry['modulation']}")
            self.frequencies[entry["name"]] = entry
        self.aircraft = comms["aircraft"]

    def frequency(self, name: str) -> Frequency:
        if name not in self.frequencies:
            fail(f"{name} is not in the comms.json frequencies")
        return self.frequencies[name]

    def resolve(
        self, items: list[str], base: str, seen: tuple[str, ...] = ()
    ) -> list[str]:
        """Frequency names of a channel list, with @ references expanded."""
        names: list[str] = []
        for item in items:
            if item == "@home":
                names += self.comms["home"][base]
            elif item.startswith("@"):
                list_name = item[1:]
                if list_name in seen:
                    fail(f"channel list {list_name} includes itself")
                if list_name not in self.comms["channelLists"]:
                    fail(f"no channel list {list_name}")
                lists = self.comms["channelLists"]
                names += self.resolve(lists[list_name], base, (*seen, list_name))
            else:
                names.append(item)
        for name in names:
            self.frequency(name)
        return names

    def radios(self, unit_type: str, base: str) -> list[Radio]:
        info = self.aircraft[unit_type]
        return [
            Radio(
                radio["label"],
                self.resolve(radio["channels"], base) if "channels" in radio else None,
                radio.get("presetNames", False),
                radio.get("firstChannel", info.get("firstChannel", 1)),
            )
            for radio in info.get("radios", [])
        ]

    def mhz(self, name: str) -> float:
        return self.frequency(name)["mhz"]

    def modulation(self, name: str) -> int:
        return MODULATIONS[self.frequency(name)["modulation"]]

    def format(self, name: str) -> str:
        entry = self.frequency(name)
        return f"{entry['mhz']:.1f} {entry['modulation']}"


# -----------------------------------------------------------------------------
# Mission file
# -----------------------------------------------------------------------------


def table(node: TableNode, key: str | int, where: str) -> TableNode:
    if key not in node or not isinstance(node[key], TableNode):
        fail(f"{where}: no table {key!r}")
    return node.table(key)


def scalar(node: TableNode, key: str | int, where: str) -> ScalarNode:
    if key not in node or not isinstance(node[key], ScalarNode):
        fail(f"{where}: no value {key!r}")
    return node.scalar(key)


def tables(node: TableNode) -> Iterator[TableNode]:
    for item in node.sequence():
        if isinstance(item, TableNode):
            yield item


def mission_groups(root: TableNode) -> dict[str, TableNode]:
    groups = {}
    for side in root.table("coalition").entries.values():
        if not isinstance(side, TableNode) or "country" not in side:
            continue
        for country in tables(side.table("country")):
            for category in GROUP_CATEGORIES:
                if category in country:
                    for group in tables(country.table(category).table("group")):
                        groups[str(group.scalar("name").value)] = group
    return groups


def templates(groups: dict[str, TableNode]) -> list[Template]:
    result = []
    for name, group in groups.items():
        if not name.startswith(TEMPLATE_PREFIX):
            continue
        base = "carrier" if name.endswith(CARRIER_SUFFIX) else "shore"
        unit = group.table("units").table(1)
        result.append(Template(name, str(unit.scalar("type").value), base))
    return result


def first_unit(group: TableNode, where: str) -> TableNode:
    return table(table(group, "units", where), 1, where)


def waypoint_action(group: TableNode, action_id: str, where: str) -> TableNode:
    """Params of an action on the group's first waypoint."""
    point = table(table(table(group, "route", where), "points", where), 1, where)
    tasks = table(table(table(point, "task", where), "params", where), "tasks", where)
    for task in tables(tasks):
        params = task.get("params")
        if isinstance(params, TableNode) and "action" in params:
            action = params.table("action")
            if action.scalar("id").value == action_id:
                return table(action, "params", where)
    fail(f"{where} has no {action_id} on its first waypoint")


def tacan_hz(tacan: Tacan) -> int:
    if tacan["mode"] != "X":
        fail(f"TACAN mode {tacan['mode']} is not supported")
    channel = tacan["channel"]
    if channel < TACAN_HIGH_CHANNEL_START:
        mhz = TACAN_X_LOW_BASE_MHZ + channel - 1
    else:
        mhz = TACAN_X_HIGH_BASE_MHZ + channel - TACAN_HIGH_CHANNEL_START
    return mhz * HZ_PER_MHZ


def hz(mhz: float) -> int:
    return round(mhz * HZ_PER_MHZ)


def write_tacan(editor: LuaEditor, beacon: TableNode, tacan: Tacan, where: str):
    editor.set(scalar(beacon, "channel", where), tacan["channel"])
    editor.set(scalar(beacon, "modeChannel", where), tacan["mode"])
    editor.set(scalar(beacon, "callsign", where), tacan["callsign"])
    editor.set(scalar(beacon, "frequency", where), tacan_hz(tacan))


def write_presets(
    editor: LuaEditor, plan: Plan, template: Template, group: TableNode
) -> None:
    where = template.group
    unit = first_unit(group, where)
    radios = plan.radios(template.type, template.base)
    mission_radios = list(tables(unit.table("Radio"))) if "Radio" in unit else []
    if len(mission_radios) != len(radios):
        fail(
            f"{where}: {len(mission_radios)} radios in the mission, "
            f"{len(radios)} in comms.json"
        )
    for i, (radio, mission_radio) in enumerate(
        zip(radios, mission_radios, strict=True), 1
    ):
        if radio.channels is None:
            continue
        radio_where = f"{where} radio {i}"
        channels = table(mission_radio, "channels", radio_where)
        if len(radio.channels) > len(channels.sequence()):
            fail(
                f"{radio_where}: {len(radio.channels)} channels in comms.json, "
                f"{len(channels.sequence())} in the mission"
            )
        modulations = (
            mission_radio.table("modulations")
            if "modulations" in mission_radio
            else None
        )
        names = (
            table(mission_radio, "channelsNames", radio_where)
            if radio.preset_names
            else None
        )
        for ch, name in enumerate(radio.channels, 1):
            editor.set(scalar(channels, ch, radio_where), plan.mhz(name))
            if modulations is not None:
                editor.set(scalar(modulations, ch, radio_where), plan.modulation(name))
            elif plan.modulation(name) != MODULATIONS["AM"]:
                fail(f"{radio_where} has no modulations for {name}")
            if names is not None:
                preset_name = plan.frequency(name).get("presetName", name.upper())
                editor.set(scalar(names, ch, radio_where), preset_name)


def write_mission(plan: Plan, text: str) -> tuple[str, list[Template]]:
    """The mission file with the comm plan's values, and its player templates."""
    editor = LuaEditor(text)
    groups = mission_groups(editor.root)
    player_templates = templates(groups)
    for template in player_templates:
        if template.type not in plan.aircraft:
            fail(f"{template.type} ({template.group}) is not in comms.json aircraft")
        write_presets(editor, plan, template, groups[template.group])

    for tanker in plan.comms["tankers"]:
        name = tanker["group"]
        if name not in groups:
            fail(f"no tanker group {name}")
        group = groups[name]
        editor.set(scalar(group, "frequency", name), plan.mhz(tanker["frequency"]))
        editor.set(
            scalar(group, "modulation", name), plan.modulation(tanker["frequency"])
        )
        beacon = waypoint_action(group, "ActivateBeacon", name)
        write_tacan(editor, beacon, tanker["tacan"], name)

    carrier = plan.comms["carrier"]
    name = carrier["group"]
    if name not in groups:
        fail(f"no carrier group {name}")
    group = groups[name]
    unit = first_unit(group, name)
    editor.set(scalar(unit, "frequency", name), hz(plan.mhz(carrier["frequency"])))
    editor.set(scalar(unit, "modulation", name), plan.modulation(carrier["frequency"]))
    write_tacan(
        editor, waypoint_action(group, "ActivateBeacon", name), carrier["tacan"], name
    )
    icls = waypoint_action(group, "ActivateICLS", name)
    editor.set(scalar(icls, "channel", name), carrier["icls"])
    link4 = waypoint_action(group, "ActivateLink4", name)
    editor.set(scalar(link4, "frequency", name), hz(carrier["link4Mhz"]))
    return editor.text(), player_templates


# -----------------------------------------------------------------------------
# Preset cards
# -----------------------------------------------------------------------------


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


def tacan_text(tacan: Tacan) -> str:
    return f"{tacan['channel']}{tacan['mode']}"


def carrier_line(plan: Plan) -> str:
    carrier = plan.comms["carrier"]
    tacan = carrier["tacan"]
    return (
        f"{plan.format(carrier['frequency'])}, TACAN {tacan_text(tacan)} "
        f"{tacan['callsign']}, ICLS {carrier['icls']}, "
        f"Link 4 {carrier['link4Mhz']:.1f}, ACLS"
    )


def primary_radio(radios: list[Radio]) -> Radio | None:
    for radio in radios:
        if radio.channels and radio.channels[0] == PRIMARY_FIRST:
            return radio
    return None


def listed_tankers(
    plan: Plan, info: AircraftSpec, radios: list[Radio], carrier_capable: bool
) -> list[TankerSpec]:
    """Tankers on the aircraft's card. Aircraft with presets list the tankers
    on their presets; Flaming Cliffs aircraft list them by refuel type. The
    recovery tanker is listed only for aircraft that can recover aboard, on
    both their shore and carrier cards. Slow-boom aircraft do not list the
    fast boom tanker."""
    on_presets = {name for radio in radios for name in radio.channels or []}
    result = []
    for tanker in plan.comms["tankers"]:
        if radios:
            listed = tanker["frequency"] in on_presets
        else:
            listed = info.get("refuel") == tanker["refuel"]
        recovery_only = tanker.get("carrierCapableOnly", False) and not carrier_capable
        too_fast = info.get("boom") == "slow" and tanker.get("boom") == "fast"
        no_refuel = info.get("refuel") == "none"
        if listed and not (recovery_only or too_fast or no_refuel):
            result.append(tanker)
    return result


def render_card(
    plan: Plan, template: Template, title: str, carrier_capable: bool
) -> str:
    info = plan.aircraft[template.type]
    radios = plan.radios(template.type, template.base)
    out = [f"# {title}", ""]

    if not radios:
        rows = [
            [plan.format(name), name.upper()]
            for name, entry in plan.frequencies.items()
            if "copyOf" not in entry and not entry.get("cockpitOnly", False)
        ]
        add_table(out, ["Freq", "Name"], rows)
        out.append("")
    for radio in radios:
        if radio.channels is None:
            continue
        rows = [
            [str(ch - 1 + radio.first_channel), plan.format(name), name.upper()]
            for ch, name in enumerate(radio.channels, 1)
        ]
        out += [f"## {radio.label}", ""]
        add_table(out, ["Ch", "Freq", "Name"], rows)
        out.append("")

    primary = primary_radio(radios)
    rows = []
    for tanker in listed_tankers(plan, info, radios, carrier_capable):
        frequency = tanker["frequency"]
        row = [
            frequency.upper(),
            tanker["type"],
            tanker["note"],
            plan.format(frequency),
            tacan_text(tanker["tacan"]),
        ]
        if primary is not None:
            assert primary.channels is not None
            if frequency not in primary.channels:
                fail(f"{tanker['group']} not on the {info['name']} primary radio")
            preset = primary.channels.index(frequency) + primary.first_channel
            row.append(str(preset))
        rows.append(row)

    header = ["Callsign", "Type", "Note", "Freq", "TACAN"]
    if primary is not None:
        header.append("Preset")
    if rows:
        out += ["## Tankers", ""]
        add_table(out, header, rows)
        out.append("")

    # Only types that can recover aboard need the carrier
    if carrier_capable:
        out += [f"## {plan.comms['carrier']['name']}", "", carrier_line(plan)]
    elif out[-1] == "":
        out.pop()
    return "\n".join(out) + "\n"


def render_cards(plan: Plan, player_templates: list[Template]) -> dict[str, str]:
    """Map of file name to Markdown for every player template."""
    carrier_types = {t.type for t in player_templates if t.base == "carrier"}
    cards = {}
    for template in player_templates:
        info = plan.aircraft[template.type]
        file, title = info["file"], info["name"]
        carrier_capable = template.type in carrier_types
        if carrier_capable:
            file += f"-{template.base}"
            title += " (Carrier)" if template.base == "carrier" else " (Shore)"
        cards[f"{file}.md"] = render_card(plan, template, title, carrier_capable)
    return cards


# -----------------------------------------------------------------------------
# SRS presets
# -----------------------------------------------------------------------------


def srs_file_name(radio_name: str) -> str:
    """The name SRS matches a radio's preset file against."""
    return re.sub(r"[^a-zA-Z0-9]", "", radio_name).lower()


def tunes(radio: SrsRadio, entry: Frequency) -> bool:
    low = radio["minMhz"] - FREQ_TOLERANCE_MHZ
    high = radio["maxMhz"] + FREQ_TOLERANCE_MHZ
    in_range = low < entry["mhz"] < high
    return in_range and entry["modulation"] == radio["modulation"]


def preset_frequencies(plan: Plan, radio: SrsRadio) -> list[Frequency]:
    """The frequencies in an SRS radio's preset file, in order."""
    if "channels" in radio:
        # No channel list here uses @home, so the base is unused
        names = plan.resolve(radio["channels"], "shore")
        for name in names:
            if not tunes(radio, plan.frequency(name)):
                fail(f"{radio['name']} cannot tune {name}")
        return [plan.frequency(name) for name in names]
    result = []
    for entry in plan.frequencies.values():
        if entry.get("cockpitOnly", False):
            continue
        original = entry.get("copyOf")
        redundant = original is not None and tunes(radio, plan.frequency(original))
        if tunes(radio, entry) and not redundant:
            result.append(entry)
    return result


def render_presets(plan: Plan) -> dict[str, str]:
    """Map of file name to SRS preset file for every SRS radio."""
    srs_radios = plan.comms["srsRadios"]
    names = [srs_file_name(radio["name"]) for radio in srs_radios]
    for name in names:
        for other in names:
            if other != name and other.startswith(name):
                fail(f"{name}.txt would also load into {other}")

    files = {}
    for radio, name in zip(srs_radios, names, strict=True):
        lines = [
            f"{entry['name'].upper()}|{entry['mhz']:.1f}"
            for entry in preset_frequencies(plan, radio)
        ]
        if not lines:
            fail(f"{radio['name']} tunes no comm plan frequency")
        files[f"{name}.txt"] = "\n".join(lines) + "\n"
    return files


def eam_radio(
    name: str, modulation: int, freq: float, low: float, high: float, guard: float
) -> dict[str, object]:
    """An SRS EAM radio, with the fields and modes of the SRS default
    awacs-radios.json. Frequencies are in Hz."""
    return {
        "enc": False,
        "encKey": 1,
        "encMode": SRS_OVERLAY,
        "freqMax": high,
        "freqMin": low,
        "freq": freq,
        "modulation": modulation,
        "name": name,
        "secFreq": guard,
        "volume": 1.0,
        "freqMode": SRS_OVERLAY,
        "volMode": SRS_OVERLAY,
        "expansion": False,
        "channel": -1,
        "simul": False,
        "rtMode": SRS_OVERLAY,
    }


def render_eam(plan: Plan) -> str:
    """The SRS awacs-radios-custom.json for the eam radios."""
    eam = plan.comms["eam"]
    srs_radios = {radio["name"]: radio for radio in plan.comms["srsRadios"]}
    guard = plan.frequency(eam["guard"])
    intercom = eam_radio("Intercom", SRS_INTERCOM, 100.0, 100.0, 100.0, 0.0)
    intercom.update(encKey=0, encMode=0, freqMode=0, rtMode=SRS_RETRANSMIT_DISABLED)
    radios = [intercom]
    for spec in eam["radios"]:
        name = spec["name"]
        if spec["srsRadio"] not in srs_radios:
            fail(f"EAM {name}: no SRS radio {spec['srsRadio']}")
        srs_radio = srs_radios[spec["srsRadio"]]
        # SRS loads the first preset file whose name is a prefix
        reduced = srs_file_name(name)
        matching = [
            other for other in srs_radios if reduced.startswith(srs_file_name(other))
        ]
        if matching != [srs_radio["name"]]:
            fail(f"EAM {name} would load the preset files of {matching}")
        frequency = plan.frequency(spec["frequency"])
        if not tunes(srs_radio, frequency):
            fail(f"EAM {name} cannot tune {spec['frequency']}")
        guard_hz = float(hz(guard["mhz"])) if tunes(srs_radio, guard) else 0.0
        radios.append(
            eam_radio(
                name,
                MODULATIONS[srs_radio["modulation"]],
                float(hz(frequency["mhz"])),
                float(hz(srs_radio["minMhz"])),
                float(hz(srs_radio["maxMhz"])),
                guard_hz,
            )
        )
    needed, found = EAM_RADIO_COUNT - 1, len(radios) - 1
    if found != needed:
        fail(f"SRS needs {needed} EAM radios, comms.json has {found}")
    return json.dumps(radios, indent=2) + "\n"


# -----------------------------------------------------------------------------
# Output
# -----------------------------------------------------------------------------


def relative(path: Path) -> str:
    return str(path.relative_to(MISSION_DIR))


def sync_file(path: Path, content: str, check: bool) -> bool:
    """Write content to path. With check, change nothing and report a
    difference. Returns whether the file was already up to date."""
    if path.exists() and path.read_text(encoding="utf-8") == content:
        return True
    if check:
        print(f"stale: {relative(path)}", file=sys.stderr)
        return False
    path.write_text(content, encoding="utf-8", newline="\n")
    print(relative(path))
    return True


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


def load_plan() -> Plan:
    return Plan(cast(Comms, json.loads(COMMS_FILE.read_text(encoding="utf-8"))))


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Write the comm plan in comms.json into the mission and documents."
    )
    parser.add_argument("--check", action="store_true", help="fail if a file is stale")
    args = parser.parse_args()

    plan = load_plan()
    mission, player_templates = write_mission(
        plan, MISSION_FILE.read_text(encoding="utf-8")
    )
    results = [
        sync_file(MISSION_FILE, mission, args.check),
        sync(CARDS_DIR, "*.md", render_cards(plan, player_templates), args.check),
        sync(PRESETS_DIR, "*.txt", render_presets(plan), args.check),
        sync_file(EAM_FILE, render_eam(plan), args.check),
    ]
    if not all(results):
        print("Run: uv run python generate_comms.py", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
