"""Parsing and editing DCS Lua data files.

``parse_lua_tree`` parses a file in assignment format (``mission = { ... }``)
into nodes that record where each value is in the text. ``LuaEditor`` replaces
scalar values and leaves every other byte of the file unchanged, so the edit
keeps the file's formatting and the diff shows only the changed values.

To read a file, or to change more than scalar values, get plain dicts and lists
with ``TableNode.data``. ``format_lua_assignment`` writes them back without the
file's comments and formatting.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field

from .lua import LuaKey, LuaScalar, LuaValue


@dataclass
class ScalarNode:
    value: LuaScalar
    start: int
    end: int


@dataclass
class TableNode:
    entries: dict[LuaKey, Node] = field(default_factory=dict)

    def __getitem__(self, key: LuaKey) -> Node:
        return self.entries[key]

    def __contains__(self, key: LuaKey) -> bool:
        return key in self.entries

    def get(self, key: LuaKey) -> Node | None:
        return self.entries.get(key)

    def table(self, key: LuaKey) -> TableNode:
        node = self.entries[key]
        if not isinstance(node, TableNode):
            raise TypeError(f"{key!r} is not a table")
        return node

    def scalar(self, key: LuaKey) -> ScalarNode:
        node = self.entries[key]
        if not isinstance(node, ScalarNode):
            raise TypeError(f"{key!r} is not a scalar")
        return node

    def sequence(self) -> list[Node]:
        """Values keyed 1..n, in order."""
        result = []
        while len(result) + 1 in self.entries:
            result.append(self.entries[len(result) + 1])
        return result

    def data(self) -> LuaValue:
        """The table as plain Python values. A table keyed 1..n, or an empty
        table, is a list. Other tables are dicts."""
        values: dict[LuaKey, LuaValue] = {
            key: node.data() if isinstance(node, TableNode) else node.value
            for key, node in self.entries.items()
        }
        if len(self.sequence()) == len(values):
            return [values[i] for i in range(1, len(values) + 1)]
        return values


type Node = ScalarNode | TableNode

_NUMBER_RE = re.compile(r"-?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?")
_NAME_RE = re.compile(r"[A-Za-z_]\w*")
_STRING_ESCAPES = {
    "n": "\n",
    "t": "\t",
    "r": "\r",
    "\\": "\\",
    '"': '"',
    "'": "'",
    "\n": "\n",
}


class _Parser:
    def __init__(self, text: str):
        self.text = text
        self.pos = 0

    def error(self, message: str) -> ValueError:
        line = self.text.count("\n", 0, self.pos) + 1
        return ValueError(f"line {line}: {message}")

    def skip(self) -> None:
        while True:
            while self.pos < len(self.text) and self.text[self.pos].isspace():
                self.pos += 1
            if self.text.startswith("--", self.pos):
                newline = self.text.find("\n", self.pos)
                self.pos = len(self.text) if newline < 0 else newline
            else:
                return

    def expect(self, token: str) -> None:
        self.skip()
        if not self.text.startswith(token, self.pos):
            raise self.error(f"expected {token!r}")
        self.pos += len(token)

    def string(self) -> str:
        quote = self.text[self.pos]
        self.pos += 1
        chars = []
        while True:
            if self.pos >= len(self.text):
                raise self.error("unterminated string")
            char = self.text[self.pos]
            if char == quote:
                self.pos += 1
                return "".join(chars)
            if char == "\\":
                escaped = self.text[self.pos + 1 : self.pos + 2]
                if not escaped:
                    raise self.error("unterminated string")
                if escaped not in _STRING_ESCAPES:
                    raise self.error(f"unsupported escape \\{escaped}")
                chars.append(_STRING_ESCAPES[escaped])
                self.pos += 2
            else:
                chars.append(char)
                self.pos += 1

    def value(self) -> Node:
        self.skip()
        start = self.pos
        char = self.text[start : start + 1]
        if char == "{":
            return self.table()
        if char in ('"', "'"):
            return ScalarNode(self.string(), start, self.pos)
        number = _NUMBER_RE.match(self.text, start)
        if number:
            self.pos = number.end()
            text = number.group()
            is_float = any(c in text for c in ".eE")
            return ScalarNode(float(text) if is_float else int(text), start, self.pos)
        name = _NAME_RE.match(self.text, start)
        if name and name.group() in ("true", "false"):
            self.pos = name.end()
            return ScalarNode(name.group() == "true", start, self.pos)
        raise self.error("expected a value")

    def table(self) -> TableNode:
        self.expect("{")
        node = TableNode()
        position = 1
        while True:
            self.skip()
            if self.text.startswith("}", self.pos):
                self.pos += 1
                return node
            key: LuaKey
            if self.text.startswith("[", self.pos):
                self.pos += 1
                key_node = self.value()
                if not isinstance(key_node, ScalarNode) or isinstance(
                    key_node.value, bool | float
                ):
                    raise self.error("unsupported table key")
                key = key_node.value
                self.expect("]")
                self.expect("=")
            else:
                name = _NAME_RE.match(self.text, self.pos)
                after = name and self.text[name.end() :].lstrip()
                if name and after and after.startswith("=") and after[1:2] != "=":
                    key = name.group()
                    self.pos = name.end()
                    self.expect("=")
                else:
                    key = position
                    position += 1
            node.entries[key] = self.value()
            self.skip()
            if self.text.startswith((",", ";"), self.pos):
                self.pos += 1
            elif not self.text.startswith("}", self.pos):
                raise self.error("expected ',' or '}'")


def parse_lua_tree(text: str) -> TableNode:
    """Parse ``name = { ... }`` and return the table's node."""
    parser = _Parser(text)
    parser.skip()
    name = _NAME_RE.match(text, parser.pos)
    if not name:
        raise parser.error("expected an assignment")
    parser.pos = name.end()
    parser.expect("=")
    root = parser.table()
    parser.skip()
    if parser.pos != len(text):
        raise parser.error("unexpected text after the table")
    return root


def format_lua_scalar(value: LuaScalar) -> str:
    """A Lua literal for value. Whole floats are written without a decimal
    point, as the Mission Editor writes them."""
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, str):
        escaped = value.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")
        return f'"{escaped}"'
    if isinstance(value, float) and value.is_integer():
        return str(int(value))
    return repr(value)


def _format_lua_value(value: LuaValue, indent: str) -> str:
    if not isinstance(value, dict | list):
        return format_lua_scalar(value)
    if not value:
        return "{}"
    entries = value.items() if isinstance(value, dict) else enumerate(value, 1)
    inner = indent + "    "
    lines = [
        f"{inner}[{format_lua_scalar(key)}] = {_format_lua_value(child, inner)},\n"
        for key, child in entries
    ]
    return "{\n" + "".join(lines) + indent + "}"


def format_lua_assignment(name: str, table: LuaValue) -> str:
    """Write ``name = { ... }`` from the plain values of ``TableNode.data``."""
    return f"{name} = {_format_lua_value(table, '')}\n"


class LuaEditor:
    """Replace scalar values in a Lua data file without reformatting it."""

    def __init__(self, text: str):
        self.original = text
        self.root = parse_lua_tree(text)
        self.edits: dict[int, tuple[int, str]] = {}

    def set(self, node: ScalarNode, value: LuaScalar) -> None:
        """Replace node's value. A value equal to the current one, of the same
        Lua type, leaves the text unchanged."""
        same_type = isinstance(value, str) == isinstance(node.value, str) and (
            isinstance(value, bool) == isinstance(node.value, bool)
        )
        if same_type and value == node.value:
            self.edits.pop(node.start, None)
            return
        self.edits[node.start] = (node.end, format_lua_scalar(value))

    def text(self) -> str:
        parts = []
        pos = 0
        for start in sorted(self.edits):
            end, literal = self.edits[start]
            parts += [self.original[pos:start], literal]
            pos = end
        parts.append(self.original[pos:])
        return "".join(parts)
