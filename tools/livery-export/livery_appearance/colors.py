"""Measure the colors of textures and sort them into paint schemes."""

import re
from collections import defaultdict
from collections.abc import Iterable, Sequence
from concurrent.futures import ProcessPoolExecutor
from dataclasses import dataclass

import numpy as np

from .install import FileRef
from .textures import Thumbnail

SCHEMES = {
    "desert": "desert scheme",
    "woodland": "woodland scheme",
    "winter": "winter/snow scheme",
    "gray": "gray scheme",
    "dark gray": "gray scheme",
    "blue": "blue scheme",
    "white": "white scheme",
    "black": "black scheme",
    "bare metal": "bare-metal finish",
    "high-visibility": "high-visibility squadron colors",
    "display": "aerobatic or display colors",
    "trainer": "trainer colors",
    "civilian": "civilian colors",
    "coast guard": "coast guard colors",
    "emergency": "emergency service colors",
    "racing": "racing colors",
    "factory": "factory or test colors",
    "green and tan": "green and tan camouflage",
    "naval gray": "naval gray paint",
    "placeholder": "placeholder texture, not a real paint scheme",
}
UNKNOWN = "unknown"

# Pixels darker than this CIELAB lightness are gaps and shadows, not paint
_SHADOW = 14
_GREENS = (
    "dark olive green",
    "olive green",
    "dark green",
    "green",
    "pale green",
    "gray-green",
)


@dataclass(frozen=True)
class Look:
    """Measured colors of a livery's body textures."""

    # Part of the paint, from 0 to 1, that has each named color
    shares: dict[str, float]
    # Mean CIELAB color
    lab: tuple[float, float, float]
    rgb: tuple[int, int, int]
    # Part of the paint that is bright and has almost no color
    snow: float
    # 90th percentile of lightness
    bright: float

    @property
    def tone(self) -> str:
        lightness = self.lab[0]
        return "dark" if lightness < 34 else "medium" if lightness < 50 else "light"

    @property
    def average_color(self) -> str:
        return "#{:02x}{:02x}{:02x}".format(*self.rgb)

    def share(self, *names: str) -> float:
        return sum(self.shares.get(name, 0) for name in names)


def to_lab(rgb: np.ndarray) -> np.ndarray:
    """Convert rows of 0-255 sRGB values to CIELAB with a D65 white point."""
    c = rgb / 255.0
    c = np.where(c > 0.04045, ((c + 0.055) / 1.055) ** 2.4, c / 12.92)
    matrix = np.array(
        [[0.4124, 0.2126, 0.0193], [0.3576, 0.7152, 0.1192], [0.1805, 0.0722, 0.9505]]
    )
    xyz = c @ matrix / np.array([0.9505, 1, 1.089])
    f = np.where(xyz > 0.008856, np.cbrt(xyz), 7.787 * xyz + 16 / 116)
    return np.stack(
        [
            116 * f[:, 1] - 16,
            500 * (f[:, 0] - f[:, 1]),
            200 * (f[:, 1] - f[:, 2]),
        ],
        axis=1,
    )


def _hue(a: float, b: float) -> float:
    return float(np.degrees(np.arctan2(b, a)) % 360)


def color_name(lightness: float, a: float, b: float) -> str:
    """Plain name of a CIELAB color."""
    chroma = float(np.hypot(a, b))
    hue = _hue(a, b)
    earthy = 20 < hue < 170
    if lightness < _SHADOW:
        return "black"
    if chroma < 4.5 or (chroma < 7 and (lightness >= 62 or not earthy)):
        names = ((84, "white"), (62, "light gray"), (40, "medium gray"))
        return next((n for limit, n in names if lightness > limit), "dark gray")
    if chroma < 8 and lightness < 62:
        if not earthy:
            return "blue-gray"
        return "gray-brown" if hue < 85 else "gray-green"
    if hue < 45 or hue >= 340:
        if chroma > 32:
            return "red"
        return "reddish brown" if lightness < 50 else "pink"
    if hue < 75:
        if chroma > 48 and lightness > 45:
            return "orange"
        names = ((32, "dark brown"), (54, "brown"))
        return next((n for limit, n in names if lightness < limit), "tan")
    if hue < 98:
        if chroma > 55 and lightness > 55:
            return "yellow"
        names = ((26, "dark brown"), (42, "olive drab"), (60, "khaki"))
        return next((n for limit, n in names if lightness < limit), "sand")
    if hue < 118:
        names = ((32, "dark olive green"), (58, "olive green"))
        return next((n for limit, n in names if lightness < limit), "pale green")
    if hue < 185:
        names = ((36, "dark green"), (62, "green"))
        return next((n for limit, n in names if lightness < limit), "pale green")
    if hue < 300:
        if chroma < 16:
            return "blue-gray" if lightness < 62 else "light blue-gray"
        names = ((38, "dark blue"), (62, "blue"))
        return next((n for limit, n in names if lightness < limit), "light blue")
    return "purple"


def body_textures(
    refs: Iterable[FileRef], thumbnails: dict[FileRef, Thumbnail]
) -> list[Thumbnail]:
    """The largest textures, without small ones that hold only details."""
    max_textures = 8
    found = [thumbnails[ref] for ref in refs if ref in thumbnails]
    found.sort(key=lambda t: -t.area)
    return [t for t in found if t.area >= found[0].area / 8][:max_textures]


def paint_pixels(pixels: np.ndarray) -> np.ndarray:
    """Pixels without the flat fill between the parts of a texture."""
    flat = pixels.reshape(-1, 3)
    codes = flat.astype(np.int64) @ np.array([65536, 256, 1])
    values, counts = np.unique(codes, return_counts=True)
    if len(values) <= 40:
        return flat
    extreme = np.isin(values, (0, 0xFFFFFF))
    fill = (counts > len(flat) * 0.10) | (extreme & (counts > len(flat) * 0.04))
    keep = ~np.isin(codes, values[fill]) & (flat.max(axis=1) > _SHADOW)
    return flat[keep] if keep.sum() > 200 else flat


def measure(textures: Sequence[Thumbnail]) -> Look:
    """Measure textures together, each weighted by its full size."""
    sample_count = 6000
    min_samples = 60
    rng = np.random.default_rng(0)
    total = sum(t.area for t in textures)
    samples = []
    for texture in textures:
        paint = paint_pixels(texture.pixels)
        count = max(min_samples, int(sample_count * texture.area / total))
        samples.append(paint[rng.integers(0, len(paint), count)])
    rgb = np.concatenate(samples).astype(float)
    lab = to_lab(rgb)
    shares: dict[str, float] = defaultdict(float)
    steps, counts = np.unique(np.round(lab / 3).astype(int), axis=0, return_counts=True)
    for step, count in zip(steps, counts, strict=True):
        shares[color_name(*(float(v) * 3 for v in step))] += float(count) / len(lab)
    chroma = np.hypot(lab[:, 1], lab[:, 2])
    lit = lab[:, 0] > _SHADOW
    if lit.sum() <= 50:
        lit[:] = True
    lightness, a, b = (float(v) for v in lab[lit].mean(axis=0))
    red, green, blue = (round(float(v)) for v in rgb[lit].mean(axis=0))
    return Look(
        shares=dict(shares),
        lab=(lightness, a, b),
        rgb=(red, green, blue),
        snow=float(((lab[:, 0] > 60) & (chroma < 10)).mean()),
        bright=float(np.percentile(lab[:, 0], 90)),
    )


def measure_all[K](looks: dict[K, list[Thumbnail]], workers: int) -> dict[K, Look]:
    with ProcessPoolExecutor(workers) as pool:
        results = pool.map(measure, looks.values(), chunksize=25)
        return dict(zip(looks, results, strict=True))


def _bright_scheme(name: str, default: str) -> str:
    """Scheme of brightly colored paint, which only the name tells apart."""
    patterns = {
        "coast guard": r"coast guard|uscg",
        "emergency": r"police|\bfire dep|rescue|\bsar\b|s\.a\.r|emergency|ambulance",
        "racing": r"\brac(e|er|ing)\b|airrace",
        "factory": r"factory|prototype|demonstrator|flight test",
        "display": r"\bteam\b|display|aerobatic|thunderbird|blue angels|anniversary",
        "trainer": r"train|school|dosaaf",
    }
    matches = (s for s, pattern in patterns.items() if re.search(pattern, name))
    return next(matches, default)


def _ground_scheme(look: Look, name: str, usual_brightness: float | None) -> str:
    # How much brighter than its siblings a livery named for winter must be to show snow
    winter_brightness = 6
    share = look.share
    lightness, a, b = look.lab
    chroma = float(np.hypot(a, b))
    sand = share("sand", "khaki", "tan")
    brown = share("brown", "dark brown", "reddish brown", "gray-brown", "pink")
    olive = share("olive drab")
    blue = share("blue", "dark blue", "light blue")
    vivid = share("red", "orange", "yellow", "purple")
    if "placeholder" in name:
        return "placeholder"
    if vivid + blue > 0.22:
        return _bright_scheme(name, "civilian")
    named_winter = re.search("winter|snow", name)
    if named_winter and look.snow > 0.03:
        return "winter"
    if look.snow > 0.3 and not re.search("white|civil", name):
        return "winter"
    if share("white") > 0.35:
        return "white"
    brighter = usual_brightness is not None and (
        look.bright - usual_brightness >= winter_brightness
    )
    if named_winter and brighter:
        return "winter"
    if chroma > 7.5 and _hue(a, b) < 91 and sand + brown + olive > 0.45:
        return "desert"
    if chroma < 3.2 and share(*_GREENS) + olive + brown < 0.35:
        return "gray" if lightness > 27 else "dark gray"
    return "black" if share("black") > 0.7 else "woodland"


def _air_scheme(look: Look, name: str) -> str:
    share = look.share
    lightness, a, b = look.lab
    green = share(*_GREENS)
    olive = share("olive drab")
    sand = share("sand", "khaki", "tan")
    brown = share("brown", "dark brown", "reddish brown", "gray-brown", "pink")
    light_earth = sand + share("pink")
    blue = share("blue", "dark blue", "light blue")
    vivid = share("red", "orange", "yellow", "purple")
    black, white = share("black"), share("white")
    if vivid > 0.16 or (vivid + blue > 0.4 and vivid > 0.05):
        return _bright_scheme(name, "high-visibility")
    if re.search(r"\bhi(gh)?[ -]?vi[sz]", name):
        return "high-visibility"
    if re.search("bare ?metal|natural metal|aluminum|aluminium|silver", name):
        return "bare metal"
    if black > 0.6:
        return "black"
    if white > 0.5:
        return "white"
    if light_earth > 0.28 and _hue(a, b) < 100 and lightness > 42 and green < 0.3:
        return "desert"
    if light_earth > 0.2 and green + olive > 0.2 and lightness > 40:
        return "green and tan"
    if white > 0.2 and green + black > 0.2 and re.search("snow|winter|arctic", name):
        return "winter"
    if blue > 0.2:
        return "blue"
    if green + olive + brown + sand > 0.42 and np.hypot(a, b) > 3.5:
        return "woodland"
    return "dark gray" if lightness < 33 else "gray"


def guess_scheme(
    look: Look, domain: str, name: str, usual_brightness: float | None = None
) -> str:
    """Scheme from measured colors, for liveries that nobody has reviewed.

    `name` is the livery's ID and display name. `usual_brightness` is the median
    `bright` of the unit's other liveries.
    """
    name = name.lower()
    if domain == "ground":
        return _ground_scheme(look, name, usual_brightness)
    scheme = _air_scheme(look, name)
    if domain == "sea" and scheme in ("gray", "dark gray", "woodland"):
        return "naval gray"
    return scheme


def main_colors(look: Look, scheme: str, domain: str) -> list[str]:
    """Up to five color names, largest first."""
    accent_colors = {
        "red",
        "orange",
        "yellow",
        "blue",
        "dark blue",
        "light blue",
        "purple",
        "white",
        "green",
    }
    shares = sorted(
        (
            (name, share)
            for name, share in look.shares.items()
            # On other vehicles, small black areas are shadows and gaps
            if name != "black" or (domain == "air" and share >= 0.45)
        ),
        key=lambda item: -item[1],
    )
    if not shares:
        return ["black"]
    colors = [name for name, share in shares if share >= 0.1][:4] or [shares[0][0]]
    if scheme == "black":
        accents = ("white", "red", "yellow", "blue", "dark blue")
        return ["black", *(name for name in colors if name in accents)]
    bright = ("high-visibility", "display", "trainer", "civilian", "coast guard")
    if scheme in (*bright, "emergency", "racing", "factory"):
        colors += [n for n, share in shares if share >= 0.05 and n in accent_colors]
        return list(dict.fromkeys(colors))[:5]
    has_snow_color = {"white", "light gray"} & set(colors)
    if scheme == "winter" and domain == "ground" and not has_snow_color:
        white, light_gray = look.share("white"), look.share("light gray")
        if look.snow > 0.04:
            colors = [*colors[:3], "white" if white > light_gray else "light gray"]
    return colors
