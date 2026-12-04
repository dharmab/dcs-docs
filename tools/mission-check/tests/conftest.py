"""Shared fixtures."""

from __future__ import annotations

from pathlib import Path
from typing import Any

import pytest

from mission_check.cli import run_checks
from tests.builders import write_mission_dir


@pytest.fixture
def run(tmp_path: Path, capsys: pytest.CaptureFixture[str]):
    """Write a mission directory, run all checks, and return (exit code, output).

    Checks run in strict mode unless strict=False.
    """

    def _run(
        mission: dict[str, Any] | None = None,
        warehouses: dict[str, Any] | None = None,
        theatre: str = "Caucasus",
        strict: bool = True,
    ) -> tuple[int, str]:
        mission_dir = write_mission_dir(tmp_path, mission, warehouses, theatre)
        code = run_checks(mission_dir, strict)
        return code, capsys.readouterr().out

    return _run
