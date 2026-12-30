# Adding Player Slots at an Airfield

This recipe creates player aircraft slots at an airfield by editing the mission [Lua](https://www.lua.org/about.html) file. Player slots let people fly aircraft in both singleplayer and multiplayer missions.

## Overview

DCS World supports three types of player slots:

| Slot Type               | `skill` Value                          | Use Case                                                           |
| ----------------------- | -------------------------------------- | ------------------------------------------------------------------ |
| Singleplayer            | `"Player"`                             | Single slot for solo missions                                      |
| Traditional Multiplayer | `"Client"`                             | Individual slots for each player aircraft                          |
| Dynamic Spawn Template  | `"Client"` + `dynSpawnTemplate = true` | Template-based spawning from warehouse (preferred for multiplayer) |

A mission typically uses one approach:

| Mission Type                                | Slots                                                                                                 |
| ------------------------------------------- | ----------------------------------------------------------------------------------------------------- |
| Singleplayer missions                       | One unit with `skill = "Player"`                                                                      |
| Traditional Multiplayer                     | Multiple units with `skill = "Client"` for each available slot                                        |
| Dynamic spawn (recommended for multiplayer) | One template per aircraft type with `dynSpawnTemplate = true`, players spawn from warehouse inventory |

## Dynamic Spawn System (Recommended for Multiplayer)

The dynamic spawn system, added in DCS 2.9, lets players spawn any aircraft in the airfield's warehouse without a pre-placed slot for every possible aircraft. This makes the mission file much simpler and removes the limit on how many aircraft slots fit at a single airfield.

### How Dynamic Spawn Works

1. The mission enables dynamic spawn in the airfield's warehouse settings.
2. The mission contains template aircraft groups with `dynSpawnTemplate = true`.
3. In the game, a player selects an aircraft type, loadout, and spawn location.
4. The aircraft spawns from the warehouse inventory, which can be unlimited or restricted.

### Enabling Dynamic Spawn on an Airfield

Dynamic spawn is enabled via the airfield's warehouse configuration in `warehouses` (a separate file in the .miz archive). Dynamic spawn applies a template group's radio presets and loadout only when the base's stock entry links it with `linkDynTempl = <template groupId>`, so set `unlimitedAircrafts = false` and stock each player aircraft type explicitly with `unlimited = true`, `wsType`, and `linkDynTempl`:

```lua
-- In the warehouses file
warehouses = {
    ["airports"] = {
        [15] = {  -- Airfield ID (e.g. 15 = Krymsk)
            ["coalition"] = "BLUE",
            ["dynamicSpawn"] = true,            -- Enables dynamic spawn at this airfield
            ["allowHotStart"] = true,           -- Enables hot starts in addition to cold starts
            ["unlimitedAircrafts"] = false,     -- Stock each type below so linkDynTempl applies
            ["unlimitedFuel"] = true,
            ["unlimitedMunitions"] = true,      -- Set false if a script stocks/restricts weapons
            ["supplier"] = true,
            ["speed"] = 16.666666,              -- Logistics speed
            ["periodicity"] = 30,               -- Restock interval
            ["size"] = 100,                     -- Warehouse capacity
            ["suppliers"] = {},
            ["dynamicCargo"] = true,
            ["OperatingLevel_Air"] = 10,
            ["OperatingLevel_Eqp"] = 10,
            ["OperatingLevel_Fuel"] = 10,
            ["aircrafts"] = {
                ["planes"] = {
                    ["F-4E-45MC"] = { ["wsType"] = { 1, 1, 1, 328 }, ["unlimited"] = true, ["initialAmount"] = 100, ["linkDynTempl"] = 1 },
                    ["F-16C_50"] = { ["wsType"] = { 1, 1, 1, 275 }, ["unlimited"] = true, ["initialAmount"] = 100, ["linkDynTempl"] = 2 },
                },
                ["helicopters"] = {},
            },
            ["weapons"] = {},
            ["gasoline"] = { ["InitFuel"] = 100000000 },
            ["methanol_mixture"] = { ["InitFuel"] = 100000000 },
            ["diesel"] = { ["InitFuel"] = 100000000 },
            ["jet_fuel"] = { ["InitFuel"] = 100000000 },
        },
    },
    ["warehouses"] = {},
}
```

The key is `aircrafts` (plural), not `aircraft`. When `unlimitedAircrafts = true`, the `aircrafts` table can be empty, but templates will not be linked with `linkDynTempl`. If a mission script restricts weapons at runtime (such as [`Warehouses.lua`](../../missions/operation-infinity/src/l10n/DEFAULT/Warehouses.lua) in Operation Infinity), set `unlimitedMunitions = false` and stock weapons by script, because scripts cannot remove weapons from a warehouse with unlimited munitions.

### Enabling Dynamic Spawn on a Ship

Carriers (and FARPs) have their own warehouse under `warehouses["warehouses"]`, keyed by the ship's `unitId` rather than an airdrome ID. The entry uses the same fields as an airfield. The multiplayer spawn dialog lists such ships as "Aircraft carrier" bases.

To offer only specific types, set `unlimitedAircrafts = false` and stock each type under `aircrafts.planes` (or `aircrafts.helicopters`) keyed by type name. Each stock entry takes `wsType` (required), `initialAmount`, `unlimited` (per-type unlimited), and `linkDynTempl` (the `groupId` of that type's template group for this base). The spawn dialog shows only flyable types that can operate from the base, greys out types with no stock, and hides the count for unlimited types.

```lua
-- In the warehouses file
warehouses = {
    ["airports"] = { --[[ airfields ]] },
    ["warehouses"] = {
        [20] = {  -- unitId of the carrier (e.g. CVN-74 Stennis)
            ["coalition"] = "BLUE",
            ["dynamicSpawn"] = true,
            ["allowHotStart"] = true,
            ["unlimitedAircrafts"] = false,      -- only the types stocked below
            ["unlimitedFuel"] = true,
            ["unlimitedMunitions"] = true,
            -- speed, periodicity, size, suppliers, OperatingLevel_*, fuels as for airfields
            ["aircrafts"] = {
                ["planes"] = {
                    ["FA-18C_hornet"] = { ["wsType"] = { 1, 1, 1, 280 }, ["unlimited"] = true, ["initialAmount"] = 100, ["linkDynTempl"] = 25 },
                    ["F-14BU"] = { ["wsType"] = { 1, 1, 1, 351 }, ["unlimited"] = true, ["initialAmount"] = 100, ["linkDynTempl"] = 28 },
                },
                ["helicopters"] = {},
            },
            ["weapons"] = {},
        },
    },
}
```

**Every aircraft stock entry needs `wsType`.** The sim matches stock to aircraft types by this 4-number type ID, not by the type-name key. An entry without `wsType` counts as zero, so in the multiplayer spawn dialog every type shows `(0)` and is greyed out, at airfields and on carriers alike. The ME always writes `wsType` (and, when `dynamicSpawn = true`, writes the full stock list even with `unlimitedAircrafts = true`). Copy the values from an ME-saved `warehouses` file, such as a stock mission under `Mods/aircraft/*/Missions`, or log them from a mission script with [`Warehouse.getResourceMap()`](../scripting/reference/classes/warehouse.md#warehousegetresourcemap). Some values for DCS 2.9:

| Type            | wsType       | Type             | wsType       |
| --------------- | ------------ | ---------------- | ------------ |
| `A-10C_2`       | 1, 1, 6, 264 | `F-15C`          | 1, 1, 1, 6   |
| `F-14A-135-GR`  | 1, 1, 1, 279 | `F-15ESE`        | 1, 1, 1, 327 |
| `F-14B`         | 1, 1, 1, 278 | `F-16C_50`       | 1, 1, 1, 275 |
| `F-14BU`        | 1, 1, 1, 351 | `F-4E-45MC`      | 1, 1, 1, 328 |
| `FA-18C_hornet` | 1, 1, 1, 280 | `JF-17`          | 1, 1, 1, 271 |
| `M-2000C`       | 1, 1, 1, 284 | `Mirage-F1CE`    | 1, 1, 1, 302 |
| `MiG-29A`       | 1, 1, 1, 2   | `Su-25`          | 1, 1, 6, 16  |
| `MiG-29G`       | 1, 1, 1, 49  | `Su-25T`         | 1, 1, 6, 54  |
| `MiG-29S`       | 1, 1, 1, 50  | `MiG-29 Fulcrum` | 1, 1, 1, 343 |
| `Su-27`         | 1, 1, 1, 3   | `Su-33`          | 1, 1, 1, 4   |
| `A-10A`         | 1, 1, 6, 17  | `AJS37`          | 1, 1, 1, 265 |
| `C-130J-30`     | 1, 1, 5, 346 | `MB-339A`        | 1, 1, 1, 324 |
| `C-101EB`       | 1, 1, 6, 269 | `C-101CC`        | 1, 1, 6, 270 |
| `L-39C`         | 1, 1, 6, 283 | `L-39ZA`         | 1, 1, 6, 61  |

Module aircraft get the fourth number assigned at load time (`WSTYPE_PLACEHOLDER`), so re-check it against a fresh ME save or `Warehouse.getResourceMap()` after a major DCS update. `mission-check` warns about any stock entry missing `wsType`, and fails it with `--strict`.

The Mission Editor fills in every type missing from `aircrafts` with `initialAmount = 100` when it loads a mission (`Config/AirportsEquipment.lua`). If a mission with a restricted carrier is re-saved in the ME, check the carrier's resource manager and zero out any added types.

A ship template's first waypoint links to the ship with `linkUnit` and `helipadId` (both the ship's `unitId`) instead of `airdromeId`:

```lua
[1] = {
    ["type"] = "TakeOffParking",
    ["action"] = "From Parking Area",
    ["linkUnit"] = 20,
    ["helipadId"] = 20,
    -- x, y, alt, speed, task as usual
},
```

The Stennis definition has `numParking = 4`, so only a handful of aircraft can be parked on deck at once.

### Dynamic Spawn Template Group

A template group has `dynSpawnTemplate = true` at the group level. `lateActivation = true` keeps the template aircraft from spawning at mission start. Players can still select the template's slot:

```lua
[1] = {
    ["dynSpawnTemplate"] = true,  -- Marks this as a dynamic spawn template
    ["lateActivation"] = true,    -- Keeps the template aircraft from spawning
    ["groupId"] = 1,
    ["name"] = "SELECT DYNAMIC ABOVE - F-4E",
    ["task"] = "CAP",
    ["modulation"] = 0,
    ["communication"] = true,
    ["frequency"] = 305,
    ["start_time"] = 0,
    ["uncontrolled"] = false,
    ["uncontrollable"] = false,
    ["units"] = {
        [1] = {
            ["unitId"] = 1,
            ["name"] = "SELECT DYNAMIC ABOVE - F-4E-1",
            ["type"] = "F-4E-45MC",
            ["skill"] = "Client",
            ["x"] = -7178.9565429688,
            ["y"] = 294729.28125,
            ["alt"] = 20,
            ["alt_type"] = "BARO",
            ["speed"] = 138.88888888889,
            ["heading"] = 0,
            ["psi"] = 0,
            ["parking"] = "55",
            ["parking_id"] = "36",
            ["onboard_num"] = "010",
            ["livery_id"] = "default",
            ["payload"] = {
                ["pylons"] = {},
                ["fuel"] = 5510.5,
                ["flare"] = 30,
                ["chaff"] = 120,
                ["gun"] = 100,
            },
            ["callsign"] = {
                [1] = 1,
                [2] = 1,
                [3] = 1,
                ["name"] = "Enfield11",
            },
        },
    },
    ["x"] = -7178.9565429688,
    ["y"] = 294729.28125,
    ["route"] = {
        ["points"] = {
            [1] = {
                ["alt"] = 20,
                ["alt_type"] = "BARO",
                ["type"] = "TakeOffParking",
                ["action"] = "From Parking Area",
                ["x"] = -7178.9565429688,
                ["y"] = 294729.28125,
                ["speed"] = 138.88888888889,
                ["speed_locked"] = true,
                ["ETA"] = 0,
                ["ETA_locked"] = true,
                ["airdromeId"] = 15,
                ["formation_template"] = "",
                ["task"] = {
                    ["id"] = "ComboTask",
                    ["params"] = {
                        ["tasks"] = {},
                    },
                },
            },
        },
    },
},
```

### Dynamic Spawn Advantages

| Advantage                   | Detail                                                                            |
| --------------------------- | --------------------------------------------------------------------------------- |
| Reduced mission complexity  | One template per aircraft type instead of dozens of individual slots              |
| Flexible player count       | Unlimited players can spawn (within warehouse limits)                             |
| In-game loadout selection   | Players choose weapons, fuel, and livery when spawning                            |
| Waypoint and preset sharing | All spawned aircraft of a type inherit the template's waypoints and radio presets |

### Dynamic Spawn Limitations

- Dynamic spawn works only in multiplayer.
- Supercarrier module behavior is unverified (older notes claim dynamic spawn does not work on it). Carriers in general are supported. See [Enabling Dynamic Spawn on a Ship](#enabling-dynamic-spawn-on-a-ship).
- Template groups appear in the slot list as traditional slots. `lateActivation` does not remove them from the list. A player who selects one gets no aircraft, because `lateActivation` keeps it from spawning. This is the intended result, because it encourages players to use dynamic slots. Give the group and unit names that direct players to the dynamic slots, such as `SELECT DYNAMIC ABOVE - F-4E`.
- To give an aircraft type custom waypoints or radio presets, give it its own template and link it with `linkDynTempl` in the base's warehouse stock entry. Without `linkDynTempl`, dynamic spawn does not apply the template's radio presets. A forum thread also reports cases where dynamic spawn can replace template radio presets with default frequencies.[^dynspawn-radio]
- Hot start requires `allowHotStart = true` in the warehouse configuration. Without it, only cold start is available.

---

## Mission File Structure

Player aircraft are placed in `coalition.[side].country[n].plane.group`. Each group contains one or more units.

```lua
["coalition"] = {
    ["blue"] = {
        ["country"] = {
            [1] = {
                ["id"] = 80,  -- CJTF Blue
                ["name"] = "CJTF Blue",
                ["plane"] = {
                    ["group"] = {
                        [1] = {
                            -- Player group definition here
                        },
                    },
                },
            },
        },
    },
},
```

## Required Fields

### Group-Level Fields

| Field              | Type    | Description                                                   |
| ------------------ | ------- | ------------------------------------------------------------- |
| `groupId`          | number  | Unique group ID (must be unique across all groups in mission) |
| `name`             | string  | Group name (displayed in mission planning)                    |
| `task`             | string  | Primary task (e.g., "CAP", "CAS", "Ground Attack")            |
| `units`            | table   | Array of unit definitions                                     |
| `route`            | table   | Route with waypoints                                          |
| `x`                | number  | Initial X position (meters, map coordinates)                  |
| `y`                | number  | Initial Y position (meters, map coordinates)                  |
| `hidden`           | boolean | Hidden on planning map                                        |
| `uncontrolled`     | boolean | Starts with engines off, no AI control                        |
| `communication`    | boolean | Radio communications enabled                                  |
| `frequency`        | number  | Radio frequency (MHz)                                         |
| `modulation`       | number  | Radio modulation (0=AM, 1=FM)                                 |
| `start_time`       | number  | Spawn time offset from mission start (seconds)                |
| `radioSet`         | boolean | Use preset radio frequencies                                  |
| `dynSpawnTemplate` | boolean | (Dynamic spawn only) Marks group as a template                |
| `lateActivation`   | boolean | Group does not spawn until a trigger or script activates it   |

### Unit-Level Fields

| Field         | Type              | Description                                                     |
| ------------- | ----------------- | --------------------------------------------------------------- |
| `unitId`      | number            | Unique unit ID (must be unique across all units in mission)     |
| `name`        | string            | Unit name (displayed in slot selection)                         |
| `type`        | string            | Aircraft type string (e.g., "F-16C_50", "F/A-18C_hornet")       |
| `skill`       | string            | `"Player"` for singleplayer, `"Client"` for multiplayer/dynamic |
| `x`           | number            | Position X (same as group for parking start)                    |
| `y`           | number            | Position Y (same as group for parking start)                    |
| `alt`         | number            | Altitude (meters, typically airfield elevation)                 |
| `alt_type`    | string            | Altitude reference ("BARO" or "RADIO")                          |
| `speed`       | number            | Initial speed (m/s)                                             |
| `heading`     | number            | Heading (radians)                                               |
| `psi`         | number            | Orientation angle (radians, typically same as heading)          |
| `parking`     | string or integer | Parking spot number at the airfield                             |
| `parking_id`  | string            | Parking spot identifier                                         |
| `onboard_num` | string            | Aircraft tail number                                            |
| `livery_id`   | string            | Livery/skin name                                                |
| `payload`     | table             | Weapons and stores configuration                                |
| `callsign`    | table             | Callsign configuration                                          |

## Parking Spot Assignment

Two fields in the unit table assign an aircraft to an airfield parking spot:

- `parking` - The parking spot number, as a string or an integer (e.g., "23" or 23). Always required.
- `parking_id` - The parking spot identifier (as a string, e.g., "17"). Required in the `mission` file. Omit it from group tables that a script passes to [`coalition.addGroup()`](../scripting/reference/singletons/coalition.md#coalitionaddgroup).

Each airfield has its own values. To find them, use either method:

1. Place a unit in the Mission Editor, save the mission, and read the `mission` file.
2. Call [`airbase:getParking()`](../scripting/reference/classes/airbase.md#airbasegetparking) from a script to list the available spots. A spot's `Term_Index` is its `parking` value. The function does not return `parking_id`. For an example, see [Spawning Aircraft on a Parking Spot](../scripting/reference/classes/airbase.md#spawning-aircraft-on-a-parking-spot).

## Start Types

The waypoint `type` and `action` fields determine how the aircraft spawns:

| Start Type   | Waypoint Type         | Waypoint Action           |
| ------------ | --------------------- | ------------------------- |
| Cold on ramp | `"TakeOffParking"`    | `"From Parking Area"`     |
| Hot on ramp  | `"TakeOffParkingHot"` | `"From Parking Area Hot"` |
| On runway    | `"TakeOff"`           | `"From Runway"`           |

## Spawn Known Issues

**AI runway starts become hot parking starts in multiplayer.** On a server, DCS turns every AI runway start at an airfield into a hot parking start, so no aircraft can be spawned onto a runway in front of a landing one. DCS picks the parking spot, sometimes one far from the runway, so the flight can taxi for several minutes before takeoff. Runway starts on ships still work.[^mp-runway-start] In a mission meant for multiplayer, give AI parking starts or air starts. Watch AI that start at parking for progress rather than a fixed takeoff time.

**AI parking starts are unreliable.** AI aircraft starting from parking at airfields, FARPs, or carriers often get stuck taxiing, hit obstacles, or never reach the runway. In singleplayer, use runway or catapult starts for AI and reserve parking starts for players, who can sort out problems themselves. In multiplayer, airfield runway starts are not available (see above), so use air starts, or parking starts with a script that removes AI that stop moving.

**Carrier spawns deadlock at time zero.** Aircraft set to spawn on a carrier at exactly mission time 0 can deadlock on deck. Set `start_time` to 1 instead.

**Large aircraft need large parking slots.** Aircraft with wingspans over about 40 m (such as the C-130) may fail to spawn in standard slots. When assigning parking programmatically, try large spots first, then fall back to standard ramp slots.

Some parking slots are broken:

| Airfield        | Parking Slots                                     |
| --------------- | ------------------------------------------------- |
| Nevatim (Sinai) | Only slots 55-66 work reliably.[^nevatim-bugs]    |
| Ramon (Sinai)   | Slots 1-6, 13-18, and 61 are broken.[^ramon-bugs] |

**In-flight spawn altitude is MSL.** Account for terrain elevation. Kerman (Persian Gulf) is at about 5,700 ft MSL, so an aircraft spawned at 2,000 m there is underground.

---

## Traditional Slot Examples

### Singleplayer Slot Example

This example places an F-16C at Kobuleti airfield (airdromeId 24) with a cold start:

```lua
[1] = {
    ["groupId"] = 1,
    ["name"] = "Player Flight",
    ["task"] = "CAP",
    ["units"] = {
        [1] = {
            ["unitId"] = 1,
            ["name"] = "Player",
            ["type"] = "F-16C_50",
            ["skill"] = "Player",
            ["x"] = -318165.3125,
            ["y"] = 635727.5,
            ["alt"] = 18,
            ["alt_type"] = "BARO",
            ["speed"] = 138.88888888889,
            ["heading"] = 0,
            ["psi"] = 0,
            ["parking"] = "23",
            ["parking_id"] = "17",
            ["onboard_num"] = "010",
            ["livery_id"] = "77th_fighter_squadron",
            ["payload"] = {
                ["pylons"] = {},
                ["fuel"] = 3249,
                ["flare"] = 60,
                ["chaff"] = 60,
                ["gun"] = 100,
            },
            ["callsign"] = {
                [1] = 7,        -- Callsign group (7 = Chevy)
                [2] = 1,        -- Flight number
                [3] = 1,        -- Aircraft number
                ["name"] = "Chevy11",
            },
        },
    },
    ["x"] = -318165.3125,
    ["y"] = 635727.5,
    ["hidden"] = false,
    ["uncontrolled"] = false,
    ["communication"] = true,
    ["frequency"] = 305,
    ["modulation"] = 0,
    ["radioSet"] = false,
    ["start_time"] = 0,
    ["route"] = {
        ["points"] = {
            [1] = {
                ["alt"] = 18,
                ["alt_type"] = "BARO",
                ["type"] = "TakeOffParking",
                ["action"] = "From Parking Area",
                ["x"] = -318165.3125,
                ["y"] = 635727.5,
                ["speed"] = 138.88888888889,
                ["speed_locked"] = true,
                ["ETA"] = 0,
                ["ETA_locked"] = true,
                ["airdromeId"] = 24,
                ["formation_template"] = "",
                ["task"] = {
                    ["id"] = "ComboTask",
                    ["params"] = {
                        ["tasks"] = {},
                    },
                },
            },
        },
    },
},
```

### Traditional Multiplayer Slots Example

For traditional multiplayer missions without dynamic spawn, use `skill = "Client"` and create a unit for each available slot:

```lua
[1] = {
    ["groupId"] = 1,
    ["name"] = "Viper Flight",
    ["task"] = "CAP",
    ["units"] = {
        [1] = {
            ["unitId"] = 1,
            ["name"] = "Viper 1-1",
            ["type"] = "F-16C_50",
            ["skill"] = "Client",
            ["x"] = -318165.3125,
            ["y"] = 635727.5,
            ["alt"] = 18,
            ["alt_type"] = "BARO",
            ["speed"] = 138.88888888889,
            ["heading"] = 0,
            ["psi"] = 0,
            ["parking"] = "23",
            ["parking_id"] = "17",
            ["onboard_num"] = "101",
            ["livery_id"] = "77th_fighter_squadron",
            ["payload"] = {
                ["pylons"] = {},
                ["fuel"] = 3249,
                ["flare"] = 60,
                ["chaff"] = 60,
                ["gun"] = 100,
            },
            ["callsign"] = {
                [1] = 7,
                [2] = 1,
                [3] = 1,
                ["name"] = "Chevy11",
            },
        },
        [2] = {
            ["unitId"] = 2,
            ["name"] = "Viper 1-2",
            ["type"] = "F-16C_50",
            ["skill"] = "Client",
            ["x"] = -318185.0,
            ["y"] = 635750.0,
            ["alt"] = 18,
            ["alt_type"] = "BARO",
            ["speed"] = 138.88888888889,
            ["heading"] = 0,
            ["psi"] = 0,
            ["parking"] = "24",
            ["parking_id"] = "18",
            ["onboard_num"] = "102",
            ["livery_id"] = "77th_fighter_squadron",
            ["payload"] = {
                ["pylons"] = {},
                ["fuel"] = 3249,
                ["flare"] = 60,
                ["chaff"] = 60,
                ["gun"] = 100,
            },
            ["callsign"] = {
                [1] = 7,
                [2] = 1,
                [3] = 2,
                ["name"] = "Chevy12",
            },
        },
    },
    ["x"] = -318165.3125,
    ["y"] = 635727.5,
    ["hidden"] = false,
    ["uncontrolled"] = false,
    ["communication"] = true,
    ["frequency"] = 305,
    ["modulation"] = 0,
    ["radioSet"] = false,
    ["start_time"] = 0,
    ["route"] = {
        ["points"] = {
            [1] = {
                ["alt"] = 18,
                ["alt_type"] = "BARO",
                ["type"] = "TakeOffParking",
                ["action"] = "From Parking Area",
                ["x"] = -318165.3125,
                ["y"] = 635727.5,
                ["speed"] = 138.88888888889,
                ["speed_locked"] = true,
                ["ETA"] = 0,
                ["ETA_locked"] = true,
                ["airdromeId"] = 24,
                ["formation_template"] = "",
                ["task"] = {
                    ["id"] = "ComboTask",
                    ["params"] = {
                        ["tasks"] = {},
                    },
                },
            },
        },
    },
},
```

---

## Callsign Reference

Common callsign group numbers for US aircraft:

| Number | Callsign    |
| ------ | ----------- |
| 1      | Enfield     |
| 2      | Springfield |
| 3      | Uzi         |
| 4      | Colt        |
| 5      | Dodge       |
| 6      | Ford        |
| 7      | Chevy       |
| 8      | Pontiac     |

## Aircraft-Specific Properties

Many aircraft have additional configuration in the `AddPropAircraft` table:

```lua
["AddPropAircraft"] = {
    ["HelmetMountedDevice"] = 1,      -- JHMCS enabled
    ["STN_L16"] = "00201",            -- Link-16 STN
    ["VoiceCallsignLabel"] = "ED",    -- Voice callsign
    ["VoiceCallsignNumber"] = "11",
    ["LAU3ROF"] = 0,                  -- LAU-3 rate of fire setting
},
```

Each aircraft type has its own properties. To find them, read a mission file that the Mission Editor saved with that aircraft.

## Datalink Configuration

For aircraft with Link-16 (F-16, F/A-18, etc.), configure the datalink:

```lua
["datalinks"] = {
    ["Link16"] = {
        ["settings"] = {
            ["flightLead"] = true,
            ["transmitPower"] = 3,
            ["specialChannel"] = 1,
            ["fighterChannel"] = 1,
            ["missionChannel"] = 1,
        },
        ["network"] = {
            ["teamMembers"] = {
                [1] = {
                    ["missionUnitId"] = 1,
                    ["TDOA"] = true,
                },
            },
            ["donors"] = {},
        },
    },
},
```

## Radio Configuration

Aircraft with multiple radios can have preset channels configured:

```lua
["Radio"] = {
    [1] = {
        ["channels"] = {
            [1] = 305,
            [2] = 264,
            [3] = 265,
            -- ... up to 20 channels
        },
        ["modulations"] = {
            [1] = 0,  -- 0 = AM, 1 = FM
            [2] = 0,
            [3] = 0,
            -- ... matching channel count
        },
    },
    [2] = {
        ["channels"] = {
            [1] = 127,
            [2] = 135,
            -- ... UHF/VHF channels
        },
        ["modulations"] = {
            [1] = 0,
            [2] = 0,
        },
    },
},
```

## Common Airfield IDs (Caucasus Map)

| Airfield             | airdromeId |
| -------------------- | ---------- |
| Anapa-Vityazevo      | 12         |
| Krasnodar-Center     | 13         |
| Novorossiysk         | 14         |
| Krymsk               | 15         |
| Maykop-Khanskaya     | 16         |
| Gelendzhik           | 17         |
| Sochi-Adler          | 18         |
| Krasnodar-Pashkovsky | 19         |
| Sukhumi-Babushara    | 20         |
| Gudauta              | 21         |
| Batumi               | 22         |
| Senaki-Kolkhi        | 23         |
| Kobuleti             | 24         |
| Kutaisi              | 25         |
| Mineralnye Vody      | 26         |
| Nalchik              | 27         |
| Mozdok               | 28         |
| Tbilisi-Lochini      | 29         |
| Soganlug             | 30         |
| Vaziani              | 31         |
| Beslan               | 32         |

## Checklist

When adding player slots, verify:

- [ ] `groupId` is unique across all groups in the mission
- [ ] `unitId` is unique across all units in the mission
- [ ] `skill` is set to `"Player"` or `"Client"` as appropriate
- [ ] `dynSpawnTemplate` is set to `true` for dynamic spawn templates
- [ ] `lateActivation` is set to `true` for dynamic spawn templates
- [ ] `parking` and `parking_id` reference valid spots at the airfield
- [ ] `airdromeId` in the first waypoint matches the airfield
- [ ] `x` and `y` coordinates match the airfield location
- [ ] `type` is a valid aircraft type string
- [ ] Unit names are descriptive for slot selection in multiplayer
- [ ] `maxDictId` in the mission root is updated if adding dictionary entries
- [ ] (Dynamic spawn) Warehouse `dynamicSpawn` is set to `true` for the airfield
- [ ] (Dynamic spawn) Warehouse aircraft inventory key is `aircrafts` (plural)

## See Also

- [Mission File Schema](../mission/mission-file-schema.md) - Complete schema reference
- [Mission Editor Guide](../mission-editor.md) - GUI-based mission creation
- [Aircraft Reference](../units/planes/index.md) - Aircraft type strings and loadouts
- [Dynamic Spawn Guide](https://forum.dcs.world/topic/352814-dynamic-spawn-guide/) - ED's guide on the DCS forum

## References

[^mp-runway-start]: [Units spawn in different positions when mission is loaded in MP instead of SP](https://forum.dcs.world/topic/202645-units-spawn-in-different-positions-when-mission-is-loaded-in-mp-instead-of-sp/#findComment-3837042).

[^nevatim-bugs]: [2.9 Nevatim ramp starts still bugged](https://forum.dcs.world/topic/335545-29-nevatim-ramp-starts-still-bugged), [Nevatim Parking spots 8-22 cannot accommodate large aircraft](https://forum.dcs.world/topic/356219-nevatim-parking-spots-8-22-cannot-accommodate-large-aircraft/), and [NEVATIM TAXI ROUTES](https://forum.dcs.world/topic/379511-nevatim-taxi-routes/).

[^ramon-bugs]: [Ramon Airbase taxiways and parking spots](https://forum.dcs.world/topic/343531-ramon-airbase-taxiways-and-parking-spots/) and [Sticky Tarmac at Ramon Airbase](https://forum.dcs.world/topic/364031-sticky-tarmac-at-ramon-airbase/).

[^dynspawn-radio]: [Radio freqs not retained in dynamic spawn template](https://forum.dcs.world/topic/380148-radio-freqs-not-retained-in-dynamic-spawn-template).
