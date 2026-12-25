# SSE Reference Check

A test mission for the [scripting reference](../../docs/scripting/reference/). It calls the scripting API and logs the results to `dcs.log`, so the reference can be compared with what DCS does. It has no player slots.

A server hook logs data that mission scripts cannot read: the name of each formation value, and the size and type of each parking stand.

## Running the Check

1. Copy [`hook/SSEReferenceCheckHook.lua`](hook/SSEReferenceCheckHook.lua) to `Saved Games\DCS\Scripts\Hooks`, then start DCS.
2. Pack the mission. From the root of the repository, run:

   ```sh
   uv run --project tools/pack-mission pack-mission missions/sse-reference-check/src "missions/sse-reference-check/SSE Reference Check.miz"
   ```

3. Open the mission in single player and leave it running at normal speed. After about 3 minutes, a message says that the ship and rocket checks have finished. After about 7 minutes, another message says that the whole check has finished.
4. Read the results in `Saved Games\DCS\Logs\dcs.log` before you start DCS again. Every result line contains `SSECHECK`.
5. Delete the hook from `Saved Games\DCS\Scripts\Hooks`.

## What It Checks

| Log Topic                                    | Question                                                                                                      |
| -------------------------------------------- | ------------------------------------------------------------------------------------------------------------- |
| `api`                                        | Which functions and enum values exist? Covers `world.event`, `Weapon.flag`, `AI.Option`, and the `Unit` enums |
| `event`                                      | Which fields does each event have? Does `S_EVENT_WEAPON_ADD` fire only for aircraft that spawn in the air?    |
| `airbase`, `runway`, `parking`, `hook.stand` | What are the parking and runway fields, and what does each `Term_Type` mean?                                  |
| `warehouse`, `Warehouse`, `resource`         | Which liquid is each liquid type? Are amounts in kilograms? What happens to unlimited stock?                  |
| `static`, `StaticObject`                     | What do the cargo functions return?                                                                           |
| `unit`, `Unit`                               | What do the sensor, cargo, infantry, and animation functions return for different kinds of unit?              |
| `weapon`                                     | What does `getCategoryEx` return for a rocket?                                                                |
| `parkingSpawn`, `shipSpot`, `shipSpawn`      | Do the spawn instructions for airfields and ships work?                                                       |
| `shipStatic`                                 | Does a ship list a spot as available when a static object is on it?                                           |
| `fog`                                        | What ranges do the fog functions accept, and how does fog change between keys?                                |
| `formation`, `hook.formation`                | Which formation and spacing is each value? Does `8` or `524288` select the helicopter wedge?                  |

Batumi starts with 101, 102, 103, and 104 tons of jet fuel, aviation gasoline, MW50, and diesel, so each amount identifies its liquid.
