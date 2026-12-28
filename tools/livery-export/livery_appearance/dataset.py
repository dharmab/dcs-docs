"""Build the livery dataset and keep track of which liveries were reviewed."""

import csv
import re
from collections import defaultdict
from collections.abc import Iterable
from dataclasses import astuple, dataclass, fields
from hashlib import sha256
from pathlib import Path
from statistics import median
from typing import Literal

from .colors import SCHEMES, UNKNOWN, Look, guess_scheme, main_colors
from .liveries import Livery
from .textures import Thumbnail
from .units import FolderUnits

type Key = tuple[str, str]
type Source = Literal["livery", "model", "none"]


@dataclass(frozen=True)
class Row:
    """A row of `liveries.csv`. Lists are joined with semicolons."""

    domain: str
    livery_folder: str
    unit_types: str
    livery_id: str
    display_name: str
    scheme: str
    tone: str
    colors: str
    average_color: str
    description: str
    countries: str
    notes: str

    @property
    def key(self) -> Key:
        return self.livery_folder.lower(), self.livery_id.lower()


@dataclass(frozen=True)
class Review:
    """The scheme a reviewer confirmed for a livery's textures."""

    livery_folder: str
    livery_id: str
    scheme: str
    fingerprint: str

    @property
    def key(self) -> Key:
        return self.livery_folder.lower(), self.livery_id.lower()


@dataclass
class Subject:
    """A livery with everything needed to describe it."""

    livery: Livery
    units: FolderUnits
    # Where the textures come from: the livery itself, or the unit's model
    source: Source
    textures: list[Thumbnail]
    look: Look | None = None
    missing_materials: bool = False

    @property
    def fingerprint(self) -> str:
        """Changes when the measured textures change. Empty without textures."""
        if not self.textures:
            return ""
        digests = sorted(texture.digest for texture in self.textures)
        return sha256("".join(digests).encode()).hexdigest()[:16]


@dataclass
class Dataset:
    rows: list[Row]
    # Liveries that are new or whose textures changed since their review
    pending: list[Subject]


def _write_csv(path: Path, header: Iterable[str], rows: Iterable[Iterable]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="") as file:
        writer = csv.writer(file, lineterminator="\n")
        writer.writerow(header)
        writer.writerows(rows)


def _read_csv(path: Path) -> list[dict[str, str]]:
    if not path.exists():
        return []
    with path.open(encoding="utf-8", newline="") as file:
        return list(csv.DictReader(file))


def write_rows(path: Path, rows: Iterable[Row]) -> None:
    _write_csv(path, (f.name for f in fields(Row)), map(astuple, rows))


def read_rows(path: Path) -> list[Row]:
    return [Row(**row) for row in _read_csv(path)]


def write_reviews(path: Path, reviews: Iterable[Review]) -> None:
    ordered = sorted(reviews, key=lambda review: review.key)
    _write_csv(path, (f.name for f in fields(Review)), map(astuple, ordered))


def read_reviews(path: Path) -> dict[Key, Review]:
    """Read reviews by livery. Raises ValueError for a scheme that does not exist."""
    names = [f.name for f in fields(Review)]
    reviews = {}
    for line, row in enumerate(_read_csv(path), start=2):
        review = Review(**{name: row[name] for name in names})
        if review.scheme not in SCHEMES and review.scheme != UNKNOWN:
            raise ValueError(f"{path}:{line}: unknown scheme {review.scheme!r}")
        reviews[review.key] = review
    return reviews


def _join(names: list[str]) -> str:
    if len(names) == 1:
        return names[0]
    return f"{', '.join(names[:-1])} and {names[-1]}"


def _unknown_note(subject: Subject) -> str:
    if not subject.textures:
        return "Body textures not found. Appearance not determined."
    if subject.source == "model":
        return "Uses a paint scheme built into the model. Appearance not determined."
    return "Changes only decals, pilot or stores. Body paint not determined."


def _notes(subject: Subject, scheme: str, reviewed: bool) -> str:
    notes = [] if reviewed else ["Scheme not reviewed."]
    livery_id = subject.livery.livery_id.lower()
    if scheme == UNKNOWN:
        notes.append(_unknown_note(subject))
    else:
        ground = subject.units.domain == "ground"
        if "winter" in livery_id and ground and scheme not in ("winter", "civilian"):
            notes.append("Named winter, but shows little or no snow.")
        if "desert" in livery_id and scheme not in ("desert", "winter"):
            notes.append(f"Named desert, but looks {scheme}.")
    if subject.missing_materials:
        notes.append(
            "Targets a material name missing from the current model, "
            "so it may have no effect."
        )
    return " ".join(notes)


def _row(subject: Subject, scheme: str, reviewed: bool) -> Row:
    livery, units, look = subject.livery, subject.units, subject.look
    tone = average_color = description = ""
    colors: list[str] = []
    if look and scheme != UNKNOWN:
        colors = main_colors(look, scheme, units.domain)
        tone = "dark" if scheme == "black" else look.tone
        average_color = "" if scheme == "black" else look.average_color
        description = f"{tone.capitalize()}-toned {SCHEMES[scheme]}: {_join(colors)}."
    return Row(
        domain=units.domain,
        livery_folder=livery.folder,
        unit_types=";".join(sorted(units.types)),
        livery_id=livery.livery_id,
        display_name=livery.display_name,
        scheme=scheme,
        tone=tone,
        colors=";".join(colors),
        average_color=average_color,
        description=description,
        countries=";".join(livery.countries),
        notes=_notes(subject, scheme, reviewed),
    )


def _guess(subject: Subject, usual_brightness: float | None, siblings: int) -> str:
    look = subject.look
    # An aircraft model holds the textures of several schemes, and only the game
    # knows which one a livery without textures of its own gets
    built_in = subject.source == "model" and subject.units.domain == "air"
    if look is None or subject.livery.only_details or (built_in and siblings > 1):
        return UNKNOWN
    name = f"{subject.livery.livery_id} {subject.livery.display_name}"
    return guess_scheme(look, subject.units.domain, name, usual_brightness)


def build(subjects: Iterable[Subject], reviews: dict[Key, Review]) -> Dataset:
    """Describe liveries, using the reviewed scheme while the textures are the same."""
    domain_order = ("ground", "air", "sea")
    subjects = list(subjects)
    brightness: dict[str, list[float]] = defaultdict(list)
    built_in: dict[str, int] = defaultdict(int)
    for subject in subjects:
        folder, livery_id = subject.livery.key
        if subject.source == "model":
            built_in[folder] += 1
        if subject.look and not re.search("winter|snow|desert", livery_id):
            brightness[folder].append(subject.look.bright)

    rows, pending = [], []
    for subject in subjects:
        folder = subject.livery.key[0]
        review = reviews.get(subject.livery.key)
        reviewed = review is not None and review.fingerprint == subject.fingerprint
        if review and reviewed:
            scheme = review.scheme
        else:
            usual = median(brightness[folder]) if brightness[folder] else None
            scheme = _guess(subject, usual, built_in[folder])
            pending.append(subject)
        rows.append(_row(subject, scheme, reviewed))
    rows.sort(key=lambda row: (domain_order.index(row.domain), *row.key))
    return Dataset(rows, pending)
