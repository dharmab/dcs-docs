# livery-export

`livery-export` scans a DCS World install for aircraft liveries and writes one Markdown file per
aircraft, plus an index `README.md`, listing the available liveries.

## Usage

Run this tool with [`uv run`](../../README.md#running-the-tools), not `python`.

```bash
# Find the DCS install automatically and write to docs/liveries
uv run extract-liveries --output-dir ../../docs/liveries
# Read from a specific DCS install
uv run extract-liveries --dcs-root "D:/DCS World" --output-dir ../../docs/liveries
```

On Windows the install folder is read from the registry, then from common
install paths. Elsewhere, pass `--dcs-root`. `--output-dir` defaults to
`docs/liveries` relative to the current directory.

## Development

```bash
# Install the tool and the dev dependencies (ruff, ty)
uv sync --group dev
# Lint the code
uv run ruff check .
# Type check the code
uv run ty check
```
