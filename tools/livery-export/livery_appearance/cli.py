"""Command line entry point."""

import argparse
import csv
import os
import pickle
import re
import subprocess
import sys
import tempfile
from collections import Counter, defaultdict
from collections.abc import Iterable
from dataclasses import replace
from pathlib import Path

import numpy as np
import structlog

from extract_liveries import find_dcs_installation

from . import colors, install, liveries, models, sheets, textures, units
from .dataset import (
    Dataset,
    Key,
    Review,
    Row,
    Subject,
    build,
    read_reviews,
    read_rows,
    write_reviews,
    write_rows,
)

log = structlog.get_logger()

_TOOL = Path(__file__).resolve().parents[1]
_REPO = _TOOL.parents[1]
_DATASET = _REPO / "docs/data/liveries.csv"
_PAGE = _REPO / "docs/data/liveries.md"
_REVIEWS = _TOOL / "reviews.csv"
_REVIEW_FOLDER = _TOOL / "build/review"
_PENDING = "pending.csv"
# Measurements of the last update, so accept does not read the install again
_MEASURED = "measured.pickle"
# Reading archives is limited by the disk, so more workers do not help
_WORKERS = min(12, os.cpu_count() or 1)
_SUMMARY = re.compile(
    r"(<!-- BEGIN GENERATED SUMMARY -->\n).*?(<!-- END GENERATED SUMMARY -->)",
    re.DOTALL,
)


def read_subjects(dcs: install.Install, datamine: Path) -> list[Subject]:
    """Read and measure every vehicle livery in an install."""
    index = liveries.TextureIndex(dcs)
    found = liveries.load_liveries(dcs.liveries, index)
    folders = units.group_by_folder((v.folder, v) for v in found.values())
    matched = units.match_folders(datamine, folders)
    ignored = sorted(set(folders) - set(matched))
    log.info("left out folders that match no vehicle", folders=ignored)

    built_in: dict[str, list[install.FileRef]] = {}
    for folder, group in folders.items():
        if folder in matched and any(not v.body_files for v in group):
            names = [folder, *sorted(matched[folder].shapes)]
            built_in[folder] = models.built_in_textures(names, dcs.models, index)
    vehicles = {folder: folders[folder] for folder in matched}
    missing = models.liveries_without_materials(vehicles, dcs.models)

    files = {ref for refs in built_in.values() for ref in refs}
    files |= {ref for v in found.values() for ref in v.body_files}
    log.info("reading textures", count=len(files))
    thumbnails, failures = textures.read_thumbnails(files, _WORKERS)
    for ref, error in failures.items():
        log.warning("could not read texture", path=ref.path, error=error)

    subjects = []
    for folder, group in vehicles.items():
        for livery in group:
            source = "livery"
            body = colors.body_textures(livery.body_files, thumbnails)
            if not livery.body_files:
                body = colors.body_textures(built_in.get(folder, []), thumbnails)
                source = "model" if body else "none"
            subjects.append(
                Subject(
                    livery=livery,
                    units=matched[folder],
                    source=source,
                    textures=body,
                    missing_materials=livery.key in missing,
                )
            )
    log.info("measuring colors", liveries=len(subjects))
    # Many liveries share textures, so measure each set once
    looks = colors.measure_all(
        {s.fingerprint: s.textures for s in subjects if s.textures}, _WORKERS
    )
    for subject in subjects:
        subject.look = looks.get(subject.fingerprint)
    return subjects


def _write_review_folder(
    folder: Path, dataset: Dataset, reviews: dict[Key, Review]
) -> None:
    """Write the liveries to review as contact sheets and a table to correct."""
    for old_file in (
        folder / _PENDING,
        folder / _MEASURED,
        *folder.glob("sheet-*.png"),
    ):
        old_file.unlink(missing_ok=True)
    if not dataset.pending:
        return
    folder.mkdir(parents=True, exist_ok=True)
    rows = {row.key: row for row in dataset.rows}
    pending = sorted(
        ((s, rows[s.livery.key]) for s in dataset.pending),
        key=lambda item: item[1].key,
    )
    with (folder / _PENDING).open("w", encoding="utf-8", newline="") as file:
        writer = csv.writer(file, lineterminator="\n")
        writer.writerow(
            [
                "sheet",
                "livery_folder",
                "livery_id",
                "scheme",
                "old_scheme",
                "colors",
                "fingerprint",
            ]
        )
        for i, (subject, row) in enumerate(pending):
            before = reviews.get(row.key)
            writer.writerow(
                [
                    i // sheets.PER_SHEET + 1,
                    row.livery_folder,
                    row.livery_id,
                    row.scheme,
                    before.scheme if before else "",
                    row.colors,
                    subject.fingerprint,
                ]
            )
    sheets.write_sheets(folder, pending)


def _write_summary(page: Path, version: str, rows: Iterable[Row]) -> None:
    """Update the version and the counts in the reference page."""
    counts = Counter(row.domain for row in rows)
    summary = (
        f"DCS World version: {version}. Liveries: {counts.total():,} "
        f"({counts['ground']:,} ground, {counts['air']:,} air, "
        f"and {counts['sea']:,} sea)."
    )
    text = page.read_text(encoding="utf-8")
    text, count = _SUMMARY.subn(rf"\g<1>\n{summary}\n\n\g<2>", text)
    if count != 1:
        raise ValueError(f"{page} has no generated summary block")
    page.write_text(text, encoding="utf-8", newline="\n")


def _by_folder(keys: Iterable[Key]) -> dict[str, list[str]]:
    groups: dict[str, list[str]] = defaultdict(list)
    for folder, livery_id in sorted(keys):
        groups[folder].append(livery_id)
    return dict(groups)


def _report(old: dict[Key, Row], dataset: Dataset) -> None:
    new = {row.key: row for row in dataset.rows}
    for title, keys in (
        ("Added", new.keys() - old.keys()),
        ("Removed", old.keys() - new.keys()),
    ):
        print(f"{title}: {len(keys)}")
        for folder, names in _by_folder(keys).items():
            print(f"  {folder}: {', '.join(names)}")
    changed = [key for key in new.keys() & old.keys() if new[key] != old[key]]
    print(f"Changed: {len(changed)}")
    for key in sorted(changed):
        if new[key].scheme != old[key].scheme:
            print(f"  {'/'.join(key)}: {old[key].scheme} -> {new[key].scheme}")
    print(f"To review: {len(dataset.pending)}")


def update(dcs_root: Path, datamine: Path, args: argparse.Namespace) -> None:
    dcs = install.scan(dcs_root)
    log.info(
        "scanned install",
        version=dcs.version,
        liveries=len(dcs.liveries),
        textures=len(dcs.textures),
    )
    mined = units.datamine_version(datamine)
    if mined != dcs.version:
        log.warning(
            "datamine is for another DCS version, so new units can be missing",
            datamine=mined,
            install=dcs.version,
        )
    subjects = read_subjects(dcs, datamine)
    dataset = _rebuild(dcs.version, subjects, args)
    _write_review_folder(args.review_folder, dataset, read_reviews(args.reviews))
    if dataset.pending:
        _save_measurements(args.review_folder / _MEASURED, dcs.version, subjects)
        print(f"  Check {args.review_folder / _PENDING} against the sheets next to it")


def _save_measurements(path: Path, version: str, subjects: list[Subject]) -> None:
    no_pixels = np.empty(0, np.uint8)
    small = [
        replace(s, textures=[replace(t, pixels=no_pixels) for t in s.textures])
        for s in subjects
    ]
    path.write_bytes(pickle.dumps((version, small)))


def _rebuild(
    version: str, subjects: list[Subject], args: argparse.Namespace
) -> Dataset:
    """Write the dataset and page, and print what changed."""
    old = {row.key: row for row in read_rows(args.output)}
    dataset = build(subjects, read_reviews(args.reviews))
    write_rows(args.output, dataset.rows)
    if args.page.exists():
        _write_summary(args.page, version, dataset.rows)
    _report(old, dataset)
    return dataset


def _update_command(args: argparse.Namespace) -> int:
    dcs_root = args.dcs_root or find_dcs_installation()
    if dcs_root is None or not dcs_root.is_dir():
        log.error("could not find DCS World installation", hint="pass --dcs-root")
        return 1
    if args.datamine:
        update(dcs_root, args.datamine, args)
        return 0
    with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as folder:
        log.info("cloning datamine", url=units.DATAMINE_URL)
        try:
            datamine = units.clone_datamine(Path(folder) / "datamine")
        except subprocess.CalledProcessError as error:
            log.error("could not clone datamine", error=str(error))
            return 1
        update(dcs_root, datamine, args)
    return 0


def _accept_command(args: argparse.Namespace) -> int:
    pending = args.review_folder / _PENDING
    measured = args.review_folder / _MEASURED
    if not pending.exists() or not measured.exists():
        log.error("nothing to accept", hint="run livery-appearance update first")
        return 1
    accepted = read_reviews(pending)
    write_reviews(args.reviews, (read_reviews(args.reviews) | accepted).values())
    version, subjects = pickle.loads(measured.read_bytes())
    _rebuild(version, subjects, args)
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        prog="livery-appearance",
        description="Describe how each vehicle livery in a DCS World install looks.",
    )
    commands = parser.add_subparsers(dest="command", required=True)
    shared = argparse.ArgumentParser(add_help=False)
    shared.add_argument("--output", type=Path, default=_DATASET, help="Dataset CSV")
    shared.add_argument("--page", type=Path, default=_PAGE, help="Reference page")
    shared.add_argument("--reviews", type=Path, default=_REVIEWS, help="Reviews CSV")
    shared.add_argument(
        "--review-folder",
        type=Path,
        default=_REVIEW_FOLDER,
        help="Folder for the liveries to review. Old sheets are replaced",
    )

    p_update = commands.add_parser(
        "update", parents=[shared], help="Rebuild the dataset from the install"
    )
    p_update.add_argument(
        "--dcs-root", type=Path, help="DCS World install (default: detected)"
    )
    p_update.add_argument(
        "--datamine", type=Path, help="Clone of dcs-lua-datamine (default: download)"
    )
    p_update.set_defaults(run=_update_command)

    p_accept = commands.add_parser(
        "accept", parents=[shared], help="Save the schemes in the review folder"
    )
    p_accept.set_defaults(run=_accept_command)

    args = parser.parse_args(argv)
    structlog.configure(logger_factory=structlog.PrintLoggerFactory(sys.stderr))
    return args.run(args)


if __name__ == "__main__":
    sys.exit(main())
