"""Pack an extracted mission directory into a .miz archive."""

from __future__ import annotations

import argparse
import sys
import zipfile
from pathlib import Path

import structlog

log = structlog.get_logger()


def mission_files(src_dir: Path) -> list[Path]:
    """Return every file under src_dir, sorted, skipping hidden files."""
    files = []
    for path in sorted(src_dir.rglob("*")):
        relative = path.relative_to(src_dir)
        is_hidden = any(part.startswith(".") for part in relative.parts)
        if path.is_file() and not is_hidden:
            files.append(path)
    return files


def pack(src_dir: Path, output: Path) -> None:
    """Write every file in src_dir to output, keeping paths relative to src_dir."""
    with zipfile.ZipFile(output, "w", zipfile.ZIP_DEFLATED) as miz:
        for path in mission_files(src_dir):
            miz.write(path, path.relative_to(src_dir).as_posix())


def main() -> int:
    parser = argparse.ArgumentParser(
        prog="pack-mission",
        description="Pack an extracted mission directory into a .miz file",
    )
    parser.add_argument(
        "src", type=Path, help="Mission directory that contains `mission`"
    )
    parser.add_argument("output", type=Path, help="Path of the .miz file to write")
    args = parser.parse_args()
    structlog.configure(logger_factory=structlog.PrintLoggerFactory(sys.stderr))

    src_dir: Path = args.src
    output: Path = args.output
    if not (src_dir / "mission").is_file():
        log.error("no mission file in source directory", path=str(src_dir))
        return 2
    if output.suffix != ".miz":
        log.error("output must end in .miz", path=str(output))
        return 2

    pack(src_dir, output)
    log.info("packed mission", path=str(output), bytes=output.stat().st_size)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
