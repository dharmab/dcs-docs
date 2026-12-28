"""Match livery folders to unit types with Quaggles' DCS Lua datamine."""

import re
import subprocess
from collections import defaultdict
from collections.abc import Iterable
from dataclasses import dataclass, field
from pathlib import Path

DATAMINE_URL = "https://github.com/Quaggles/dcs-lua-datamine.git"
# Static objects that DCS lists as ground vehicles
_STATIC_FOLDERS = {"boxcartrinity", "generator_5i57"}
# Vehicle folders that no unit type in the datamine uses by name
_EXTRA_FOLDERS = {
    "oh58d": ("air", ["OH-58D"]),
    "otocar cobra": ("ground", ["Cobra"]),
    "f-111f": ("air", []),
    "gaz-66_searchlight": ("ground", []),
    "hawk-mep816": ("ground", []),
    "hq-7_ln_eo": ("ground", []),
    "ka-52": ("air", []),
    "kc-10a": ("air", []),
    "liaz_677": ("ground", []),
    "mi-24w": ("air", []),
    "mig-29k": ("air", []),
    "rls-37": ("ground", []),
    "s-300_40v6m": ("ground", []),
    "stinger manpad dsr": ("ground", []),
    "su-39": ("air", []),
    "tornado gr3": ("air", []),
    "tpz1_fuchs": ("ground", []),
    "ural-apa": ("ground", []),
    "ural_atmz-5": ("ground", []),
}


@dataclass
class FolderUnits:
    """What the datamine says about the units that use a livery folder."""

    domain: str
    types: set[str] = field(default_factory=set)
    shapes: set[str] = field(default_factory=set)


def clone_datamine(target: Path) -> Path:
    subprocess.run(
        ["git", "clone", "--quiet", "--depth", "1", DATAMINE_URL, str(target)],
        check=True,
    )
    return target


def datamine_version(datamine: Path) -> str:
    """DCS version of the datamine, which is the title of its last commit."""
    result = subprocess.run(
        ["git", "-C", str(datamine), "log", "-1", "--format=%s"],
        check=True,
        capture_output=True,
        text=True,
    )
    return result.stdout.strip()


def _field(source: str, name: str) -> str | None:
    match = re.search(rf'^\t(?:\["{name}"\]|{name}) = "([^"]*)"', source, re.MULTILINE)
    return match[1] if match else None


def _shape(source: str) -> str | None:
    visual_pattern = re.compile(r"^\tvisual = \{.*?^\t\}", re.MULTILINE | re.DOTALL)
    shape_pattern = re.compile(r'^\t\tshape = "([^"]*)"', re.MULTILINE)
    visual = visual_pattern.search(source)
    match = shape_pattern.search(visual[0]) if visual else None
    if match:
        return match[1]
    return _field(source, "Shape") or _field(source, "ShapeName")


def _folder_name(name: str) -> str:
    # DCS replaces the slash in a type name, such as F/A-18A, to get the folder
    return name.lower().replace("/", "_")


def match_folders(datamine: Path, folders: Iterable[str]) -> dict[str, FolderUnits]:
    """Map lowercase livery folder names to the units that use them.

    A unit uses the folder named by its `livery_entry`, its type, or its model shape.
    Folders missing from the result, such as cockpits, are not vehicles.
    """
    domains = {"Cars": "ground", "Ships": "sea", "Planes": "air", "Helicopters": "air"}
    known = {folder.lower() for folder in folders} - _STATIC_FOLDERS
    matched: dict[str, FolderUnits] = {}
    for group, domain in domains.items():
        for path in sorted((datamine / "_G/db/Units" / group).rglob("*.lua")):
            source = path.read_text(encoding="utf-8", errors="replace")
            unit_type = _field(source, "type") or _field(source, "Name")
            if unit_type is None:
                continue
            shape = _shape(source)
            names = [_field(source, "livery_entry"), unit_type, shape]
            candidates = [_folder_name(name) for name in names if name]
            folder = next((name for name in candidates if name in known), None)
            if folder is None:
                continue
            units = matched.setdefault(folder, FolderUnits(domain))
            units.types.add(unit_type)
            if shape:
                units.shapes.add(shape)
    for folder, (domain, types) in _EXTRA_FOLDERS.items():
        if folder in known:
            units = matched.setdefault(folder, FolderUnits(domain))
            units.types.update(types)
    return matched


def group_by_folder[T](items: Iterable[tuple[str, T]]) -> dict[str, list[T]]:
    groups: dict[str, list[T]] = defaultdict(list)
    for folder, item in items:
        groups[folder.lower()].append(item)
    return dict(groups)
