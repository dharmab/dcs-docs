#!/usr/bin/env python3
"""
Generate the ATIS recording of every variant of the mission.

Usage:
    uv run python generate_atis.py          # record variants whose text changed
    uv run python generate_atis.py --all    # record every variant
    uv run python generate_atis.py --check  # fail if a recording is stale

Recording needs Windows, for its speech synthesizer, and an ffmpeg with the
libvorbis encoder on PATH. The check does not.

The weather is the same for the whole mission, so each variant has one
recording. Its text comes from the variant's weather, start time, and dew point, and
from the runways and magnetic variation of its start in variants.json.

Outputs:

- atis/<start> - <conditions>.ogg: the recording. build_variants.py copies it
  into the variant.
- atis/<start> - <conditions>.txt: the text of the recording. The check compares
  it with the variant's weather.
- src/l10n/DEFAULT/ATIS.ogg: a copy of the first variant's recording, because src
  is that variant.
"""

import argparse
import copy
import re
import shutil
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path

from build_variants import (
    ATIS_DIR,
    ATIS_RECORDING,
    SOURCE_DIR,
    Conditions,
    LuaDict,
    Start,
    apply_conditions,
    atis_recording,
    load_variants,
    read_table,
)

ATIS_SCRIPT = SOURCE_DIR / "l10n" / "DEFAULT" / "ATIS.lua"

VOICE = "Microsoft Zira Desktop"
SPEECH_RATE = 1  # -10 to 10, where 0 is the voice's normal speed
# Reads speech.txt and writes speech.wav in the working directory
SPEECH_SCRIPT = f"""
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Speech
$synthesizer = New-Object System.Speech.Synthesis.SpeechSynthesizer
$synthesizer.SelectVoice('{VOICE}')
$synthesizer.Rate = {SPEECH_RATE}
$synthesizer.SetOutputToWaveFile("$pwd\\speech.wav")
$synthesizer.Speak([IO.File]::ReadAllText("$pwd\\speech.txt"))
$synthesizer.Dispose()
"""
LOUDNESS_LUFS = -16
VORBIS_QUALITY = 3
# Silence between the end of a recording and its next broadcast
MIN_PAUSE_SECONDS = 2.0

FEET_PER_METER = 1 / 0.3048
KNOTS_PER_METER_PER_SECOND = 3600 / 1852
INHG_PER_MMHG = 1 / 25.4
HPA_PER_MMHG = 1013.25 / 760
LAPSE_CELSIUS_PER_METER = 0.0065
DEW_POINT_LAPSE_CELSIUS_PER_METER = 0.0018
CAUCASUS_UTC_OFFSET_HOURS = 4
SECONDS_PER_DAY = 86400
# ATIS gives a longer visibility as "or more"
MAX_VISIBILITY_KILOMETERS = 10

LETTERS = ("Alpha", "Bravo", "Charlie", "Delta", "Echo", "Foxtrot", "Golf", "Hotel")
DIGITS = (
    "zero",
    "one",
    "two",
    "three",
    "four",
    "five",
    "six",
    "seven",
    "eight",
    "niner",
)
# Coverage of the lowest layer of each cloud preset the variants use
CLOUD_COVERAGE = {"Preset1": "few", "RainyPreset4": "broken"}
PRECIPITATION = {0: None, 1: "Light rain", 3: "Light snow"}
# Spellings that make the voice say a word correctly
PRONUNCIATIONS = {
    "Krymsk": "Krimsk",
    "Vaziani": "Vah zee ah knee",
    "Batumi": "Bah too mee",
    "QNH": "Q N H",
    # Otherwise, it rhymes with "kind"
    "wind": "winned",
}


@dataclass(frozen=True)
class Recording:
    path: Path
    text: str

    @property
    def text_path(self) -> Path:
        return self.path.with_suffix(".txt")

    def is_current(self) -> bool:
        return (
            self.path.exists()
            and self.text_path.exists()
            and self.text_path.read_text(encoding="utf-8") == self.text + "\n"
        )


def spell(digits: str) -> str:
    """The digits read one at a time, such as "two two zero"."""
    return " ".join(DIGITS[int(digit)] for digit in digits)


def spell_altitude(feet: int) -> str:
    """An altitude in hundreds of feet, such as "one one thousand four hundred"."""
    thousands, hundreds = feet // 1000, feet % 1000 // 100
    parts = []
    if thousands:
        parts.append(f"{spell(str(thousands))} thousand")
    if hundreds:
        parts.append(f"{spell(str(hundreds))} hundred")
    return " ".join(parts)


def wind_text(weather: LuaDict, start: Start) -> str:
    ground = weather["wind"]["atGround"]
    knots = round(ground["speed"] * KNOTS_PER_METER_PER_SECOND)
    if knots == 0:
        return "Surface wind calm"
    # The mission file has the direction the wind blows toward
    wind_from = ground["dir"] + 180 - start["magneticVariation"]
    heading = round(wind_from / 10) * 10 % 360 or 360
    unit = "knot" if knots == 1 else "knots"
    return f"Surface wind {spell(f'{heading:03}')} degrees, {spell(str(knots))} {unit}"


def visibility_text(weather: LuaDict) -> str:
    if weather["enable_fog"] or weather["enable_dust"]:
        raise ValueError("fog and dust are not supported")
    kilometers = weather["visibility"]["distance"] // 1000
    if kilometers >= MAX_VISIBILITY_KILOMETERS:
        maximum = spell(str(MAX_VISIBILITY_KILOMETERS))
        return f"Visibility {maximum} kilometers or more"
    return f"Visibility {spell(str(kilometers))} kilometers"


def weather_text(weather: LuaDict, start: Start) -> str:
    """Precipitation and clouds."""
    clouds = weather["clouds"]
    if "preset" not in clouds:
        return "Sky clear"
    # The base is above sea level, but ATIS gives heights above the airfield
    feet = (clouds["base"] - start["elevation"]) * FEET_PER_METER
    # ICAO rounds down, in larger steps above 10,000 ft
    step = 100 if feet < 10000 else 1000
    altitude = spell_altitude(int(feet // step) * step)
    text = f"Clouds {CLOUD_COVERAGE[clouds['preset']]}, {altitude} feet"
    precipitation = PRECIPITATION[clouds["iprecptns"]]
    return f"{precipitation}. {text}" if precipitation else text


def spell_temperature(celsius: float) -> str:
    rounded = round(celsius)
    sign = "minus " if rounded < 0 else ""
    return sign + spell(str(abs(rounded)))


def temperature_text(weather: LuaDict, start: Start, conditions: Conditions) -> str:
    # Both are at sea level in their files
    elevation = start["elevation"]
    temperature = weather["season"]["temperature"] - elevation * LAPSE_CELSIUS_PER_METER
    dew_point = conditions["dewPoint"] - elevation * DEW_POINT_LAPSE_CELSIUS_PER_METER
    if dew_point > temperature:
        raise ValueError(f"{conditions['label']}: dew point is above the temperature")
    return (
        f"Temperature {spell_temperature(temperature)}, "
        f"dew point {spell_temperature(dew_point)}"
    )


def spell_runways(runways: list[str]) -> str:
    """Runway numbers, such as "runways zero four and two two"."""
    noun = "runway" if len(runways) == 1 else "runways"
    return f"{noun} {' and '.join(spell(runway) for runway in runways)}"


def runway_text(start: Start) -> str:
    landing, departure = start["landingRunways"], start["departureRunways"]
    if landing == departure:
        return f"Landing and departing {spell_runways(landing)}"
    return f"Landing {spell_runways(landing)}, departing {spell_runways(departure)}"


def atis_text(
    mission: LuaDict, start: Start, conditions: Conditions, letter: str
) -> str:
    weather = mission["weather"]
    # The mission's start time, in UTC
    utc = mission["start_time"] - CAUCASUS_UTC_OFFSET_HOURS * 3600
    minutes = utc % SECONDS_PER_DAY // 60
    clock = f"{minutes // 60:02}{minutes % 60:02}"
    altimeter = f"{round(weather['qnh'] * INHG_PER_MMHG * 100):04}"
    qnh = f"{round(weather['qnh'] * HPA_PER_MMHG):04}"
    # The order and units of an international (ICAO) ATIS, with the altimeter setting
    # in inches of mercury for aircraft that need it
    sentences = (
        f"{start['airfield']} information {letter}",
        f"Time {spell(clock)} Zulu",
        runway_text(start),
        wind_text(weather, start),
        visibility_text(weather),
        weather_text(weather, start),
        temperature_text(weather, start, conditions),
        f"QNH {spell(qnh.removeprefix('0'))}",
        f"Altimeter {spell(altimeter)}",
        f"Acknowledge information {letter} on first contact",
    )
    return ". ".join(sentences) + "."


def recordings() -> list[Recording]:
    """The recording of every variant. The first is the recording of src."""
    variants = load_variants()
    source = read_table(SOURCE_DIR / "mission")
    result = []
    for start in variants["starts"]:
        for letter, conditions in zip(LETTERS, variants["conditions"], strict=False):
            mission = copy.deepcopy(source)
            apply_conditions(mission, start, conditions)
            text = atis_text(mission, start, conditions, letter)
            result.append(Recording(atis_recording(start, conditions), text))
    return result


def broadcast_interval() -> float:
    """Seconds between broadcasts, from ATIS.lua."""
    script = ATIS_SCRIPT.read_text(encoding="utf-8")
    match = re.search(r"interval = ([\d.]+)", script)
    if match is None:
        raise ValueError(f"no interval in {ATIS_SCRIPT}")
    return float(match.group(1))


def duration(path: Path) -> float:
    """Seconds of audio in a mono or stereo Ogg Vorbis file."""
    data = path.read_bytes()
    # The sample rate is 12 bytes into the identification header. The last page
    # has the number of samples 6 bytes after its capture pattern.
    header = data.index(b"\x01vorbis")
    sample_rate = int.from_bytes(data[header + 12 : header + 16], "little")
    last_page = data.rindex(b"OggS")
    samples = int.from_bytes(data[last_page + 6 : last_page + 14], "little")
    return samples / sample_rate


def record(recording: Recording) -> None:
    speech = recording.text
    for word, pronunciation in PRONUNCIATIONS.items():
        speech = speech.replace(word, pronunciation)
    with tempfile.TemporaryDirectory() as directory:
        Path(directory, "speech.txt").write_text(speech, encoding="utf-8")
        # Windows PowerShell, because PowerShell 7 does not include System.Speech
        subprocess.run(
            ["powershell.exe", "-NoProfile", "-Command", SPEECH_SCRIPT],
            cwd=directory,
            check=True,
        )
        subprocess.run(
            [
                *("ffmpeg", "-hide_banner", "-loglevel", "error", "-y"),
                *("-i", "speech.wav"),
                *("-af", f"loudnorm=I={LOUDNESS_LUFS},aresample=22050"),
                *("-ac", "1", "-c:a", "libvorbis", "-q:a", str(VORBIS_QUALITY)),
                # Without these, each run writes a different file
                *("-fflags", "+bitexact", "-flags:a", "+bitexact"),
                "speech.ogg",
            ],
            cwd=directory,
            check=True,
        )
        recording.path.parent.mkdir(exist_ok=True)
        shutil.copyfile(Path(directory, "speech.ogg"), recording.path)
    recording.text_path.write_text(
        recording.text + "\n", encoding="utf-8", newline="\n"
    )


def problems(expected: list[Recording]) -> list[str]:
    result = [f"stale: {r.path.name}" for r in expected if not r.is_current()]
    names = {path.name for r in expected for path in (r.path, r.text_path)}
    extra = sorted(p.name for p in ATIS_DIR.glob("*") if p.name not in names)
    result += [f"not generated: {name}" for name in extra]
    if result:
        return result
    source_copy = SOURCE_DIR / ATIS_RECORDING
    if (
        not source_copy.exists()
        or source_copy.read_bytes() != expected[0].path.read_bytes()
    ):
        result.append(f"stale: src/{ATIS_RECORDING.as_posix()}")
    longest = broadcast_interval() - MIN_PAUSE_SECONDS
    for recording in expected:
        seconds = duration(recording.path)
        if seconds > longest:
            result.append(
                f"{recording.path.name} is {seconds:.1f} s long, but the interval in "
                f"ATIS.lua allows {longest:.1f} s"
            )
    return result


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Generate the ATIS recording of every variant of the mission."
    )
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--all", action="store_true", help="record every variant")
    group.add_argument(
        "--check", action="store_true", help="fail if a recording is stale"
    )
    args = parser.parse_args()

    expected = recordings()
    if not args.check:
        for recording in expected:
            if args.all or not recording.is_current():
                record(recording)
                print(f"{recording.path.name}: {duration(recording.path):.1f} s")
        names = {path.name for r in expected for path in (r.path, r.text_path)}
        for path in ATIS_DIR.glob("*"):
            if path.name not in names:
                path.unlink()
                print(f"removed {path.name}")
        shutil.copyfile(expected[0].path, SOURCE_DIR / ATIS_RECORDING)

    found = problems(expected)
    for problem in found:
        print(problem, file=sys.stderr)
    if found and args.check:
        print("Run: uv run python generate_atis.py", file=sys.stderr)
    return 1 if found else 0


if __name__ == "__main__":
    raise SystemExit(main())
