"""Dictionary and resource references."""

from __future__ import annotations

import re
from collections.abc import Generator
from pathlib import Path

from ..diagnostics import DiagnosticCollector
from ..lua import LuaKey, LuaValue

DICT_KEY_RE = re.compile(r"DictKey_\w+")
RES_KEY_RE = re.compile(r"ResKey_\w+")
DICT_ID_RE = re.compile(r"^DictKey_.*_(\d+)$")


def _iter_strings(obj: object) -> Generator[str]:
    if isinstance(obj, str):
        yield obj
    elif isinstance(obj, dict):
        for value in obj.values():
            yield from _iter_strings(value)
    elif isinstance(obj, list):
        for value in obj:
            yield from _iter_strings(value)


def check_references(
    mission_dir: Path,
    mission: dict[LuaKey, LuaValue],
    dictionary: object,
    map_resource: object,
    diag: DiagnosticCollector,
) -> None:
    """Check dictionary and resource references.

    The game shows a missing dictionary key as the key and skips a missing
    resource, and shipped missions have both, so these are warnings.
    """
    diag = diag.lenient()
    dict_keys = set(dictionary) if isinstance(dictionary, dict) else set()
    res_keys = set(map_resource) if isinstance(map_resource, dict) else set()

    used_dict_keys: set[str] = set()
    used_res_keys: set[str] = set()
    for text in _iter_strings(mission):
        used_dict_keys.update(DICT_KEY_RE.findall(text))
        used_res_keys.update(RES_KEY_RE.findall(text))

    for key in sorted(used_dict_keys - dict_keys):
        diag.fail("mission", f"'{key}' is not in l10n/DEFAULT/dictionary")
    for key in sorted(used_res_keys - res_keys):
        diag.fail("mission", f"'{key}' is not in l10n/DEFAULT/mapResource")

    if isinstance(map_resource, dict):
        l10n = mission_dir / "l10n" / "DEFAULT"
        for key, filename in sorted(map_resource.items(), key=lambda kv: str(kv[0])):
            if not isinstance(filename, str) or not (l10n / filename).is_file():
                diag.fail(
                    f"mapResource.{key}",
                    f"file '{filename}' is missing from l10n/DEFAULT",
                )

    max_dict_id = mission.get("maxDictId")
    if isinstance(max_dict_id, int):
        for key in sorted(dict_keys, key=str):
            match = DICT_ID_RE.match(str(key))
            if match and int(match.group(1)) > max_dict_id:
                diag.fail(
                    f"dictionary.{key}",
                    f"ID {match.group(1)} is greater than maxDictId {max_dict_id}",
                )
