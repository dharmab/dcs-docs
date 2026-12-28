"""Tests for mission_check.lua_edit."""

from __future__ import annotations

import pytest

from mission_check.lua import LuaValue
from mission_check.lua_edit import (
    LuaEditor,
    format_lua_assignment,
    format_lua_scalar,
    parse_lua_tree,
)

SAMPLE = """mission = {
    ["name"] = "Texaco",
    ["frequency"] = 270.5,
    ["blue"] = {80},
    ["flag"] = false,
    -- a comment
    plain = -1.5e-3,
    ["Radio"] = {
        [1] = {
            ["channels"] = {
                [1] = 255.1,
                [2] = 243,
            },
        },
    },
    ["text"] = "a\\nb \\"q\\"",
}
"""


def test_parse_keys_and_values() -> None:
    root = parse_lua_tree(SAMPLE)
    assert root.scalar("name").value == "Texaco"
    assert root.scalar("frequency").value == 270.5
    assert root.table("blue").scalar(1).value == 80
    assert root.scalar("flag").value is False
    assert root.scalar("plain").value == -1.5e-3
    channels = root.table("Radio").table(1).table("channels")
    assert len(channels.sequence()) == 2
    assert [channels.scalar(k).value for k in (1, 2)] == [255.1, 243]
    assert root.scalar("text").value == 'a\nb "q"'


@pytest.mark.parametrize(
    ("lua", "expected"),
    [
        ("3.055902197933e-11", 3.055902197933e-11),
        ("1e5", 1e5),
        ("1E5", 1e5),
        ("-2.5e+3", -2.5e3),
        ("2.e-3", 2e-3),
        (".5e1", 5.0),
        ("1.7976931348623157e308", 1.7976931348623157e308),
    ],
)
def test_parse_exponent(lua: str, expected: float) -> None:
    value = parse_lua_tree(f'mission = {{ ["heading"] = {lua}, }}').scalar("heading")
    assert isinstance(value.value, float)
    assert value.value == expected


def test_parse_keeps_exponents_in_strings() -> None:
    lua = (
        'mission = { ["a"] = "x 1e5 \\" 2e3", ["b"] = \'3e2\', ["DictKey_1e5"] = 1e5 }'
    )
    assert parse_lua_tree(lua).data() == {
        "a": 'x 1e5 " 2e3',
        "b": "3e2",
        "DictKey_1e5": 1e5,
    }


def test_parse_comments_around_the_table() -> None:
    root = parse_lua_tree("-- before\nx = { 1 } -- end of x\n")
    assert root.data() == [1]


def test_unchanged_text_round_trips() -> None:
    assert LuaEditor(SAMPLE).text() == SAMPLE


def test_set_replaces_only_the_value() -> None:
    editor = LuaEditor(SAMPLE)
    channels = editor.root.table("Radio").table(1).table("channels")
    editor.set(channels.scalar(2), 121.5)
    editor.set(editor.root.scalar("name"), 'Arco "2"\n')
    expected = SAMPLE.replace("[2] = 243,", "[2] = 121.5,").replace(
        '"Texaco"', '"Arco \\"2\\"\\n"'
    )
    assert editor.text() == expected
    assert parse_lua_tree(editor.text()).scalar("name").value == 'Arco "2"\n'


def test_equal_value_leaves_text_unchanged() -> None:
    editor = LuaEditor(SAMPLE)
    channels = editor.root.table("Radio").table(1).table("channels")
    editor.set(channels.scalar(2), 243.0)
    assert editor.text() == SAMPLE


def test_type_change_is_written() -> None:
    editor = LuaEditor(SAMPLE)
    editor.set(editor.root.scalar("flag"), 0)
    assert '["flag"] = 0,' in editor.text()


@pytest.mark.parametrize(
    ("value", "literal"),
    [(243.0, "243"), (270.1, "270.1"), (254700000, "254700000"), (True, "true")],
)
def test_format_lua_scalar(value: float | bool, literal: str) -> None:
    assert format_lua_scalar(value) == literal


def test_rejects_trailing_text() -> None:
    with pytest.raises(ValueError, match="unexpected text"):
        parse_lua_tree("x = {} y")


@pytest.mark.parametrize(
    "text", ['x = { ["a"] = 1 ["b"] = 2 }', "x = { {} {} }", 'x = { "a" "b" }']
)
def test_rejects_missing_separator(text: str) -> None:
    with pytest.raises(ValueError, match="expected ',' or '}'"):
        parse_lua_tree(text)


def test_rejects_text_that_ends_inside_a_string() -> None:
    with pytest.raises(ValueError, match="unterminated string"):
        parse_lua_tree('x = { "a\\')


def test_format_lua_assignment_round_trips() -> None:
    table: LuaValue = {
        "text": 'say "hi"\nC:\\n',
        "flag": True,
        "number": -7178.96,
        15: {"list": [1, 2.5, {"x": 0}], "empty": []},
    }
    text = format_lua_assignment("mission", table)
    assert text.startswith("mission = {\n")
    assert parse_lua_tree(text).data() == table
