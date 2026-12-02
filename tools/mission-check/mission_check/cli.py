"""Command line entry point."""

from __future__ import annotations

import argparse
import os
import sys
import tempfile
import zipfile
from pathlib import Path

import structlog

from .checks.consistency import (
    check_airfield_consistency,
    check_coalition_countries,
    check_id_uniqueness,
    check_parking_starts,
    check_tacan_beacons,
)
from .checks.drawings import check_drawing_layers, check_drawings
from .checks.dyn_spawn import check_dyn_spawn_templates
from .checks.files import check_files
from .checks.mission import check_mission_schema
from .checks.options import check_options_file, check_options_tables
from .checks.references import check_references
from .checks.triggers import (
    check_compiled_triggers,
    check_trigger_zones,
    check_trigrules,
)
from .checks.units import check_groups_and_units
from .checks.warehouses import (
    check_warehouse_schema,
    check_warehouse_units,
    normalize_warehouses,
)
from .checks.weather import check_weather
from .diagnostics import DiagnosticCollector

log = structlog.get_logger()


def run_checks(mission_dir: Path, strict: bool = False) -> int:
    """Run all validation checks on the given mission directory. Returns exit code.

    In strict mode warnings fail the check too.
    """
    diag = DiagnosticCollector(strict)
    log.info("checking mission", path=str(mission_dir))

    parsed = check_files(mission_dir, diag)

    mission_data = parsed.get("mission")
    warehouses_data = parsed.get("warehouses")
    theatre = parsed.get("theatre")
    theatre_text = theatre if isinstance(theatre, str) else None

    if isinstance(mission_data, dict):
        check_mission_schema(mission_data, theatre_text, diag)
    if "options" in parsed:
        check_options_file(parsed["options"], diag)

    warehouse_ids: set[int] = set()
    if isinstance(warehouses_data, dict):
        normalize_warehouses(warehouses_data)
        warehouse_ids = check_warehouse_schema(warehouses_data, diag)

    if isinstance(mission_data, dict):
        check_groups_and_units(mission_data, diag)
        if isinstance(warehouses_data, dict):
            check_dyn_spawn_templates(mission_data, warehouses_data, diag)
        check_id_uniqueness(mission_data, diag)
        check_airfield_consistency(mission_data, warehouse_ids, diag)
        check_coalition_countries(mission_data, diag)
        check_parking_starts(mission_data, diag)
        check_tacan_beacons(mission_data, diag)
        check_drawing_layers(mission_data, diag)
        check_drawings(mission_data, diag)
        check_options_tables(mission_data, diag)
        check_weather(mission_data, diag)
        check_trigger_zones(mission_data, diag)
        check_trigrules(mission_data, diag)
        check_compiled_triggers(mission_data, diag)
        if isinstance(warehouses_data, dict):
            check_warehouse_units(mission_data, warehouses_data, diag)
        check_references(
            mission_dir,
            mission_data,
            parsed.get(os.path.join("l10n", "DEFAULT", "dictionary")),
            parsed.get(os.path.join("l10n", "DEFAULT", "mapResource")),
            diag,
        )

    diag.print_report()
    return 1 if diag.has_failures() else 0


def main() -> int:
    parser = argparse.ArgumentParser(
        prog="check-mission",
        description="Validate a DCS mission directory or .miz file",
    )
    sub = parser.add_subparsers(dest="command")
    check_parser = sub.add_parser("check", help="Run validation checks")
    check_parser.add_argument(
        "path",
        type=Path,
        help="Path to a mission directory or .miz file",
    )
    check_parser.add_argument(
        "--strict",
        action="store_true",
        help="Fail on warnings too: things missions that work in the game can have",
    )
    args = parser.parse_args()
    structlog.configure(logger_factory=structlog.PrintLoggerFactory(sys.stderr))

    if args.command != "check":
        parser.print_help()
        return 2

    target: Path = args.path
    if not target.exists():
        log.error("path does not exist", path=str(target))
        return 2

    if target.is_file() and target.suffix == ".miz":
        with tempfile.TemporaryDirectory() as tmpdir:
            log.info("extracting mission", path=str(target))
            with zipfile.ZipFile(target, "r") as zf:
                zf.extractall(tmpdir)
            return run_checks(Path(tmpdir), args.strict)
    elif target.is_dir():
        return run_checks(target, args.strict)
    else:
        log.error("path must be a directory or .miz file", path=str(target))
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
