"""Tests for mission_check.walk."""

from __future__ import annotations

from mission_check.walk import iter_groups
from tests.builders import GROUP_PATH, make_mission


def test_iter_groups_paths_and_categories() -> None:
    mission = make_mission()
    vehicle = {"groupId": 2, "name": "Tanks", "units": []}
    mission["coalition"]["red"]["country"][0]["vehicle"] = {"group": [vehicle]}
    found = [(side, cat, path) for side, cat, _, _, path, _ in iter_groups(mission)]
    assert found == [
        ("blue", "plane", GROUP_PATH),
        ("red", "vehicle", "coalition.red.country[0].vehicle.group[0]"),
    ]
