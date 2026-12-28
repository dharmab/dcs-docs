# livery-export

`livery-export` reads the liveries in a DCS World install. It has two commands:

- `extract-liveries` lists the livery names of each unit in [liveries](../../liveries/README.md).
- `livery-appearance` describes how each ground, air, and sea livery looks in [docs/data/liveries.csv](../../docs/data/liveries.md).

Run them with [`uv run`](../../README.md#running-the-tools), not `python`.

## Livery Lists

`extract-liveries` writes one Markdown file per livery folder and an index `README.md`.

```bash
# Find the DCS install automatically and write to liveries
uv run extract-liveries --output-dir ../../liveries
# Read from a specific DCS install
uv run extract-liveries --dcs-root "D:/DCS World" --output-dir ../../liveries
```

On Windows the install folder is read from the registry, then from common
install paths. Elsewhere, pass `--dcs-root`. `--output-dir` defaults to
`docs/liveries` relative to the current directory.

## Livery Appearance

Run these steps after a DCS patch:

1. Rebuild the dataset. This reads about 1,000 archives and takes about 1.5 minutes:

   ```bash
   uv run livery-appearance update
   ```

   It prints the liveries that were added, removed, or changed. If it prints `To review: 0`, skip to step 4.

2. Compare each `scheme` in `build/review/pending.csv` with the pictures in `build/review/sheet-*.png`, and correct the ones that are wrong. The rows are in the same order as the pictures. `old_scheme` is the reviewed scheme from before the livery's textures changed.

3. Save the schemes and update the dataset:

   ```bash
   uv run livery-appearance accept
   ```

4. Commit `docs/data/liveries.csv`, `docs/data/liveries.md`, and `reviews.csv`.

`accept` marks every livery in `pending.csv` as reviewed. Until then, the dataset uses the tool's guess and marks it `Scheme not reviewed.` in `notes`.

### Reviews

The guess is often wrong, so [`reviews.csv`](reviews.csv) keeps the reviewed scheme of each livery with a fingerprint of its textures. A livery needs another review only when its textures change. To change a reviewed scheme, edit it in `reviews.csv` and run `update`. The [schemes](../../docs/data/liveries.md#schemes) are listed with the dataset.

### New Units

The tool matches livery folders to unit types with [dcs-lua-datamine](https://github.com/Quaggles/dcs-lua-datamine), which it downloads on each run. It warns you if the datamine is for another DCS version, because units from the new patch can be missing until the datamine is updated.

The log lists the folders that match no unit. These are normally cockpits and static objects. If a vehicle is in the list, add its folder to `_EXTRA_FOLDERS` in `livery_appearance/units.py`.

### Install Contents

The dataset covers only the modules in the install. If a module is not installed, its liveries are reported as removed, so check that list before you commit.

## Development

```bash
# Install the tool and the dev dependencies (ruff, ty)
uv sync --group dev
# Lint the code
uv run ruff check .
# Type check the code
uv run ty check
# Run the tests
uv run pytest
```
