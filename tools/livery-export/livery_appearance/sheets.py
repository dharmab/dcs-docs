"""Draw contact sheets of liveries for a person or an agent to review."""

from collections.abc import Sequence
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

from .dataset import Row, Subject

_COLUMNS, _ROWS = 8, 6
PER_SHEET = _COLUMNS * _ROWS
_TILE_WIDTH, _TILE_HEIGHT = 200, 182


def _draw_tile(sheet: Image.Image, x: int, y: int, subject: Subject, row: Row) -> None:
    texture_spots = ((0, 0, 128), (132, 0, 62), (132, 66, 62))
    swatch = (0, 131, 194, 139)
    label_top = 141
    label_length = 34
    draw = ImageDraw.Draw(sheet)
    font = ImageFont.load_default(11)
    for (dx, dy, size), texture in zip(texture_spots, subject.textures, strict=False):
        image = Image.fromarray(texture.pixels)
        image.thumbnail((size, size))
        sheet.paste(image, (x + dx, y + dy))
    if subject.look:
        left, top, right, bottom = swatch
        box = (x + left, y + top, x + right, y + bottom)
        draw.rectangle(box, fill=subject.look.rgb)
    labels = (
        (row.livery_folder, "yellow"),
        (row.livery_id, "white"),
        (f"{row.scheme} {row.tone}", "cyan"),
    )
    for i, (text, color) in enumerate(labels):
        position = (x, y + label_top + i * 13)
        draw.text(position, text[:label_length], fill=color, font=font)


def write_sheets(folder: Path, liveries: Sequence[tuple[Subject, Row]]) -> list[Path]:
    """Write PNG sheets that show textures, average color, name, and scheme."""
    paths = []
    for start in range(0, len(liveries), PER_SHEET):
        size = (_COLUMNS * _TILE_WIDTH, _ROWS * _TILE_HEIGHT)
        sheet = Image.new("RGB", size, (20, 20, 40))
        for i, (subject, row) in enumerate(liveries[start : start + PER_SHEET]):
            y, x = divmod(i, _COLUMNS)
            _draw_tile(sheet, x * _TILE_WIDTH, y * _TILE_HEIGHT, subject, row)
        path = folder / f"sheet-{start // PER_SHEET + 1:02}.png"
        sheet.save(path)
        paths.append(path)
    return paths
