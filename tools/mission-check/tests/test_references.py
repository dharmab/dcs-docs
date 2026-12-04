"""Tests for mission_check.checks.references."""

from __future__ import annotations

from pathlib import Path

import pytest

from mission_check.cli import run_checks
from tests.builders import make_dictionary, make_mission, write_lua, write_mission_dir


def test_missing_dictionary_key(run) -> None:
    mission = make_mission()
    mission["sortie"] = "DictKey_sortie_7"
    mission["maxDictId"] = 7
    _, out = run(mission)
    assert "mission: 'DictKey_sortie_7' is not in l10n/DEFAULT/dictionary" in out


def test_missing_resource_key_in_trigger_string(run) -> None:
    mission = make_mission()
    mission["trig"]["actions"] = [
        'a_do_script_file(getValueResourceByKey("ResKey_Missing"));'
    ]
    _, out = run(mission)
    assert "mission: 'ResKey_Missing' is not in l10n/DEFAULT/mapResource" in out


def test_resource_file_missing(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    mission_dir = write_mission_dir(tmp_path)
    (mission_dir / "l10n" / "DEFAULT" / "Script.lua").unlink()
    assert run_checks(mission_dir, strict=True) == 1
    out = capsys.readouterr().out
    assert "mapResource.ResKey_Script: file 'Script.lua' is missing" in out


def test_dictionary_id_above_max_dict_id(
    tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    mission_dir = write_mission_dir(tmp_path)
    dictionary = make_dictionary()
    dictionary["DictKey_ActionText_12"] = "Hello"
    write_lua(mission_dir / "l10n" / "DEFAULT" / "dictionary", "dictionary", dictionary)
    assert run_checks(mission_dir, strict=True) == 1
    out = capsys.readouterr().out
    assert "dictionary.DictKey_ActionText_12: ID 12 is greater than maxDictId 0" in out
