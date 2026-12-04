"""Tests for mission_check.checks.consistency."""

from __future__ import annotations

import copy
from typing import Any

import pytest

from mission_check.checks.consistency import tacan_frequency_hz
from tests.builders import (
    GROUP_PATH,
    add_carrier,
    blue_group,
    make_aircraft_group,
    make_aircraft_unit,
    make_beacon_mission,
    make_mission,
    make_waypoint,
)


def add_second_group(mission: dict[str, Any], group: dict[str, Any]) -> None:
    mission["coalition"]["blue"]["country"][0]["plane"]["group"].append(group)


def test_duplicate_group_id(run) -> None:
    mission = make_mission()
    add_second_group(
        mission, make_aircraft_group(1, "Hornet", [make_aircraft_unit(2, "Hornet-1")])
    )
    _, out = run(mission)
    assert f"duplicate groupId 1 (first seen at {GROUP_PATH})" in out


def test_duplicate_group_name(run) -> None:
    mission = make_mission()
    add_second_group(
        mission, make_aircraft_group(2, "Viper", [make_aircraft_unit(2, "Hornet-1")])
    )
    _, out = run(mission)
    assert "duplicate group name 'Viper'" in out


def test_duplicate_unit_id_and_name(run) -> None:
    mission = make_mission()
    unit = copy.deepcopy(blue_group(mission)["units"][0])
    add_second_group(mission, make_aircraft_group(2, "Hornet", [unit]))
    _, out = run(mission)
    assert "duplicate unitId 1" in out
    assert "duplicate unit name 'Viper-1'" in out


def test_waypoint_airdrome_not_in_warehouses(run) -> None:
    mission = make_mission()
    blue_group(mission)["route"]["points"].append(make_waypoint(airdromeId=99))
    code, out = run(mission)
    assert code == 1
    assert (
        f"{GROUP_PATH}.route.points[1]: airdromeId 99 not found in warehouse airports"
    ) in out


def test_country_not_in_its_coalition(run) -> None:
    mission = make_mission()
    mission["coalitions"]["blue"] = [21]
    mission["coalitions"]["red"] = [0, 2]
    _, out = run(mission)
    assert "coalition.blue.country[0]: country 2 is not in mission.coalitions.blue" in (
        out
    )


def test_country_in_two_coalitions(run) -> None:
    mission = make_mission()
    mission["coalitions"]["red"] = [0, 2]
    _, out = run(mission)
    assert "mission.coalitions.red: country 2 is also assigned to 'blue'" in out


def test_unassigned_country_under_blue(run) -> None:
    mission = make_mission()
    mission["coalitions"]["blue"] = [21]
    _, out = run(mission)
    assert "coalition.blue.country[0]: country 2 is not in mission.coalitions.blue" in (
        out
    )


def make_parking_mission(**unit_fields: Any) -> dict[str, Any]:
    mission = make_mission()
    group = blue_group(mission)
    group["route"]["points"][0]["type"] = "TakeOffParking"
    group["units"][0].update(unit_fields)
    return mission


def test_parking_start_passes(run) -> None:
    code, out = run(make_parking_mission(parking="55", parking_id="36"))
    assert code == 0, out


def test_parking_start_missing_parking_id(run) -> None:
    _, out = run(make_parking_mission(parking="55"))
    assert f"{GROUP_PATH}.units[0]: airfield parking start needs 'parking_id'" in out


def test_parking_start_missing_parking(run) -> None:
    _, out = run(make_parking_mission(parking_id="36"))
    assert f"{GROUP_PATH}.units[0]: airfield parking start needs 'parking'" in out


def test_hot_parking_start_is_checked(run) -> None:
    mission = make_parking_mission()
    blue_group(mission)["route"]["points"][0]["type"] = "TakeOffParkingHot"
    _, out = run(mission)
    assert "airfield parking start needs 'parking'" in out


def test_parking_id_must_be_string(run) -> None:
    _, out = run(make_parking_mission(parking="55", parking_id=36))
    assert "'parking_id' must be a string, got 36" in out


def test_numeric_parking_passes(run) -> None:
    code, out = run(make_parking_mission(parking=55, parking_id="36"))
    assert code == 0, out


@pytest.mark.parametrize("value", [55.5, True, {"spot": 55}])
def test_parking_must_be_string_or_integer(run, value: Any) -> None:
    _, out = run(make_parking_mission(parking=value, parking_id="36"))
    assert "'parking' must be a string or integer, got" in out


def test_ship_parking_start_needs_no_parking(run) -> None:
    mission = make_mission()
    add_carrier(mission)
    blue_group(mission)["route"]["points"] = [
        make_waypoint(type="TakeOffParking", linkUnit=100, helipadId=100)
    ]
    code, out = run(mission)
    assert code == 0, out


@pytest.mark.parametrize(
    ("channel", "mode", "aa", "mhz"),
    [
        (1, "X", False, 962),
        (63, "X", False, 1024),
        (64, "X", False, 1151),
        (100, "X", False, 1187),
        (1, "Y", False, 1088),
        (100, "Y", False, 1061),
        (100, "X", True, 1061),
    ],
)
def test_tacan_frequency_hz(channel: int, mode: str, aa: bool, mhz: int) -> None:
    assert tacan_frequency_hz(channel, mode, aa) == mhz * 1_000_000


def test_valid_tacan_passes(run) -> None:
    code, out = run(make_beacon_mission())
    assert code == 0, out


@pytest.mark.parametrize(("mode", "mhz"), [("X", 1187), ("Y", 1061)])
def test_ship_tacan_system_valid_in_both_modes(run, mode: str, mhz: int) -> None:
    mission = make_beacon_mission(system=3, modeChannel=mode, frequency=mhz * 10**6)
    code, out = run(mission)
    assert code == 0, out


@pytest.mark.parametrize(("system", "mode"), [(13, "X"), (14, "Y")])
def test_air_to_air_tacan_passes(run, system: int, mode: str) -> None:
    mission = make_beacon_mission(
        system=system, modeChannel=mode, AA=True, frequency=1061000000
    )
    code, out = run(mission)
    assert code == 0, out


@pytest.mark.parametrize(("system", "mode"), [(13, "Y"), (14, "X")])
def test_air_to_air_tacan_system_mismatch(run, system: int, mode: str) -> None:
    mission = make_beacon_mission(
        system=system, modeChannel=mode, AA=True, frequency=1061000000
    )
    _, out = run(mission)
    assert f"TACAN 100{mode} has system {system}, not valid for mode {mode}" in out


def test_tacan_frequency_mismatch(run) -> None:
    _, out = run(make_beacon_mission(channel=101))
    assert (
        "TACAN 101X frequency 1187000000 does not match channel, expected 1188000000"
    ) in out


def test_tacan_system_mismatch(run) -> None:
    _, out = run(make_beacon_mission(modeChannel="Y", frequency=1061000000))
    assert "TACAN 100Y has system 4, not valid for mode Y" in out


def test_tacan_channel_out_of_range(run) -> None:
    _, out = run(make_beacon_mission(channel=127))
    assert "TACAN channel 127 must be 1 to 126" in out


def test_tacan_bad_mode(run) -> None:
    _, out = run(make_beacon_mission(modeChannel="Z"))
    assert "TACAN modeChannel 'Z' must be 'X' or 'Y'" in out


def test_non_tacan_beacon_ignored(run) -> None:
    code, out = run(make_beacon_mission(type=1, frequency=0))
    assert code == 0, out
