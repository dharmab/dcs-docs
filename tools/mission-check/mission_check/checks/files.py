"""File existence and parseability."""

from __future__ import annotations

import os
from pathlib import Path

from ..diagnostics import DiagnosticCollector
from ..lua import LuaValue
from ..lua_edit import parse_lua_tree

REQUIRED_FILES = ["mission", "warehouses"]
# The Mission Editor always writes these, but some shipped missions lack them
RECOMMENDED_FILES = [
    os.path.join("l10n", "DEFAULT", "dictionary"),
    os.path.join("l10n", "DEFAULT", "mapResource"),
]
# Checked when present. The terrain comes from mission.theatre.
OPTIONAL_FILES = ["options", "theatre"]


def check_files(mission_dir: Path, diag: DiagnosticCollector) -> dict[str, LuaValue]:
    """Check mission files exist and parse, returning parsed data keyed by filename."""
    parsed: dict[str, LuaValue] = {}
    for rel in REQUIRED_FILES + RECOMMENDED_FILES + OPTIONAL_FILES:
        fpath = mission_dir / rel
        if not fpath.is_file():
            if rel in REQUIRED_FILES:
                diag.fail(rel, "required file is missing")
            elif rel in RECOMMENDED_FILES:
                diag.warn(rel, "file is missing")
            continue
        content = fpath.read_text(encoding="utf-8", errors="replace")
        if rel == "theatre":
            parsed[rel] = content.strip()
            continue
        try:
            parsed[rel] = parse_lua_tree(content).data()
        except Exception as exc:
            diag.fail(rel, f"failed to parse Lua: {exc}")
    return parsed
