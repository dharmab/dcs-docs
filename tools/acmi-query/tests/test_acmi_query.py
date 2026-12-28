"""Tests against the synthetic recording described in conftest.py."""

from __future__ import annotations

import gc
import sqlite3
import warnings
import zipfile
from contextlib import closing
from pathlib import Path

import pytest

import acmi_query
from acmi_query import (
    Recording,
    classify,
    clean,
    flight_columns,
    interpolate,
    iter_lines,
    split_props,
)


def test_clean_removes_terminal_escapes():
    assert clean("a\x1b[31mb‮c\nd") == "a [31mb c d"


@pytest.mark.parametrize(
    ("tags", "kind"),
    [
        ("Air+FixedWing", "unit"),
        ("Weapon+Missile", "weapon"),
        ("Projectile+Shell", "ephemeral"),
        ("Misc+Decoy+Flare", "ephemeral"),
        ("Navaid+Static+Bullseye", "navaid"),
    ],
)
def test_classify(tags: str, kind: str):
    assert classify(tags) == kind


def test_split_props_unescapes_commas():
    assert split_props("Name=A\\, B,Color=Red,junk") == [
        ("Name", "A, B"),
        ("Color", "Red"),
    ]


def test_iter_lines_joins_continuations(tmp_path: Path):
    path = tmp_path / "x.acmi"
    path.write_text("a\\\n-b\nc\\\\\n\nd\n", encoding="utf-8")
    assert list(iter_lines(path)) == ["a\n-b", "c\\\\", "d"]


def test_iter_lines_rejects_multi_file_zip(tmp_path: Path):
    path = tmp_path / "x.zip.acmi"
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("a.txt.acmi", "")
        archive.writestr("b.txt.acmi", "")
    with pytest.raises(SystemExit, match="exactly one file"):
        list(iter_lines(path))


def test_iter_lines_rejects_oversized_zip(tmp_path: Path, monkeypatch):
    path = tmp_path / "x.zip.acmi"
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("a.txt.acmi", "FileType=text/acmi/tacview\n")
    monkeypatch.setattr(acmi_query, "MAX_TEXT_BYTES", 10)
    with pytest.raises(SystemExit, match="byte limit"):
        list(iter_lines(path))


def test_interpolate():
    before = {"t": 0.0, "lat": 0.0, "lon": 10.0, "alt": 100.0}
    after = {"t": 10.0, "lat": 1.0, "lon": 20.0, "alt": 200.0}
    assert interpolate(before, after, 2.5) == (0.25, 12.5, 125.0)
    assert interpolate(None, after, 0.0) == (1.0, 20.0, 200.0)
    assert interpolate(before, None, 99.0) == (0.0, 10.0, 100.0)
    assert interpolate(None, None, 0.0) is None


def test_flight_columns_converts_units():
    raw = '{"IAS": 100.0, "FuelWeight": 1234.4, "AOA": 5.5}'
    assert flight_columns(raw) == {
        "f_aoa": 5.5,
        "f_fuel_kg": 1234,
        "f_ias_kt": 194,
    }


def test_parse_time(acmi: Path):
    with closing(acmi_query.open_db(acmi)) as db:
        rec = Recording(db)
        assert rec.parse_time("90") == 90.0
        assert rec.parse_time("10:01") == 60.0
        assert rec.parse_time("10:00:30") == 30.0
        # Clock times before the start are on the next day.
        assert rec.parse_time("09:59:00") == 86_400 - 60


def test_summary(query):
    result = query("summary")
    info = result["info"]
    assert info["Title"] == "Test, mission"
    assert info["DataSource"] == "DCS 2.9"
    assert info["Duration"].startswith("60s")
    assert info["MissionClock"] == "10:00:00 - 10:01:00"
    assert info["Events"] == "2"
    counts = {(r["kind"], r["type"]): r["n"] for r in result["types"]}
    assert counts[("unit", "Ground+Vehicle")] == 2
    assert counts[("weapon", "Weapon+Missile")] == 1
    assert counts[("ephemeral", "Projectile+Shell")] == 3


def test_zipped_recording_matches_text(query, zipped_acmi: Path):
    assert query("summary", path=zipped_acmi) == query("summary")


def test_cache_is_reused(acmi: Path, isolated_cache: Path):
    acmi_query.open_db(acmi).close()
    (cache,) = (isolated_cache / "acmi-query").glob("*.db")
    # Rebuilding the index would restore the title from the recording.
    with closing(sqlite3.connect(cache)) as db, db:
        db.execute("UPDATE meta SET value = 'cached' WHERE key = 'Title'")
    with closing(acmi_query.open_db(acmi)) as db:
        title = db.execute("SELECT value FROM meta WHERE key = 'Title'").fetchone()[0]
    assert title == "cached"


def test_cache_rebuilt_when_schema_changes(acmi: Path, isolated_cache: Path):
    acmi_query.open_db(acmi).close()
    (cache,) = (isolated_cache / "acmi-query").glob("*.db")
    with closing(sqlite3.connect(cache)) as db, db:
        db.execute("UPDATE meta SET value = '0' WHERE key = 'SchemaVersion'")
    with closing(acmi_query.open_db(acmi)) as db:
        version = db.execute(
            "SELECT value FROM meta WHERE key = 'SchemaVersion'"
        ).fetchone()[0]
    assert version == str(acmi_query.SCHEMA_VERSION)


def test_objects(query):
    rows = {r["unit"]: r for r in query("objects")}
    viper = rows["Viper 1-1"]
    assert viper["id"] == "102"
    assert viper["spawn"] == "10:00:00"
    assert viper["gone"] == "10:01:00"
    assert viper["spawn_x"] == 11000
    assert viper["spawn_y"] == 0
    # The escape sequence in the unit name is stripped.
    assert "Hum [31mvee 1-1" in rows


def test_objects_alive_at(query):
    rows = query("objects", "--alive-at", "15", "--unit", "Truck")
    assert [r["id"] for r in rows] == ["105"]


def test_objects_kind_weapon(query):
    rows = query("objects", "--kind", "weapon")
    assert [(r["id"], r["name"], r["life_s"]) for r in rows] == [("201", "9M38", 29.0)]


def test_type_filter_matches_whole_tags(query):
    rows = query("objects", "--type", "Air")
    assert [r["unit"] for r in rows] == ["Viper 1-1"]


def test_color_filter_ignores_case(query):
    rows = query("objects", "--color", "blue")
    assert {r["unit"] for r in rows} == {"Viper 1-1", "Hum [31mvee 1-1"}


def test_coalition_filter_ignores_case(query):
    rows = query("objects", "--coalition", "allies")
    assert {r["unit"] for r in rows} == {"SA-11 Site 1-1", "AAA 1-1"}


def test_groups(query):
    rows = {r["group"]: r for r in query("groups")}
    convoy = rows["Convoy"]
    assert convoy["units"] == 2
    assert convoy["removed"] == 1
    assert convoy["first_spawn"] == "10:00:10"
    assert convoy["last_spawn"] == "10:00:40"
    assert rows["Viper 1"]["removed"] == 1
    assert rows["SA-11 Site 1"]["removed"] == 0


def test_timeline(query):
    rows = query("timeline", "--from", "5", "--to", "30")
    events = [(r["t"], r["event"], r["what"]) for r in rows]
    assert events == [
        (5.0, "Message", "101 Hello, world"),
        (6.0, "Message", "101 line one -line two"),
        (10.0, "SPAWN", "Truck 1-1 (Ural) [105]"),
        (20.0, "REMOVE", "Truck 1-1 (Ural) [105]"),
        (30.0, "LAUNCH", "9M38 by SA-11 Site 1-1 (SA-11) [101]"),
    ]


def test_timeline_no_weapons(query):
    rows = query("timeline", "--no-weapons")
    assert "LAUNCH" not in {r["event"] for r in rows}


def test_track(query):
    rows = query("track", "Viper 1-1", "--interval", "20")
    assert [r["t"] for r in rows] == [0.0, 20.0, 40.0, 60.0]
    first, second = rows[0], rows[1]
    assert first["alt_ft"] == 9843  # 3000 m
    assert first["agl_ft"] == 9186  # 2800 m
    assert first["hdg"] == 90
    assert first["f_ias_kt"] == 292  # 150 m/s
    assert second["vs_fpm"] == 0
    # 0.1 degrees of longitude per minute at latitude 42.1 is 137.7 m/s.
    assert second["gs_kt"] == pytest.approx(267.6, abs=1)


def test_track_by_hex_id(query):
    rows = query("track", "102", "--interval", "100")
    assert {r["id"] for r in rows} == {"102"}


def test_track_ambiguous_name_exits(query):
    with pytest.raises(SystemExit, match="matches 2 objects"):
        query("track", "Truck 1-1")


def test_track_ambiguous_name_narrowed_by_time(query):
    rows = query("track", "Truck 1-1", "--from", "30")
    assert {r["id"] for r in rows} == {"107"}


def test_track_unknown_name_exits(query):
    with pytest.raises(SystemExit, match="no object"):
        query("track", "Nobody")


def test_near(query):
    rows = {r["id"]: r for r in query("near", "Viper 1-1", "--range", "10")}
    assert set(rows) == {"101", "104", "106"}
    sa11 = rows["101"]
    # Closest at the end of the flight, about 2.8 km below the F-16.
    assert sa11["closest_nm"] == pytest.approx(2800 / 1852, abs=0.05)
    assert sa11["closest_at"] in ("10:00:59", "10:01:00")


def test_near_weapons(query):
    rows = query("near", "Viper 1-1", "--range", "1", "--kind", "weapon")
    assert [(r["id"], r["closest_nm"]) for r in rows] == [("201", 0.0)]


def test_shots_infers_same_coalition_launcher(query):
    (shot,) = query("shots")
    assert shot["weapon"] == "9M38"
    # The Humvee is nearer the launch point, but it is on the other side.
    assert shot["launcher"] == "SA-11 Site 1-1 (SA-11) [101]"
    assert shot["launch_dist_m"] == pytest.approx(255, abs=10)
    assert shot["flight_s"] == 29.0
    assert shot["nearest_at_end"] == "Viper 1-1 (F-16C_50) [102]"
    assert shot["miss_m"] == 0
    assert shot["nearest_fate"] == "removed +1.0s"


def test_shots_by_launcher_group(query):
    assert len(query("shots", "--launcher", "SA-11 Site 1")) == 1
    assert query("shots", "--launcher", "AAA 1") == []


def test_shots_finds_stationary_target(query, tmp_path: Path):
    """A parked unit is the nearest unit even if it last moved long before."""
    path = tmp_path / "stationary.txt.acmi"
    path.write_text(
        "FileType=text/acmi/tacview\n"
        "FileVersion=2.2\n"
        "0,ReferenceTime=2024-06-01T10:00:00Z\n"
        "#0\n"
        "101,T=41|42|100,Type=Ground+Vehicle,Name=Ural,Pilot=Truck 1-1,Color=Red\n"
        "#100\n"
        "201,T=41|42.01|3000,Type=Weapon+Bomb,Name=Mk-82,Color=Blue\n"
        # A shell that ends nearer the bomb than the truck does
        "301,T=41|42|101,Type=Projectile+Shell,Name=23mm,Color=Red\n"
        "#110\n"
        "201,T=41|42|101\n"
        "-201\n"
        "-301\n"
        "#115\n"
        "-101\n",
        encoding="utf-8",
    )
    (shot,) = query("shots", path=path)
    assert shot["nearest_at_end"] == "Truck 1-1 (Ural) [101]"
    assert shot["miss_m"] == 1
    assert shot["nearest_fate"] == "removed +5.0s"


def test_removals(query):
    rows = {r["unit"]: r for r in query("removals")}
    viper = rows["Viper 1-1 (F-16C_50) [102]"]
    assert viper["likely_cause"] == (
        "9M38 ended 0m away; from SA-11 Site 1-1 (SA-11) [101]"
    )
    # Speed skips the frozen samples before removal.
    assert viper["gs_kt"] > 250
    truck = rows["Truck 1-1 (Ural) [105]"]
    assert truck["likely_cause"] == "no weapon nearby"
    assert truck["gs_kt"] == 0


def test_guns(query):
    (row,) = query("guns")
    assert row["shooter"] == "AAA 1-1 (ZU-23) [106]"
    assert row["shell"] == "23mm"
    assert row["rounds"] == 3
    assert (row["first"], row["last"]) == ("10:00:20", "10:00:22")


def test_text_output(acmi: Path, monkeypatch, capsys):
    monkeypatch.setattr("sys.argv", ["acmi-query", "groups", str(acmi)])
    acmi_query.main()
    out = capsys.readouterr().out.splitlines()
    assert out[0].split()[:3] == ["group", "color", "units"]
    assert len(out) == 6


def test_command_closes_database(query):
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always", ResourceWarning)
        query("summary")
        # An unclosed connection warns when it is garbage collected.
        gc.collect()
    assert [str(w.message) for w in caught] == []


def test_missing_file_exits(tmp_path: Path):
    with pytest.raises(SystemExit, match="not found"):
        acmi_query.open_db(tmp_path / "missing.acmi")
