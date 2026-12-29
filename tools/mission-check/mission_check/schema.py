"""Checking parsed Lua tables against declarative field specs."""

from __future__ import annotations

from collections.abc import Collection, Generator, Mapping
from dataclasses import dataclass

from .diagnostics import DiagnosticCollector
from .lua import LuaKey, LuaScalar, LuaValue, is_integer, is_number
from .walk import index_map, iter_items


def edit_distance(a: str, b: str) -> int:
    """Compute Levenshtein distance between two strings."""
    if len(a) < len(b):
        return edit_distance(b, a)
    if not b:
        return len(a)
    prev = list(range(len(b) + 1))
    for i, ca in enumerate(a):
        curr = [i + 1]
        for j, cb in enumerate(b):
            cost = 0 if ca == cb else 1
            curr.append(min(curr[j] + 1, prev[j + 1] + 1, prev[j] + cost))
        prev = curr
    return prev[-1]


def suggest_field(unknown: str, known: set[str]) -> str | None:
    """Return the closest known field name if edit distance is small enough."""
    best: str | None = None
    best_dist = float("inf")
    for k in sorted(known):
        d = edit_distance(unknown.lower(), k.lower())
        if d < best_dist:
            best_dist = d
            best = k
    threshold = max(3, len(unknown) // 3 + 1)
    if best is not None and best_dist <= threshold:
        return best
    return None


def did_you_mean(unknown: str, known: set[str]) -> str:
    """Return a " (did you mean ...?)" message suffix, or "" if no name is close."""
    suggestion = suggest_field(unknown, known)
    return f" (did you mean '{suggestion}'?)" if suggestion else ""


_TYPE_TESTS = {
    "number": is_number,
    "integer": is_integer,
    "string": lambda v: isinstance(v, str),
    "boolean": lambda v: isinstance(v, bool),
    # A table keyed 1..n (or empty) is parsed as a list, others as a dict
    "table": lambda v: isinstance(v, dict | list),
}

_TYPE_LABELS = {
    "number": "a number",
    "integer": "an integer",
    "string": "a string",
    "boolean": "a boolean",
    "table": "a table",
}

# A field type: one kind, or a tuple of accepted kinds
Kind = str | tuple[str, ...]


@dataclass(frozen=True)
class OneOf:
    """A field of the given kind, limited to the given values."""

    kind: Kind
    values: frozenset[LuaScalar]


@dataclass(frozen=True)
class Table:
    """A nested table checked against its own spec.

    With many=True the field is a table of such tables, as in an array.
    """

    spec: Mapping[LuaKey, Spec]
    required: tuple[LuaKey, ...] = ()
    many: bool = False
    recommended: tuple[LuaKey, ...] = ()


@dataclass(frozen=True)
class Lenient:
    """A rule that missions which work in the game can break: it only warns."""

    rule: Kind | OneOf | Table


# A field rule: a kind, a kind with allowed values, a nested table, or a
# lenient rule
type Spec = Kind | OneOf | Table | Lenient


def _type_ok(value: object, kind: Kind) -> bool:
    kinds = (kind,) if isinstance(kind, str) else kind
    return any(_TYPE_TESTS[k](value) for k in kinds)


def short_repr(value: object) -> str:
    text = repr(value)
    return text if len(text) <= 60 else text[:57] + "..."


def check_type(
    path: str, field: LuaKey, value: object, kind: Kind, diag: DiagnosticCollector
) -> bool:
    """Fail unless value has the given kind. Returns whether it does."""
    if _type_ok(value, kind):
        return True
    kinds = (kind,) if isinstance(kind, str) else kind
    expected = " or ".join(_TYPE_LABELS[k] for k in kinds)
    diag.fail(path, f"'{field}' must be {expected}, got {short_repr(value)}")
    return False


def check_fields(
    path: str,
    table: Mapping[LuaKey, LuaValue],
    spec: Mapping[LuaKey, Spec],
    diag: DiagnosticCollector,
    required: tuple[LuaKey, ...] | set[LuaKey] = (),
    recommended: tuple[LuaKey, ...] = (),
) -> None:
    """Check the required fields are present and every field in spec obeys its rule.

    Missing recommended fields are warnings. Nested tables are checked against
    their own specs.
    """
    for field in sorted(required, key=str):
        if field not in table:
            diag.fail(path, f"missing required field '{field}'")
    for field in recommended:
        if field not in table:
            diag.warn(path, f"missing field '{field}'")
    for field, rule in spec.items():
        if field in table:
            _check_rule(path, field, table[field], rule, diag)


def _check_rule(
    path: str, field: LuaKey, value: LuaValue, rule: Spec, diag: DiagnosticCollector
) -> None:
    match rule:
        case Lenient(rule=inner):
            _check_rule(path, field, value, inner, diag.lenient())
        case OneOf(kind=kind, values=values):
            if check_type(path, field, value, kind, diag):
                check_one_of(path, field, value, values, diag)
        case Table(spec=sub, required=sub_required, many=many, recommended=sub_rec):
            if not check_type(path, field, value, "table", diag):
                return
            rows = list(iter_items(value)) if many else [(None, value)]
            for key, row in rows:
                rpath = f"{path}.{field}" + ("" if key is None else f"[{key}]")
                if check_table(rpath, row, diag):
                    check_fields(
                        rpath, index_map(row), sub, diag, sub_required, sub_rec
                    )
        case _:
            check_type(path, field, value, rule, diag)


def check_table(path: str, value: object, diag: DiagnosticCollector) -> bool:
    """Fail unless value is a table. Returns whether it is."""
    if isinstance(value, dict | list):
        return True
    diag.fail(path, f"must be a table, got {short_repr(value)}")
    return False


def iter_tables(
    path: str, tables: object, diag: DiagnosticCollector
) -> Generator[tuple[LuaKey, str, dict[LuaKey, LuaValue]]]:
    """Yield (key, path, table) for each entry of a table of tables.

    Each yielded table is keyed by its Lua keys. Fails for each entry that is not
    a table, and skips it.
    """
    for key, value in iter_items(tables):
        entry_path = f"{path}[{key}]"
        if check_table(entry_path, value, diag):
            yield key, entry_path, index_map(value)


def check_unique[K: LuaKey](
    path: str, label: str, value: K, seen: dict[K, str], diag: DiagnosticCollector
) -> None:
    """Fail if value is already in seen, which maps each value to its first path.

    Otherwise, add it.
    """
    if value in seen:
        shown = f"'{value}'" if isinstance(value, str) else value
        diag.fail(path, f"duplicate {label} {shown} (first seen at {seen[value]})")
    else:
        seen[value] = path


def check_one_of(
    path: str,
    field: LuaKey,
    value: object,
    allowed: Collection[LuaScalar],
    diag: DiagnosticCollector,
) -> None:
    if value in allowed:
        return
    choices = ", ".join(repr(a) for a in sorted(allowed, key=str))
    expected = choices if len(allowed) == 1 else f"one of {choices}"
    diag.fail(path, f"'{field}' {short_repr(value)} must be {expected}")
