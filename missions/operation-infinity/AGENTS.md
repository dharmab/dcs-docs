# Operation Infinity - Agent Notes

Player-facing overview is in `README.md`. Tunables (regions, SAM counts, support aircraft, durations) are in `OperationInfinity.config` in `src/l10n/DEFAULT/OperationInfinity.lua`. Read the code for numbers rather than trusting docs.

## Scripts

Load order is `Harness.scripts` in `tests/harness.lua`. When adding a script, also add it to the "Load Mission Scripts" trigger (`trigrules` and `trig.actions` in `src/mission`) and `src/l10n/DEFAULT/mapResource`. `tests/script_list_test.lua` fails if they disagree.

Style:

- `array[#array + 1] = value`, not `table.insert()`
- Name all magic numbers except -1, 0, and 1 as constants
- Verbose logging is intentional; DCS has little observability. IADS state changes log with an `[IADS]` prefix.
- Use `Logging`, `Measure`, `Units`, and `Spatial` for shared functionality
- Store quantities in meters, m/s, and radians. Convert other units with the `Measure` fields (`20000 * Measure.foot`) and round for display with `Measure.toFeet` and the other `to` functions

## Tests

`tests/` runs the scripts offline under LuaJIT (Lua 5.1, like DCS): `make test`, or `luajit tests/run.lua tests/*_test.lua` from this directory. `env.advance(seconds)` runs scheduled functions. `generation_test.lua` runs seeds 1-3 for every region, playtime, and difficulty; set `GENERATION_SEEDS=N` to run seeds 1-N.

Scripts run without `io`, `lfs`, `os`, `require`, `loadlib`, and `package`, as in DCS. Test code reads script globals through `_G`.

The mock has no AI. Units only move when a test moves them. The generation tests fail if a script calls an API the mock lacks; add it to `dcs_mock.lua` with behavior checked against `docs/scripting/reference`.

`tests/terrain_model.lua` answers surface type, road, and coordinate queries from the terrain export. Height is flat. Its roads are the Mission Editor map overlay, which has fewer roads than the 3D terrain, so road placement fails more often offline than in DCS.

## Terrain Data

`TerrainData.lua` and `tests/mock_terrain.lua` are generated; do not edit them. Regenerate with `uv run python generate_terrain_data.py` after a terrain re-export or a change to the mission area.

Place groups with `Terrain:findValidLayout`, which checks every unit's position, and convoys with `Terrain:findRoadLayout`. Buildings are only checked at runtime, because the land cover `town` class is too loose to reject on. The generation tests fail if any spawned ground unit is on blocked ground.

## Player Slots

Dynamic spawn at Krymsk and on the Stennis. Templates only apply when the warehouse stock entry links them with `linkDynTempl`, so both bases stock each type explicitly (`unlimitedAircrafts = false`, per-type `unlimited = true`).

Players can select a template group's slot. `lateActivation = true` keeps the aircraft from spawning, so the player has no aircraft and `coalition.getPlayers` does not list them. `checkTemplateSlots` runs in the player check loop. It compares each player's `net.get_player_info(id, 'slot')` with the template unit IDs, sends the player a message as group text and in chat, and moves them to spectators with `net.force_player_slot` after `TEMPLATE_SLOT_KICK_DELAY`. This has not been checked in a server test yet, including whether group text reaches a player in an unspawned group.

`F-14BU` is a real type string (Quaggles' datamine, display name "F-14B(U)").

`C-130J-30` is the type string of the ASC C-130J and of the free AI version in `CoreMods/aircraft/C130J`. Its radios come from that entry's `panelRadio`. It has no refuelling receptacle. Its wsType `1, 1, 5, 346` comes from stock ME-saved missions. It has not been checked in a server test yet.

`C-101EB`, `C-101CC`, `MB-339A`, `L-39C`, and `L-39ZA` radios come from `panelRadio` in Quaggles' datamine (DCS 2.9.27). None has a refuelling receptacle. Their wsTypes are the datamine `attribute` first three numbers plus `WorldID`, not an ME save. The L-39 R-832M and the MB-339A SRT-651/N number their presets from 0 (`firstChannel`). They have not been checked in a server test yet.

## Comms Plan

Follow `docs/recipes/comm-plan.md`. Mission-specific rules:

- Primary radio: every channel means the same thing in every aircraft except ch3-6 (home block, by spawn base) and ch7-8 (tankers, by boom or probe). 18 channels so the F-4E fits.
- V/UHF aux radios: ch1 Magic, ch2 Strike, ch3-20 = primary ch3-20. Radios start on ch1, so radio 1 starts on Strike and radio 2 on GCI with no input from the pilot.
- One Magic preset per radio: UHF on any radio that tunes UHF. VHF (F-16 COMM2) or FM (A-10C ARC-186) only on radios that cannot.
- A-10 ARC-210 preset names go in `channelsNames` beside `channels`; it is the only radio with editable names.
- Flaming Cliffs aircraft get no mission presets. Their SRS radios get channel preset files in `srs-presets/`.
- SRS External AWACS Mode (EAM) radios are the `eam` section. SRS needs exactly 10 plus the intercom. Each name must start with the name of its `srsRadio`, and with no other, so SRS loads that radio's preset file. Radios and channel lists are ordered ATC, Strike, then tactical.
- The in-game AWACS has `communication = false` (datalink only). Voice GCI is SkyEye.

`comms.json` is the source of the comm plan. Change comms data there, not in the Mission Editor or the generated files. A new aircraft type needs an entry in its `aircraft`.

`uv run python generate_comms.py` writes radio, TACAN, ICLS, and Link 4 values into `src/mission` (the rest of the file is kept byte for byte), `comms/*.md` preset cards, `srs-presets/*.txt`, and `srs-presets/awacs-radios-custom.json`. `make check-comms` fails if any of them is stale.

Scripts read comms values from the mission file at runtime. The briefing and the welcome message have no comms values; they point to the kneeboard.

After changing a card, run `uv run python render_kneeboard.py` to re-render the kneeboard pages in `src/KNEEBOARD/`. Nothing checks that pages are current. Rendering on a different OS than last time rewrites every page.

## Factions

- ISAF: `docs/factions/isaf-2004.md` or `isaf-2005.md`
- Erusea: `docs/factions/erusea-2004.md` for Easy/Normal, `erusea-2005.md` for Hard

## Gotchas

- The intercept zone is built after generation (`OperationInfinity:buildInterceptZone`): a circle around each frontline platoon and placed target (approach route targets on Hard only), minus the `Patriot ln` threat range around each ISAF launcher. Launch airfields are the region aerodromes at least as far from Krymsk as the target area (`getInterceptAirfields`).
- Interceptors start hot at parking (`TakeOffParkingHot`), because in multiplayer DCS turns every AI runway start into a hot parking start. DCS picks the spot, sometimes a shelter far from the runway, and the flight can taxi for minutes (server test, 2026-12-10). AI on a runway damaged by an OCA strike stops moving, and AI blocked on a taxiway stops partway. `checkDeparture` polls each interceptor on the ground every `departureCheckInterval` until `S_EVENT_TAKEOFF` or `inAir()`. The event fires several seconds after liftoff, so `inAir()` matters. An aircraft is stuck when it has not moved `departureProgressDistance` in `departureStallTimeout` (`departureParkingTimeout` before it first leaves parking, because AI waits there for taxi clearance), or is still on the ground `departureDeadline` after spawn. A flight with no unit airborne is removed once every unit is stuck, and its airfield is closed for `airfieldClosedDuration`; the nearest open airfield launches instead. After a unit takes off, a stuck wingman is removed alone and the airfield stays open.
- Interceptors read their spawn point from the airbase at runtime. A route point off the airdrome makes DCS air-start the group.
- Interceptor removal can fire DEAD, CRASH, UNIT_LOST, and LAND for one aircraft; removals are de-duplicated by unit name.
- The S-3B recovery tanker (`Arco 2`) shares the Arco callsign because DCS has only three tanker callsigns. It is not in `supportAircraft`; `CarrierOps` re-tasks it beside each into-wind leg.
- The `supportAircraft` groups air-start over Krymsk when activated. From parking stands 01-04 they never spawned (server test, 2026-11-22).
- `supportAircraft` stores altitude in feet and IAS in knots; Orbit TAS is computed at runtime.
- Support and recovery tankers fly `Anchored` orbits, where `point` is the ARCP at the end of the hot leg, not the start (see `docs/scripting/reference/ai/tasks.md#anchored-pattern-geometry`). Anchored has not been checked in a server test yet.
- `CarrierOps.lua` starts at mission load, independent of F10 settings. Carrier radio/TACAN/ICLS/Link 4 are set on waypoint 1 and must be re-applied after every route change.
- The per-group F10 item (Mission Info) is added by the late-joiner loop and replies only to that group. Settings items are coalition-wide.

## Not Implemented

Do not assume these exist: enemy helicopters, Very Easy immortal/hold-fire targets, virtualized air assets, EPLRS membership for late joiners.
