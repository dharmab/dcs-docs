# Operation Infinity - Agent Notes

Player-facing overview is in `README.md`. Tunables (regions, SAM counts, support aircraft, durations) live in `OperationInfinity.config` in `src/l10n/DEFAULT/OperationInfinity.lua`; read the code for numbers rather than trusting docs.

## Scripts

Load order (dependencies):

1. `Logging.lua`
2. `Units.lua`
3. `Spatial.lua`
4. `BatchScheduler.lua`
5. `TerrainData.lua`
6. `Terrain.lua`
7. `UnitTemplates.lua`
8. `Formations.lua`
9. `Virtualization.lua`
10. `IADS.lua`
11. `AirIntercept.lua`
12. `BattlefieldGeneration.lua`
13. `CarrierOps.lua`
14. `OperationInfinity.lua`

When adding a script, update all four places: `Harness.scripts` in `tests/harness.lua`, the "Load Mission Scripts" trigger (`trigrules` and `trig.actions` in `src/mission`), and `src/l10n/DEFAULT/mapResource`. `tests/script_list_test.lua` fails if they disagree.

Style:

- `array[#array + 1] = value`, not `table.insert()`
- Name all magic numbers except -1, 0, and 1 as constants
- Verbose logging is intentional; DCS has little observability. IADS state changes log with an `[IADS]` prefix.
- Use `Logging`, `Units`, and `Spatial` for shared functionality

## Tests

`tests/` runs the scripts offline under LuaJIT (Lua 5.1, like DCS): `make test`, or `luajit tests/run.lua tests/*_test.lua` from this directory. `harness.load()` gives each test a fresh `dcs_mock.lua` environment with the mission file's groups and all 14 scripts loaded; `env.advance(seconds)` runs scheduled functions. `generation_test.lua` runs seeds 1-3 for every region, playtime, and difficulty; set `GENERATION_SEEDS=N` to run seeds 1-N (about 0.6 s per seed).

Scripts run in their own global table without `io`, `lfs`, `os`, `require`, `loadlib`, and `package`, as in DCS. Test code keeps the full standard library and reads script globals through `_G`.

The mock has no AI. Units only move when a test moves them. Enum values come from `docs/scripting/reference`. The generation tests fail if a script calls an API the mock lacks; add it to `dcs_mock.lua` with behavior checked against the docs.

`tests/terrain_model.lua` answers `land.getSurfaceType`, `land.getClosestPointOnRoads`, and `coord.LOtoLL`/`LLtoLO`/`LLtoMGRS` from the terrain export. Surface types come from the 100 m land cover; ROAD is within 5 m of a road line. Height is flat because the export has no elevation. The roads are the Mission Editor map overlay, which has fewer roads than the 3D terrain, so road placement fails more often offline than in DCS. Only the `roads` network exists.

## Terrain Data

`TerrainData.lua` is generated; do not edit it. It is a 200 m mask of forest, water, and off-mesh ground built from `docs/data/terrains/Caucasus/landcover.tif`. Regenerate with `uv run python generate_terrain_data.py` after a terrain re-export or a change to the mission area. The generator also writes `tests/mock_terrain.lua`, the test mock's terrain, which the mission does not load.

`Terrain:isValidTerrainForUnits` checks the mask first, then surface type, slope, roughness, and road distance, then scenery (buildings, bridges, pylons) within `sceneryClearance`. The land cover `town` class is too loose to reject on, so buildings are only checked at runtime. That check covers only one point, so groups are placed with `Terrain:findValidLayout`, which builds the units at each candidate center and also checks every unit's position against the mask and surface type (`isValidUnitPosition`). Convoys use `Terrain:findRoadLayout` instead: snapped onto a road, laid out as a column along it, and exempt from the scenery check. The generation tests fail if any spawned ground unit is on blocked ground. Airfield positions are read from the airbases at init and support tracks are offsets from Krymsk.

## Player Slots

Dynamic spawn at Krymsk (airdromeId 15) and on the Stennis (ship warehouse keyed by unitId 20, carrier types only). Templates only apply when the warehouse stock entry links them with `linkDynTempl`, so both bases stock each type explicitly (`unlimitedAircrafts = false`, per-type `unlimited = true`). Krymsk templates are groups 1-14, 29, 31-33, and 36-39; Stennis templates are 25-28.

`F-14BU` is a real type string (Quaggles' datamine, `F-14BU.lua`, display name "F-14B(U)").

## Comms Plan

Follow `docs/recipes/comm-plan.md`. Mission-specific rules:

- Primary radio: every channel means the same thing in every aircraft except ch3-6 (home block, by spawn base) and ch7-8 (tankers, by boom or probe). 18 channels so the F-4E fits.
- V/UHF aux radios: ch1 Magic, ch2 Strike, ch3-20 = primary ch3-20. Radios start on ch1, so radio 1 starts on Strike and radio 2 on GCI with no input from the pilot.
- One Magic preset per radio: UHF on any radio that tunes UHF. VHF (F-16 COMM2) or FM (A-10C ARC-186) only on radios that cannot.
- A-10 ARC-210 preset names go in `channelsNames` beside `channels`; it is the only radio with editable names.
- Flaming Cliffs aircraft get no mission presets. Their SRS radios get channel preset files in `srs-presets/`; `srs-presets/README.md` covers server setup and how SRS matches files to radios.
- The in-game AWACS has `communication = false` (datalink only). Voice GCI is SkyEye.

`comms.json` is the source of the comm plan. It contains the named frequencies, channel lists, each player aircraft type's radios, the tankers, the carrier systems, and the Flaming Cliffs SRS radios. Change comms data there, not in the Mission Editor or the generated files. A new aircraft type needs an entry in its `aircraft`.

`uv run python generate_comms.py` writes:

- `src/mission`: template radio presets, tanker group frequency and TACAN, and the Stennis radio, TACAN, ICLS, and Link 4. Only those values change; the rest of the file is kept byte for byte (`mission_check.lua_edit`).
- `dictionary`: the comms card at the end of the briefing (`DictKey_descriptionText_1`), from the heading `=== COMMUNICATIONS PLAN ===` to the end.
- `comms/*.md`: per-aircraft preset cards.
- `srs-presets/*.txt`.

`make check-comms` fails if any of them is stale.

Scripts read comms values from the mission file at runtime (`Units:getMissionGroup`, `Units:getWaypointActions`). `CarrierOps` re-issues the Stennis and Arco 2 waypoint-1 actions after route changes. `getSupportAssetText` builds tanker and carrier lines from the mission groups, and copies the SkyEye voice line from the briefing card. `tests/comms_plan_test.lua` checks the support asset text against the mission file.

Each preset card is also a kneeboard page, `src/KNEEBOARD/<unit type>/IMAGES/<NN>-<card>.png`, rendered by `uv run python render_kneeboard.py` after regenerating the cards. DCS orders pages by file name, so `NN` is 01 for shore and single-base cards and 02 for carrier cards. The unit type is read from `comms.json`. Nothing checks that pages are current, so re-render whenever a card changes. The script only rewrites pages whose pixels change. Text renders slightly differently on each OS, so rendering on a different OS than last time rewrites every page. Page size and format follow `docs/recipes/kneeboard.md`.

## Factions

- ISAF: `docs/factions/isaf-2004.md` or `isaf-2005.md`
- Erusea: `docs/factions/erusea-2004.md` for Easy/Normal, `erusea-2005.md` for Hard

## Gotchas

- Interceptors read their spawn point from the airbase at runtime. A route point off the airdrome makes DCS air-start the group.
- Interceptor removal can fire DEAD, CRASH, UNIT_LOST, and LAND for one aircraft; removals are de-duplicated by unit name.
- The S-3B recovery tanker (`Arco 2`) shares the Arco callsign because DCS has only three tanker callsigns. It is not in `supportAircraft`; it starts at mission load with its tasks on waypoint 1, `CarrierOps` re-tasks it to an Anchored track beside each into-wind leg (offset toward Anapa, turning toward shore, re-activating its TACAN), and `getSupportAssetText` lists it on its own line.
- The `supportAircraft` groups air-start over Krymsk when activated. From parking stands 01-04 they never spawned (server test, 2026-11-22).
- `supportAircraft` stores altitude in feet and IAS in knots; Orbit TAS is computed at runtime.
- Support and recovery tankers fly `Anchored` orbits, where `point` is the ARCP at the end of the hot leg, not the start (see `docs/scripting/reference/ai/tasks.md#anchored-pattern-geometry`). `supportRacetracks[region].offset` is the middle of the hot leg. Anchored has not been checked in a server test yet.
- `CarrierOps.lua` starts at mission load, independent of F10 settings. Carrier radio/TACAN/ICLS/Link 4 are set on waypoint 1 and must be re-applied after every route change.
- The per-group F10 item (Mission Info) is added by the late-joiner loop and replies only to that group. Settings items are coalition-wide.

## Not Implemented

Do not assume these exist: enemy helicopters, Very Easy immortal/hold-fire targets, virtualized air assets, EPLRS membership for late joiners. `UnitTemplates.AAA` is defined but unused. The Maykop region has no enemy fighters (no intercept zone covers it).
