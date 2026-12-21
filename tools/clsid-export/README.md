# CLSID Export Tool

`clsid-export` generates a lookup table between DCS weapon display names and the CLSIDs (class IDs) that mission files use. The table can be searched in either direction.

## Usage

Run this tool with [`uv run`](../../README.md#running-the-tools), not `python`.

```bash
# Regenerate docs/data/clsid-lookup.json from the latest datamine
uv run generate-clsid-lookup
```

The script clones the latest [dcs-lua-datamine](https://github.com/Quaggles/dcs-lua-datamine) repository into a temporary directory, parses all launcher definitions, and outputs `docs/data/clsid-lookup.json`.

## Output Format

```json
{
  "version": "1.0.0",
  "dcs_version": "2.9.23.18431",
  "generated": "2026-01-09T12:00:00Z",
  "by_clsid": {
    "{BRU-32 GBU-24}": {
      "displayName": "GBU-24",
      "category": 1,
      "origin": "F-14B AI by Heatblur Simulations"
    }
  },
  "by_display_name": {
    "GBU-24": ["{BRU-32 GBU-24}"]
  }
}
```

The `by_display_name` index maps to arrays because multiple CLSIDs can share the same display name (different aircraft modules may define the same weapon differently).

## jq Examples

### Find CLSIDs for a Weapon by Display Name

```bash
jq '.by_display_name["GBU-24"]' docs/data/clsid-lookup.json
```

### Find Display Name for a CLSID

```bash
jq '.by_clsid["{BRU-32 GBU-24}"].displayName' docs/data/clsid-lookup.json
```

### List All Weapons Containing "Maverick" (Case-Insensitive)

```bash
jq '.by_display_name | keys | map(select(test("Maverick"; "i")))' docs/data/clsid-lookup.json
```

### Get All CLSIDs for Bombs (Category 1)

```bash
jq '[.by_clsid | to_entries[] | select(.value.category == 1) | .key]' docs/data/clsid-lookup.json
```

### Find All Weapons from a Specific Module

```bash
jq '[.by_clsid | to_entries[] | select(.value.origin | test("Heatblur")) | {clsid: .key, name: .value.displayName}]' docs/data/clsid-lookup.json
```

### Count Weapons by Category

```bash
jq '[.by_clsid | to_entries[] | .value.category] | group_by(.) | map({category: .[0], count: length})' docs/data/clsid-lookup.json
```

## Development

Install dependencies, then run the linter and type checker:

```bash
# Install the tool and the dev dependencies (ruff, ty)
uv sync --group dev
# Lint the code
uv run ruff check .
# Type check the code
uv run ty check
```
