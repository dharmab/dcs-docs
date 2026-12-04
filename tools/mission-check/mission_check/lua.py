"""Parsing DCS Lua data files."""

from __future__ import annotations

import re
from collections.abc import Container
from decimal import Decimal
from typing import TypeIs

import luadata

# Parsed Lua data. luadata parses a table keyed 1..n (or empty) as a list,
# others as a dict.
type LuaScalar = str | int | float | bool
type LuaKey = LuaScalar
type LuaValue = LuaScalar | dict[LuaKey, LuaValue] | list[LuaValue]
type LuaTable = dict[LuaKey, LuaValue] | list[LuaValue]


# A Lua string literal, or a number with an exponent outside one
_LUA_STRING_OR_EXPONENT_RE = re.compile(
    r"""(?P<string>"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')"""
    r"|(?<![\w.])(?P<number>(?:\d+\.?\d*|\.\d+)[eE][+-]?\d+)(?![\w.])",
    re.DOTALL,
)


def _expand_exponent(match: re.Match[str]) -> str:
    number = match.group("number")
    if number is None:
        return match.group(0)
    # Fixed-point text parses to the same float as the exponent form
    text = format(Decimal(number), "f")
    return text if "." in text else text + ".0"


def expand_exponents(content: str) -> str:
    """Rewrite numbers like ``1.5e-11`` in fixed-point form, which luadata accepts.

    luadata rejects exponents, but Lua accepts them and the Mission Editor writes
    them. String literals are left unchanged.
    """
    return _LUA_STRING_OR_EXPONENT_RE.sub(_expand_exponent, content)


def parse_lua_assignment(content: str) -> LuaTable:
    """Parse a DCS Lua file that uses assignment format (e.g. ``mission = { ... }``)."""
    idx = content.index("{")
    raw = expand_exponents(content[idx:])
    return luadata.unserialize(raw)


def is_number(value: object) -> TypeIs[int | float]:
    return isinstance(value, int | float) and not isinstance(value, bool)


def is_key(value: object) -> TypeIs[LuaKey]:
    """Whether value is a scalar rather than a table.

    A Lua table parses to a dict or list, which is not hashable in Python and
    therefore cannot be a dict key or set member. Before looking up or storing a
    value from the mission in a dict or set, check it with this, so a malformed
    mission gets a specific error instead of a TypeError.
    """
    return isinstance(value, str | int | float | bool)


def contains(container: Container[object], value: object) -> bool:
    """Like ``value in container``, but False for a table instead of raising.

    Use this instead of ``in`` on values from the mission, so a malformed mission
    gets a specific error instead of a TypeError.
    """
    return is_key(value) and value in container


def is_integer(value: object) -> bool:
    is_whole_float = isinstance(value, float) and value.is_integer()
    return (isinstance(value, int) and not isinstance(value, bool)) or is_whole_float
