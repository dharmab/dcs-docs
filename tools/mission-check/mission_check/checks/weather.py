"""Weather."""

from __future__ import annotations

from ..diagnostics import DiagnosticCollector
from ..lua import LuaKey, LuaValue
from ..schema import Spec, Table, check_fields

WIND_LAYER = Table({"speed": "number", "dir": "number"}, required=("speed", "dir"))
CYCLONE_FIELDS = (
    "centerX",
    "centerZ",
    "pressure_excess",
    "pressure_spread",
    "ellipticity",
    "rotation",
)

WEATHER_SPEC: dict[LuaKey, Spec] = {
    "atmosphere_type": "number",
    "type_weather": "number",
    "name": "string",
    "modifiedTime": "boolean",
    "wind": Table({"atGround": WIND_LAYER, "at2000": WIND_LAYER, "at8000": WIND_LAYER}),
    "clouds": Table(
        {
            "preset": "string",
            "base": "number",
            "thickness": "number",
            "density": "number",
            "iprecptns": "number",
        }
    ),
    "fog": Table({"thickness": "number", "visibility": "number"}),
    "visibility": Table({"distance": "number"}),
    "season": Table({"temperature": "number"}),
    "groundTurbulence": "number",
    "halo": Table({"preset": "string"}),
    "enable_fog": "boolean",
    "enable_dust": "boolean",
    "dust_density": "number",
    "qnh": "number",
    "cyclones": Table(dict.fromkeys(CYCLONE_FIELDS, "number"), many=True),
}


def check_weather(mission: dict[LuaKey, LuaValue], diag: DiagnosticCollector) -> None:
    weather = mission.get("weather")
    if isinstance(weather, dict):
        check_fields("mission.weather", weather, WEATHER_SPEC, diag)
