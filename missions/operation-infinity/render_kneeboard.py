#!/usr/bin/env python3
"""
Render the comms cards in comms/*.md as kneeboard pages in src/KNEEBOARD.

Usage:
    uv run python render_kneeboard.py          # write the pages
    uv run python render_kneeboard.py --check  # fail if a page is stale

Each card is written to src/KNEEBOARD/<aircraft type>/IMAGES/<NN>-<card>.png, so a
pilot sees only the cards for their aircraft. DCS stretches a kneeboard image
to the 2:3 kneeboard, so pages are 1024 x 1536.

Each page stores the SHA-256 of its card, this script, and the logo in a PNG text
chunk. --check compares that hash instead of the pixels, so the check does not
depend on the Pillow or FreeType version.
"""

import argparse
import hashlib
import io
import sys
from dataclasses import dataclass
from pathlib import Path

import matplotlib
import oxipng
from PIL import Image, ImageChops, ImageDraw, ImageFont
from PIL.PngImagePlugin import PngInfo

MISSION_DIR = Path(__file__).resolve().parent
COMMS_DIR = MISSION_DIR / "comms"
KNEEBOARD_DIR = MISSION_DIR / "src" / "KNEEBOARD"
HASH_KEY = "source-sha256"

# Card file name (without -shore or -carrier) to the unit type DCS uses as the
# kneeboard folder name
AIRCRAFT_TYPES = {
    "f-4e": "F-4E-45MC",
    "f-16c": "F-16C_50",
    "f-15e": "F-15ESE",
    "f-15c": "F-15C",
    "mig-29a": "MiG-29A",
    "mig-29s": "MiG-29S",
    "mig-29g": "MiG-29G",
    "mig-29-fulcrum": "MiG-29 Fulcrum",
    "su-27": "Su-27",
    "su-33": "Su-33",
    "fa-18c": "FA-18C_hornet",
    "a-10c": "A-10C_2",
    "a-10a": "A-10A",
    "ajs37": "AJS37",
    "m-2000c": "M-2000C",
    "mirage-f1": "Mirage-F1CE",
    "f-14a": "F-14A-135-GR",
    "f-14b": "F-14B",
    "f-14bu": "F-14BU",
    "jf-17": "JF-17",
    "su-25": "Su-25",
    "su-25t": "Su-25T",
}
# Card file name (as in AIRCRAFT_TYPES) to the quote drawn in italics after
# the card title
QUOTES = {
    "f-4e": "World's Leading Supplier of MiG Parts.",
    "f-16c": "First In, Last Out.",
    "f-15e": "Fortune Favors the Bold.",
    "f-15c": "Not a Pound for Air-to-Ground.",
    "mig-29a": "Knights of the Air.",
    "mig-29s": "Knights of the Air.",
    "mig-29g": "Knights of the Air.",
    "mig-29-fulcrum": "Knights of the Air.",
    "su-27": "Altitude, Speed, Maneuver, Fire.",
    "su-33": "Altitude, Speed, Maneuver, Fire.",
    "fa-18c": "Don't Think. Just Do.",
    "a-10c": "Old Iron, New Battles.",
    "a-10a": "Old Iron, New Battles.",
    "ajs37": "Let Your Senses Guide You.",
    "m-2000c": "For an Aircraft to Fly Well, It Must Be Beautiful.",
    "mirage-f1": "Speed Is Life.",
    "f-14a": "Defender of the Fleet.",
    "f-14b": "Defender of the Fleet.",
    "f-14bu": "Defender of the Fleet.",
    "jf-17": "Bring the Thunder.",
    "su-25": "Fighter Pilots Make Movies. Attack Pilots Make History.",
    "su-25t": "Fighter Pilots Make Movies. Attack Pilots Make History.",
}
BASE_SUFFIXES = ("-shore", "-carrier")
# File name prefix by card suffix: shore and single-base cards come first
PAGE_ORDER = {"": 1, "-carrier": 2}

# Page size: the kneeboard's 2:3 portrait, 1.33 times ED's 768 px page width
PAGE_WIDTH = 1024
PAGE_HEIGHT = 1536
# The 2D kneeboard window draws its controls over the top-left and
# bottom-right corners, so the margins keep text clear of them
MARGIN_LEFT = 80
MARGIN_RIGHT = 80
MARGIN_TOP = 72
MARGIN_BOTTOM = 96
COLUMN_GAP = 40

# DejaVu fonts, installed with matplotlib so every machine renders the same
# glyphs without a font file in the repo
FONT_DIR = Path(matplotlib.get_data_path()) / "fonts" / "ttf"
BODY_FONT = "DejaVuSans.ttf"
BOLD_FONT = "DejaVuSans-Bold.ttf"
ITALIC_FONT = "DejaVuSans-Oblique.ttf"
MONO_FONT = "DejaVuSansMono.ttf"
# Columns drawn in the monospace font, right-aligned so decimal points line up
MONO_COLUMNS = {"Freq"}
# Preset tables have a channel column; they are scanned top to bottom in flight
CHANNEL_COLUMN = "Ch"

# Page title; the card title (module and spawn base) and the aircraft's quote
# are drawn below it in gray
TITLE = "OPERATION INFINITY"
QUOTE_SEPARATOR = " — "

# Logo watermark, centered in the free space below the page content and sized
# to fit it. The source is white on transparent; its alpha channel is the mask.
LOGO_PATH = MISSION_DIR / "assets" / "isaf-logo.png"
WATERMARK_MAX_HEIGHT = 240
WATERMARK_PADDING = 24  # above and below the logo
WATERMARK_SHADE = 180  # gray level of the logo on a white page

# oxipng level 6 is 3% smaller than the default level 2; zopfli saves 2% more
# at 15 times the time
OXIPNG_LEVEL = 6

# Body font sizes in pixels, tried largest first. A radio's preset table is
# split across columns only if the page does not fit at SPLIT_FONT_SIZE
# without it.
MAX_FONT_SIZE = 36
SPLIT_FONT_SIZE = 20
MIN_FONT_SIZE = 14
LINE_SPACING = 1.4
TITLE_SCALE = 1.4
CELL_PADDING = 0.5  # of the font size, each side of a cell
BLOCK_GAP = 0.6  # of the line height, after each block

WHITE = (255, 255, 255)
BLACK = (0, 0, 0)
SUBTITLE_GRAY = (110, 110, 110)
HEADER_FILL = (200, 200, 200)
STRIPE_FILL = (235, 235, 235)


@dataclass
class Table:
    heading: str | None
    header: list[str]
    rows: list[list[str]]


@dataclass
class Paragraph:
    text: str
    heading: str | None = None


@dataclass
class Card:
    title: str
    blocks: list[Table | Paragraph]
    quote: str = ""


def cells(line: str) -> list[str]:
    return [cell.strip() for cell in line.strip().strip("|").split("|")]


def parse_card(markdown: str) -> Card:
    title = ""
    blocks: list[Table | Paragraph] = []
    heading: str | None = None
    table: Table | None = None
    for line in markdown.splitlines():
        is_table_line = line.startswith("|")
        if not is_table_line:
            table = None
        if line.startswith("# "):
            title = line[2:]
        elif line.startswith("## "):
            heading = line[3:]
        elif is_table_line:
            is_rule = set(line) <= set("|- ")
            if table is None:
                table = Table(heading, cells(line), [])
                blocks.append(table)
                heading = None
            elif not is_rule:
                table.rows.append(cells(line))
        elif line.strip():
            blocks.append(Paragraph(line.strip(), heading))
            heading = None
    return Card(title, blocks)


class Fonts:
    def __init__(self, size: int):
        self.size = size
        self.body = ImageFont.truetype(FONT_DIR / BODY_FONT, size)
        self.bold = ImageFont.truetype(FONT_DIR / BOLD_FONT, size)
        self.italic = ImageFont.truetype(FONT_DIR / ITALIC_FONT, size)
        self.mono = ImageFont.truetype(FONT_DIR / MONO_FONT, size)
        self.title = ImageFont.truetype(FONT_DIR / BOLD_FONT, round(size * TITLE_SCALE))
        self.line = round(size * LINE_SPACING)
        self.title_line = round(size * TITLE_SCALE * LINE_SPACING)
        self.gap = round(self.line * BLOCK_GAP)
        self.pad = round(size * CELL_PADDING)

    def width(self, text: str) -> float:
        return self.body.getlength(text)

    def cell_font(self, column: str, is_header: bool) -> ImageFont.FreeTypeFont:
        if is_header:
            return self.bold
        return self.mono if column in MONO_COLUMNS else self.body

    def column_widths(self, table: Table) -> list[int]:
        widths = []
        for i, column in enumerate(table.header):
            widest = self.bold.getlength(column)
            cell_font = self.cell_font(column, is_header=False)
            for row in table.rows:
                widest = max(widest, cell_font.getlength(row[i]))
            widths.append(round(widest) + 2 * self.pad)
        return widths

    def wrap(
        self, text: str, width: int, font: ImageFont.FreeTypeFont | None = None
    ) -> list[str]:
        font = font or self.body
        lines: list[str] = []
        for word in text.split():
            candidate = f"{lines[-1]} {word}" if lines else word
            if lines and font.getlength(candidate) <= width:
                lines[-1] = candidate
            else:
                lines.append(word)
        return lines

    def subtitle(self, card: Card, width: int) -> list[list[tuple[str, bool]]]:
        """Lines of (text, is_italic) runs below the page title: the card title,
        then the quote on the same line if it fits, otherwise wrapped below."""
        if not card.quote:
            return [[(card.title, False)]]
        title_with_separator = card.title + QUOTE_SEPARATOR
        one_line_width = self.width(title_with_separator)
        one_line_width += self.italic.getlength(card.quote)
        if one_line_width <= width:
            return [[(title_with_separator, False), (card.quote, True)]]
        quote_lines = self.wrap(card.quote, width, self.italic)
        return [[(card.title, False)]] + [[(line, True)] for line in quote_lines]


# A row of a table in a column region: the table, the row index (-1 for the
# column header), and whether the heading is drawn above it
@dataclass
class Row:
    table: Table
    index: int
    heading: bool = False
    continued: bool = False


def column_rows(tables: list[Table]) -> list[Row]:
    rows: list[Row] = []
    for table in tables:
        rows.append(Row(table, -1, heading=table.heading is not None))
        rows.extend(Row(table, i) for i in range(len(table.rows)))
    return rows


def is_last_of_table(column: list[Row], i: int) -> bool:
    is_last_in_column = i + 1 == len(column)
    return is_last_in_column or column[i + 1].table is not column[i].table


def column_height(fonts: Fonts, column: list[Row]) -> int:
    total = 0
    for i, row in enumerate(column):
        total += fonts.line
        if row.heading:
            total += fonts.line
        if is_last_of_table(column, i):
            total += fonts.gap
    return total


def split_columns(
    fonts: Fonts, rows: list[Row], split_tables: bool
) -> tuple[list[Row], list[Row], int]:
    """Split rows into two columns of the least height. A table can continue in
    the second column under a repeated heading and column header. A radio's
    preset table (with a channel column) is split only with split_tables."""

    best: tuple[list[Row], list[Row], int] | None = None
    for split in range(1, len(rows)):
        first, second = rows[:split], rows[split:]
        if first[-1].index == -1:
            continue  # never leave a header alone at the bottom
        continues_table = second[0].index >= 0
        is_preset_table = CHANNEL_COLUMN in second[0].table.header
        if continues_table and is_preset_table and not split_tables:
            continue
        if continues_table:
            # A table continues: repeat its heading and header
            table = second[0].table
            has_heading = table.heading is not None
            second = [Row(table, -1, heading=has_heading, continued=True)] + second
        tallest = max(column_height(fonts, first), column_height(fonts, second))
        if best is None or tallest < best[2]:
            best = (first, second, tallest)
    if best is None:
        return rows, [], column_height(fonts, rows)
    return best


@dataclass
class Placed:
    """A block placed on the page: a full-width block or a column region."""

    block: Table | Paragraph | None
    columns: tuple[list[Row], list[Row]] | None
    height: int


def layout(
    card: Card, fonts: Fonts, two_columns: bool, split_tables: bool
) -> list[Placed] | None:
    """Place the blocks at one font size, or return None if they do not fit."""
    content_width = PAGE_WIDTH - MARGIN_LEFT - MARGIN_RIGHT
    column_width = (content_width - COLUMN_GAP) // 2
    subtitle_lines = len(fonts.subtitle(card, content_width))
    header_height = fonts.title_line + subtitle_lines * fonts.line
    available = PAGE_HEIGHT - MARGIN_TOP - MARGIN_BOTTOM - header_height
    available -= fonts.gap

    def fits_column(block: Table | Paragraph) -> bool:
        is_table = isinstance(block, Table)
        return is_table and sum(fonts.column_widths(block)) <= column_width

    placed: list[Placed] = []
    region: list[Table] = []

    def close_region() -> None:
        if region:
            rows = column_rows(region)
            first, second, height = split_columns(fonts, rows, split_tables)
            placed.append(Placed(None, (first, second), height))
            region.clear()

    for block in card.blocks:
        if two_columns and fits_column(block):
            assert isinstance(block, Table)
            region.append(block)
            continue
        close_region()
        heading_lines = 1 if block.heading else 0
        if isinstance(block, Table):
            if sum(fonts.column_widths(block)) > content_width:
                return None
            lines = heading_lines + 1 + len(block.rows)
        else:
            lines = heading_lines + len(fonts.wrap(block.text, content_width))
        placed.append(Placed(block, None, lines * fonts.line + fonts.gap))
    close_region()

    if sum(p.height for p in placed) > available:
        return None
    return placed


def draw_heading(draw: ImageDraw.ImageDraw, fonts: Fonts, x: int, y: int, text: str):
    draw.text((x, y), text, font=fonts.bold, fill=BLACK)


def draw_table_row(
    draw: ImageDraw.ImageDraw, fonts: Fonts, x: int, y: int, table: Table, index: int
) -> None:
    widths = fonts.column_widths(table)
    is_header = index == -1
    texts = table.header if is_header else table.rows[index]
    is_striped = index % 2 == 1
    fill = HEADER_FILL if is_header else (STRIPE_FILL if is_striped else None)
    if fill:
        draw.rectangle((x, y, x + sum(widths), y + fonts.line - 1), fill=fill)
    text_y = y + (fonts.line - fonts.size) // 2
    for column, text, width in zip(table.header, texts, widths, strict=True):
        font = fonts.cell_font(column, is_header)
        is_right_aligned = column in MONO_COLUMNS and not is_header
        if is_right_aligned:
            text_x = x + width - fonts.pad - font.getlength(text)
        else:
            text_x = x + fonts.pad
        draw.text((text_x, text_y), text, font=font, fill=BLACK)
        x += width


def draw_column(
    draw: ImageDraw.ImageDraw, fonts: Fonts, x: int, y: int, column: list[Row]
) -> None:
    for i, row in enumerate(column):
        if row.heading:
            assert row.table.heading is not None
            suffix = " (cont.)" if row.continued else ""
            draw_heading(draw, fonts, x, y, row.table.heading + suffix)
            y += fonts.line
        draw_table_row(draw, fonts, x, y, row.table, row.index)
        y += fonts.line
        if is_last_of_table(column, i):
            y += fonts.gap


def add_watermark(image: Image.Image, content_bottom: int) -> Image.Image:
    with Image.open(LOGO_PATH) as source:
        alpha = source.convert("RGBA").getchannel("A")
    alpha = alpha.crop(alpha.getbbox())
    free_height = PAGE_HEIGHT - content_bottom
    height = min(WATERMARK_MAX_HEIGHT, free_height - 2 * WATERMARK_PADDING)
    width = round(alpha.width * height / alpha.height)
    mask = alpha.resize((width, height), Image.Resampling.LANCZOS)
    layer = Image.new("RGB", image.size, WHITE)
    shade = (WATERMARK_SHADE,) * 3
    x = (PAGE_WIDTH - width) // 2
    y = content_bottom + (free_height - height) // 2
    layer.paste(shade, (x, y, x + width, y + height), mask)
    return ImageChops.multiply(image, layer)


def draw_page(card: Card, fonts: Fonts, placed: list[Placed]) -> Image.Image:
    image = Image.new("RGB", (PAGE_WIDTH, PAGE_HEIGHT), WHITE)
    draw = ImageDraw.Draw(image)
    content_width = PAGE_WIDTH - MARGIN_LEFT - MARGIN_RIGHT
    column_width = (content_width - COLUMN_GAP) // 2
    x = MARGIN_LEFT
    y = MARGIN_TOP
    draw.text((x, y), TITLE, font=fonts.title, fill=BLACK)
    y += fonts.title_line
    for line in fonts.subtitle(card, content_width):
        run_x = x
        for text, is_italic in line:
            font = fonts.italic if is_italic else fonts.body
            draw.text((run_x, y), text, font=font, fill=SUBTITLE_GRAY)
            run_x += font.getlength(text)
        y += fonts.line
    y += fonts.gap
    for p in placed:
        if p.columns:
            draw_column(draw, fonts, x, y, p.columns[0])
            draw_column(draw, fonts, x + column_width + COLUMN_GAP, y, p.columns[1])
        else:
            line_y = y
            block = p.block
            assert block is not None
            if block.heading:
                draw_heading(draw, fonts, x, line_y, block.heading)
                line_y += fonts.line
            if isinstance(block, Table):
                draw_table_row(draw, fonts, x, line_y, block, -1)
                for index in range(len(block.rows)):
                    line_y += fonts.line
                    draw_table_row(draw, fonts, x, line_y, block, index)
            else:
                for line in fonts.wrap(block.text, content_width):
                    draw.text((x, line_y), line, font=fonts.body, fill=BLACK)
                    line_y += fonts.line
        y += p.height
    return add_watermark(image, y)


def render(card: Card) -> Image.Image:
    passes = [(False, SPLIT_FONT_SIZE), (True, MIN_FONT_SIZE)]
    for split_tables, min_size in passes:
        for size in range(MAX_FONT_SIZE, min_size - 1, -1):
            fonts = Fonts(size)
            for two_columns in (False, True):
                placed = layout(card, fonts, two_columns, split_tables)
                if placed is not None:
                    return draw_page(card, fonts, placed)
    raise ValueError(f"{card.title} does not fit on a page at {MIN_FONT_SIZE} px")


def aircraft_key(card_path: Path) -> str:
    """The card's key in AIRCRAFT_TYPES and QUOTES: its name without a base
    suffix."""
    base = card_path.stem
    for suffix in BASE_SUFFIXES:
        base = base.removesuffix(suffix)
    if base not in AIRCRAFT_TYPES:
        raise KeyError(f"{card_path.name}: no aircraft type in AIRCRAFT_TYPES")
    if base not in QUOTES:
        raise KeyError(f"{card_path.name}: no quote in QUOTES")
    return base


def page_path(card_path: Path) -> Path:
    name = card_path.stem
    base = aircraft_key(card_path)
    # DCS orders kneeboard pages by file name; the prefix puts shore first
    order = PAGE_ORDER["-carrier"] if name.endswith("-carrier") else PAGE_ORDER[""]
    file_name = f"{order:02d}-{name}.png"
    return KNEEBOARD_DIR / AIRCRAFT_TYPES[base] / "IMAGES" / file_name


def source_hash(card_path: Path) -> str:
    digest = hashlib.sha256()
    digest.update(card_path.read_bytes())
    digest.update(Path(__file__).read_bytes())
    digest.update(LOGO_PATH.read_bytes())
    return digest.hexdigest()


def encode_png(image: Image.Image, source_sha256: str) -> bytes:
    """Encode the page as 24-bit RGB PNG, compressed with oxipng. Color type
    and bit depth reductions are off: DCS draws palette PNGs wrongly."""
    info = PngInfo()
    info.add_text(HASH_KEY, source_sha256)
    buffer = io.BytesIO()
    image.save(buffer, format="PNG", pnginfo=info)
    return oxipng.optimize_from_memory(
        buffer.getvalue(),
        level=OXIPNG_LEVEL,
        bit_depth_reduction=False,
        color_type_reduction=False,
        palette_reduction=False,
        grayscale_reduction=False,
    )


def stored_hash(path: Path) -> str | None:
    if not path.is_file():
        return None
    with Image.open(path) as image:
        return image.info.get(HASH_KEY)


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Render comms cards as kneeboard pages."
    )
    parser.add_argument("--check", action="store_true", help="fail if a page is stale")
    args = parser.parse_args()

    expected: dict[Path, Path] = {}
    for card_path in sorted(COMMS_DIR.glob("*.md")):
        expected[page_path(card_path)] = card_path
    existing = set(KNEEBOARD_DIR.glob("*/IMAGES/*.png"))
    extra = sorted(existing - set(expected))

    problems: list[str] = []
    for page, card_path in expected.items():
        current = source_hash(card_path)
        if stored_hash(page) == current:
            continue
        if args.check:
            problems.append(f"stale or missing: {page.relative_to(MISSION_DIR)}")
            continue
        page.parent.mkdir(parents=True, exist_ok=True)
        card = parse_card(card_path.read_text())
        card.quote = QUOTES[aircraft_key(card_path)]
        image = render(card)
        page.write_bytes(encode_png(image, current))
        print(page.relative_to(MISSION_DIR))
    for page in extra:
        if args.check:
            problems.append(f"no comms card: {page.relative_to(MISSION_DIR)}")
        else:
            page.unlink()
            print(f"removed {page.relative_to(MISSION_DIR)}")

    for problem in problems:
        print(problem, file=sys.stderr)
    if problems:
        print("Run: uv run python render_kneeboard.py", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
