# mission-check

Validates a DCS MIZ file or unpacked MIZ directory. Validation includes:

- The `mission`, `warehouses`, `dictionary`, and `mapResource` files exist and
  parse as [Lua](https://www.lua.org/about.html), and `options` parses when present
- `mission.theatre` matches the `theatre` file when present
- The `mission` table has every required key, and each documented field has the
  documented type and allowed values. This covers `date`, `coalition`,
  `drawings`, `failures`, `forcedOptions`, `groundControl`, `map`,
  `pictureFileName*`, `requiredModules`, `weather`, `triggers`, and the
  `options` file
- Warehouse entries for airfields, ships, and FARPs are valid. Suppliers name
  existing entries, and `warehouses.warehouses` is keyed by ship or static units
- Groups and units have the required fields, and valid `skill` and `alt_type`
  values. Static units have no `skill`.
- Routes have waypoint coordinates and at least one locked ETA. Waypoint tasks
  are `ComboTask`s, and task entries are numbered by position. Static routes
  have one point, and a linked static names an existing unit
- Trigger zones have unique IDs, and polygon zones have at least three vertices
- Trigger rules and goals use known predicates with all their fields. Unit,
  group, zone, and AI task references exist
- `trig` and `result` have one compiled entry per trigger and per goal
- Each trigger is checked in `trig.func`, `trig.funcStartup`, or
  `trig.events` as the Mission Editor saves it, with the standard check source.
  A `triggerOnce` trigger's actions end by clearing its own check
- Dynamic spawn templates are valid
- Group and unit IDs are unique
- Airfield references are consistent
- Each country is assigned to the coalition it is placed under, and to only one
  coalition
- Units starting from airfield parking have `parking` (a string or integer) and
  a string `parking_id`
- TACAN beacons have a valid channel and mode, a `system` that matches the
  mode, and a frequency that matches the channel
- When `drawings.options` is present, `drawings.layers` has exactly the `Red`,
  `Blue`, `Neutral`, `Common`, and `Author` layers
- Every `DictKey_*` and `ResKey_*` in the mission exists in `dictionary` and
  `mapResource`, every `mapResource` file exists, and no dictionary ID is
  greater than `maxDictId`

## Errors and warnings

The checker accepts any mission that works in the game. A problem that a working
mission can still have is a warning, not an error. Every mission shipped with
DCS passes without errors. Warnings cover:

- Fields that older Mission Editor versions did not write, such as newer trigger
  action fields, unit `skill`, zone `type`, failure `id`, and `neutrals`
  ground control slots
- Numbers where the Mission Editor now writes strings, such as `livery_id`,
  `onboard_num`, and `formation_template`
- References the game ignores or works around: missing dictionary keys and
  resources, trigger references to deleted units, warehouses of deleted units,
  and airfield parking without `parking` or `parking_id`
- Mistakes that break one feature but not the mission: TACAN frequencies that
  do not match the channel, invalid dynamic spawn templates, stale compiled
  goals, duplicate unit names, and countries outside their coalition

With `--strict`, warnings are errors. Use it for missions you write.
`make check` checks the missions in this repository with `--strict`.

## Usage

You must use [uv](https://docs.astral.sh/uv/) to run this tool. Trying to run it
with just `python check_mission.py` will not work.

```bash
# Check an extracted mission directory
uv run check-mission check ../../missions/operation-infinity/src
# Check a packed .miz file
uv run check-mission check ~/Saved\ Games/DCS/Missions/example.miz
# Fail on warnings too
uv run check-mission check --strict ../../missions/operation-infinity/src
```

The tool exits with status 0 when the mission passes, 1 when a check fails, and
2 when the path is missing or is not a directory or `.miz` file. Warnings do
not fail the check unless you pass `--strict`.

## Development

```bash
# Install the tool and the dev dependencies (ruff, ty, pytest)
uv sync --group dev
# Run the tests
uv run pytest
# Lint the code
uv run ruff check .
# Type check the code
uv run ty check
```
