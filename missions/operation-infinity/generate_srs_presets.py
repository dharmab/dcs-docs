#!/usr/bin/env python3
"""
Write SRS channel preset files for the Flaming Cliffs radios to srs-presets/.

Usage:
    uv run python generate_srs_presets.py          # write the files
    uv run python generate_srs_presets.py --check  # fail if a file is stale

Reads the comm plan and the SRS radios from comms.json. Each radio gets one
file of "NAME|MHz" lines: the comm plan frequencies it can tune (in range and
on its modulation), in comm plan order. The files carry no modulation; SRS uses
the radio's. A copy of a frequency for radios that cannot tune the original (copyOf)
is left out when the radio can tune the original.

SRS loads a preset file into a radio when the file name, reduced to lowercase
letters and digits, is a prefix of the radio name reduced the same way. Files
are named with the reduced radio name, and no file may be a prefix of another
listed radio, or SRS could load it into the wrong radio.
"""

import argparse
import json
import re
import sys
from pathlib import Path

MISSION_DIR = Path(__file__).resolve().parent
COMMS_FILE = MISSION_DIR / "comms.json"
PRESETS_DIR = MISSION_DIR / "srs-presets"
FREQ_TOLERANCE_MHZ = 0.001


def srs_file_name(radio_name: str) -> str:
    """The name SRS matches a radio's preset file against."""
    return re.sub(r"[^a-zA-Z0-9]", "", radio_name).lower()


def render(comms: dict) -> dict[str, str]:
    """Map of file name to file content for every SRS radio."""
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


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[1])
    parser.add_argument("--check", action="store_true", help="fail if a file is stale")
    args = parser.parse_args()

    files = render(json.loads(COMMS_FILE.read_text(encoding="utf-8")))
    on_disk = {path.name for path in PRESETS_DIR.glob("*.txt")}

    if args.check:
        stale = [
            name
            for name, content in sorted(files.items())
            if name not in on_disk
            or (PRESETS_DIR / name).read_text(encoding="utf-8") != content
        ]
        extra = sorted(on_disk - files.keys())
        for name in stale:
            print(f"{name} is stale; run uv run python generate_srs_presets.py")
        for name in extra:
            print(f"{name} has no radio in comms.json")
        if stale or extra:
            sys.exit(1)
        return

    PRESETS_DIR.mkdir(exist_ok=True)
    for name in on_disk - files.keys():
        (PRESETS_DIR / name).unlink()
    for name, content in files.items():
        (PRESETS_DIR / name).write_text(content, encoding="utf-8", newline="\n")
        print(name)


if __name__ == "__main__":
    main()
