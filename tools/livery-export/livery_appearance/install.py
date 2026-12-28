"""Find liveries, textures, and models in a DCS World install."""

import json
import os
import re
import zipfile
from collections import defaultdict
from collections.abc import Iterable
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path

# Lower rank wins when a texture exists in several formats
TEXTURE_RANK = {".dds": 0, ".tga": 1, ".png": 2, ".bmp": 3, ".jpg": 4}
# Module folders that hold no liveries, textures, or models. Some are huge.
SKIPPED_FOLDERS = {
    "bin",
    "campaigns",
    "cockpit",
    "doc",
    "effects",
    "input",
    "l10n",
    "missions",
    "options",
    "quickstart",
    "shapes",
    "skins",
    "sounds",
    "terrains",
    "theme",
    "training",
}


@dataclass(frozen=True)
class FileRef:
    """A file on disk, or a member of a zip archive."""

    path: str
    archive: str | None = None

    def read(self) -> bytes:
        if self.archive is None:
            return Path(self.path).read_bytes()
        with zipfile.ZipFile(self.archive) as archive:
            return archive.read(self.path)


@dataclass
class LiveryFiles:
    """The files of one livery. Keys of `files` are lowercase relative paths."""

    folder: str
    livery_id: str
    root: Path
    files: dict[str, FileRef]


@dataclass
class Install:
    """Everything the tool reads from a DCS World install."""

    root: Path
    version: str
    liveries: list[LiveryFiles]
    textures: list[FileRef]
    models: dict[str, list[str]]


def texture_stem(name: str) -> str:
    """Lowercase texture name with forward slashes and no image extension."""
    name = name.replace("\\", "/").lower().strip()
    stem, extension = os.path.splitext(name)
    return stem if extension in TEXTURE_RANK else name


def model_key(name: str) -> str:
    """Model or unit name reduced to letters and digits, without a LOD suffix."""
    name = re.sub(r"(?i)_?lods?_?\d*$", "", name)
    return re.sub(r"[^a-z0-9]", "", name.lower())


def read_version(dcs_root: Path) -> str:
    """Version of the install, such as `2.9.34.31370`."""
    config = json.loads((dcs_root / "autoupdate.cfg").read_text(encoding="utf-8"))
    return config["version"]


def _zip_members(path: str) -> list[FileRef]:
    with zipfile.ZipFile(path) as archive:
        return [
            FileRef(info.filename, path)
            for info in archive.infolist()
            if not info.is_dir()
        ]


def _module_folders(dcs_root: Path) -> list[Path]:
    """Every `CoreMods/<kind>/<module>` and `Mods/<kind>/<module>` folder."""
    kinds = [
        kind
        for base in ("CoreMods", "Mods")
        if (dcs_root / base).is_dir()
        for kind in (dcs_root / base).iterdir()
        if kind.is_dir() and kind.name.lower() not in SKIPPED_FOLDERS
    ]
    return sorted(m for kind in kinds for m in kind.iterdir() if m.is_dir())


def _livery_and_texture_roots(module: Path) -> tuple[list[Path], list[Path]]:
    liveries: list[Path] = []
    textures: list[Path] = []

    def visit(folder: Path, depth: int) -> None:
        for entry in sorted(p for p in folder.iterdir() if p.is_dir()):
            name = entry.name.lower()
            if name == "liveries":
                liveries.append(entry)
            elif "texture" in name:
                textures.append(entry)
            elif name not in SKIPPED_FOLDERS and depth < 2:
                visit(entry, depth + 1)

    visit(module, 0)
    return liveries, textures


def _scan_textures(root: Path) -> list[FileRef]:
    found: list[FileRef] = []
    archives: list[str] = []
    for folder, _, names in os.walk(root):
        for name in names:
            extension = os.path.splitext(name)[1].lower()
            path = os.path.join(folder, name)
            if extension in TEXTURE_RANK:
                found.append(FileRef(path))
            elif extension == ".zip":
                archives.append(path)
    for archive in archives:
        found += [
            ref
            for ref in _zip_members(archive)
            if os.path.splitext(ref.path)[1].lower() in TEXTURE_RANK
        ]
    return found


def _scan_livery_folder(folder: Path) -> list[LiveryFiles]:
    found = []
    for entry in sorted(folder.iterdir()):
        if entry.is_dir():
            files = {
                p.relative_to(entry).as_posix().lower(): FileRef(str(p))
                for p in entry.rglob("*")
                if p.is_file()
            }
            livery_id = entry.name
        elif entry.suffix.lower() == ".zip":
            files = {ref.path.lower(): ref for ref in _zip_members(str(entry))}
            livery_id = entry.stem
        else:
            continue
        found.append(LiveryFiles(folder.name, livery_id, folder, files))
    return found


def _scan_models(roots: Iterable[Path]) -> dict[str, list[str]]:
    models: dict[str, list[str]] = defaultdict(list)
    for root in roots:
        for folder, _, names in os.walk(root):
            for name in names:
                stem, extension = os.path.splitext(name)
                if extension.lower() == ".edm":
                    models[model_key(stem)].append(os.path.join(folder, name))
    return dict(models)


def scan(dcs_root: Path) -> Install:
    """List the liveries, textures, and models of an install.

    The install is close to 1 TB, so this visits only the folders that can hold
    them instead of walking the whole tree.
    """
    threads = 8
    modules = _module_folders(dcs_root)
    bazar = dcs_root / "Bazar"
    livery_roots = [bazar / "Liveries"]
    texture_folders = ("Textures", "World/textures", "TempTextures")
    texture_roots = [bazar / name for name in texture_folders]
    with ThreadPoolExecutor(threads) as pool:
        for liveries, textures in pool.map(_livery_and_texture_roots, modules):
            livery_roots += liveries
            texture_roots += textures
        folders = [
            folder
            for root in livery_roots
            if root.is_dir()
            for folder in sorted(root.iterdir())
            if folder.is_dir()
        ]
        scanned_textures = pool.map(_scan_textures, texture_roots)
        scanned_liveries = pool.map(_scan_livery_folder, folders)
        return Install(
            root=dcs_root,
            version=read_version(dcs_root),
            liveries=[livery for group in scanned_liveries for livery in group],
            textures=[ref for group in scanned_textures for ref in group],
            models=_scan_models(
                [bazar / "World/Shapes", *(module / "Shapes" for module in modules)]
            ),
        )
