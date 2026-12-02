"""Drawing layers and objects."""

from __future__ import annotations

import re

from ..diagnostics import DiagnosticCollector
from ..lua import LuaKey, LuaValue
from ..schema import Kind, OneOf, Spec, check_fields, check_table
from ..walk import index_map, iter_items
from .mission import POINTS

# ---------------------------------------------------------------------------
# Drawing layers
# ---------------------------------------------------------------------------

DRAWING_LAYERS = ("Red", "Blue", "Neutral", "Common", "Author")


def check_drawing_layers(
    mission: dict[LuaKey, LuaValue], diag: DiagnosticCollector
) -> None:
    """With drawings.options present, the Mission Editor needs all five layers.

    It sorts its built-in layers by their index in drawings.layers, so a missing
    layer fails the sort, and a layer with an unknown name is looked up as nil.
    """
    drawings = mission.get("drawings")
    if not isinstance(drawings, dict) or "options" not in drawings:
        return
    layers = drawings.get("layers")
    path = "mission.drawings.layers"
    if not isinstance(layers, (dict, list)):
        diag.fail(path, "required when drawings.options is present")
        return

    seen: dict[str, str] = {}
    for li, layer in iter_items(layers):
        lpath = f"{path}[{li}]"
        name = layer.get("name") if isinstance(layer, dict) else None
        if not isinstance(name, str) or name not in DRAWING_LAYERS:
            diag.fail(
                lpath,
                f"layer name {name!r} must be one of {', '.join(DRAWING_LAYERS)}",
            )
        elif name in seen:
            diag.fail(lpath, f"duplicate layer '{name}' (first seen at {seen[name]})")
        else:
            seen[name] = lpath

    for name in DRAWING_LAYERS:
        if name not in seen:
            diag.fail(path, f"missing layer '{name}'")


# ---------------------------------------------------------------------------
# Drawing options and objects
# ---------------------------------------------------------------------------

DRAWING_ROLES = {
    "Observer",
    "Instructor",
    "ForwardObserver",
    "ArtilleryCommander",
    "Spectrator",
    "Pilot",
}
DRAWING_ROLE_SIDES = {"Neutral", "Blue", "Red"}

PRIMITIVE_TYPES = frozenset({"Line", "Polygon", "TextBox", "Icon"})
LINE_MODES = frozenset({"segments", "segment", "free"})
POLYGON_MODES = frozenset({"circle", "oval", "rect", "free", "arrow"})
LINE_STYLES = frozenset(
    {
        "solid",
        "solid2",
        "dash",
        "dot",
        "dot2",
        "dotdash",
        "cross",
        "square",
        "triangle",
        "strongpoint",
        "wirefence",
        "boundry1",
        "boundry2",
        "boundry3",
        "boundry4",
        "boundry5",
    }
)

DRAWING_OBJECT_SPEC: dict[LuaKey, Spec] = {
    "primitiveType": OneOf("string", PRIMITIVE_TYPES),
    "name": "string",
    "colorString": "string",
    "fillColorString": "string",
    "mapX": "number",
    "mapY": "number",
    "visible": "boolean",
    "layerName": "string",
    "hiddenOnPlanner": "boolean",
    "lineMode": OneOf("string", LINE_MODES),
    "polygonMode": OneOf("string", POLYGON_MODES),
    "style": OneOf("string", LINE_STYLES),
    "closed": "boolean",
    "thickness": "number",
    "points": POINTS,
    "radius": "number",
    "r1": "number",
    "r2": "number",
    "width": "number",
    "height": "number",
    "angle": "number",
    "length": "number",
    "text": "string",
    "font": "string",
    "fontSize": "number",
    "borderThickness": "number",
    "file": "string",
    "scale": "number",
}
DRAWING_OBJECT_REQUIRED = (
    "primitiveType",
    "name",
    "colorString",
    "mapX",
    "mapY",
    "visible",
    "layerName",
)
# Fields required by primitiveType, or by (primitiveType, polygonMode)
DRAWING_TYPE_FIELDS: dict[str | tuple[str, str], tuple[str, ...]] = {
    "Line": ("lineMode", "style", "closed", "thickness", "points"),
    ("Polygon", "circle"): ("style", "thickness", "radius", "fillColorString"),
    ("Polygon", "oval"): (
        "style",
        "thickness",
        "r1",
        "r2",
        "angle",
        "fillColorString",
    ),
    ("Polygon", "rect"): (
        "style",
        "thickness",
        "width",
        "height",
        "angle",
        "fillColorString",
    ),
    ("Polygon", "free"): ("style", "thickness", "points", "fillColorString"),
    ("Polygon", "arrow"): (
        "style",
        "thickness",
        "points",
        "angle",
        "length",
        "fillColorString",
    ),
    "TextBox": (
        "text",
        "font",
        "fontSize",
        "borderThickness",
        "angle",
        "fillColorString",
    ),
    "Icon": ("file", "scale", "angle"),
}
COLOR_STRING_RE = re.compile(r"^0x[0-9a-fA-F]{8}$")


def _check_drawing_object(
    path: str,
    obj: dict[LuaKey, LuaValue],
    layer_name: object,
    diag: DiagnosticCollector,
) -> None:
    check_fields(path, obj, DRAWING_OBJECT_SPEC, diag, required=DRAWING_OBJECT_REQUIRED)
    primitive = obj.get("primitiveType")
    type_key = primitive if isinstance(primitive, str) else None
    if primitive == "Polygon":
        if "polygonMode" not in obj:
            diag.fail(path, "missing required field 'polygonMode' for Polygon")
        mode = obj.get("polygonMode")
        type_key = ("Polygon", mode) if isinstance(mode, str) else None
    type_fields = DRAWING_TYPE_FIELDS.get(type_key, ()) if type_key else ()
    for field in type_fields:
        if field not in obj:
            diag.fail(path, f"missing required field '{field}' for {primitive}")

    for field in ("colorString", "fillColorString"):
        color = obj.get(field)
        if isinstance(color, str) and not COLOR_STRING_RE.match(color):
            diag.fail(path, f"'{field}' {color!r} must be an RGBA hex string")

    object_layer = obj.get("layerName")
    if object_layer is not None and object_layer != layer_name:
        diag.fail(
            path,
            f"layerName {object_layer!r} does not match its layer {layer_name!r}",
        )


def check_drawings(mission: dict[LuaKey, LuaValue], diag: DiagnosticCollector) -> None:
    """Check drawing options and objects. Drawings are ignored without options."""
    drawings = mission.get("drawings")
    if not isinstance(drawings, dict) or "options" not in drawings:
        return
    options = drawings["options"]
    opath = "mission.drawings.options"
    if not check_table(opath, options, diag):
        return
    hidden = index_map(options).get("hiddenOnF10Map")
    hpath = f"{opath}.hiddenOnF10Map"
    if hidden is not None and check_table(hpath, hidden, diag):
        for role, sides in index_map(hidden).items():
            rpath = f"{hpath}.{role}"
            if role not in DRAWING_ROLES:
                diag.fail(hpath, f"unknown role '{role}'")
            elif check_table(rpath, sides, diag):
                spec: dict[LuaKey, Kind] = dict.fromkeys(DRAWING_ROLE_SIDES, "boolean")
                check_fields(rpath, index_map(sides), spec, diag)

    for li, layer in iter_items(drawings.get("layers")):
        if not isinstance(layer, dict):
            continue
        lpath = f"mission.drawings.layers[{li}]"
        check_fields(
            lpath,
            layer,
            {"visible": "boolean", "name": "string", "objects": "table"},
            diag,
        )
        for oi, obj in iter_items(layer.get("objects")):
            obj_path = f"{lpath}.objects[{oi}]"
            if check_table(obj_path, obj, diag):
                _check_drawing_object(obj_path, index_map(obj), layer.get("name"), diag)
