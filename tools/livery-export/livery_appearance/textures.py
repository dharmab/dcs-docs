"""Decode small versions of textures.

A DDS file stores smaller copies of its image, called mip levels. Reading one of
them is much faster than decoding the full image, which is often 4096 pixels wide.
"""

import io
import struct
import zipfile
from collections import defaultdict
from collections.abc import Iterable
from concurrent.futures import ProcessPoolExecutor
from dataclasses import dataclass
from hashlib import sha256
from typing import IO

import numpy as np
from PIL import Image

from .install import FileRef

THUMBNAIL_SIZE = 128


@dataclass(frozen=True)
class Thumbnail:
    """A texture reduced to at most `THUMBNAIL_SIZE` pixels wide and high."""

    pixels: np.ndarray
    # Pixels in the full-size texture
    area: int
    # Hash of the bytes the pixels came from
    digest: str


def _open_full(data: bytes) -> tuple[Image.Image, int]:
    image = Image.open(io.BytesIO(data))
    image.load()
    return image, image.width * image.height


def _block_size(header: bytes, extension: bytes) -> int | None:
    block_sizes = {
        b"DXT1": 8,
        b"ATI1": 8,
        b"BC4U": 8,
        b"DXT3": 16,
        b"DXT5": 16,
        b"ATI2": 16,
        b"BC5U": 16,
    }
    # DXGI format numbers of the block-compressed formats with 8 and 16 byte blocks
    small_blocks = {70, 71, 72, 79, 80, 81}
    blocks = range(70, 100)
    fourcc = header[84:88]
    if fourcc != b"DX10":
        return block_sizes.get(fourcc)
    dxgi = struct.unpack_from("<I", extension)[0]
    if dxgi in small_blocks:
        return 8
    return 16 if dxgi in blocks else None


def _skip(stream: IO[bytes], count: int) -> None:
    chunk_size = 1 << 22
    while count > 0:
        chunk = stream.read(min(count, chunk_size))
        if not chunk:
            raise EOFError("texture is truncated")
        count -= len(chunk)


def _small_dds(stream: IO[bytes]) -> tuple[bytes, int | None]:
    """A DDS file with one small mip level, and the pixel count of the full image.

    Returns the whole file and no count if its format is not known.
    """
    header_size = 128
    fourcc_flag = 4
    mip_count_flag = 0x20000
    header = stream.read(header_size)
    if header[:4] != b"DDS ":
        return header + stream.read(), None
    height, width = struct.unpack_from("<II", header, 12)
    mip_count = max(1, struct.unpack_from("<I", header, 28)[0])
    pixel_flags = struct.unpack_from("<I", header, 80)[0]
    bits = struct.unpack_from("<I", header, 88)[0]
    compressed = bool(pixel_flags & fourcc_flag)
    extension = stream.read(20) if compressed and header[84:88] == b"DX10" else b""
    block = _block_size(header, extension) if compressed else None
    if compressed and block is None:
        return header + extension + stream.read(), None

    def size(w: int, h: int) -> int:
        if block is None:
            return (w * bits + 7) // 8 * h
        return max(1, (w + 3) // 4) * max(1, (h + 3) // 4) * block

    area = width * height
    offset = 0
    for _ in range(mip_count - 1):
        if max(width, height) <= THUMBNAIL_SIZE:
            break
        offset += size(width, height)
        width, height = max(1, width // 2), max(1, height // 2)
    if isinstance(stream, zipfile.ZipExtFile):
        _skip(stream, offset)
    else:
        stream.seek(offset, io.SEEK_CUR)

    # Present the mip level as a texture of its own
    single = bytearray(header)
    flags = struct.unpack_from("<I", header, 8)[0] & ~mip_count_flag
    struct.pack_into("<III", single, 8, flags, height, width)
    struct.pack_into("<I", single, 28, 1)
    return bytes(single) + extension + stream.read(size(width, height)), area


def read_thumbnail(stream: IO[bytes], name: str) -> Thumbnail:
    is_dds = name.lower().endswith(".dds")
    data, area = _small_dds(stream) if is_dds else (stream.read(), None)
    source, source_area = _open_full(data)
    image = source.convert("RGB")
    scale = THUMBNAIL_SIZE / max(image.size)
    if scale < 1:
        width = max(1, round(image.width * scale))
        height = max(1, round(image.height * scale))
        image = image.resize((width, height), Image.Resampling.BOX)
    return Thumbnail(np.asarray(image), area or source_area, sha256(data).hexdigest())


def _read_batch(refs: list[FileRef]) -> list[tuple[FileRef, Thumbnail | str]]:
    """Read textures of one archive, or loose ones. A failure gives its message."""
    Image.MAX_IMAGE_PIXELS = None
    archive = refs[0].archive
    results: list[tuple[FileRef, Thumbnail | str]] = []
    opened = zipfile.ZipFile(archive) if archive else None
    try:
        for ref in refs:
            try:
                with opened.open(ref.path) if opened else open(ref.path, "rb") as file:
                    results.append((ref, read_thumbnail(file, ref.path)))
            except (OSError, EOFError, ValueError, NotImplementedError) as error:
                results.append((ref, f"{type(error).__name__}: {error}"))
    finally:
        if opened:
            opened.close()
    return results


def read_thumbnails(
    refs: Iterable[FileRef], workers: int
) -> tuple[dict[FileRef, Thumbnail], dict[FileRef, str]]:
    """Decode textures in parallel. Returns the thumbnails and the failures."""
    batch_size = 24
    groups: dict[str | None, list[FileRef]] = defaultdict(list)
    for ref in sorted(set(refs), key=lambda r: (r.archive or "", r.path)):
        groups[ref.archive].append(ref)
    batches = [
        group[i : i + batch_size]
        for group in groups.values()
        for i in range(0, len(group), batch_size)
    ]
    thumbnails: dict[FileRef, Thumbnail] = {}
    failures: dict[FileRef, str] = {}
    with ProcessPoolExecutor(workers) as pool:
        for batch in pool.map(_read_batch, batches):
            for ref, result in batch:
                if isinstance(result, str):
                    failures[ref] = result
                else:
                    thumbnails[ref] = result
    return thumbnails, failures
