"""Read livery descriptions and find the textures they use."""

import os
import posixpath
import re
from collections import defaultdict
from collections.abc import Iterable
from dataclasses import dataclass, field

from .install import TEXTURE_RANK, FileRef, Install, LiveryFiles, texture_stem


@dataclass(frozen=True)
class TextureUse:
    """A color texture that a livery puts on a material of the model."""

    material: str
    texture: str
    file: FileRef | None

    @property
    def is_body(self) -> bool:
        return is_body_texture(self.material) and is_body_texture(self.texture)


@dataclass
class Livery:
    """A livery as its `description.lua` defines it."""

    folder: str
    livery_id: str
    display_name: str = ""
    countries: list[str] = field(default_factory=list)
    uses: list[TextureUse] = field(default_factory=list)

    @property
    def key(self) -> tuple[str, str]:
        return self.folder.lower(), self.livery_id.lower()

    @property
    def body_files(self) -> list[FileRef]:
        """Files of the body textures, without duplicates."""
        return list(dict.fromkeys(u.file for u in self.uses if u.file and u.is_body))

    @property
    def only_details(self) -> bool:
        """Whether the livery sets textures, but none of them on the body."""
        return any(u.file for u in self.uses) and not self.body_files


def is_body_texture(name: str) -> bool:
    # Materials and textures that are not body paint
    not_body = re.compile(
        r"glass|pilot|helmet|hgu|cockpit|cpt|wheel|tire|tyre|koles|track(?!er)|trak(?!t)"
        r"|trck|trcs|gusen|gusli|drop_?tank|fuel_?tank|ptb|pylon|lau[-_]"
        r"|missile(?! launcher)|agm[-_]?\d|bomb|number|bort(?!_body)|decal|(?<!red)flag"
        r"|driver|gunner|crew|interior|engine|nozzle|chute|light|bano|mirror|prop(?!ject)"
        r"|rotor|blade|damage|hole|ladder|(?<!t)rack|weapon|gear|shassi|stoika|seat|canopy"
        r"|normal|_nrm|patch|numb|tex_?num|tail_?num|empty|soldier_face|rope|steklo",
        re.IGNORECASE,
    )
    return not not_body.search(name)


def decode_text(data: bytes) -> str:
    for encoding in ("utf-8-sig", "cp1251"):
        try:
            return data.decode(encoding)
        except UnicodeDecodeError:
            continue
    return data.decode("latin1")


def strip_comments(source: str) -> str:
    source = re.sub(r"--\[(=*)\[.*?\]\1\]", "", source, flags=re.DOTALL)
    return re.sub(r"--.*", "", source)


def _module(path: str) -> str:
    match = re.search(r"(?:CoreMods|Mods)[\\/][^\\/]+[\\/][^\\/]+", path, re.IGNORECASE)
    return match[0].lower().replace("\\", "/") if match else ""


class TextureIndex:
    """Finds texture files by the names that liveries use."""

    def __init__(self, install: Install) -> None:
        self._shared: dict[str, list[FileRef]] = defaultdict(list)
        for ref in install.textures:
            self._shared[posixpath.basename(texture_stem(ref.path))].append(ref)
        ranked: dict[str, tuple[int, FileRef]] = {}
        for livery in install.liveries:
            for name, ref in livery.files.items():
                rank = TEXTURE_RANK.get(posixpath.splitext(name)[1])
                if rank is None:
                    continue
                key = f"{_livery_path(livery)}/{texture_stem(name)}"
                if key not in ranked or rank < ranked[key][0]:
                    ranked[key] = rank, ref
        self._local = {key: ref for key, (_, ref) in ranked.items()}

    def shared(self, name: str, module: str = "") -> FileRef | None:
        """Shared texture with this name, preferring the module's own copy."""

        def order(ref: FileRef) -> tuple[bool, int]:
            extension = os.path.splitext(ref.path)[1].lower()
            other_module = _module(ref.archive or ref.path) != module
            return other_module, TEXTURE_RANK[extension]

        found = self._shared.get(posixpath.basename(texture_stem(name)))
        return min(found, key=order) if found else None

    def find(self, livery: LiveryFiles, name: str, shared: bool) -> FileRef | None:
        """Texture that a livery names, which can be `../other livery/name`."""
        stem = texture_stem(name)
        base = _livery_path(livery)
        local = self._local.get(posixpath.normpath(f"{base}/{stem}"))
        local = local or self._local.get(f"{base}/{posixpath.basename(stem)}")
        common = self.shared(name, _module(str(livery.root)))
        return (common or local) if shared else (local or common)


def _livery_path(livery: LiveryFiles) -> str:
    return f"{livery.root}/{livery.livery_id}".lower().replace("\\", "/")


def parse_livery(files: LiveryFiles, index: TextureIndex) -> Livery | None:
    """Read a livery, or return None if it has no description."""
    entry_pattern = re.compile(
        r"""\{\s*(["'])(?P<material>.*?)\1\s*,\s*(?P<slot>[\w.]+)\s*,"""
        r"""\s*(["'])(?P<texture>.*?)\4\s*(?:,\s*(?P<shared>\w+))?\s*[,;]?\s*\}"""
    )
    name_pattern = re.compile(
        r"""^\s*name\s*=\s*(["'])(.*?)\1""", re.MULTILINE | re.IGNORECASE
    )
    countries_pattern = re.compile(
        r"^\s*countries\s*=\s*\{(.*?)\}", re.MULTILINE | re.DOTALL
    )
    diffuse_slots = {"0", "DIFFUSE"}
    names = [name for name in files.files if name.endswith("description.lua")]
    if not names:
        return None
    name = min(names, key=len)
    source = strip_comments(decode_text(files.files[name].read()))
    # Some archives hold the livery in a subfolder
    subfolder = posixpath.dirname(name)
    prefix = f"{subfolder}/" if subfolder else ""

    livery = Livery(files.folder, files.livery_id)
    if match := name_pattern.search(source):
        livery.display_name = match[2]
    if match := countries_pattern.search(source):
        livery.countries = re.findall(r"""["'](\w+)["']""", match[1])
    for entry in entry_pattern.finditer(source):
        if entry["slot"] in diffuse_slots:
            texture = entry["texture"]
            shared = entry["shared"] == "true"
            file = index.find(files, prefix + texture, shared)
            livery.uses.append(TextureUse(entry["material"], texture, file))
    return livery


def load_liveries(
    files: Iterable[LiveryFiles], index: TextureIndex
) -> dict[tuple[str, str], Livery]:
    """Read liveries. A module's livery replaces a Bazar livery with the same name."""
    found: dict[tuple[str, str], Livery] = {}
    from_module: set[tuple[str, str]] = set()
    for item in files:
        livery = parse_livery(item, index)
        if livery is None or livery.key in from_module:
            continue
        found[livery.key] = livery
        if _module(str(item.root)):
            from_module.add(livery.key)
    return found
