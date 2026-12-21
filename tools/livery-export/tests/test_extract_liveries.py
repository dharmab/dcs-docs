"""Tests for extract_liveries."""

import re
from pathlib import Path

import extract_liveries as el


def test_index_links_only_to_written_pages(tmp_path: Path) -> None:
    entries = {
        "A-10C": el.LiveryEntry(
            name="A-10C",
            liveries=[el.Livery("usaf", "USAF", tmp_path / "usaf")],
        ),
        "Mirage-F1B": el.LiveryEntry(name="Mirage-F1B"),
    }

    el.write_output(entries, tmp_path)

    index = (tmp_path / "README.md").read_text()
    links = re.findall(r"\]\(([^)]+)\)", index)
    assert links == ["a-10c.md"]
    for link in links:
        assert (tmp_path / link).exists()
    assert "| Mirage-F1B | 0 |" in index
