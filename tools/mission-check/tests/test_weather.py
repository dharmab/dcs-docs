"""Tests for mission_check.checks.weather."""

from __future__ import annotations

from tests.builders import make_mission


def test_weather_wind_needs_direction(run) -> None:
    mission = make_mission()
    mission["weather"]["wind"] = {"atGround": {"speed": 3}}
    _, out = run(mission)
    assert "mission.weather.wind.atGround: missing required field 'dir'" in out
