# Operation Infinity - Agent Notes

Player-facing overview is in `README.md`. Tunables (regions, SAM counts, support aircraft, durations) are in `OperationInfinity.config` in `src/l10n/DEFAULT/OperationInfinity.lua`. Read the code for numbers rather than trusting docs.

## Scripts

Load order is `Harness.scripts` in `tests/harness.lua`. When adding a script, also add it to the "Load Mission Scripts" trigger (`trigrules` and `trig.actions` in `src/mission`) and `src/l10n/DEFAULT/mapResource`. `tests/script_list_test.lua` fails if they disagree.

Style:

- `array[#array + 1] = value`, not `table.insert()`
- Name all magic numbers except -1, 0, and 1 as constants
- Use `Logging`, `Measure`, `IDs`, `Names`, `MissionFile`, `Tasks`, and `Spatial` for shared functionality
- Store quantities in meters, m/s, and radians. Convert other units with the `Measure` fields (`20000 * Measure.foot`) and round for display with `Measure.toFeet` and the other `to` functions

## Logging

`Logging` writes each line to `dcs.log` as one JSON object with `event`, `level`, `module`, `run`, and the call's fields. `run` is a random ID per mission load. The logs are the main forensic record of a server session, so log verbosely:

```lua
local log = Logging:create("Virtualization")
log.info("group spawned", { group = vGroup.name, units = #units })
```

- Log every decision with the inputs behind it. A skip records its reason (`reason = "noTerrain"`), and a fallback records what it fell back to.
- Inside a batch, log each item at debug and a summary of outcomes at info. `BatchScheduler:processArray` logs `batch completed` with its `name`. BattlefieldGeneration counts placements with `recordPlacement` and logs `placement summary` when generation ends.
- Log before an operation that can crash DCS or fail, such as `coalition.addGroup`, then log the failure at error. Wrap DCS calls that can raise errors in `pcall`.
- In loops that run on a timer, log state changes rather than state.
- Levels: debug for per-item detail, info for decisions and summaries, warning for a fallback that degrades the mission, error when something the mission meant to do did not happen.
- The event is a short plain phrase, such as `"target skipped"`. There is no separate message. Put values in fields, not in the event. Field keys are camelCase. Name fields in display units with the unit, such as `courseDegrees`. Write positions with `Logging.position`.
- `log.with({ group = name })` returns a logger that adds the fields to every line, so one query on `group` returns that group's history.
- Test log lines with `env.logHasEvent(event, text)` in `tests/dcs_mock.lua`, not with message text.

## Group and Unit Names

Build every group, unit, and static name with `Names` (`src/l10n/DEFAULT/Names.lua`), not with string concatenation. Tests match names with literal patterns, not by calling `Names`.

Every unit and static is named `<side>-<system>-<group type>-<group number>-<unit type>-<unit number>`, such as `FRE-AD-SA11-2-LN-3`. Its group is named by the first four parts, such as `FRE-AD-SA11-2`.

- The side is `ISAF` or `FRE` (Federal Republic of Erusea).
- The system is a two-letter code from `Names.System`, listed below.
- Groups are numbered from 1 for each side, system, and group type, in spawn order.
- The unit type is the role tag from `UnitTemplates.TypesByRole`, and unit numbers count from 1 for each role in the group. SAM site parts are `SR` (search radar), `TR` (track radar), `STR` (search and track radar), `LN` (launcher), and `CP` (command post). A new ground unit type needs a tag. Otherwise, `generation_test.lua` fails. Interceptors are `Fighter`, and compound decoration statics are `Static`.

| Code | System                                                                        | Group types                                                                                        |
| ---- | ----------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------- |
| `FL` | Frontline: ISAF and Erusea armor platoons, and SHORAD behind the Erusea lines | `Armor`, `SHORAD`                                                                                  |
| `BL` | Behind-lines targets and their SHORAD escorts                                 | `Artillery`, `Convoy`, `Depot`, `Encampment`, `RepairPoint`, `FuelStorage`, patrol types, `SHORAD` |
| `AR` | Approach route targets, in deep strike regions                                | Patrol types, `Armor`, `Convoy`, `Checkpoint`                                                      |
| `AD` | SAM sites and EWRs                                                            | `IADS.siteTypes` keys, such as `SA11`, and `EWR`                                                   |
| `AB` | Airbase SHORAD                                                                | `SHORAD`                                                                                           |
| `IN` | Interceptors from `AirIntercept`                                              | `Flight`                                                                                           |

Patrol types are the keys of `UnitTemplates.ScatteredPatrols`.

The generation logs record what names leave out. Erusea frontline platoons log `frontlineIndex` and ISAF platoons `index`, behind-lines SHORAD escorts log their `target`, approach route targets log their `waypoint`, and airbase SHORAD logs its `aerodrome`. A group's name is the `name` field of its generation log lines and the `group` field of its `Virtualization` log lines.

A virtualized group keeps its names when it respawns. Interceptor names are never reused. The carrier group, its escorts, and the support aircraft keep their Mission Editor names.

## Tests

`tests/` runs the scripts offline under LuaJIT (Lua 5.1, like DCS): `make test`, or `luajit tests/run.lua tests/*_test.lua` from this directory. `env.advance(seconds)` runs scheduled functions. `generation_test.lua` runs seeds 1-3 for every region, playtime, and difficulty. Set `GENERATION_SEEDS=N` to run seeds 1-N.

Scripts run without `io`, `lfs`, `os`, `require`, `loadlib`, and `package`, as in DCS. Test code reads script globals through `_G`.

The mock has no AI. Units only move when a test moves them. The generation tests fail if a script calls an API the mock lacks. Add the API to `dcs_mock.lua` with behavior checked against `docs/scripting/reference`.

`tests/terrain_model.lua` answers surface type, road, and coordinate queries from the terrain export. Height is flat. Its roads are the Mission Editor map overlay, which has fewer roads than the 3D terrain, so road placement fails more often offline than in DCS.

## Terrain Data

`TerrainData.lua` and `tests/mock_terrain.lua` are generated. Do not edit them. Regenerate with `uv run python generate_terrain_data.py` after a terrain re-export or a change to the mission area.

Place groups with `Terrain:findValidLayout`, which checks every unit's position, and convoys with `Terrain:findRoadLayout`. Buildings are only checked at runtime, because the land cover `town` class is too loose to reject on. The generation tests fail if any spawned ground unit is on blocked ground.

## Player Slots

Dynamic spawn at Krymsk and on the Stennis. Templates only apply when the warehouse stock entry links them with `linkDynTempl`, so both bases stock each type explicitly (`unlimitedAircrafts = false`, per-type `unlimited = true`).

Template groups have `lateActivation = true`. Players can still select a template group's slot, but its aircraft does not spawn.

`F-14BU` is a real type string (display name "F-14B(U)").

Not yet checked in a server test: `C-130J-30`, `C-101EB`, `C-101CC`, `MB-339A`, `L-39C`, and `L-39ZA`. Their radios are read from `panelRadio` in Quaggles' datamine. The `C-130J-30` wsType is copied from stock ME-saved missions. The others' wsTypes are the datamine `attribute` first three numbers plus `WorldID`. The L-39 R-832M and the MB-339A SRT-651/N number presets from 0 (`firstChannel`).

## Comms Plan

Follow `docs/recipes/comm-plan.md`. Mission-specific rules:

- Primary radio: every channel means the same thing in every aircraft except ch4-7 (home block, by spawn base) and ch8-9 (tankers, by boom or probe). 18 channels so the F-4E fits.
- C2 is ch3 on the primary and aux radios, so it does not move between aircraft.
- V/UHF aux radios: ch1 Magic, ch2 Strike, ch3-20 = primary ch3-20. Radios start on ch1, so radio 1 starts on Strike and radio 2 on GCI with no input from the pilot.
- One Magic preset per radio: UHF on any radio that tunes UHF. VHF (F-16 COMM2) or FM (A-10C ARC-186) only on radios that cannot.
- A-10 ARC-210 preset names go in `channelsNames` beside `channels`. It is the only radio with editable names.
- Flaming Cliffs aircraft get no mission presets. Their SRS radios get channel preset files in `srs-presets/`.
- SRS External AWACS Mode (EAM) radios are the `eam` section. SRS needs exactly 10 plus the intercom. Each name must start with the name of its `srsRadio`, and with no other, so SRS loads that radio's preset file. Radios and channel lists are ordered C2, ATC, Strike, then tactical.
- The in-game AWACS has `communication = false` (datalink only). Voice GCI is SkyEye.

`comms.json` is the source of the comm plan. Change comms data there, not in the Mission Editor or the generated files. A new aircraft type needs an entry in its `aircraft`.

`uv run python generate_comms.py` writes radio, TACAN, ICLS, and Link 4 values into `src/mission` (the rest of the file is kept byte for byte), `comms/*.md` preset cards, `srs-presets/*.txt`, and `srs-presets/awacs-radios-custom.json`. `make check-comms` fails if any of them is stale.

Scripts read comms values from the mission file at runtime. The briefing and the welcome message have no comms values. They point to the kneeboard.

After changing a card, run `uv run python render_kneeboard.py` to re-render the kneeboard pages in `src/KNEEBOARD/`. Nothing checks that pages are current. Rendering on a different OS than last time rewrites every page.

## Factions

- ISAF: `docs/factions/isaf-2004.md` or `isaf-2005.md`
- Erusea: `docs/factions/erusea-2004.md` for Easy/Normal, `erusea-2005.md` for Hard

## Gotchas

- The intercept zone is built after generation (`OperationInfinity:buildInterceptZone`). Launch airfields are chosen by `getInterceptAirfields`, ordered front to rear by distance from Krymsk. `AirIntercept:planLaunch` reads that order to find rear airfields.
- Interceptors start hot at parking (`TakeOffParkingHot`), because in multiplayer DCS turns every AI runway start into a hot parking start. DCS picks the spot and the flight can taxi for minutes (server test, 2026-12-10). AI stops on a damaged runway or a blocked taxiway, so `checkDeparture` in `AirIntercept.lua` removes stuck interceptors and closes their airfield. `S_EVENT_TAKEOFF` fires several seconds after liftoff, so it also checks `inAir()`.
- Interceptors read their spawn point from the airbase at runtime. A route point off the airdrome makes DCS air-start the group.
- Interceptor removal can fire DEAD, CRASH, UNIT_LOST, and LAND for one aircraft. The script de-duplicates removals by unit name.
- The S-3B recovery tanker (`Arco 2`) shares the Arco callsign because DCS has only three tanker callsigns. It is not in `supportAircraft`. `CarrierOps` re-tasks it beside each into-wind leg.
- The `supportAircraft` groups air-start over Krymsk when activated. From parking stands 01-04 they never spawned (server test, 2026-11-22).
- `supportAircraft` stores altitude in feet and IAS in knots; Orbit TAS is computed at runtime.
- Support aircraft get a new one-waypoint route with their `Tanker` or `AWACS` task and the Orbit in one ComboTask, then their TACAN is re-issued. With a bare Orbit pushed over the mission file route, Arco did not answer "Intent to refuel" though its TACAN worked (server test, 2026-12-12).
- Support and recovery tankers fly `Anchored` orbits, where `point` is the ARCP at the end of the hot leg, not the start (see `docs/scripting/reference/ai/tasks.md#anchored-pattern-geometry`). Anchored has not been checked in a server test yet.
- `CarrierOps.lua` starts at mission load, independent of F10 settings. Carrier radio/TACAN/ICLS/Link 4 are set on waypoint 1 and must be re-applied after every route change.
- The per-group F10 item (Mission Info) is added by the late-joiner loop and replies only to that group. Settings items are coalition-wide.

## Not Implemented

Do not assume these exist: enemy helicopters, Very Easy immortal/hold-fire targets, virtualized air assets, EPLRS membership for late joiners.
