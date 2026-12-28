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

# lupa.lua51 is a compiled module without type stubs
from lupa.lua51 import LuaRuntime  # ty: ignore[import-not-found]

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

    lua = LuaRuntime()
    # The harness splits paths on "/", which Lua also accepts on Windows
    lua.globals().package.path = f"{TESTS_DIR.as_posix()}/?.lua"
    harness = lua.require("harness")
    harness.scriptFiles = lua.table_from(
        sorted(path.name for path in SCRIPTS_DIR.glob("*.lua"))
    )
    # Exits the process with the result of the tests
    harness.run(lua.table_from(path.as_posix() for path in files))


if __name__ == "__main__":
    main()
