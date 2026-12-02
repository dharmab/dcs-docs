"""Tests for mission_check.checks.drawings."""

from __future__ import annotations

from typing import Any

from mission_check.checks.drawings import DRAWING_LAYERS
from tests.builders import make_drawing_object, make_drawings_mission, make_mission

LAYERS_PATH = "mission.drawings.layers"


def test_all_drawing_layers_pass(run) -> None:
    code, out = run(make_drawings_mission(list(DRAWING_LAYERS)))
    assert code == 0, out


def test_drawing_layers_without_options_pass(run) -> None:
    mission = make_mission()
    mission["drawings"] = {}
    code, out = run(mission)
    assert code == 0, out


def test_empty_drawing_layers(run) -> None:
    _, out = run(make_drawings_mission([]))
    for name in DRAWING_LAYERS:
        assert f"{LAYERS_PATH}: missing layer '{name}'" in out


def test_missing_author_layer(run) -> None:
    _, out = run(make_drawings_mission(["Red", "Blue", "Neutral", "Common"]))
    assert f"{LAYERS_PATH}: missing layer 'Author'" in out
    assert "missing layer 'Red'" not in out


def test_drawing_layers_required_with_options(run) -> None:
    _, out = run(make_drawings_mission(None))
    assert f"{LAYERS_PATH}: required when drawings.options is present" in out


def test_unknown_drawing_layer(run) -> None:
    _, out = run(make_drawings_mission([*DRAWING_LAYERS, "Green"]))
    assert f"{LAYERS_PATH}[5]: layer name 'Green' must be one of" in out


def test_duplicate_drawing_layer(run) -> None:
    _, out = run(make_drawings_mission([*DRAWING_LAYERS, "Red"]))
    assert (
        f"{LAYERS_PATH}[5]: duplicate layer 'Red' (first seen at {LAYERS_PATH}[0])"
    ) in out


def run_drawing(run, obj: dict[str, Any]) -> tuple[int, str]:
    mission = make_drawings_mission(list(DRAWING_LAYERS))
    mission["drawings"]["layers"][0]["objects"] = [obj]
    return run(mission)


DRAWING_PATH = "mission.drawings.layers[0].objects[0]"


def test_valid_drawing_object_passes(run) -> None:
    code, out = run_drawing(run, make_drawing_object())
    assert code == 0, out


def test_drawing_object_missing_type_field(run) -> None:
    obj = make_drawing_object()
    del obj["radius"]
    _, out = run_drawing(run, obj)
    assert f"{DRAWING_PATH}: missing required field 'radius' for Polygon" in out


def test_polygon_needs_mode(run) -> None:
    obj = make_drawing_object()
    del obj["polygonMode"]
    _, out = run_drawing(run, obj)
    assert f"{DRAWING_PATH}: missing required field 'polygonMode' for Polygon" in out


def test_drawing_points_need_coordinates(run) -> None:
    obj = make_drawing_object(polygonMode="free", points=[{"x": 0}])
    _, out = run_drawing(run, obj)
    assert f"{DRAWING_PATH}.points[0]: missing required field 'y'" in out


def test_drawing_object_style(run) -> None:
    _, out = run_drawing(run, make_drawing_object(style="wavy"))
    assert f"{DRAWING_PATH}: 'style' 'wavy' must be one of" in out


def test_drawing_object_color(run) -> None:
    _, out = run_drawing(run, make_drawing_object(colorString="red"))
    assert f"{DRAWING_PATH}: 'colorString' 'red' must be an RGBA hex string" in out


def test_drawing_object_layer_name(run) -> None:
    _, out = run_drawing(run, make_drawing_object(layerName="Blue"))
    assert f"{DRAWING_PATH}: layerName 'Blue' does not match its layer 'Red'" in out


def test_drawing_unknown_role(run) -> None:
    mission = make_drawings_mission(list(DRAWING_LAYERS))
    mission["drawings"]["options"]["hiddenOnF10Map"]["Spectator"] = {}
    _, out = run(mission)
    assert "hiddenOnF10Map: unknown role 'Spectator'" in out
