import shutil
import subprocess
import sys
from pathlib import Path

import pytest

from lua_format import apply_edits, split_by_size

TOOL = Path(__file__).parents[1] / "lua_format.py"


def edit(start: tuple[int, int], end: tuple[int, int], new_text: str) -> dict:
    return {
        "range": {
            "start": {"line": start[0], "character": start[1]},
            "end": {"line": end[0], "character": end[1]},
        },
        "newText": new_text,
    }


def test_apply_edits_in_any_order() -> None:
    text = "local x =   1\nprint( x )\n"
    edits = [edit((0, 9), (0, 12), " "), edit((1, 6), (1, 7), "")]
    assert apply_edits(text, edits) == "local x = 1\nprint(x )\n"


def test_apply_edits_counts_utf16_units() -> None:
    # The emoji is two UTF-16 code units
    text = 'local s = "\U0001f600"  -- x\n'
    assert apply_edits(text, [edit((0, 14), (0, 16), " ")]) == (
        'local s = "\U0001f600" -- x\n'
    )


def test_apply_edits_replaces_whole_document() -> None:
    assert apply_edits("a\nb\n", [edit((0, 0), (2, 0), "c\n")]) == "c\n"


def test_split_by_size_balances_batches(tmp_path: Path) -> None:
    sizes = {"a": 100, "b": 60, "c": 50, "d": 10}
    for name, size in sizes.items():
        (tmp_path / name).write_text("x" * size)
    paths = [tmp_path / name for name in sizes]

    batches = split_by_size(paths, 2)

    assert [[p.name for p in batch] for batch in batches] == [["a", "d"], ["b", "c"]]
    assert len(split_by_size(paths[:1], 4)) == 1


needs_server = pytest.mark.skipif(
    shutil.which("lua-language-server") is None,
    reason="lua-language-server is not installed",
)


@needs_server
def test_check_and_format(tmp_path: Path) -> None:
    (tmp_path / ".editorconfig").write_text(
        "root = true\n\n[*.lua]\nindent_style = space\nindent_size = 4\n"
        "quote_style = double\n"
    )
    lua = tmp_path / "a.lua"
    lua.write_text("if x then\n  print( 'a' )\nend\n")
    command = [sys.executable, str(TOOL), "--root", str(tmp_path), str(lua)]

    check = subprocess.run([*command, "--check"], capture_output=True, text=True)
    assert check.returncode == 1
    assert "-  print( 'a' )" in check.stdout

    subprocess.run(command, check=True)
    assert lua.read_text() == 'if x then\n    print("a")\nend\n'

    recheck = subprocess.run([*command, "--check"], capture_output=True, text=True)
    assert recheck.returncode == 0
