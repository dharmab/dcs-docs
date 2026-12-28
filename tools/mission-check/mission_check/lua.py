"""Types and type checks for parsed DCS Lua data."""

from __future__ import annotations

from collections.abc import Container
from typing import TypeIs

# Parsed Lua data. lua_edit parses a table keyed 1..n (or empty) as a list,
# others as a dict.
type LuaScalar = str | int | float | bool
type LuaKey = LuaScalar
type LuaValue = LuaScalar | dict[LuaKey, LuaValue] | list[LuaValue]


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
