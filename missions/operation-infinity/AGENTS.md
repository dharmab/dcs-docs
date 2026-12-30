# Operation Infinity - Agent Notes

Player-facing overview is in `README.md`. Tunables (difficulties, eras, SAM counts, support aircraft, durations) are in `OperationInfinity.config` in `src/l10n/DEFAULT/OperationInfinity.lua`. Read the code for numbers rather than trusting docs.

## Variants

`src` is the Krymsk daytime mission. `build_variants.py` builds every start and conditions combination in `variants.json` (see its docstring for how starts and conditions transform `src`), and `scripts/deploy_operation_infinity.py` installs them.

- Edit groups in `src/mission` for the Krymsk start. For a new start, add an entry to `starts` in `variants.json` and a matching scenario to `src/l10n/DEFAULT/Scenarios.lua`.
- Do not write `Krymsk` in scripts outside `Scenarios.lua`. Use `OperationInfinity.config.homeAirbase`.
- For rain or snow conditions, keep the cloud base as high as is plausible so aircraft can still see targets.
- After changing a start, conditions, or weather in `src/mission`, run `uv run python generate_atis.py` (needs Windows and `ffmpeg`). `make check-atis` fails if a recording is stale.
- SRS presets are installed once for the server, so every variant shares one comm plan. The Vaziani missions keep the carrier and recovery tanker channels.

Not yet checked in a server test: everything in the Vaziani and Batumi missions, including the parking spots of the templates, which are Krymsk's numbers, the light level of the dawn missions, and the visibility of targets in the rain and snow missions.

## Scripts

Load order is `Harness.scripts` in `tests/harness.lua`. When adding a script, also add it to the "Load Mission Scripts" trigger (`trigrules` and `trig.actions` in `src/mission`) and `src/l10n/DEFAULT/mapResource`. `tests/script_list_test.lua` fails if they disagree.

Style:

- `array[#array + 1] = value`, not `table.insert()`
- Name all magic numbers except -1, 0, and 1 as constants
- Use `Logging`, `Measure`, `IDs`, `Names`, `MissionFile`, `Tasks`, and `Spatial` for shared functionality
- Store quantities in meters, m/s, and radians. Convert other units with the `Measure` fields (`20000 * Measure.foot`) and round for display with `Measure.toFeet` and the other `to` functions

## Logging

The logs are the main forensic record of a server session, so log verbosely with `Logging`. `Logging.lua` documents the levels and the line format.

- Log every decision with the inputs behind it. A skip records its reason (`reason = "noTerrain"`), and a fallback records what it fell back to.
- Inside a batch, log each item at debug and a summary of outcomes at info.
- Log before an operation that can crash DCS or fail, such as `coalition.addGroup`, then log the failure at error. Wrap DCS calls that can raise errors in `pcall`.
- In loops that run on a timer, log state changes rather than state.
- Put values in fields, not in the event. Name fields in display units with the unit, such as `courseDegrees`. Write positions with `Logging.position`.
- Use `log.with({ group = name })` for a flow that acts on one group, so one query on `group` returns that group's history.
- Test log lines with `env.logHasEvent(event, text)` in `tests/dcs_mock.lua`, not with message text.

## Group and Unit Names

Build every group, unit, and static name with `Names`, not with string concatenation. `Names.lua` documents the format. Tests match names with literal patterns, not by calling `Names`.

A new ground unit type needs a role tag in `UnitTemplates.TypesByRole`. Otherwise, `generation_test.lua` fails.

A group's name is the `name` field of its generation log lines and the `group` field of its `Virtualization` log lines.

The carrier group, its escorts, and the support aircraft keep their Mission Editor names.

## Tests

`tests/` runs the scripts offline on Lua 5.1, like DCS: `make test-lua` from the repository root, or `uv run python tests/run.py [tests/file.lua]` from this directory. Set `GENERATION_SEEDS=N` to run seeds 1-N in `generation_test.lua`. The tests build missions into `build/variants`, so two test runs at the same time conflict.

Scripts run without `io`, `lfs`, `os`, `require`, `loadlib`, and `package`, as in DCS. Test code reads script globals through `_G`.

The mock has no AI, and units only move when a test moves them. When a script needs an API the mock lacks, add it to `dcs_mock.lua` with behavior checked against `docs/scripting/reference`.

The offline terrain model uses 1 km elevation data, so slopes are gentler than in DCS. Set `env.heightAt` to test steep ground. The model also has fewer roads than the 3D terrain, so road placement fails more often offline.

Not yet checked in a server test: how the slopes logged in `ground slope measured` and `ground slopes measured` compare with the offline slopes.

## Difficulties and Eras

Difficulty sets who shoots and whether very hard SAMs spawn, while era selects equipment in `UnitTemplates`. Keep them separate: do not make equipment depend on difficulty.

Register red ground groups through `Virtualization` so `Virtualization.config.redHoldsFire` applies on training difficulties.

When adding units or loadouts in `UnitTemplates.lua`:

- Add any ground unit type that does not fit every era to `FIRST_ERAS` in `tests/generation_test.lua`. Otherwise, the tests do not catch it in an earlier era.
- Add an entry to `UnitTemplates.GroundLiveries` or `UnitTemplates.FighterLiveries` if `docs/data/liveries.csv` has a matching `scheme`. Patriot liveries are in `src/mission`, and the NASAMS livery is in `build_variants.py`.
- Check that the aircraft's `Pylons` table in the DCS Lua Datamine lists each store for its station in `FighterPayloads` and `EraFighterPayloads`. Nothing in the tests checks this.
- Do not use `PT_76`: DCS does not include its textures.

Not yet checked in a server test: hold fire on red SAM sites and interceptors, the SA-5 site, `P14_SR` and `p-19 s-125 sr` as EWRs, the fighter payloads, the liveries, and the ground units of each era, including whether `Roland ADS` engages without a `Roland Radar`.

## Terrain Data

`TerrainData.lua` and `tests/mock_terrain.lua` are generated. Do not edit them. Regenerate with `uv run python generate_terrain_data.py` after a terrain re-export or a change to the mission area.

Place groups with `Terrain:findValidLayout`, which checks every unit's position, and convoys with `Terrain:findRoadLayout`.

## Player Slots

Dynamic spawn at the home airfield and, in missions with the carrier, on the Stennis. Both bases stock each type explicitly and link its template. See `docs/recipes/player-slots.md`.

Template groups have `lateActivation = true`. Players can still select a template group's slot, but its aircraft does not spawn. Template groups are named `SELECT DYNAMIC ABOVE - <aircraft>`, with ` Stennis` at the end for carrier templates. `generate_comms.py` finds the templates and their spawn base by these names.

`F-14BU` is a real type string (display name "F-14B(U)").

Not yet checked in a server test: `C-130J-30`, `C-101EB`, `C-101CC`, `MB-339A`, `L-39C`, and `L-39ZA`. The `C-130J-30` wsType is copied from stock ME-saved missions. The others' wsTypes are the first three numbers of the datamine `attribute` plus `WorldID`.

## Weapon Stock

Do not set `unlimitedMunitions` in `src/warehouses`. `Warehouses.lua` stocks the home airfield and the carrier at mission start so the era weapon restriction can remove later weapons.

When adding a player aircraft, add its weapons newer than the 1960s-1970s era to `Warehouses.WeaponsByFirstEra`. Otherwise, they stay available in every era. Nothing in the tests checks this.

Not yet checked in a server test: whether scripted stock reaches every player, including players who join late, whether every weapon, pylon, pod, and fuel tank is available without the restriction, and whether guns have ammunition.

## Comms Plan

Follow `docs/recipes/comm-plan.md`. On the primary radio, every channel means the same thing in every aircraft except ch4-7 (home block, by spawn base) and ch8-9 (tankers, by boom or probe). The list has 18 channels so the F-4E fits.

`comms.json` is the source of the comm plan. Change comms data there, not in the Mission Editor or the generated files. A new aircraft type needs an entry in its `aircraft`.

After changing `comms.json`:

1. Run `uv run python generate_comms.py` to update the mission, preset cards, and SRS presets. `make check-comms` fails if any of them is stale.
2. Run `uv run python render_kneeboard.py` to re-render the kneeboard pages. Nothing checks that pages are current. Rendering on a different OS than last time rewrites every page.

Scripts read comms values from the mission file at runtime. The briefing and the welcome message have no comms values. They point to the kneeboard.

Not yet checked in a server test: whether players hear the ATIS, including players who join late, and whether its wind matches the wind at each airfield.

## Factions

Ground units, air defenses, and interceptors follow the era chosen in the F10 menu, not the faction lists in `docs/factions`. The tests read the ISAF lists to check that Erusean groups use no ISAF types.

## Gotchas

- The S-3B recovery tanker (`Arco 2`) shares the Arco callsign because DCS has only three tanker callsigns. It is not in `supportAircraft`. `CarrierOps` re-tasks it beside each into-wind leg.
- The `supportAircraft` groups air-start over the home airfield when activated. From parking stands 01-04 they never spawned (server test, 2026-11-22).
- Carrier radio, TACAN, ICLS, and Link 4 are set on waypoint 1 and must be re-applied after every route change.

## Not Implemented

Do not assume these exist: enemy helicopters, virtualized air assets, EPLRS membership for late joiners.
