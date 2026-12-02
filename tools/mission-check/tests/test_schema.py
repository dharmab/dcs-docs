"""Tests for mission_check.schema."""

from __future__ import annotations

import pytest

from mission_check.checks.warehouses import KNOWN_WAREHOUSE_FIELDS
from mission_check.schema import edit_distance, suggest_field


@pytest.mark.parametrize(
    ("a", "b", "expected"),
    [
        ("", "", 0),
        ("abc", "", 3),
        ("", "abc", 3),
        ("kitten", "sitting", 3),
        ("coalition", "coalition", 0),
        ("dynamicSpwn", "dynamicSpawn", 1),
    ],
)
def test_edit_distance(a: str, b: str, expected: int) -> None:
    assert edit_distance(a, b) == expected


def test_suggest_field_finds_close_match() -> None:
    assert suggest_field("dynamicSpwn", KNOWN_WAREHOUSE_FIELDS) == "dynamicSpawn"


def test_suggest_field_ignores_case() -> None:
    assert suggest_field("COALITION", KNOWN_WAREHOUSE_FIELDS) == "coalition"


def test_suggest_field_rejects_distant_name() -> None:
    assert suggest_field("zzzzzzzzzzzzzzzz", {"planes", "helicopters"}) is None
