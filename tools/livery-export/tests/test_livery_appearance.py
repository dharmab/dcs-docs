"""Tests for livery_appearance."""

import io
import json
import zipfile
from pathlib import Path

import numpy as np
import pytest
from PIL import Image

from livery_appearance import cli, colors, dataset, install, liveries, models, units
from livery_appearance.textures import Thumbnail, read_thumbnail

OLIVE = (72, 78, 48)
SAND = (190, 165, 120)


def _png(color: tuple[int, int, int], size: int = 64) -> bytes:
    data = io.BytesIO()
    Image.new("RGB", (size, size), color).save(data, "PNG")
    return data.getvalue()


def _write(path: Path, content: str | bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    data = content.encode() if isinstance(content, str) else content
    path.write_bytes(data)


def _description(texture: str, shared: str = "false") -> str:
    return (
        f'livery = {{\n  {{"Hull", DIFFUSE, "{texture}", {shared}}};\n'
        '  -- {"Hull", DIFFUSE, "commented_out", true};\n'
        '  {"Hull", ROUGHNESS_METALLIC, "hull_rough", true};\n}\n'
        'name = "Test Name"\ncountries = {"RUS", "UKR"}\n'
    )


@pytest.fixture
def dcs_root(tmp_path: Path) -> Path:
    """Install with a tank that has a loose livery and a zipped one."""
    root = tmp_path / "dcs"
    _write(root / "autoupdate.cfg", json.dumps({"version": "1.2.3.4"}))
    tank = root / "Bazar/Liveries/tank_model"
    _write(tank / "summer/description.lua", _description("hull_summer"))
    _write(tank / "summer/hull_summer.png", _png(OLIVE))
    with zipfile.ZipFile(tank / "desert.zip", "w") as archive:
        archive.writestr("description.lua", _description("hull_desert", "true"))
    _write(root / "Bazar/Liveries/cockpit_tank/default/description.lua", "")
    (root / "CoreMods/tech/Pack/Textures").mkdir(parents=True)
    with zipfile.ZipFile(root / "CoreMods/tech/Pack/Textures/t.zip", "w") as archive:
        archive.writestr("hull_desert.png", _png(SAND))
    _write(root / "Bazar/World/Shapes/tank_model.edm", b"\0Hull\0hull_summer\0")
    return root


@pytest.fixture
def datamine(tmp_path: Path) -> Path:
    folder = tmp_path / "datamine"
    _write(
        folder / "_G/db/Units/Cars/Car/Tank.lua",
        '_G["db"] = {\n\ttype = "Tank-1",\n\tvisual = {\n'
        '\t\tshape = "Tank_Model"\n\t}\n}\n',
    )
    return folder


@pytest.fixture
def run(
    tmp_path: Path, dcs_root: Path, datamine: Path, monkeypatch: pytest.MonkeyPatch
):
    """Run a command on the test install, with every output in `tmp_path`."""
    monkeypatch.setattr(units, "datamine_version", lambda _: "1.2.3.4")
    (tmp_path / "page.md").write_text(
        "Intro\n\n<!-- BEGIN GENERATED SUMMARY -->\n<!-- END GENERATED SUMMARY -->\n"
    )

    def run(command: str) -> int:
        args = [command, "--output", str(tmp_path / "out.csv")]
        args += ["--reviews", str(tmp_path / "reviews.csv")]
        args += ["--review-folder", str(tmp_path / "review")]
        args += ["--page", str(tmp_path / "page.md")]
        if command == "update":
            args += ["--dcs-root", str(dcs_root), "--datamine", str(datamine)]
        return cli.main(args)

    return run


def _schemes(path: Path) -> dict[str, tuple[str, bool]]:
    return {
        row.livery_id: (row.scheme, "not reviewed" in row.notes)
        for row in dataset.read_rows(path)
    }


def test_patch_workflow(
    tmp_path: Path, dcs_root: Path, run, capsys: pytest.CaptureFixture[str]
) -> None:
    output, pending = tmp_path / "out.csv", tmp_path / "review/pending.csv"
    assert run("update") == 0
    assert _schemes(output) == {
        "summer": ("woodland", True),
        "desert": ("desert", True),
    }
    assert (tmp_path / "review/sheet-01.png").exists()
    assert "1.2.3.4. Liveries: 2 (2 ground" in (tmp_path / "page.md").read_text()

    # The reviewer corrects a scheme, and the correction survives the next update
    pending.write_text(pending.read_text().replace("woodland", "green and tan"))
    assert run("accept") == 0
    reviewed = {"summer": ("green and tan", False), "desert": ("desert", False)}
    assert _schemes(output) == reviewed
    assert run("update") == 0
    assert _schemes(output) == reviewed
    assert not pending.exists()

    # A patch repaints one livery, adds one, and removes one
    folder = dcs_root / "Bazar/Liveries/tank_model"
    _write(folder / "summer/hull_summer.png", _png(SAND))
    _write(folder / "autumn/description.lua", _description("a"))
    _write(folder / "autumn/a.png", _png(OLIVE))
    (folder / "desert.zip").unlink()
    capsys.readouterr()
    assert run("update") == 0
    report = capsys.readouterr().out
    assert "Added: 1\n  tank_model: autumn" in report
    assert "Removed: 1\n  tank_model: desert" in report
    assert "tank_model/summer: green and tan -> desert" in report
    assert "To review: 2" in report
    assert _schemes(output) == {
        "autumn": ("woodland", True),
        "summer": ("desert", True),
    }


def test_accept_without_update(run) -> None:
    assert run("accept") == 1


def test_row_contents(tmp_path: Path, run) -> None:
    run("update")
    row = dataset.read_rows(tmp_path / "out.csv")[1]
    assert (row.livery_folder, row.unit_types) == ("tank_model", "Tank-1")
    assert (row.display_name, row.countries) == ("Test Name", "RUS;UKR")
    assert (row.tone, row.average_color) == ("dark", "#484e30")


def test_reviews_reject_unknown_scheme(tmp_path: Path) -> None:
    path = tmp_path / "reviews.csv"
    path.write_text("livery_folder,livery_id,scheme,fingerprint\na,b,dessert,\n")
    with pytest.raises(ValueError, match=r"reviews.csv:2: unknown scheme 'dessert'"):
        dataset.read_reviews(path)


def test_saved_reviews_are_valid() -> None:
    assert dataset.read_reviews(Path(__file__).parents[1] / "reviews.csv")


@pytest.mark.parametrize(
    ("name", "expected"),
    [
        ("tank_body", True),
        ("RedFlag_wing", True),
        ("traktor", True),
        ("rapier_tracker_unit", True),
        ("missile launcher", True),
        ("pilot_helmet", False),
        ("tank_track", False),
        ("bomb_rack", False),
        ("AGM_65B", False),
    ],
)
def test_is_body_texture(name: str, expected: bool) -> None:
    assert liveries.is_body_texture(name) is expected


@pytest.mark.parametrize(
    ("rgb", "expected"),
    [
        ((255, 255, 255), "white"),
        ((0, 0, 0), "black"),
        ((128, 128, 128), "medium gray"),
        (OLIVE, "dark olive green"),
        (SAND, "sand"),
        ((200, 20, 20), "red"),
        ((30, 60, 160), "dark blue"),
    ],
)
def test_color_name(rgb: tuple[int, int, int], expected: str) -> None:
    lightness, a, b = colors.to_lab(np.array([rgb]))[0]
    assert colors.color_name(lightness, a, b) == expected


@pytest.mark.parametrize(
    ("name", "expected"),
    [
        ("USCG, CGAS Elizabeth City", "coast guard"),
        ("Hellenic Airforce SAR", "emergency"),
        ("USAF Voodoo AirRace", "racing"),
        ("XE25-02 Prototype", "factory"),
        ("Blue Angels Jet Team", "display"),
        ("Russia DOSAAF", "trainer"),
        ("Grace Fireballs", "high-visibility"),
    ],
)
def test_guess_bright_scheme(name: str, expected: str) -> None:
    look = colors.Look({"red": 1.0}, (45, 60, 40), (200, 30, 30), 0, 50)
    assert colors.guess_scheme(look, "air", name) == expected


def test_guess_high_visibility_from_name() -> None:
    look = colors.Look({"light gray": 1.0}, (70, 0, 0), (170, 170, 170), 0, 75)
    names = ("VF-301 ND101 HiVis", "VMFA-232 high visibility", "VF-101 Low Vis")
    schemes = [colors.guess_scheme(look, "air", name) for name in names]
    assert schemes == ["high-visibility", "high-visibility", "gray"]


def _dds(mips: list[tuple[int, int, int]], size: int) -> bytes:
    """Uncompressed DDS file in which each mip level has its own color."""
    header = np.zeros(32, "<u4")
    header[0] = int.from_bytes(b"DDS ", "little")
    header[1:4] = 124, 0x2100F, size
    header[4], header[7] = size, len(mips)
    header[19:21] = 32, 0x40
    header[22:26] = 24, 0xFF0000, 0xFF00, 0xFF
    header[27] = 0x401008
    data = header.tobytes()
    for level, (red, green, blue) in enumerate(mips):
        data += bytes((blue, green, red)) * (size >> level) ** 2
    return data


def test_reads_only_the_small_mip_level() -> None:
    data = _dds([(255, 0, 0), (0, 255, 0), (0, 0, 255)], 512)
    thumbnail = read_thumbnail(io.BytesIO(data), "a.dds")
    assert thumbnail.pixels.shape == (128, 128, 3)
    assert tuple(thumbnail.pixels[0, 0]) == (0, 0, 255)
    assert thumbnail.area == 512 * 512


def test_paint_pixels_drops_background() -> None:
    rng = np.random.default_rng(0)
    paint = rng.integers(80, 120, (100, 128, 3), np.uint8)
    background = np.zeros((28, 128, 3), np.uint8)
    pixels = colors.paint_pixels(np.concatenate([paint, background]))
    assert len(pixels) == 100 * 128


def test_body_textures_drops_small_ones() -> None:
    refs = [install.FileRef(name) for name in "abc"]
    pixels = np.zeros((1, 1, 3), np.uint8)
    found = {
        ref: Thumbnail(pixels, area, ref.path)
        for ref, area in zip(refs, (100, 1000, 500), strict=True)
    }
    assert [t.digest for t in colors.body_textures(refs, found)] == ["b", "c"]


def test_materials_missing_from_model(tmp_path: Path) -> None:
    model = tmp_path / "tank.edm"
    model.write_bytes(b"\0Hull\0")

    def livery(name: str, material: str) -> liveries.Livery:
        use = liveries.TextureUse(material, "paint", None)
        return liveries.Livery("Tank", name, uses=[use])

    group = [livery("good", "hull"), livery("old", "Body"), livery("crew", "pilot")]
    missing = models.liveries_without_materials({"Tank": group}, {"tank": [str(model)]})
    assert missing == {("tank", "old")}
