#!/usr/bin/env python3
"""
Run the mission script tests on Lua 5.1, the version DCS uses.

Usage:
    uv run python run.py [TEST_FILE ...]

Runs every *_test.lua file in this directory by default, on every CPU core. The
Lua interpreter is part of the lupa package (https://github.com/scoder/lupa), so
uv installs it.
"""

import argparse
import os
import sys
import time
from concurrent.futures import ProcessPoolExecutor
from dataclasses import dataclass
from pathlib import Path

import numpy as np
import rasterio
from lupa.lua51 import LuaRuntime

TESTS_DIR = Path(__file__).resolve().parent
MISSION_DIR = TESTS_DIR.parent
VARIANTS_DIR = MISSION_DIR / "build" / "variants"
SCRIPTS_DIR = MISSION_DIR / "src" / "l10n" / "DEFAULT"

# Python only looks for modules in this script's directory by default
sys.path.insert(0, str(MISSION_DIR))
from build_variants import build_variants, load_variants, variant_name  # noqa: E402
from generate_terrain_data import MOCK_Z_MIN, THEATRE, TOWN, read_window  # noqa: E402

TERRAIN_DIR = MISSION_DIR.parents[1] / "docs" / "data" / "terrains" / THEATRE


@dataclass
class TestResult:
    file: str
    name: str
    seconds: float
    error: str | None


# A grid for terrain_model.lua: `data` holds the cells, north to south, and the
# other keys say where the cells are
type Grid = dict[str, bytes | float]


def read_elevation() -> Grid:
    """Read ground heights as little-endian int16 metres. Sea and lakes are 0."""
    with rasterio.open(TERRAIN_DIR / "elevation.tif") as src:
        heights = src.read(1)
        heights[heights == src.nodata] = 0
        transform = src.transform
    return {
        "data": heights.astype("<i2").tobytes(),
        "rows": heights.shape[0],
        "columns": heights.shape[1],
        "cellSize": transform.a,
        "northX": transform.f,
        "westZ": transform.c,
    }


def read_towns() -> Grid:
    """Read town cells as one bit per cell, with each row padded to whole bytes."""
    classes, north_x, west_z, pixel = read_window(
        TERRAIN_DIR / "landcover.tif", MOCK_Z_MIN
    )
    return {
        "data": np.packbits(classes == TOWN, axis=1).tobytes(),
        "rows": classes.shape[0],
        "columns": classes.shape[1],
        "cellSize": pixel,
        "northX": north_x,
        "westZ": west_z,
    }


def run_worker(
    files: list[Path],
    variant_dirs: dict[str, str],
    grids: dict[str, Grid],
    worker: int,
    worker_count: int,
) -> list[TestResult]:
    """Run one worker's share of the tests. Workers are numbered from 1."""
    results: list[TestResult] = []

    def report_test(
        file: str, name: str, seconds: float, error: str | None = None
    ) -> None:
        results.append(TestResult(file, name, seconds, error))

    script_files = sorted(path.name for path in SCRIPTS_DIR.glob("*.lua"))

    # The type stubs require unpack_returned_tuples. False is lupa's default.
    lua = LuaRuntime(unpack_returned_tuples=False)
    # The harness splits paths on "/", which Lua also accepts on Windows.
    lua.execute(
        """
        local testsDir, scriptFiles, starts, variantDirs, grids, testFiles,
            worker, workerCount, reportTest = ...
        package.path = testsDir .. "/?.lua"
        local harness = require("harness")
        harness.scriptFiles = scriptFiles
        harness.starts = starts
        harness.variantDirs = variantDirs
        harness.terrainGrids = grids
        harness.run(testFiles, worker, workerCount, reportTest)
        """,
        TESTS_DIR.as_posix(),
        lua.table_from(script_files),
        lua.table_from(variant_dirs.keys()),
        lua.table_from(variant_dirs),
        lua.table_from({name: lua.table_from(grid) for name, grid in grids.items()}),
        lua.table_from(path.as_posix() for path in files),
        worker,
        worker_count,
        report_test,
    )
    return results


def main() -> int:
    parser = argparse.ArgumentParser(description="Run the mission script tests.")
    parser.add_argument(
        "files", nargs="*", type=Path, help="Test files (default: all of them)"
    )
    args = parser.parse_args()
    files = args.files or sorted(TESTS_DIR.glob("*_test.lua"))
    start_time = time.monotonic()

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

    grids = {"elevation": read_elevation(), "towns": read_towns()}

    worker_count = os.process_cpu_count() or 1
    with ProcessPoolExecutor(worker_count) as pool:
        futures = [
            pool.submit(run_worker, files, variant_dirs, grids, worker, worker_count)
            for worker in range(1, worker_count + 1)
        ]
        results = [result for future in futures for result in future.result()]

    for file in files:
        file_results = [result for result in results if result.file == file.name]
        failed = sum(result.error is not None for result in file_results)
        failed_text = f", {failed} FAILED" if failed else ""
        # The sum over all workers, so it can be more than the time that passed
        seconds = sum(result.seconds for result in file_results)
        passed = len(file_results) - failed
        print(f"{file.name:<28}{passed:4} passed{failed_text} ({seconds:.1f}s)")

    failures = [result for result in results if result.error is not None]
    for failure in failures:
        print(f"\nFAIL {failure.file}: {failure.name}\n{failure.error}")

    passed = len(results) - len(failures)
    elapsed = time.monotonic() - start_time
    print(
        f"\n{passed} passed, {len(failures)} failed"
        f" ({elapsed:.1f}s on {worker_count} cores)"
    )
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
