# AI Air-to-Air Fighter Configuration

This recipe configures AI fighters for air-to-air roles by editing the mission [Lua](https://www.lua.org/about.html) file. It covers Combat Air Patrol, Fighter Sweep, Intercept, and Strike Escort.

For dynamic spawning of interceptors in response to player actions, see the [Dynamic Air Intercept Script](air-intercept-script.md). This recipe covers AI fighters placed in the mission file.

## Overview

An air-to-air AI group needs:

| Component      | Purpose                                               |
| -------------- | ----------------------------------------------------- |
| Aircraft Group | A fighter-capable aircraft with appropriate loadout   |
| Route          | Waypoints defining the patrol area or attack vector   |
| En-route Tasks | Engagement behavior (what targets to attack)          |
| AI Options     | Rules of engagement, radar usage, and combat behavior |

This recipe covers four scenarios:

| Scenario          | Purpose                            | Primary Task                 | Key Characteristic                       |
| ----------------- | ---------------------------------- | ---------------------------- | ---------------------------------------- |
| Combat Air Patrol | Defend an area from enemy aircraft | Orbit + EngageTargets        | Loiters on station                       |
| Fighter Sweep     | Clear enemy aircraft from an area  | EngageTargets (linear route) | Moves through hostile airspace           |
| Intercept         | Engage a specific known threat     | AttackGroup/AttackUnit       | Direct attack on designated target       |
| Strike Escort     | Protect a friendly group           | Escort                       | Maintains formation with protected group |

## Fighter Aircraft Type Strings

| Aircraft        | Type String     | Coalition | Role              | Radar Range |
| --------------- | --------------- | --------- | ----------------- | ----------- |
| F-15C Eagle     | `F-15C`         | Blue      | Air superiority   | Long        |
| F-16C Viper     | `F-16C_50`      | Blue      | Multirole         | Medium      |
| F/A-18C Hornet  | `FA-18C_hornet` | Blue      | Multirole         | Medium      |
| F-14B Tomcat    | `F-14B`         | Blue      | Fleet defense     | Long        |
| Su-27 Flanker   | `Su-27`         | Red       | Air superiority   | Long        |
| Su-33 Flanker-D | `Su-33`         | Red       | Carrier-based     | Long        |
| MiG-29A Fulcrum | `MiG-29A`       | Red       | Tactical fighter  | Medium      |
| MiG-29S Fulcrum | `MiG-29S`       | Red       | Improved tactical | Medium      |
| MiG-31 Foxhound | `MiG-31`        | Red       | Interceptor       | Very long   |
| Mirage 2000-5   | `Mirage 2000-5` | Blue      | Multirole         | Medium      |

## AI Options Reference

AI options control fighter behavior in combat. Set them via waypoint tasks using `WrappedAction` or via script using `controller:setOption()`.

### Rules of Engagement (ROE)

| Value | Constant                | Behavior                                                     |
| ----- | ----------------------- | ------------------------------------------------------------ |
| 0     | `WEAPON_FREE`           | Attack any detected enemy                                    |
| 1     | `OPEN_FIRE_WEAPON_FREE` | Attack enemies threatening friendlies while engaging at will |
| 2     | `OPEN_FIRE`             | Attack only enemies threatening friendlies                   |
| 3     | `RETURN_FIRE`           | Fire only when fired upon                                    |
| 4     | `WEAPON_HOLD`           | Do not fire weapons                                          |

For air-to-air, use `WEAPON_FREE` (0) for aggressive patrols or `OPEN_FIRE_WEAPON_FREE` (1) for escort missions.

### Reaction on Threat

| Value | Constant              | Behavior                   | Use Case               |
| ----- | --------------------- | -------------------------- | ---------------------- |
| 0     | `NO_REACTION`         | No defensive action        | Suicide attackers      |
| 1     | `PASSIVE_DEFENCE`     | Countermeasures only       | BVR-focused intercepts |
| 2     | `EVADE_FIRE`          | Maneuver + countermeasures | Standard dogfighting   |
| 3     | `BYPASS_AND_ESCAPE`   | Route around threats       | Non-combat transit     |
| 4     | `ALLOW_ABORT_MISSION` | RTB if situation critical  | Defensive CAP          |

Use `EVADE_FIRE` (2) for most combat scenarios.

### Radar Usage

| Value | Constant                 | Behavior                    |
| ----- | ------------------------ | --------------------------- |
| 0     | `NEVER`                  | Radar off (EMCON)           |
| 1     | `FOR_ATTACK_ONLY`        | Radar on only when engaging |
| 2     | `FOR_SEARCH_IF_REQUIRED` | Search when needed          |
| 3     | `FOR_CONTINUOUS_SEARCH`  | Radar always active         |

Use `FOR_CONTINUOUS_SEARCH` (3) for CAP and sweep missions. Use `FOR_ATTACK_ONLY` (1) for stealthy intercepts.

### Missile Attack Range

| Value | Constant            | Behavior                         | Tactical Use      |
| ----- | ------------------- | -------------------------------- | ----------------- |
| 0     | `MAX_RANGE`         | Fire at maximum range            | BVR engagement    |
| 1     | `NEZ_RANGE`         | Fire at no-escape zone           | Close-in fights   |
| 2     | `HALF_WAY_RMAX_NEZ` | Fire halfway between max and NEZ | Balanced approach |
| 3     | `TARGET_THREAT_EST` | Based on threat assessment       | Escort missions   |
| 4     | `RANDOM_RANGE`      | Random selection                 | Variety           |

### RTB Behavior

| Option               | Default   | Description                                                                                                                                                                                                  |
| -------------------- | --------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `RTB_ON_BINGO`       | `true`    | When the group reaches bingo fuel, it refuels from a tanker if one is available, and returns to base if not. `false`: never return for fuel. `2`: at bingo fuel, return to base without looking for a tanker |
| `RTB_ON_OUT_OF_AMMO` | `0` (off) | [Weapon flags](../scripting/reference/enums/ai.md#weapon-flags) value; RTB when the group runs out of that weapon type, e.g. `264241152` for all air-to-air missiles                                         |

Setting `RTB_ON_BINGO` to `false` and `RTB_ON_OUT_OF_AMMO` to `0` keeps the group fighting instead of heading home. Use this when finishing the fight matters more than bringing the aircraft back, such as carrier fighters defending against bombers: if the carrier is lost, they have nowhere to land.

## Combat Air Patrol (CAP)

CAP aircraft orbit a zone and engage hostile aircraft that enter detection range. CAP is the most common air defense configuration.

### Key Components

| Component                   | Purpose                                                             |
| --------------------------- | ------------------------------------------------------------------- |
| Orbit task                  | Defines the patrol pattern (use Race-Track for consistent coverage) |
| EngageTargets en-route task | Specifies what targets to attack                                    |
| Aggressive ROE              | WEAPON_FREE lets the flight engage any detected hostile             |
| Continuous radar            | Gives the longest detection range                                   |

### Complete CAP Example

This example creates a 2-ship F-15C CAP flight orbiting at 25,000 feet.

```lua
[1] = {
    ["groupId"] = 300,
    ["name"] = "Viper CAP",
    ["task"] = "CAP",
    ["modulation"] = 0,
    ["communication"] = true,
    ["frequency"] = 124,
    ["start_time"] = 0,
    ["uncontrolled"] = false,
    ["hidden"] = false,
    ["x"] = -100000,
    ["y"] = 500000,
    ["units"] = {
        [1] = {
            ["unitId"] = 300,
            ["name"] = "Viper-1",
            ["type"] = "F-15C",
            ["skill"] = "Excellent",
            ["x"] = -100000,
            ["y"] = 500000,
            ["alt"] = 7620,           -- 25,000 feet
            ["alt_type"] = "BARO",
            ["speed"] = 220,          -- m/s (~430 knots)
            ["heading"] = 0,
            ["psi"] = 0,
            ["payload"] = {
                ["flare"] = 60,
                ["chaff"] = 60,
                ["fuel"] = 6103,
                ["gun"] = 100,
                ["pylons"] = {
                    -- Configure A2A loadout - obtain CLSIDs from Mission Editor
                    -- F-15C typical: AIM-9M on pylons 1, 9, 11; AIM-120C on pylons 3-8
                },
            },
            ["callsign"] = {
                [1] = 1,              -- Enfield
                [2] = 1,
                [3] = 1,
                ["name"] = "Enfield11",
            },
        },
        [2] = {
            ["unitId"] = 301,
            ["name"] = "Viper-2",
            ["type"] = "F-15C",
            ["skill"] = "High",
            ["x"] = -100050,
            ["y"] = 499950,
            ["alt"] = 7620,
            ["alt_type"] = "BARO",
            ["speed"] = 220,
            ["heading"] = 0,
            ["psi"] = 0,
            ["payload"] = {
                ["flare"] = 60,
                ["chaff"] = 60,
                ["fuel"] = 6103,
                ["gun"] = 100,
                ["pylons"] = {},
            },
            ["callsign"] = {
                [1] = 1,
                [2] = 1,
                [3] = 2,
                ["name"] = "Enfield12",
            },
        },
    },
    ["route"] = {
        ["routeRelativeTOT"] = true,
        ["points"] = {
            [1] = {
                ["alt"] = 7620,
                ["type"] = "Turning Point",
                ["action"] = "Turning Point",
                ["x"] = -100000,
                ["y"] = 500000,
                ["speed"] = 220,
                ["speed_locked"] = true,
                ["ETA"] = 0,
                ["ETA_locked"] = true,
                ["task"] = {
                    ["id"] = "ComboTask",
                    ["params"] = {
                        ["tasks"] = {
                            -- EngageTargets en-route task
                            [1] = {
                                ["enabled"] = true,
                                ["auto"] = false,
                                ["id"] = "EngageTargets",
                                ["number"] = 1,
                                ["params"] = {
                                    ["targetTypes"] = {"Air"},
                                    ["priority"] = 0,
                                },
                            },
                            -- ROE: Weapon Free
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
                                            ["value"] = 0,  -- WEAPON_FREE
                                        },
                                    },
                                },
                            },
                            -- Radar: Continuous Search
                            [3] = {
                                ["enabled"] = true,
                                ["auto"] = false,
                                ["id"] = "WrappedAction",
                                ["number"] = 3,
                                ["params"] = {
                                    ["action"] = {
                                        ["id"] = "Option",
                                        ["params"] = {
                                            ["name"] = 3,   -- RADAR_USING
                                            ["value"] = 3,  -- FOR_CONTINUOUS_SEARCH
                                        },
                                    },
                                },
                            },
                            -- Reaction on Threat: Evade Fire
                            [4] = {
                                ["enabled"] = true,
                                ["auto"] = false,
                                ["id"] = "WrappedAction",
                                ["number"] = 4,
                                ["params"] = {
                                    ["action"] = {
                                        ["id"] = "Option",
                                        ["params"] = {
                                            ["name"] = 1,   -- REACTION_ON_THREAT
                                            ["value"] = 2,  -- EVADE_FIRE
                                        },
                                    },
                                },
                            },
                            -- Orbit task (Race-Track pattern)
                            [5] = {
                                ["enabled"] = true,
                                ["auto"] = false,
                                ["id"] = "Orbit",
                                ["number"] = 5,
                                ["params"] = {
                                    ["pattern"] = "Race-Track",
                                    ["point"] = {
                                        ["x"] = -100000,
                                        ["y"] = 500000,
                                    },
                                    ["point2"] = {
                                        ["x"] = -100000,
                                        ["y"] = 580000,  -- 80 km leg
                                    },
                                    ["speed"] = 220,
                                    ["altitude"] = 7620,
                                },
                            },
                        },
                    },
                },
            },
            [2] = {
                ["alt"] = 7620,
                ["type"] = "Turning Point",
                ["action"] = "Turning Point",
                ["x"] = -100000,
                ["y"] = 580000,
                ["speed"] = 220,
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
},
```

### Zone-Constrained CAP

To restrict engagement to a specific area, use `EngageTargetsInZone` instead of `EngageTargets`:

```lua
[1] = {
    ["enabled"] = true,
    ["auto"] = false,
    ["id"] = "EngageTargetsInZone",
    ["number"] = 1,
    ["params"] = {
        ["targetTypes"] = {"Air"},
        ["priority"] = 0,
        ["point"] = {
            ["x"] = -100000,
            ["y"] = 540000,
        },
        ["zoneRadius"] = 60000,  -- 60 km radius
    },
},
```

## Fighter Sweep

Fighter sweep aircraft fly a route through enemy territory and engage any hostile aircraft they encounter. Unlike CAP, sweep flights do not loiter in one area. They continue along their route.

### Key Components

| Component                   | Purpose                                              |
| --------------------------- | ---------------------------------------------------- |
| Linear multi-waypoint route | Leads the flight through hostile airspace            |
| EngageTargets en-route task | Stays active for the whole route                     |
| Aggressive settings         | WEAPON_FREE ROE, RTB disabled                        |
| EVADE_FIRE reaction         | The flight evades missiles, then continues its route |

### Fighter Sweep Example

This example creates a 4-ship sweep pushing 150 km into enemy territory.

```lua
[1] = {
    ["groupId"] = 400,
    ["name"] = "Sweep Flight",
    ["task"] = "Fighter Sweep",
    ["modulation"] = 0,
    ["communication"] = true,
    ["frequency"] = 127,
    ["start_time"] = 0,
    ["uncontrolled"] = false,
    ["hidden"] = false,
    ["x"] = -50000,
    ["y"] = 400000,
    ["units"] = {
        [1] = {
            ["unitId"] = 400,
            ["name"] = "Sweep-1",
            ["type"] = "F-16C_50",
            ["skill"] = "Excellent",
            ["x"] = -50000,
            ["y"] = 400000,
            ["alt"] = 7620,
            ["alt_type"] = "BARO",
            ["speed"] = 250,
            ["heading"] = 0,
            ["psi"] = 0,
            ["payload"] = {
                ["flare"] = 60,
                ["chaff"] = 60,
                ["fuel"] = 3249,
                ["gun"] = 100,
                ["pylons"] = {},  -- Configure A2A loadout
            },
            ["callsign"] = {
                [1] = 3,          -- Springfield
                [2] = 1,
                [3] = 1,
                ["name"] = "Springfield11",
            },
        },
        -- Add units 2-4 with similar configuration
    },
    ["route"] = {
        ["routeRelativeTOT"] = true,
        ["points"] = {
            [1] = {
                ["alt"] = 7620,
                ["type"] = "Turning Point",
                ["action"] = "Turning Point",
                ["x"] = -50000,
                ["y"] = 400000,
                ["speed"] = 250,
                ["speed_locked"] = true,
                ["ETA"] = 0,
                ["ETA_locked"] = true,
                ["task"] = {
                    ["id"] = "ComboTask",
                    ["params"] = {
                        ["tasks"] = {
                            -- EngageTargets
                            [1] = {
                                ["enabled"] = true,
                                ["auto"] = false,
                                ["id"] = "EngageTargets",
                                ["number"] = 1,
                                ["params"] = {
                                    ["targetTypes"] = {"Air"},
                                    ["priority"] = 0,
                                },
                            },
                            -- ROE: Weapon Free
                            [2] = {
                                ["enabled"] = true,
                                ["auto"] = false,
                                ["id"] = "WrappedAction",
                                ["number"] = 2,
                                ["params"] = {
                                    ["action"] = {
                                        ["id"] = "Option",
                                        ["params"] = {
                                            ["name"] = 0,
                                            ["value"] = 0,
                                        },
                                    },
                                },
                            },
                            -- Disable RTB on Bingo
                            [3] = {
                                ["enabled"] = true,
                                ["auto"] = false,
                                ["id"] = "WrappedAction",
                                ["number"] = 3,
                                ["params"] = {
                                    ["action"] = {
                                        ["id"] = "Option",
                                        ["params"] = {
                                            ["name"] = 6,    -- RTB_ON_BINGO
                                            ["value"] = false,
                                        },
                                    },
                                },
                            },
                            -- Disable RTB on Out of Ammo
                            [4] = {
                                ["enabled"] = true,
                                ["auto"] = false,
                                ["id"] = "WrappedAction",
                                ["number"] = 4,
                                ["params"] = {
                                    ["action"] = {
                                        ["id"] = "Option",
                                        ["params"] = {
                                            ["name"] = 10,   -- RTB_ON_OUT_OF_AMMO (weapon flags; 0 = off)
                                            ["value"] = 0,
                                        },
                                    },
                                },
                            },
                            -- Missile Attack: NEZ Range (close-in)
                            [5] = {
                                ["enabled"] = true,
                                ["auto"] = false,
                                ["id"] = "WrappedAction",
                                ["number"] = 5,
                                ["params"] = {
                                    ["action"] = {
                                        ["id"] = "Option",
                                        ["params"] = {
                                            ["name"] = 18,   -- MISSILE_ATTACK
                                            ["value"] = 1,   -- NEZ_RANGE
                                        },
                                    },
                                },
                            },
                        },
                    },
                },
            },
            -- Waypoint 2: First turn
            [2] = {
                ["alt"] = 7620,
                ["type"] = "Turning Point",
                ["action"] = "Turning Point",
                ["x"] = 0,
                ["y"] = 450000,
                ["speed"] = 250,
                ["speed_locked"] = true,
                ["ETA"] = 0,
                ["ETA_locked"] = false,
                ["task"] = {
                    ["id"] = "ComboTask",
                    ["params"] = {["tasks"] = {}},
                },
            },
            -- Waypoint 3: Deep penetration
            [3] = {
                ["alt"] = 7620,
                ["type"] = "Turning Point",
                ["action"] = "Turning Point",
                ["x"] = 50000,
                ["y"] = 500000,
                ["speed"] = 250,
                ["speed_locked"] = true,
                ["ETA"] = 0,
                ["ETA_locked"] = false,
                ["task"] = {
                    ["id"] = "ComboTask",
                    ["params"] = {["tasks"] = {}},
                },
            },
            -- Waypoint 4: Egress
            [4] = {
                ["alt"] = 7620,
                ["type"] = "Turning Point",
                ["action"] = "Turning Point",
                ["x"] = -50000,
                ["y"] = 400000,
                ["speed"] = 250,
                ["speed_locked"] = true,
                ["ETA"] = 0,
                ["ETA_locked"] = false,
                ["task"] = {
                    ["id"] = "ComboTask",
                    ["params"] = {["tasks"] = {}},
                },
            },
        },
    },
},
```

## Intercept

Intercept sends fighters directly at a known group or unit. Unlike CAP, which waits for targets, or sweep, which searches an area, intercept attacks a specific target.

### Using AttackGroup

For pre-planned intercepts where the target is known at mission start, use the `AttackGroup` main task:

```lua
["task"] = {
    ["id"] = "ComboTask",
    ["params"] = {
        ["tasks"] = {
            [1] = {
                ["enabled"] = true,
                ["auto"] = false,
                ["id"] = "AttackGroup",
                ["number"] = 1,
                ["params"] = {
                    ["groupId"] = 500,  -- Target group ID
                    ["weaponType"] = 264241152,  -- AAM (all air-to-air missiles)
                },
            },
            -- ROE: Weapon Free
            [2] = {
                ["enabled"] = true,
                ["auto"] = false,
                ["id"] = "WrappedAction",
                ["number"] = 2,
                ["params"] = {
                    ["action"] = {
                        ["id"] = "Option",
                        ["params"] = {
                            ["name"] = 0,
                            ["value"] = 0,
                        },
                    },
                },
            },
            -- Missile Attack: Max Range (BVR)
            [3] = {
                ["enabled"] = true,
                ["auto"] = false,
                ["id"] = "WrappedAction",
                ["number"] = 3,
                ["params"] = {
                    ["action"] = {
                        ["id"] = "Option",
                        ["params"] = {
                            ["name"] = 18,
                            ["value"] = 0,  -- MAX_RANGE
                        },
                    },
                },
            },
        },
    },
},
```

### Scripted Intercept

For dynamic intercepts triggered during mission execution, use the SSE to assign targets:

```lua
-- Get the interceptor group and target
local interceptors = Group.getByName("Alert Fighters")
local target = Group.getByName("Incoming Bombers")

if interceptors and target then
    local controller = interceptors:getController()

    -- Build the intercept task
    local interceptTask = {
        id = 'AttackGroup',
        params = {
            groupId = target:getID(),
            weaponType = 264241152,  -- AAM (all air-to-air missiles)
        }
    }

    -- Set options for aggressive BVR engagement
    controller:setOption(AI.Option.Air.id.ROE, AI.Option.Air.val.ROE.WEAPON_FREE)
    controller:setOption(AI.Option.Air.id.RADAR_USING, AI.Option.Air.val.RADAR_USING.FOR_CONTINUOUS_SEARCH)
    controller:setOption(AI.Option.Air.id.MISSILE_ATTACK, AI.Option.Air.val.MISSILE_ATTACK.MAX_RANGE)

    -- Issue the task (delay 1 second after spawn if newly created)
    controller:setTask(interceptTask)
end
```

## Strike Escort

Escort fighters protect a strike package from enemy aircraft. They maintain formation relative to the protected group and engage threats within a specified range.

### Escort Task Structure

```lua
[1] = {
    ["enabled"] = true,
    ["auto"] = false,
    ["id"] = "Escort",
    ["number"] = 1,
    ["params"] = {
        ["groupId"] = 600,           -- ID of group to escort
        ["engagementDistMax"] = 60000,  -- Max pursuit distance (60 km)
        ["targetTypes"] = {"Air"},   -- Only engage air threats
        ["pos"] = {
            ["x"] = -500,            -- 500m behind
            ["y"] = 300,             -- 300m above
            ["z"] = 1000,            -- 1000m to the side
        },
    },
},
```

### Complete Escort Example

```lua
[1] = {
    ["groupId"] = 350,
    ["name"] = "Escort Flight",
    ["task"] = "Escort",
    ["modulation"] = 0,
    ["communication"] = true,
    ["frequency"] = 130,
    ["start_time"] = 0,
    ["uncontrolled"] = false,
    ["hidden"] = false,
    ["x"] = -80000,
    ["y"] = 480000,
    ["units"] = {
        [1] = {
            ["unitId"] = 350,
            ["name"] = "Escort-1",
            ["type"] = "F-15C",
            ["skill"] = "Excellent",
            ["x"] = -80000,
            ["y"] = 480000,
            ["alt"] = 7620,
            ["alt_type"] = "BARO",
            ["speed"] = 200,
            ["heading"] = 0,
            ["psi"] = 0,
            ["payload"] = {
                ["flare"] = 60,
                ["chaff"] = 60,
                ["fuel"] = 6103,
                ["gun"] = 100,
                ["pylons"] = {},  -- Configure A2A loadout
            },
            ["callsign"] = {
                [1] = 2,          -- Springfield
                [2] = 1,
                [3] = 1,
                ["name"] = "Springfield11",
            },
        },
        [2] = {
            ["unitId"] = 351,
            ["name"] = "Escort-2",
            ["type"] = "F-15C",
            ["skill"] = "High",
            ["x"] = -80050,
            ["y"] = 479950,
            ["alt"] = 7620,
            ["alt_type"] = "BARO",
            ["speed"] = 200,
            ["heading"] = 0,
            ["psi"] = 0,
            ["payload"] = {
                ["flare"] = 60,
                ["chaff"] = 60,
                ["fuel"] = 6103,
                ["gun"] = 100,
                ["pylons"] = {},
            },
            ["callsign"] = {
                [1] = 2,
                [2] = 1,
                [3] = 2,
                ["name"] = "Springfield12",
            },
        },
    },
    ["route"] = {
        ["routeRelativeTOT"] = true,
        ["points"] = {
            [1] = {
                ["alt"] = 7620,
                ["type"] = "Turning Point",
                ["action"] = "Turning Point",
                ["x"] = -80000,
                ["y"] = 480000,
                ["speed"] = 200,
                ["speed_locked"] = true,
                ["ETA"] = 0,
                ["ETA_locked"] = true,
                ["task"] = {
                    ["id"] = "ComboTask",
                    ["params"] = {
                        ["tasks"] = {
                            -- Escort task
                            [1] = {
                                ["enabled"] = true,
                                ["auto"] = false,
                                ["id"] = "Escort",
                                ["number"] = 1,
                                ["params"] = {
                                    ["groupId"] = 600,  -- Strike package group ID
                                    ["engagementDistMax"] = 60000,
                                    ["targetTypes"] = {"Air"},
                                    ["pos"] = {
                                        ["x"] = -500,
                                        ["y"] = 300,
                                        ["z"] = 1000,
                                    },
                                },
                            },
                            -- ROE: Open Fire Weapon Free
                            [2] = {
                                ["enabled"] = true,
                                ["auto"] = false,
                                ["id"] = "WrappedAction",
                                ["number"] = 2,
                                ["params"] = {
                                    ["action"] = {
                                        ["id"] = "Option",
                                        ["params"] = {
                                            ["name"] = 0,
                                            ["value"] = 1,  -- OPEN_FIRE_WEAPON_FREE
                                        },
                                    },
                                },
                            },
                            -- Missile Attack: Target Threat Estimate
                            [3] = {
                                ["enabled"] = true,
                                ["auto"] = false,
                                ["id"] = "WrappedAction",
                                ["number"] = 3,
                                ["params"] = {
                                    ["action"] = {
                                        ["id"] = "Option",
                                        ["params"] = {
                                            ["name"] = 18,
                                            ["value"] = 3,  -- TARGET_THREAT_EST
                                        },
                                    },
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

## AI Skill and Difficulty

Most players find air-to-air combat difficult. Two to four enemy fighters are a fair challenge for a typical group, while a dozen will overwhelm even experienced pilots. Lean toward easier encounters so players have room to recover from mistakes.

### Skill Levels

The Mission Editor has four AI skill levels: Average, Good, High, and Excellent. Higher levels fly more aggressively and accurately, but even Excellent AI flies only about as well as a moderately skilled human player.

Use High and Excellent for enemy fighters. Below High, AI sometimes stops maneuvering or makes suicidal decisions mid-fight, which breaks immersion instead of making the fight easier. Excellent AI is highly consistent and becomes predictable after a few engagements, so mix High and Excellent within a flight (for example, lead at Excellent, wingmen at High). See [Mission Design Wisdom](../wisdom.md#ai-behavior).

Avoid the "Random" skill level. It can produce erratic behavior.

### Flight Size Guidelines

| Scenario         | Recommended Size                | Rationale            |
| ---------------- | ------------------------------- | -------------------- |
| Light opposition | 2 aircraft                      | Manageable threat    |
| Standard CAP     | 2-4 aircraft                    | Meaningful challenge |
| Major threat     | 4 aircraft                      | Difficult engagement |
| Boss fight       | 4 aircraft (all High/Excellent) | Climactic encounter  |

## Recommended Configurations

This table lists the AI options for each scenario:

| Scenario       | ROE                       | Threat Reaction     | Radar           | Missile Attack        | RTB Bingo | RTB Ammo    |
| -------------- | ------------------------- | ------------------- | --------------- | --------------------- | --------- | ----------- |
| Defensive CAP  | OPEN_FIRE (2)             | EVADE_FIRE (2)      | CONTINUOUS (3)  | HALF_WAY (2)          | true      | `264241152` |
| Aggressive CAP | WEAPON_FREE (0)           | EVADE_FIRE (2)      | CONTINUOUS (3)  | MAX_RANGE (0)         | false     | `0`         |
| Fighter Sweep  | WEAPON_FREE (0)           | EVADE_FIRE (2)      | CONTINUOUS (3)  | NEZ_RANGE (1)         | false     | `0`         |
| Intercept      | WEAPON_FREE (0)           | PASSIVE_DEFENCE (1) | ATTACK_ONLY (1) | MAX_RANGE (0)         | false     | `0`         |
| Strike Escort  | OPEN_FIRE_WEAPON_FREE (1) | EVADE_FIRE (2)      | CONTINUOUS (3)  | TARGET_THREAT_EST (3) | true      | `264241152` |

## Obtaining Weapon CLSIDs

To get weapon CLSIDs for the `pylons` table:

1. Open the DCS Mission Editor
2. Place the desired aircraft and configure its loadout
3. Save the mission
4. Open the `.miz` file (it's a ZIP archive)
5. Extract and open the `mission` file
6. Find the aircraft group and copy the `pylons` table with CLSIDs

Alternatively, read the default loadout `.lua` files in the DCS installation directory. They are in `MissionEditor\data\scripts\UnitPayloads\` and, for some modules, in `Mods\aircraft\<module>\UnitPayloads\`.
The [Dynamic Air Intercept Script](air-intercept-script.md) recipe contains example CLSID configurations for MiG-29A and Su-27 loadouts.

## Checklist

Before finalizing air-to-air configuration, verify:

- [ ] Aircraft type is fighter-capable (check its tasks in the [Aircraft Reference](../units/planes/index.md))
- [ ] ROE is appropriate for mission type (not WEAPON_HOLD)
- [ ] EngageTargets includes `"Air"` in targetTypes
- [ ] PROHIBIT_AA option is not set to true
- [ ] Radar usage is configured (CONTINUOUS_SEARCH for patrol)
- [ ] Skill level provides desired challenge (2-4 fighters at High/Excellent)
- [ ] Orbit pattern uses Race-Track for CAP (not Circle)
- [ ] Altitude appropriate for engagement (20,000-30,000 ft typical)
- [ ] Flight size is manageable (2-4 aircraft recommended)
- [ ] All groupId and unitId values are unique

## Troubleshooting

### Fighters Not Engaging

- Verify ROE is WEAPON_FREE or OPEN_FIRE_WEAPON_FREE
- Check that `targetTypes` includes `"Air"`
- Check that PROHIBIT_AA option is not set
- Confirm targets are within radar range

### Fighters Breaking Off Too Easily

- Set REACTION_ON_THREAT to EVADE_FIRE, not ALLOW_ABORT_MISSION
- If finishing the fight matters more than getting home, disable `RTB_ON_BINGO` and `RTB_ON_OUT_OF_AMMO` (see [RTB Behavior](#rtb-behavior))
- Check fuel load is sufficient for mission duration

### Fighters Ignoring Bandits

- Verify radar usage is FOR_CONTINUOUS_SEARCH
- Check EngageTargets task is enabled
- Check that priority is 0 (highest)

### Fighters Wasting Missiles at Long Range

- Set MISSILE_ATTACK to NEZ_RANGE or HALF_WAY_RMAX_NEZ
- Or set MISSILE_ATTACK to TARGET_THREAT_EST, which picks the launch range from a threat assessment

### CAP Leaving Station

- Verify Orbit task altitude matches waypoint altitude
- Check that Orbit speed matches waypoint speed
- Check that orbit point coordinates are within the waypoint route

### Escort Not Protecting Strike Package

- Verify groupId references the correct strike group
- Check engagementDistMax is large enough (40-60 km)
- Check that targetTypes includes the expected threat types

## See Also

- [AI Tasks Reference](../scripting/reference/ai/tasks.md) - Complete task documentation
- [AI Options Reference](../scripting/reference/ai/options.md) - All AI option values
- [AI Commands Reference](../scripting/reference/ai/commands.md) - Instant AI commands
- [Dynamic Air Intercept Script](air-intercept-script.md) - Scripted spawning system
- [AWACS Setup](awacs-setup.md) - Early warning and datalink configuration
- [Aircraft Reference](../units/planes/index.md) - Aircraft types and loadouts
- [Mission Design Wisdom](../wisdom.md) - Difficulty balancing guidance
