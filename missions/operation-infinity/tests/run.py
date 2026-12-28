#!/usr/bin/env python3
"""
Run the mission script tests on Lua 5.1, the version DCS uses.

Usage:
    uv run python run.py [TEST_FILE ...]

Runs every *_test.lua file in this directory by default. The Lua interpreter is
part of the lupa package (https://github.com/scoder/lupa), so uv installs it.
"""

import argparse
import sys
from pathlib import Path

from lupa.lua51 import LuaRuntime

TESTS_DIR = Path(__file__).resolve().parent
MISSION_DIR = TESTS_DIR.parent
VARIANTS_DIR = MISSION_DIR / "build" / "variants"
SCRIPTS_DIR = MISSION_DIR / "src" / "l10n" / "DEFAULT"

# Python only looks for modules in this script's directory by default
sys.path.insert(0, str(MISSION_DIR))
from build_variants import build_variants, load_variants, variant_name  # noqa: E402


def main() -> None:
    parser = argparse.ArgumentParser(description="Run the mission script tests.")
    parser.add_argument(
        "files", nargs="*", type=Path, help="Test files (default: all of them)"
    )
    args = parser.parse_args()
    files = args.files or sorted(TESTS_DIR.glob("*_test.lua"))

    build_variants(VARIANTS_DIR)
    variants = load_variants()
    # The tests load each start with the first conditions
    conditions = variants["conditions"][0]
    variant_dirs = {
        start["airfield"]: (
            VARIANTS_DIR / variant_name(variants, start, conditions)
        ).as_posix()
        for start in variants["starts"]
    }

    script_files = sorted(path.name for path in SCRIPTS_DIR.glob("*.lua"))

    # The type stubs require unpack_returned_tuples. False is lupa's default.
    lua = LuaRuntime(unpack_returned_tuples=False)
    # harness.run exits the process with the result of the tests.
    # The harness splits paths on "/", which Lua also accepts on Windows.
    lua.execute(
        """
        local testsDir, scriptFiles, starts, variantDirs, testFiles = ...
        package.path = testsDir .. "/?.lua"
        local harness = require("harness")
        harness.scriptFiles = scriptFiles
        harness.starts = starts
        harness.variantDirs = variantDirs
        harness.run(testFiles)
        """,
        TESTS_DIR.as_posix(),
        lua.table_from(script_files),
        lua.table_from(variant_dirs.keys()),
        lua.table_from(variant_dirs),
        lua.table_from(path.as_posix() for path in files),
    )


if __name__ == "__main__":
    main()
