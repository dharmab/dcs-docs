#!/usr/bin/env python3
"""
Run the mission script tests on Lua 5.1, the version DCS uses.

Usage:
    uv run python run.py [TEST_FILE ...]

Runs every *_test.lua file in this directory by default. The Lua interpreter is
part of the lupa package (https://github.com/scoder/lupa), so uv installs it.
"""

import argparse
import subprocess
import sys
from pathlib import Path

from lupa.lua51 import LuaRuntime

TESTS_DIR = Path(__file__).resolve().parent
MISSION_DIR = TESTS_DIR.parent
SCRIPTS_DIR = MISSION_DIR / "src" / "l10n" / "DEFAULT"


def main() -> None:
    parser = argparse.ArgumentParser(description="Run the mission script tests.")
    parser.add_argument(
        "files", nargs="*", type=Path, help="Test files (default: all of them)"
    )
    args = parser.parse_args()
    files = args.files or sorted(TESTS_DIR.glob("*_test.lua"))

    subprocess.run(
        [
            sys.executable,
            MISSION_DIR / "build_variants.py",
            MISSION_DIR / "build" / "variants",
        ],
        check=True,
        stdout=subprocess.DEVNULL,
    )

    script_files = sorted(path.name for path in SCRIPTS_DIR.glob("*.lua"))

    # The type stubs require unpack_returned_tuples. False is lupa's default.
    lua = LuaRuntime(unpack_returned_tuples=False)
    # harness.run exits the process with the result of the tests.
    # The harness splits paths on "/", which Lua also accepts on Windows.
    lua.execute(
        """
        local testsDir, scriptFiles, testFiles = ...
        package.path = testsDir .. "/?.lua"
        local harness = require("harness")
        harness.scriptFiles = scriptFiles
        harness.run(testFiles)
        """,
        TESTS_DIR.as_posix(),
        lua.table_from(script_files),
        lua.table_from(path.as_posix() for path in files),
    )


if __name__ == "__main__":
    main()
