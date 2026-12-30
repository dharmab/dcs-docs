# Aerial Refueling Tanker Setup

This recipe creates tankers by editing the mission [Lua](https://www.lua.org/about.html) file. A tanker flies a racetrack, broadcasts a TACAN beacon for navigation, and refuels aircraft that request it.

## Overview

A tanker aircraft requires:

| Component            | Purpose                                                                        |
| -------------------- | ------------------------------------------------------------------------------ |
| Aircraft Group       | A tanker-capable aircraft (KC-135, KC-135MPRS, KC-130, S-3B Tanker, or IL-78M) |
| Tanker Task          | Activates aerial refueling capability                                          |
| TACAN Beacon         | Allows aircraft without radar to navigate to the tanker                        |
| Orbit Task           | Defines the refueling track                                                    |
| Unlimited Fuel       | Keeps the tanker from running out of fuel during long missions                 |
| Immortal / Invisible | Prevents enemy AI from targeting or destroying the tanker (optional)           |
| Radio Frequency      | Sets the communication frequency for tanker requests                           |

> ℹ️ In multiplayer, air-start tankers (at mission start or with `lateActivation = true` activated by script) rather than starting them from parking stands, where large AI aircraft can fail to spawn.

## Refueling System Compatibility

DCS models two aerial refueling systems. Each aircraft must use a tanker that matches its refueling system:

| Refueling System          | Tanker Aircraft                         | Receiver Aircraft                                                            |
| ------------------------- | --------------------------------------- | ---------------------------------------------------------------------------- |
| Probe-and-Drogue (Basket) | KC-130, KC-135MPRS, S-3B Tanker, IL-78M | F/A-18, F-14, AV-8B, Mirage, JF-17, Su-33, all refueling-capable helicopters |
| Flying Boom               | KC-135                                  | F-15, F-16, A-10, F-4                                                        |

> ⚠️ The KC-135MPRS (Multi-Point Refueling System) is a KC-135 variant with wing-mounted drogue pods. The real aircraft also has a functioning boom, but in DCS the KC-135MPRS refuels only probe-equipped aircraft. Use a standard KC-135 for boom receivers.

## Unit Type Strings

| Aircraft            | Type String   | Coalition    | Refueling System | Recommended Altitude             |
| ------------------- | ------------- | ------------ | ---------------- | -------------------------------- |
| KC-135 Stratotanker | `KC-135`      | Blue (NATO)  | Flying Boom      | 15,000-25,000 ft (4,572-7,620 m) |
| KC-135MPRS          | `KC135MPRS`   | Blue (NATO)  | Probe-and-Drogue | 18,000-25,000 ft (5,486-7,620 m) |
| KC-130 Hercules     | `KC130`       | Blue (NATO)  | Probe-and-Drogue | 15,000-20,000 ft (4,572-6,096 m) |
| S-3B Viking Tanker  | `S-3B Tanker` | Blue (NATO)  | Probe-and-Drogue | 8,000-15,000 ft (2,438-4,572 m)  |
| Il-78M Midas        | `IL-78M`      | Red (Russia) | Probe-and-Drogue | 20,000-25,000 ft (6,096-7,620 m) |

> ℹ️ The S-3B Tanker is typically used for carrier operations, giving the carrier air wing its own tanker.

> ⚠️ When supporting slow aircraft such as the A-10, configure the tanker to fly much slower, between 180 and 250 knots indicated airspeed. An A-10 with a combat load may not be able to catch or stay in formation with a tanker flying at typical jet speeds (350-400 knots).

## Orbit Pattern Selection

Use the Race-Track pattern for tankers. It flies two straight legs joined by turns, so receivers can join and refuel in level flight. A Circle keeps receivers in a constant turn. See [Orbit Task (Race-Track)](#orbit-task-race-track).

> ⚠️ Never use the Anchored pattern for a tanker. DCS has a bug where the tanker can leave its track and altitude while it refuels a player.

### Track Orientation

- Point the hot leg along the expected flow of receiver traffic, such as toward the target area, so receivers leave the tanker heading where they need to go
- Consider a track perpendicular to the threat axis so receivers refuel close to their operating area
- A typical leg length of 30-50 nm provides adequate time for refueling on each leg
- Keep both sides of the track clear of enemy air defenses and other traffic, such as a carrier's pattern, because DCS picks the turn direction
- Keep a carrier's recovery tanker over water, near the ship. Other tankers can fly over land

## Mission File Structure

Tanker aircraft are placed in `coalition.[side].country[n].plane.group`. Each group contains units and a route.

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
                            -- Tanker group definition here
                        },
                    },
                },
            },
        },
    },
},
```

## Complete KC-135 Tanker Group Definition

The following example creates a KC-135 fast-boom tanker ("Texaco") on a track at 20,000 feet, 280 KIAS (~198 m/s TAS), 270.5 MHz AM, and TACAN 100X (matching the [standardized comm plan](comm-plan.md)).

```lua
[1] = {
    ["groupId"] = 200,
    ["name"] = "Texaco",
    ["task"] = "Refueling",
    ["modulation"] = 0,           -- 0 = AM
    ["communication"] = true,
    ["frequency"] = 270.5,        -- MHz (fighter boom per comm plan)
    ["start_time"] = 0,
    ["uncontrolled"] = false,
    ["hidden"] = false,
    ["x"] = -200000,              -- Initial X position (meters)
    ["y"] = 550000,               -- Initial Y position (meters)
    ["units"] = {
        [1] = {
            ["unitId"] = 200,
            ["name"] = "Texaco-1",
            ["type"] = "KC-135",
            ["skill"] = "Excellent",
            ["x"] = -200000,
            ["y"] = 550000,
            ["alt"] = 6096,       -- 20,000 feet in meters
            ["alt_type"] = "BARO",
            ["speed"] = 198,      -- TAS in m/s (~280 KIAS at 20,000 ft)
            ["heading"] = 0,
            ["psi"] = 0,
            ["payload"] = {
                ["flare"] = 0,
                ["chaff"] = 0,
                ["fuel"] = 90700,
                ["gun"] = 0,
                ["pylons"] = {},
            },
            ["callsign"] = {
                [1] = 1,          -- Texaco
                [2] = 1,          -- 1
                [3] = 1,          -- 1 (full: "Texaco 11")
                ["name"] = "Texaco11",
            },
        },
    },
    ["route"] = {
        -- Route definition (see below)
    },
},
```

## Route Configuration

The route has two waypoints. Waypoint 1 is where the tanker spawns. The tanker, beacon, radio, and fuel tasks are assigned there. Waypoint 2 is the ARCP (Air Refueling Control Point), where the hot leg ends. The Orbit task is assigned there. In this example, waypoint 1 is at the start of the hot leg, so the tanker flies the hot leg first.

### Route Structure

```lua
["route"] = {
    ["routeRelativeTOT"] = true,
    ["points"] = {
        -- Waypoint 1: start of the hot leg
        [1] = {
            ["alt"] = 6096,           -- 20,000 feet in meters
            ["type"] = "Turning Point",
            ["action"] = "Turning Point",
            ["x"] = -200000,
            ["y"] = 550000,
            ["speed"] = 198,          -- TAS in m/s (~280 KIAS at 20,000 ft)
            ["speed_locked"] = true,
            ["ETA"] = 0,
            ["ETA_locked"] = true,
            ["task"] = {
                ["id"] = "ComboTask",
                ["params"] = {
                    ["tasks"] = {
                        -- Tanker, TACAN, Unlimited Fuel, Immortal, Invisible tasks here
                    },
                },
            },
        },
        -- Waypoint 2: the ARCP, at the end of the hot leg
        [2] = {
            ["alt"] = 6096,
            ["type"] = "Turning Point",
            ["action"] = "Turning Point",
            ["x"] = -120000,
            ["y"] = 550000,
            ["speed"] = 198,
            ["speed_locked"] = true,
            ["ETA"] = 0,
            ["ETA_locked"] = false,
            ["task"] = {
                ["id"] = "ComboTask",
                ["params"] = {
                    ["tasks"] = {
                        -- Orbit task here
                    },
                },
            },
        },
    },
},
```

## Waypoint Tasks

Each waypoint's tasks are in a `ComboTask` container. Assign these tasks at the first waypoint:

| #   | Task               | Purpose                                                    |
| --- | ------------------ | ---------------------------------------------------------- |
| 1   | `Tanker`           | Activates tanker functionality                             |
| 2   | `ActivateBeacon`   | Enables TACAN beacon                                       |
| 3   | `SetUnlimitedFuel` | Prevents fuel depletion                                    |
| 4   | `SetImmortal`      | Prevents the tanker from being destroyed (optional)        |
| 5   | `SetInvisible`     | Prevents enemy AI from targeting the tanker (optional)     |
| 6   | `SetFrequency`     | Overrides the group-level `frequency` if needed (optional) |

Assign the `Orbit` task at the second waypoint, which is the ARCP.

> ⚠️ When a script moves a tanker to a new track with `controller:setTask()`, include `{ id = "Tanker", params = {} }` in the same `ComboTask` as `Orbit` (otherwise the tanker may not answer "Intent to refuel"), and re-issue `ActivateBeacon` after `setTask()` because a new route can drop the TACAN beacon.

### Tanker Task

The Tanker task turns on the aircraft's refueling capability so it answers refueling requests.

```lua
{
    ["enabled"] = true,
    ["auto"] = true,
    ["id"] = "Tanker",
    ["number"] = 1,
    ["params"] = {},
},
```

### TACAN Beacon Configuration

The TACAN beacon lets receiving aircraft find the tanker with their TACAN. It is an `ActivateBeacon` command on the tanker's first waypoint.

| Field         | Value                                                                              |
| ------------- | ---------------------------------------------------------------------------------- |
| `type`        | `4` (`BEACON_TYPE_TACAN`)                                                          |
| `system`      | `4` (`TACAN_TANKER_MODE_X`) or `5` (`TACAN_TANKER_MODE_Y`), matching `modeChannel` |
| `channel`     | `1` to `126`                                                                       |
| `modeChannel` | `"X"` or `"Y"`                                                                     |
| `frequency`   | Hz, calculated from the channel and mode (see below)                               |
| `AA`          | `false`                                                                            |
| `bearing`     | `true`                                                                             |
| `callsign`    | Morse identifier, e.g. `"TXC"`                                                     |

TACAN has two modes, X and Y, each with channels 1 to 126, for 252 channels in total. Channels with the same number in different modes use different frequencies, so 33X and 33Y do not conflict.

The frequency of an X-mode channel is:

- Channels 1-63: 962 + channel - 1 MHz
- Channels 64-126: 1151 + channel - 64 MHz

For example, channel 100X is 1151 + 100 - 64 = 1187 MHz, so `frequency = 1187000000`. See [ActivateBeacon](../scripting/reference/ai/commands.md#activatebeacon) for Y-mode channels.

```lua
{
    ["enabled"] = true,
    ["auto"] = false,
    ["id"] = "WrappedAction",
    ["number"] = 2,
    ["params"] = {
        ["action"] = {
            ["id"] = "ActivateBeacon",
            ["params"] = {
                ["type"] = 4,
                ["system"] = 4,
                ["name"] = "Texaco",
                ["callsign"] = "TXC",
                ["frequency"] = 1187000000,  -- Channel 100X
                ["channel"] = 100,
                ["modeChannel"] = "X",
                ["AA"] = false,
                ["bearing"] = true,
            },
        },
    },
},
```

### Set Frequency Task

The `SetFrequency` command sets the radio frequency that players use to request a join-up with the tanker.

```lua
{
    ["enabled"] = true,
    ["auto"] = false,
    ["id"] = "WrappedAction",
    ["number"] = 3,
    ["params"] = {
        ["action"] = {
            ["id"] = "SetFrequency",
            ["params"] = {
                ["frequency"] = 251000000,  -- 251 MHz (common tanker frequency)
                ["modulation"] = 0,         -- 0 = AM
                ["power"] = 10,
            },
        },
    },
},
```

### Orbit Task (Race-Track)

The Orbit task defines the tanker's track. `Race-Track` flies back and forth between `point` and `point2`. Set `point` to the ARCP and `point2` to the start of the hot leg.

The `speed` parameter is **true airspeed (TAS) in m/s**, not indicated airspeed (IAS). Below 11 km (~36,000 ft), convert target IAS (`knots × 0.514444`) to TAS at altitude `h` (meters) using the ISA troposphere density ratio:

```text
TAS = IAS / (1 - 2.25577e-5 × h)^2.12794
```

Without this conversion, the tanker flies slower than intended at altitude. For example, 280 KIAS (144 m/s) at 20,000 ft (6,096 m) is 198 m/s TAS.

This example continues the KC-135 route above: an 80 km (~43 nm) hot leg flown north from waypoint 1 into the ARCP at waypoint 2. In the mission file `x` is north and `y` is east.

```lua
{
    ["enabled"] = true,
    ["auto"] = false,
    ["id"] = "Orbit",
    ["number"] = 1,
    ["params"] = {
        ["pattern"] = "Race-Track",
        ["point"] = {                 -- ARCP, same as waypoint 2
            ["x"] = -120000,
            ["y"] = 550000,
        },
        ["point2"] = {                -- start of the hot leg, same as waypoint 1
            ["x"] = -200000,
            ["y"] = 550000,
        },
        ["speed"] = 198,              -- TAS in m/s (~280 KIAS at 20,000 ft)
        ["altitude"] = 6096,          -- 20,000 feet in meters
    },
},
```

DCS picks the direction and width of the turns. To estimate how far a turn reaches to either side of the track, calculate the diameter of a turn at 20° of bank:

```text
diameter = 2 × TAS² / (g × tan(bank))      TAS in m/s, g = 9.81 m/s²
```

For example, an S-3B at 250 KIAS and 8,000 ft flies at 145 m/s TAS, so its turns are about 6.5 nm (11.8 km) wide. The bank angle that DCS uses on a Race-Track has not been measured, so leave a margin.

### Unlimited Fuel Task

Enable unlimited fuel so the tanker does not run out of fuel before the mission ends.

```lua
{
    ["enabled"] = true,
    ["auto"] = false,
    ["id"] = "WrappedAction",
    ["number"] = 3,
    ["params"] = {
        ["action"] = {
            ["id"] = "SetUnlimitedFuel",
            ["params"] = {
                ["value"] = true,
            },
        },
    },
},
```

### Immortal Task

For a persistent support tanker, `SetImmortal` keeps the aircraft from being destroyed.

```lua
{
    ["enabled"] = true,
    ["auto"] = false,
    ["id"] = "WrappedAction",
    ["number"] = 4,
    ["params"] = {
        ["action"] = {
            ["id"] = "SetImmortal",
            ["params"] = {
                ["value"] = true,
            },
        },
    },
},
```

### Invisible Task

`SetInvisible` stops enemy AI fighters and SAMs from targeting the tanker.

```lua
{
    ["enabled"] = true,
    ["auto"] = false,
    ["id"] = "WrappedAction",
    ["number"] = 5,
    ["params"] = {
        ["action"] = {
            ["id"] = "SetInvisible",
            ["params"] = {
                ["value"] = true,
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
                ["auto"] = true,
                ["id"] = "Tanker",
                ["number"] = 1,
                ["params"] = {},
            },
            [2] = {
                ["enabled"] = true,
                ["auto"] = false,
                ["id"] = "WrappedAction",
                ["number"] = 2,
                ["params"] = {
                    ["action"] = {
                        ["id"] = "ActivateBeacon",
                        ["params"] = {
                            ["type"] = 4,
                            ["system"] = 4,
                            ["name"] = "Texaco",
                            ["callsign"] = "TXC",
                            ["frequency"] = 1187000000,
                            ["channel"] = 100,
                            ["modeChannel"] = "X",
                            ["AA"] = false,
                            ["bearing"] = true,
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
                        ["id"] = "SetUnlimitedFuel",
                        ["params"] = {
                            ["value"] = true,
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
                        ["id"] = "SetImmortal",
                        ["params"] = {
                            ["value"] = true,
                        },
                    },
                },
            },
            [5] = {
                ["enabled"] = true,
                ["auto"] = false,
                ["id"] = "WrappedAction",
                ["number"] = 5,
                ["params"] = {
                    ["action"] = {
                        ["id"] = "SetInvisible",
                        ["params"] = {
                            ["value"] = true,
                        },
                    },
                },
            },
        },
    },
},
```

## KC-135MPRS Example (Drogue-Equipped)

The KC-135MPRS is configured the same way as the KC-135. In DCS it provides only probe-and-drogue refueling, so it supports probe-equipped aircraft such as Navy and Marine jets but not boom receivers.

```lua
[1] = {
    ["groupId"] = 201,
    ["name"] = "Shell",
    ["task"] = "Refueling",
    ["modulation"] = 0,
    ["communication"] = true,
    ["frequency"] = 264,
    ["start_time"] = 0,
    ["uncontrolled"] = false,
    ["hidden"] = false,
    ["x"] = -180000,
    ["y"] = 520000,
    ["units"] = {
        [1] = {
            ["unitId"] = 201,
            ["name"] = "Shell-1",
            ["type"] = "KC135MPRS",
            ["skill"] = "Excellent",
            ["x"] = -180000,
            ["y"] = 520000,
            ["alt"] = 6706,       -- 22,000 feet
            ["alt_type"] = "BARO",
            ["speed"] = 154,      -- m/s (~300 knots)
            ["heading"] = 0,
            ["psi"] = 0,
            ["payload"] = {
                ["flare"] = 0,
                ["chaff"] = 0,
                ["fuel"] = 90700,
                ["gun"] = 0,
                ["pylons"] = {},
            },
            ["callsign"] = {
                [1] = 2,          -- Shell
                [2] = 1,
                [3] = 1,
                ["name"] = "Shell11",
            },
        },
    },
    ["route"] = {
        -- Same route structure as KC-135
    },
},
```

## KC-130 Example (Tactical Tanker)

The KC-130 flies at lower altitudes and speeds, which suits refueling helicopters and slower aircraft.

```lua
[1] = {
    ["groupId"] = 202,
    ["name"] = "Arco",
    ["task"] = "Refueling",
    ["modulation"] = 0,
    ["communication"] = true,
    ["frequency"] = 276,
    ["start_time"] = 0,
    ["uncontrolled"] = false,
    ["hidden"] = false,
    ["x"] = -160000,
    ["y"] = 500000,
    ["units"] = {
        [1] = {
            ["unitId"] = 202,
            ["name"] = "Arco-1",
            ["type"] = "KC130",
            ["skill"] = "Excellent",
            ["x"] = -160000,
            ["y"] = 500000,
            ["alt"] = 5486,       -- 18,000 feet in meters
            ["alt_type"] = "BARO",
            ["speed"] = 154,      -- m/s (~300 knots)
            ["heading"] = 0,
            ["psi"] = 0,
            ["payload"] = {
                ["flare"] = 0,
                ["chaff"] = 0,
                ["fuel"] = 30000,
                ["gun"] = 0,
                ["pylons"] = {},
            },
            ["callsign"] = {
                [1] = 3,          -- Arco
                [2] = 1,
                [3] = 1,
                ["name"] = "Arco11",
            },
        },
    },
    ["route"] = {
        ["routeRelativeTOT"] = true,
        ["points"] = {
            [1] = {
                ["alt"] = 5486,
                ["type"] = "Turning Point",
                ["action"] = "Turning Point",
                ["x"] = -160000,
                ["y"] = 500000,
                ["speed"] = 154,
                ["speed_locked"] = true,
                ["ETA"] = 0,
                ["ETA_locked"] = true,
                ["task"] = {
                    ["id"] = "ComboTask",
                    ["params"] = {
                        ["tasks"] = {
                            [1] = {
                                ["enabled"] = true,
                                ["auto"] = true,
                                ["id"] = "Tanker",
                                ["number"] = 1,
                                ["params"] = {},
                            },
                            [2] = {
                                ["enabled"] = true,
                                ["auto"] = false,
                                ["id"] = "WrappedAction",
                                ["number"] = 2,
                                ["params"] = {
                                    ["action"] = {
                                        ["id"] = "ActivateBeacon",
                                        ["params"] = {
                                            ["type"] = 4,
                                            ["system"] = 4,
                                            ["name"] = "Arco",
                                            ["callsign"] = "ARC",
                                            ["frequency"] = 1160000000,  -- Channel 73X
                                            ["channel"] = 73,
                                            ["modeChannel"] = "X",
                                            ["AA"] = false,
                                            ["bearing"] = true,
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
                                        ["id"] = "SetFrequency",
                                        ["params"] = {
                                            ["frequency"] = 276000000,
                                            ["modulation"] = 0,
                                            ["power"] = 10,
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
                                        ["id"] = "SetUnlimitedFuel",
                                        ["params"] = {
                                            ["value"] = true,
                                        },
                                    },
                                },
                            },
                        },
                    },
                },
            },
            [2] = {
                ["alt"] = 5486,
                ["type"] = "Turning Point",
                ["action"] = "Turning Point",
                ["x"] = -100000,
                ["y"] = 500000,
                ["speed"] = 154,
                ["speed_locked"] = true,
                ["ETA"] = 0,
                ["ETA_locked"] = false,
                ["task"] = {
                    ["id"] = "ComboTask",
                    ["params"] = {
                        ["tasks"] = {
                            [1] = {
                                ["enabled"] = true,
                                ["auto"] = false,
                                ["id"] = "Orbit",
                                ["number"] = 1,
                                ["params"] = {
                                    ["pattern"] = "Race-Track",
                                    ["point"] = {             -- ARCP, same as this waypoint
                                        ["x"] = -100000,
                                        ["y"] = 500000,
                                    },
                                    ["point2"] = {            -- start of the hot leg, same as waypoint 1
                                        ["x"] = -160000,
                                        ["y"] = 500000,
                                    },
                                    ["speed"] = 154,
                                    ["altitude"] = 5486,
                                },
                            },
                        },
                    },
                },
            },
        },
    },
},
```

## S-3B Tanker Example (Carrier-Based)

The S-3B Tanker serves carrier air wings as a recovery tanker, flying at 8,000 feet and 250 KIAS (145 m/s TAS) beside the carrier's into-wind leg.

```lua
[1] = {
    ["groupId"] = 203,
    ["name"] = "Arco 2",
    ["task"] = "Refueling",
    ["modulation"] = 0,
    ["communication"] = true,
    ["frequency"] = 270.3,
    ["start_time"] = 0,
    ["uncontrolled"] = false,
    ["hidden"] = false,
    ["x"] = -150000,
    ["y"] = 480000,
    ["units"] = {
        [1] = {
            ["unitId"] = 203,
            ["name"] = "Arco 2-1",
            ["type"] = "S-3B Tanker",
            ["skill"] = "Excellent",
            ["x"] = -150000,
            ["y"] = 480000,
            ["alt"] = 2438,       -- 8,000 feet in meters
            ["alt_type"] = "BARO",
            ["speed"] = 145,      -- TAS in m/s (~250 KIAS at 8,000 ft)
            ["heading"] = 0,
            ["psi"] = 0,
            ["payload"] = {
                ["flare"] = 30,
                ["chaff"] = 30,
                ["fuel"] = 7813,
                ["gun"] = 0,
                ["pylons"] = {},
            },
            ["callsign"] = {
                [1] = 2,          -- Arco
                [2] = 2,
                [3] = 1,
                ["name"] = "Arco21",
            },
        },
    },
    ["route"] = {
        -- Orbit task at 2438 m (8,000 ft) and 145 m/s TAS, TACAN 103X (AR2, 1190000000 Hz)
    },
},
```

## IL-78M Example (REDFOR)

The Ilyushin Il-78M provides aerial refueling capability for Russian and allied aircraft.

```lua
[1] = {
    ["groupId"] = 210,
    ["name"] = "Midas",
    ["task"] = "Refueling",
    ["modulation"] = 0,
    ["communication"] = true,
    ["frequency"] = 132,
    ["start_time"] = 0,
    ["uncontrolled"] = false,
    ["hidden"] = false,
    ["x"] = 100000,
    ["y"] = 400000,
    ["units"] = {
        [1] = {
            ["unitId"] = 210,
            ["name"] = "Midas-1",
            ["type"] = "IL-78M",
            ["skill"] = "Excellent",
            ["x"] = 100000,
            ["y"] = 400000,
            ["alt"] = 7010,       -- 23,000 feet in meters
            ["alt_type"] = "BARO",
            ["speed"] = 154,      -- m/s (~300 knots)
            ["heading"] = 0,
            ["psi"] = 0,
            ["payload"] = {
                ["flare"] = 0,
                ["chaff"] = 0,
                ["fuel"] = 70000,
                ["gun"] = 0,
                ["pylons"] = {},
            },
            ["callsign"] = 605,   -- Numeric callsign for Russian aircraft
        },
    },
    ["route"] = {
        ["routeRelativeTOT"] = true,
        ["points"] = {
            [1] = {
                ["alt"] = 7010,
                ["type"] = "Turning Point",
                ["action"] = "Turning Point",
                ["x"] = 100000,
                ["y"] = 400000,
                ["speed"] = 154,
                ["speed_locked"] = true,
                ["ETA"] = 0,
                ["ETA_locked"] = true,
                ["task"] = {
                    ["id"] = "ComboTask",
                    ["params"] = {
                        ["tasks"] = {
                            [1] = {
                                ["enabled"] = true,
                                ["auto"] = true,
                                ["id"] = "Tanker",
                                ["number"] = 1,
                                ["params"] = {},
                            },
                            [2] = {
                                ["enabled"] = true,
                                ["auto"] = false,
                                ["id"] = "WrappedAction",
                                ["number"] = 2,
                                ["params"] = {
                                    ["action"] = {
                                        ["id"] = "ActivateBeacon",
                                        ["params"] = {
                                            ["type"] = 4,
                                            ["system"] = 4,
                                            ["name"] = "Midas",
                                            ["callsign"] = "MID",
                                            ["frequency"] = 1177000000,  -- Channel 90X
                                            ["channel"] = 90,
                                            ["modeChannel"] = "X",
                                            ["AA"] = false,
                                            ["bearing"] = true,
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
                                        ["id"] = "SetFrequency",
                                        ["params"] = {
                                            ["frequency"] = 132000000,
                                            ["modulation"] = 0,
                                            ["power"] = 10,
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
                                        ["id"] = "SetUnlimitedFuel",
                                        ["params"] = {
                                            ["value"] = true,
                                        },
                                    },
                                },
                            },
                        },
                    },
                },
            },
            [2] = {
                ["alt"] = 7010,
                ["type"] = "Turning Point",
                ["action"] = "Turning Point",
                ["x"] = 180000,
                ["y"] = 400000,
                ["speed"] = 154,
                ["speed_locked"] = true,
                ["ETA"] = 0,
                ["ETA_locked"] = false,
                ["task"] = {
                    ["id"] = "ComboTask",
                    ["params"] = {
                        ["tasks"] = {
                            [1] = {
                                ["enabled"] = true,
                                ["auto"] = false,
                                ["id"] = "Orbit",
                                ["number"] = 1,
                                ["params"] = {
                                    ["pattern"] = "Race-Track",
                                    ["point"] = {             -- ARCP, same as this waypoint
                                        ["x"] = 180000,
                                        ["y"] = 400000,
                                    },
                                    ["point2"] = {            -- start of the hot leg, same as waypoint 1
                                        ["x"] = 100000,
                                        ["y"] = 400000,
                                    },
                                    ["speed"] = 154,
                                    ["altitude"] = 7010,
                                },
                            },
                        },
                    },
                },
            },
        },
    },
},
```

## Tanker Callsigns

### NATO Callsigns (Array Format)

For BLUEFOR tankers, use the three-element array callsign format:

| Callsign Name | Index [1] | Example                             |
| ------------- | --------- | ----------------------------------- |
| Texaco        | 1         | `[1]=1, [2]=1, [3]=1` → "Texaco 11" |
| Arco          | 2         | `[1]=2, [2]=1, [3]=1` → "Arco 11"   |
| Shell         | 3         | `[1]=3, [2]=1, [3]=1` → "Shell 11"  |

DCS has only three tanker callsign names. A mission with more than three tankers must reuse a name with a different flight number (`[2]`), such as "Arco 21".

### Russian Callsigns (Numeric Format)

For REDFOR tankers, use a three-digit numeric callsign:

```lua
["callsign"] = 605,
```

## Common Tanker Frequencies

These are typical values. Missions that follow the [standardized comm plan](comm-plan.md) should use its tanker frequencies instead (270.1 basket, 270.3 recovery, 270.5 fighter boom, 270.7 heavy boom).

| Tanker Role    | Frequency | Notes             |
| -------------- | --------- | ----------------- |
| Primary Boom   | 251.0 MHz | KC-135            |
| Primary Drogue | 264.0 MHz | KC-135MPRS/KC-130 |
| Alternate      | 276.0 MHz | Secondary tanker  |
| Carrier Tanker | 290.0 MHz | S-3B Viking       |
| REDFOR         | 132.0 MHz | IL-78M            |

## Common TACAN Channels

| Tanker         | Channel | Frequency (Hz) |
| -------------- | ------- | -------------- |
| Primary Boom   | 100X    | 1187000000     |
| Primary Drogue | 101X    | 1188000000     |
| KC-130         | 73X     | 1160000000     |
| S-3B           | 75X     | 1162000000     |
| REDFOR         | 90X     | 1177000000     |

## Unit Conversions

| Measurement | Conversion |
| ----------- | ---------- |
| 25,000 ft   | 7,620 m    |
| 22,000 ft   | 6,706 m    |
| 20,000 ft   | 6,096 m    |
| 18,000 ft   | 5,486 m    |
| 15,000 ft   | 4,572 m    |
| 350 knots   | 180 m/s    |
| 300 knots   | 154 m/s    |
| 275 knots   | 141 m/s    |
| 250 knots   | 128 m/s    |
| 200 knots   | 103 m/s    |
| 50 nm       | 92,600 m   |
| 40 nm       | 74,080 m   |
| 30 nm       | 55,560 m   |

## Checklist

Before finalizing the tanker setup, verify:

- [ ] Aircraft type matches coalition (KC-135/KC-130/S-3B for Blue, IL-78M for Red)
- [ ] Aircraft type matches receiver refueling system (boom vs. drogue)
- [ ] Tanker task is enabled on first waypoint (`["id"] = "Tanker"`)
- [ ] TACAN beacon uses `["system"] = 4` (`TACAN_TANKER_MODE_X`), `["AA"] = false`, and a frequency that matches the channel
- [ ] TACAN channel is unique and doesn't conflict with other beacons
- [ ] Radio frequency is set via `SetFrequency` action
- [ ] `SetUnlimitedFuel` is enabled to prevent fuel depletion (plus `SetImmortal` and `SetInvisible` for persistent support tankers)
- [ ] Orbit `speed` is TAS in m/s (converted from target IAS at the orbit altitude)
- [ ] Orbit pattern is `Race-Track`
- [ ] Leg length is at least 30-50 nm (55-93 km)
- [ ] Waypoint 2 is at the ARCP, where the hot leg ends
- [ ] The Orbit task is assigned at waypoint 2, not waypoint 1
- [ ] Altitude is realistic for aircraft type (15,000-25,000 ft typical)
- [ ] Speed is appropriate for aircraft and expected receivers (~275-350 kts for KC-135 with fast jets, ~180-250 kts when supporting slow aircraft like A-10, ~300 kts for KC-130, ~250 kts for S-3B)
- [ ] The altitude of both waypoints matches the Orbit task's `altitude`
- [ ] The speed of both waypoints matches the Orbit task's `speed`
- [ ] All `groupId` and `unitId` values are unique within the mission

## Troubleshooting

### Tanker Not Responding to Requests

- Verify the Tanker task is enabled (`["enabled"] = true`)
- Check that the aircraft has reached its patrol altitude
- Check that you are on the correct radio frequency (AM band)
- Verify the receiver aircraft is compatible with the tanker's refueling system

### TACAN Not Appearing

- Verify `["system"] = 4` (`TACAN_TANKER_MODE_X`) or `5` (Y mode) is set, not `3` (`TACAN`)
- Check that `["frequency"]` matches the channel, mode, and `AA` flag (see [ActivateBeacon](../scripting/reference/ai/commands.md#activatebeacon))
- Check that the TACAN channel doesn't conflict with other beacons
- Verify the `ActivateBeacon` task is on the first waypoint

### Tanker Running Out of Fuel

- Add `SetUnlimitedFuel` command with `["value"] = true`
- Check that the task is on the first waypoint

### Receiver Cannot Connect

- Verify the receiver is compatible with the tanker's refueling system
- Boom receivers (F-15, F-16, A-10) need KC-135
- Probe receivers (F/A-18, AV-8B, Su-27) need KC-135MPRS, KC-130, S-3B, or IL-78M
- Check that the tanker is established on its track, not still flying to it

### Tanker Returning to Base

- Check that the orbit altitude in the task matches waypoint altitudes
- Verify speed settings are consistent between waypoints and orbit task
- Check that `SetUnlimitedFuel` is enabled

## See Also

- [AWACS Setup](awacs-setup.md) - Similar airborne support asset configuration
- [Carrier Strike Group Setup](csg-setup.md) - S-3B tanker in carrier operations context
- [Mission File Schema](../mission/mission-file-schema.md) - Complete mission file reference
- [AI Tasks](../scripting/reference/ai/tasks.md) - Tanker task reference
- [AI Commands](../scripting/reference/ai/commands.md) - ActivateBeacon, SetUnlimitedFuel reference
- [AI Enums](../scripting/reference/enums/ai.md) - Beacon type and system constants
- [Planes](../units/planes/index.md) - Tanker aircraft specifications
