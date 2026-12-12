"""A synthetic recording with known answers, and a fixture that queries it.

The recording, relative to ReferenceLatitude 42 and ReferenceLongitude 41:

- 101 "SA-11 Site 1-1": Red SA-11 launcher, static at lat +0.1, lon +0.103.
- 104 Humvee: Blue vehicle at lat +0.1, lon +0.1. It is nearer the missile's
  launch point than the SA-11, but the missile is Red, so the SA-11 is the
  launcher.
- 102 "Viper 1-1": Blue F-16 at 3000 m flying east from lon 0 at t=0 to lon
  0.1 * 59/60 at t=59. It freezes at t=59, as destroyed units do, and is removed
  at t=60.
- 201: Red 9M38 missile launched at t=30 from lon +0.1 at 205 m. It ends on
  the F-16 at t=59.
- 105 and 107 "Truck 1-1": the same Red unit name spawned twice. 105 lives from
  t=10 to t=20 with no weapon nearby. 107 spawns at t=40 and lives to the end.
- 106 "AAA 1-1": Red ZU-23 at lat +0.2 that fires three shells at t=20-22.
- Events: a message with an escaped comma at t=5, and a message continued onto
  a line that starts with "-" at t=6.
"""

from __future__ import annotations

import json
import sys
import tempfile
import zipfile
from collections import defaultdict
from collections.abc import Iterator
from pathlib import Path

import pytest
import structlog

import acmi_query

END_T = 60
F16_STOP_T = 59


def f16_lon(t: float) -> float:
    return 0.1 * min(t, F16_STOP_T) / END_T


def missile_point(t: float) -> tuple[float, float]:
    """Missile lon offset and altitude, linear from launch to the F-16."""
    f = (t - 30) / (F16_STOP_T - 30)
    return 0.1 + (f16_lon(F16_STOP_T) - 0.1) * f, 205 + (3000 - 205) * f


def recording_text() -> str:
    frames: dict[int, list[str]] = defaultdict(list)
    frames[0] += [
        "101,T=0.103|0.1|200|0|0|0|8000|11000|0,Type=Ground+AntiAircraft,"
        "Name=SA-11,Pilot=SA-11 Site 1-1,Group=SA-11 Site 1,Color=Red,"
        "Coalition=Allies,Country=ru",
        "104,T=0.1|0.1|200|0|0|0|7900|11000|0,Type=Ground+Light+Vehicle,"
        "Name=Humvee,Pilot=Hum\x1b[31mvee 1-1,Group=Humvee,Color=Blue,"
        "Coalition=Enemies,Country=us",
        "106,T=0|0.2|150|0|0|0|0|22000|0,Type=Ground+AntiAircraft,Name=ZU-23,"
        "Pilot=AAA 1-1,Group=AAA 1,Color=Red,Coalition=Allies,Country=ru",
        "102,T=0|0.1|3000|0|0|90|0|11000|90,Type=Air+FixedWing,Name=F-16C_50,"
        "Pilot=Viper 1-1,Group=Viper 1,Color=Blue,Coalition=Enemies,Country=us,"
        "AGL=2800,IAS=150",
    ]
    for t in range(1, END_T + 1):
        frames[t].append(f"102,T={f16_lon(t):.6f}||||||||")
    frames[END_T].append("-102")

    frames[5].append("0,Event=Message|101|Hello\\, world")
    frames[6].append("0,Event=Message|101|line one\\\n-line two")

    truck = "Type=Ground+Vehicle,Name=Ural,Pilot=Truck 1-1,Group=Convoy,Color=Red"
    frames[10].append(f"105,T=0|0.5|100|0|0|0|0|55000|0,{truck}")
    frames[20].append("-105")
    frames[40].append(f"107,T=0|0.5|100|0|0|0|0|55000|0,{truck}")

    for i, t in enumerate((20, 21, 22)):
        shell = 0x301 + i
        frames[t].append(
            f"{shell:x},T=0|0.2|152,Type=Projectile+Shell,Name=23mm,Color=Red"
        )
        frames[t + 1].append(f"-{shell:x}")

    lon, alt = missile_point(30)
    frames[30].append(
        f"201,T={lon}|0.1|{alt}||||||,Type=Weapon+Missile,Name=9M38,Color=Red,"
        "Coalition=Allies"
    )
    for t in range(31, F16_STOP_T + 1):
        lon, alt = missile_point(t)
        frames[t].append(f"201,T={lon:.6f}||{alt:.1f}||||||")
    frames[F16_STOP_T].append("-201")

    lines = [
        "FileType=text/acmi/tacview",
        "FileVersion=2.2",
        "0,ReferenceTime=2024-06-01T10:00:00Z",
        "0,ReferenceLatitude=42",
        "0,ReferenceLongitude=41",
        "0,Title=Test\\, mission",
        "0,DataSource=DCS 2.9",
        "// a comment",
    ]
    for t in sorted(frames):
        lines.append(f"#{t}")
        lines += frames[t]
    return "\n".join(lines) + "\n"


@pytest.fixture(autouse=True)
def isolated_cache(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Iterator[Path]:
    """Keep caches out of the real temp directory."""
    temp = tmp_path / "temp"
    temp.mkdir()
    monkeypatch.setattr(tempfile, "tempdir", str(temp))
    yield temp
    # main() binds structlog to this test's captured stderr, which pytest
    # closes after the test.
    structlog.reset_defaults()


@pytest.fixture
def acmi(tmp_path: Path) -> Path:
    path = tmp_path / "test.txt.acmi"
    path.write_text(recording_text(), encoding="utf-8")
    return path


@pytest.fixture
def zipped_acmi(tmp_path: Path) -> Path:
    path = tmp_path / "test.zip.acmi"
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("test.txt.acmi", recording_text())
    return path


@pytest.fixture
def query(acmi: Path, monkeypatch, capsys):
    """Run an acmi-query command against the recording and return its JSON."""

    def _query(command: str, *args: str, path: Path = acmi):
        argv = ["acmi-query", command, str(path), "--json", *args]
        monkeypatch.setattr(sys, "argv", argv)
        acmi_query.main()
        return json.loads(capsys.readouterr().out)

    return _query
