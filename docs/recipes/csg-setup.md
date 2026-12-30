# Carrier Strike Group Setup

This recipe creates a U.S. Navy Carrier Strike Group (CSG) by editing the mission [Lua](https://www.lua.org/about.html) file. The CSG is built around the CVN-74 John C. Stennis, escorted by a Ticonderoga-class cruiser, Arleigh Burke-class destroyers, an Oliver Hazard Perry-class frigate, and an SH-60B plane guard helicopter.

For a scripted CSG that steers into the wind, keeps escorts on parallel tracks, flies a plane guard helicopter, and re-tasks an S-3B recovery tanker, see [`CarrierOps.lua`](../../missions/operation-infinity/src/l10n/DEFAULT/CarrierOps.lua) in Operation Infinity.

## Overview

A typical CSG consists of:

| Role                          | Quantity | Unit                    | Type String             |
| ----------------------------- | -------- | ----------------------- | ----------------------- |
| Aircraft Carrier              | 1        | CVN-74 John C. Stennis  | `Stennis`               |
| Ticonderoga-class Cruiser     | 1        | CG Ticonderoga          | `TICONDEROG`            |
| Arleigh Burke-class Destroyer | 2        | DDG Arleigh Burke IIa   | `USS_Arleigh_Burke_IIa` |
| Oliver Hazard Perry Frigate   | 1        | FFG Oliver Hazard Perry | `PERRY`                 |
| Plane Guard Helicopter        | 1        | SH-60B Seahawk          | `SH-60B`                |

Place escorts 3-4 nautical miles (5.5-7.5 km) around the carrier. For a static mission-file route, all ships can share one group so they hold formation automatically. If a script steers the carrier dynamically, put each escort in its own ship group so the script can keep them on parallel tracks without crossing during downwind turns.

You can also pair the CSG with an S-3B recovery tanker flying a racetrack parallel to the carrier's into-wind leg (see [Aerial Refueling Tanker Setup](tanker-setup.md)).

## Unit Type Strings

| Unit                    | Type String             |
| ----------------------- | ----------------------- |
| CVN-74 John C. Stennis  | `Stennis`               |
| CG Ticonderoga          | `TICONDEROG`            |
| DDG Arleigh Burke IIa   | `USS_Arleigh_Burke_IIa` |
| FFG Oliver Hazard Perry | `PERRY`                 |
| SH-60B Seahawk          | `SH-60B`                |

> ℹ️ The Stennis is recommended because it is free to all DCS users and does not require the Supercarrier DLC.

## Wind and Course Calculation

Carriers steam into the wind during flight operations to maintain about 25 knots (12.9 m/s) of wind over deck (WOD) for launch and recovery.

Because the carrier's angled landing deck points about 9° to port of the bow, steer 9° to the right of the wind direction so the wind blows straight down the angled deck:

```
Ship Heading = Wind Direction (where wind comes FROM) + 9°
WOD = Ship Speed + (Wind Speed × cos(Wind Direction - Ship Heading))
```

### Example Calculation

If mission wind is set to:

- Wind speed: 8 m/s (15.6 knots)
- Wind direction: 045° (wind coming FROM northeast)

Required ship course and speed:

- Ship heading: 045° + 9° = 054°
- Headwind along deck: 8 × cos(9°) = 7.9 m/s
- Target WOD: 25 knots = 12.9 m/s
- Ship speed needed: 12.9 - 7.9 = 5.0 m/s (9.7 knots)

## Mission File Structure

### Weather Configuration

Set a nonzero wind at ground level. The `dir` field is the direction the wind blows toward in degrees, the opposite of the direction it comes from.

```lua
["weather"] = {
    ["atmosphere_type"] = 0,
    ["wind"] = {
        ["atGround"] = {
            ["speed"] = 10,  -- m/s (approximately 19.4 knots)
            ["dir"] = 225,   -- Wind FROM 045 degrees (northeast)
        },
        ["at2000"] = {
            ["speed"] = 12,
            ["dir"] = 230,
        },
        ["at8000"] = {
            ["speed"] = 15,
            ["dir"] = 235,
        },
    },
    -- other weather fields...
},
```

### Ship Group Structure

Ships are placed in `coalition.[side].country[n].ship.group`. Each ship group contains units and a route.

```lua
["coalition"] = {
    ["blue"] = {
        ["country"] = {
            [1] = {
                ["id"] = 80,  -- CJTF Blue
                ["name"] = "CJTF Blue",
                ["ship"] = {
                    ["group"] = {
                        [1] = {
                            -- Carrier Strike Group definition here
                        },
                    },
                },
            },
        },
    },
},
```

## Complete CSG Group Definition

This example places the carrier at (x, y) with escorts around it. All ships share the same route to hold formation.

```lua
[1] = {
    ["groupId"] = 100,
    ["name"] = "CVN-74 Stennis CSG",
    ["hidden"] = false,
    ["units"] = {
        -- Carrier (center of formation)
        [1] = {
            ["unitId"] = 101,
            ["name"] = "CVN-74 John C. Stennis",
            ["type"] = "Stennis",
            ["skill"] = "Excellent",
            ["x"] = -200000,     -- Center position X
            ["y"] = 500000,      -- Center position Y
            ["heading"] = 0.942, -- Heading in radians (54°: 45° wind + 9° angled deck offset)
            ["frequency"] = 254700000,  -- 254.7 MHz AM
            ["modulation"] = 0,
        },
        -- Ticonderoga cruiser (3 nm ahead, 1 nm starboard)
        [2] = {
            ["unitId"] = 102,
            ["name"] = "CG-47 Ticonderoga",
            ["type"] = "TICONDEROG",
            ["skill"] = "Excellent",
            ["x"] = -198236,
            ["y"] = 505586,
            ["heading"] = 0.942,
        },
        -- Arleigh Burke #1 (1 nm ahead, 3 nm port)
        [3] = {
            ["unitId"] = 103,
            ["name"] = "DDG-51 Arleigh Burke",
            ["type"] = "USS_Arleigh_Burke_IIa",
            ["skill"] = "Excellent",
            ["x"] = -194414,
            ["y"] = 498236,
            ["heading"] = 0.942,
        },
        -- Arleigh Burke #2 (3 nm starboard)
        [4] = {
            ["unitId"] = 104,
            ["name"] = "DDG-52 Barry",
            ["type"] = "USS_Arleigh_Burke_IIa",
            ["skill"] = "Excellent",
            ["x"] = -204496,
            ["y"] = 503266,
            ["heading"] = 0.942,
        },
        -- Oliver Hazard Perry frigate (4 nm astern)
        [5] = {
            ["unitId"] = 105,
            ["name"] = "FFG-7 Oliver Hazard Perry",
            ["type"] = "PERRY",
            ["skill"] = "Excellent",
            ["x"] = -204354,
            ["y"] = 494007,
            ["heading"] = 0.942,
        },
    },
    ["x"] = -200000,
    ["y"] = 500000,
    ["route"] = {
        ["routeRelativeTOT"] = true,
        ["points"] = {
            -- See route section below
        },
    },
},
```

## Route Configuration

The carrier group needs a looped route, such as a racetrack or box, with the longest leg oriented into the wind.

### Waypoint Structure

```lua
["route"] = {
    ["routeRelativeTOT"] = true,
    ["points"] = {
        -- Waypoint 1: Starting position
        [1] = {
            ["alt"] = 0,
            ["type"] = "Turning Point",
            ["action"] = "Turning Point",
            ["x"] = -200000,
            ["y"] = 500000,
            ["speed"] = 5.4,              -- m/s (~10.5 knots to achieve 30kt WOD)
            ["speed_locked"] = true,
            ["ETA"] = 0,
            ["ETA_locked"] = true,
            ["task"] = {
                ["id"] = "ComboTask",
                ["params"] = {
                    ["tasks"] = {
                        -- TACAN, ICLS, Frequency tasks here (see below)
                    },
                },
            },
        },
        -- Waypoint 2: End of into-wind leg (~50 nm / 92 km)
        [2] = {
            ["alt"] = 0,
            ["type"] = "Turning Point",
            ["action"] = "Turning Point",
            ["x"] = -200000 + 65000,      -- 50 nm into the wind (NE)
            ["y"] = 500000 + 65000,
            ["speed"] = 5.4,
            ["speed_locked"] = true,
            ["ETA"] = 0,
            ["ETA_locked"] = false,
            ["task"] = {
                ["id"] = "ComboTask",
                ["params"] = {
                    ["tasks"] = {},
                },
            },
        },
        -- Waypoint 3: Turn point (crosswind leg)
        [3] = {
            ["alt"] = 0,
            ["type"] = "Turning Point",
            ["action"] = "Turning Point",
            ["x"] = -200000 + 65000 + 18500,  -- 10 nm crosswind
            ["y"] = 500000 + 65000 - 18500,
            ["speed"] = 7.7,              -- Faster during non-ops (~15 knots)
            ["speed_locked"] = true,
            ["ETA"] = 0,
            ["ETA_locked"] = false,
            ["task"] = {
                ["id"] = "ComboTask",
                ["params"] = {
                    ["tasks"] = {},
                },
            },
        },
        -- Waypoint 4: Return leg start
        [4] = {
            ["alt"] = 0,
            ["type"] = "Turning Point",
            ["action"] = "Turning Point",
            ["x"] = -200000 + 18500,
            ["y"] = 500000 - 18500,
            ["speed"] = 7.7,
            ["speed_locked"] = true,
            ["ETA"] = 0,
            ["ETA_locked"] = false,
            ["task"] = {
                ["id"] = "ComboTask",
                ["params"] = {
                    ["tasks"] = {},
                },
            },
        },
        -- Waypoint 5: Close the loop (back to start area)
        [5] = {
            ["alt"] = 0,
            ["type"] = "Turning Point",
            ["action"] = "Turning Point",
            ["x"] = -200000,
            ["y"] = 500000,
            ["speed"] = 5.4,
            ["speed_locked"] = true,
            ["ETA"] = 0,
            ["ETA_locked"] = false,
            ["task"] = {
                ["id"] = "ComboTask",
                ["params"] = {
                    ["tasks"] = {},
                },
            },
        },
    },
},
```

## Carrier Systems Configuration

Configure TACAN, ICLS, Link 4, and ACLS as waypoint tasks on the first waypoint, each referencing the carrier's `unitId`. Set the carrier's ATC radio frequency (`frequency` in Hz and `modulation = 0` for AM) on the carrier unit itself, or with a `SetFrequency` task.

> ⚠️ Changing a carrier's route at runtime with `controller:setTask()` turns off TACAN, ICLS, Link 4, and ACLS. A script that updates the carrier's route must re-issue `ActivateBeacon`, `ActivateICLS`, `ActivateLink4`, `ActivateACLS`, and `SetFrequency` after every route change.

### TACAN Configuration

Aircraft use the carrier's TACAN beacon to find the ship. TACAN shows the bearing and distance to the carrier. Use channel 74X for CVN-74 Stennis (matching its hull number).

TACAN frequency calculation for channel 74X:

- X-mode channels 64-126: frequency = 1151 + channel - 64 = 1151 + 74 - 64 = 1161 MHz = 1161000000 Hz

```lua
{
    ["enabled"] = true,
    ["auto"] = false,
    ["id"] = "WrappedAction",
    ["number"] = 1,
    ["params"] = {
        ["action"] = {
            ["id"] = "ActivateBeacon",
            ["params"] = {
                ["type"] = 4,           -- BEACON_TYPE_TACAN
                ["system"] = 3,         -- TACAN system
                ["name"] = "Stennis",
                ["callsign"] = "STN",
                ["frequency"] = 1161000000,  -- 1161 MHz (Channel 74X)
                ["channel"] = 74,
                ["modeChannel"] = "X",
                ["AA"] = false,
                ["bearing"] = true,
                ["unitId"] = 101,
            },
        },
    },
},
```

### ICLS Configuration

The Instrument Carrier Landing System (ICLS) provides glideslope and localizer guidance. ICLS channels range from 1 to 20. This recipe uses channel 4.

```lua
{
    ["enabled"] = true,
    ["auto"] = false,
    ["id"] = "WrappedAction",
    ["number"] = 2,
    ["params"] = {
        ["action"] = {
            ["id"] = "ActivateICLS",
            ["params"] = {
                ["type"] = 131584,    -- ICLS type constant
                ["channel"] = 4,
                ["unitId"] = 101,
                ["name"] = "Stennis",
            },
        },
    },
},
```

### Link 4 and ACLS Configuration

Link 4 carries carrier datalink and Automatic Carrier Landing System (ACLS) guidance for aircraft such as the F/A-18C and F-14.

```lua
{
    ["enabled"] = true,
    ["auto"] = false,
    ["id"] = "WrappedAction",
    ["number"] = 3,
    ["params"] = {
        ["action"] = {
            ["id"] = "ActivateLink4",
            ["params"] = {
                ["unitId"] = 101,
                ["frequency"] = 336000000,  -- 336.0 MHz
                ["name"] = "Stennis",
            },
        },
    },
},
{
    ["enabled"] = true,
    ["auto"] = false,
    ["id"] = "WrappedAction",
    ["number"] = 4,
    ["params"] = {
        ["action"] = {
            ["id"] = "ActivateACLS",
            ["params"] = {
                ["unitId"] = 101,
                ["name"] = "Stennis",
            },
        },
    },
},
```

### Radio Frequency Configuration

Set the carrier's ATC radio frequency on the carrier unit (`["frequency"] = 254700000`, `["modulation"] = 0` for 254.7 MHz AM, matching the [standardized comm plan](comm-plan.md)). If you re-task the carrier by script, also re-issue `SetFrequency`:

```lua
{
    ["enabled"] = true,
    ["auto"] = false,
    ["id"] = "WrappedAction",
    ["number"] = 5,
    ["params"] = {
        ["action"] = {
            ["id"] = "SetFrequency",
            ["params"] = {
                ["frequency"] = 254700000,  -- 254.7 MHz
                ["modulation"] = 0,         -- 0 = AM
                ["power"] = 10,
            },
        },
    },
},
```

## Complete First Waypoint Task Block

```lua
["task"] = {
    ["id"] = "ComboTask",
    ["params"] = {
        ["tasks"] = {
            [1] = {
                ["enabled"] = true,
                ["auto"] = false,
                ["id"] = "WrappedAction",
                ["number"] = 1,
                ["params"] = {
                    ["action"] = {
                        ["id"] = "ActivateBeacon",
                        ["params"] = {
                            ["type"] = 4,
                            ["system"] = 3,
                            ["name"] = "Stennis",
                            ["callsign"] = "STN",
                            ["frequency"] = 1161000000,
                            ["channel"] = 74,
                            ["modeChannel"] = "X",
                            ["AA"] = false,
                            ["bearing"] = true,
                            ["unitId"] = 101,
                        },
                    },
                },
            },
            [2] = {
                ["enabled"] = true,
                ["auto"] = false,
                ["id"] = "WrappedAction",
                ["number"] = 2,
                ["params"] = {
                    ["action"] = {
                        ["id"] = "ActivateICLS",
                        ["params"] = {
                            ["type"] = 131584,
                            ["channel"] = 4,
                            ["unitId"] = 101,
                            ["name"] = "Stennis",
                        },
                    },
                },
            },
            [3] = {
                ["enabled"] = true,
                ["auto"] = false,
                ["id"] = "WrappedAction",
                ["number"] = 3,
                ["params"] = {
                    ["action"] = {
                        ["id"] = "ActivateLink4",
                        ["params"] = {
                            ["unitId"] = 101,
                            ["frequency"] = 336000000,
                            ["name"] = "Stennis",
                        },
                    },
                },
            },
            [4] = {
                ["enabled"] = true,
                ["auto"] = false,
                ["id"] = "WrappedAction",
                ["number"] = 4,
                ["params"] = {
                    ["action"] = {
                        ["id"] = "ActivateACLS",
                        ["params"] = {
                            ["unitId"] = 101,
                            ["name"] = "Stennis",
                        },
                    },
                },
            },
        },
    },
},
```

## Formation Geometry

The following diagram illustrates escort positioning relative to the carrier:

```
                    Wind Direction (FROM)
                           ↓
                         045°
                           
        CG Yorktown                    CG Ticonderoga
            ●                               ●
             \                             /
              \         7 nm             /
               \                        /
                \                      /
    DDG Barry    \                    /    DDG Arleigh Burke
        ●─────────●──────────────────●─────────●
        6 nm      │     STENNIS      │      6 nm
                  │        ▲         │
                  │    (center)      │
                  │                  │
                  │                  │
                  │                  │
                  │      10 nm       │
                  │                  │
                  ●                  
           DDG John Paul Jones
               (astern)
```

## Distance Conversions

| Distance     | Nautical Miles | Meters   |
| ------------ | -------------- | -------- |
| Close escort | 5 nm           | 9,260 m  |
| Standard     | 7 nm           | 12,964 m |
| Wide         | 10 nm          | 18,520 m |
| Maximum      | 12 nm          | 22,224 m |

## Speed Conversions

| Speed            | Knots | m/s      |
| ---------------- | ----- | -------- |
| Minimum steerage | 5 kt  | 2.6 m/s  |
| Cruise           | 12 kt | 6.2 m/s  |
| Flight ops       | 15 kt | 7.7 m/s  |
| High speed       | 20 kt | 10.3 m/s |
| Flank            | 30 kt | 15.4 m/s |

## Rescue Helicopter (Plane Guard)

During flight operations, an SH-60B plane guard helicopter holds station on the carrier's starboard side, clear of the Case I pattern (break, downwind, and approach are all on the port side).

### Helicopter Position

The plane guard helicopter maintains:

| Parameter | Value                                                 |
| --------- | ----------------------------------------------------- |
| Altitude  | 91 meters (300 feet)                                  |
| Ahead     | 300 meters ahead of the carrier's bow                 |
| Starboard | 900 meters to starboard (right of the carrier course) |

### Following the Carrier

DCS does not have a "follow ship" task for helicopters. For a static carrier route, create a helicopter group whose waypoints mirror the carrier's route, offset to the starboard side, at the same speed as the carrier. (When a script steers the carrier dynamically, as in `CarrierOps.lua`, the script updates the helicopter's route periodically toward a lead point ahead of its station.)

The helicopter stays airborne for the whole of flight operations, so it needs `SetUnlimitedFuel` and `ROE = WEAPON_HOLD` on its first waypoint.

### Helicopter Group Definition

Place the helicopter group in `coalition.[side].country[n].helicopter.group`:

```lua
[1] = {
    ["groupId"] = 200,
    ["name"] = "Angel",
    ["task"] = "Transport",
    ["hidden"] = false,
    ["units"] = {
        [1] = {
            ["unitId"] = 201,
            ["name"] = "Angel-1",
            ["type"] = "SH-60B",
            ["skill"] = "Excellent",
            ["x"] = -200552,               -- 300 m ahead + 900 m starboard (at 54° heading)
            ["y"] = 500772,
            ["alt"] = 91,
            ["alt_type"] = "RADIO",
            ["speed"] = 5.0,               -- Match carrier speed
            ["heading"] = 0.942,           -- Match carrier heading (54°)
            ["psi"] = -0.942,
            ["onboard_num"] = "001",
            ["callsign"] = {
                [1] = 9,                   -- Callsign group (9 = custom)
                [2] = 1,
                [3] = 1,
                ["name"] = "Angel11",
            },
            ["payload"] = {
                ["pylons"] = {},
                ["fuel"] = 1000,
                ["flare"] = 30,
                ["chaff"] = 30,
                ["gun"] = 100,
            },
        },
    },
    ["x"] = -200552,
    ["y"] = 500772,
    ["communication"] = true,
    ["frequency"] = 254.7,
    ["modulation"] = 0,
    ["route"] = {
        ["routeRelativeTOT"] = true,
        ["points"] = {
            -- Waypoints mirror carrier route with starboard offset
        },
    },
},
```

### Helicopter Route Waypoints

Each helicopter waypoint is the matching carrier waypoint plus a starboard-side offset. The offset depends on the carrier's heading at that waypoint.

`x` is north and `y` is east. For a carrier waypoint at (x, y) with heading θ (radians, clockwise from north), an offset of `ahead` meters forward and `starboard` meters to starboard is:

```
helo_x = carrier_x + (ahead × cos(θ)) - (starboard × sin(θ))
helo_y = carrier_y + (ahead × sin(θ)) + (starboard × cos(θ))
```

At heading 054° (0.942 rad), `cos(θ) = 0.588` and `sin(θ) = 0.809`. For 300 m ahead and 900 m starboard:

```
helo_x = carrier_x + 300×0.588 - 900×0.809 = carrier_x - 552
helo_y = carrier_y + 300×0.809 + 900×0.588 = carrier_y + 772
```

### Complete Helicopter Waypoint Example

```lua
["route"] = {
    ["routeRelativeTOT"] = true,
    ["points"] = {
        -- Waypoint 1: Starting position (starboard of carrier WP1)
        [1] = {
            ["alt"] = 91,
            ["alt_type"] = "RADIO",
            ["type"] = "Turning Point",
            ["action"] = "Turning Point",
            ["x"] = -200552,              -- 300 m ahead + 900 m starboard
            ["y"] = 500772,
            ["speed"] = 5.0,
            ["speed_locked"] = true,
            ["ETA"] = 0,
            ["ETA_locked"] = true,
            ["task"] = {
                ["id"] = "ComboTask",
                ["params"] = {
                    ["tasks"] = {
                        [1] = {
                            ["enabled"] = true,
                            ["auto"] = false,
                            ["id"] = "WrappedAction",
                            ["number"] = 1,
                            ["params"] = {
                                ["action"] = {
                                    ["id"] = "SetUnlimitedFuel",
                                    ["params"] = {
                                        ["value"] = true,
                                    },
                                },
                            },
                        },
                        [2] = {
                            ["enabled"] = true,
                            ["auto"] = false,
                            ["id"] = "WrappedAction",
                            ["number"] = 2,
                            ["params"] = {
                                ["action"] = {
                                    ["id"] = "Option",
                                    ["params"] = {
                                        ["name"] = 0,   -- ROE
                                        ["value"] = 4,  -- WEAPON_HOLD
                                    },
                                },
                            },
                        },
                    },
                },
            },
        },
        -- Waypoint 2: End of into-wind leg (starboard of carrier WP2)
        [2] = {
            ["alt"] = 91,
            ["alt_type"] = "RADIO",
            ["type"] = "Turning Point",
            ["action"] = "Turning Point",
            ["x"] = -200000 + 65000 - 552,
            ["y"] = 500000 + 65000 + 772,
            ["speed"] = 5.0,
            ["speed_locked"] = true,
            ["ETA"] = 0,
            ["ETA_locked"] = false,
            ["task"] = {
                ["id"] = "ComboTask",
                ["params"] = {
                    ["tasks"] = {},
                },
            },
        },
        -- Continue mirroring all carrier waypoints with offset...
        -- Waypoint 3, 4, 5 follow the same pattern
    },
},
```

## Checklist

Before finalizing the CSG setup, verify:

- [ ] Wind `atGround` speed is nonzero (or the carrier steams fast enough to make 25 knots WOD on its own)
- [ ] Carrier heading is into the wind plus 9° for the angled deck
- [ ] Ship speed + headwind along deck ≈ 25 knots (12.9 m/s) for WOD
- [ ] TACAN activated with channel 74X, frequency 1161000000 Hz, and `unitId`
- [ ] ICLS activated with channel 4 and `unitId`
- [ ] Link 4 (336.0 MHz) and ACLS activated with `unitId`
- [ ] Radio frequency set to 254.7 MHz AM (`254700000` Hz)
- [ ] Scripted route changes re-issue TACAN, ICLS, Link 4, ACLS, and `SetFrequency`
- [ ] Route forms a closed loop with longest leg into the wind
- [ ] Escorts placed 3-4 nm from the carrier (in one group for a static route, or separate groups if scripted)
- [ ] SH-60B plane guard holds station on the starboard side (clear of the Case I pattern) at 300 ft
- [ ] Plane guard has `SetUnlimitedFuel` and `ROE = WEAPON_HOLD`
- [ ] All `groupId` and `unitId` values are unique within the mission

## See Also

- [Mission File Schema](../mission/mission-file-schema.md) - Complete mission file reference
- [Sea Units](../units/sea.md) - Naval unit type strings and capabilities
- [Helicopters](../units/helicopters/index.md) - Helicopter unit type strings
- [AI Commands](../scripting/reference/ai/commands.md) - ActivateBeacon, ActivateICLS reference
- [AI Enums](../scripting/reference/enums/ai.md) - Beacon type and system constants
