# JTAC Setup Guide

This recipe configures AI Joint Terminal Attack Controllers (JTACs) and Forward Air Controllers (FACs) by editing the mission [Lua](https://www.lua.org/about.html) file. A JTAC provides target coordinates, laser designation, and smoke marks for Close Air Support (CAS).

> ℹ️ Line of sight, range, and unit type affect whether a JTAC designates its target. Ground units need a clear line of sight to the target. UAVs designate more reliably because they see the target from altitude.

## Overview

A JTAC needs:

| Component              | Purpose                                                    |
| ---------------------- | ---------------------------------------------------------- |
| JTAC Unit              | A ground vehicle or aircraft capable of target designation |
| FAC Task               | Either FAC-Assign Group or FAC-Engage Group                |
| Callsign and Frequency | Radio settings for player communication                    |
| Target Group           | Enemy units for the JTAC to designate                      |
| EPLRS (optional)       | Datalink for target coordinates                            |

## JTAC-Capable Units

### Ground Units

Ground JTACs must be armed vehicles with optical targeting systems. Unarmed vehicles cannot reliably designate targets, and neither can infantry at night.

| Unit               | Type ID                | Notes                                      |
| ------------------ | ---------------------- | ------------------------------------------ |
| M1045 HMMWV TOW    | `M1045 HMMWV TOW`      | Good optical system, ~4 km effective range |
| M1134 Stryker ATGM | `M1134 Stryker ATGM`   | Superior optics, recommended for night ops |
| M1043 HMMWV        | `M1043 HMMWV Armament` | Armed Humvee, shorter range                |

> ⚠️ For night missions requiring IR pointer designation, use the M1134 Stryker ATGM. Other ground units are unreliable at night.

### UAV Units

UAVs are the most reliable JTACs because their altitude keeps targets in line of sight. Set the aircraft task to AFAC (Armed Forward Air Controller).

| Unit           | Type ID          | Notes                                  |
| -------------- | ---------------- | -------------------------------------- |
| MQ-9 Reaper    | `MQ-9 Reaper`    | Recommended for JTAC, superior sensors |
| MQ-1A Predator | `RQ-1A Predator` | Lighter payload, still effective       |

## Mission File Structure

Ground JTACs are placed in `coalition.[side].country[n].vehicle.group`. UAV JTACs are placed in `coalition.[side].country[n].plane.group`.

```lua
["coalition"] = {
    ["blue"] = {
        ["country"] = {
            [1] = {
                ["id"] = 80,  -- CJTF Blue
                ["name"] = "CJTF Blue",
                ["vehicle"] = {
                    ["group"] = {
                        [1] = {
                            -- Ground JTAC group here
                        },
                    },
                },
                ["plane"] = {
                    ["group"] = {
                        [1] = {
                            -- UAV JTAC group here
                        },
                    },
                },
            },
        },
    },
},
```

---

## Ground JTAC Setup

### Group Definition

The following example creates a ground JTAC using an M1045 HMMWV TOW.

```lua
[1] = {
    ["groupId"] = 500,
    ["name"] = "Axeman",
    ["task"] = "Ground Nothing",
    ["start_time"] = 0,
    ["visible"] = false,      -- Set true for debugging, false for production
    ["hidden"] = false,
    ["x"] = -100000,
    ["y"] = 500000,
    ["units"] = {
        [1] = {
            ["unitId"] = 500,
            ["name"] = "Axeman-1",
            ["type"] = "M1045 HMMWV TOW",
            ["skill"] = "Excellent",
            ["x"] = -100000,
            ["y"] = 500000,
            ["heading"] = 0,
            ["playerCanDrive"] = false,
        },
    },
    ["route"] = {
        ["points"] = {
            [1] = {
                ["x"] = -100000,
                ["y"] = 500000,
                ["type"] = "Turning Point",
                ["action"] = "Off Road",
                ["speed"] = 0,
                ["ETA"] = 0,
                ["ETA_locked"] = true,
                ["formation_template"] = "",
                ["task"] = {
                    ["id"] = "ComboTask",
                    ["params"] = {
                        ["tasks"] = {
                            -- JTAC tasks defined below
                        },
                    },
                },
            },
        },
    },
},
```

### Waypoint Tasks for Ground JTAC

The first waypoint must include:

| #   | Task                              | Purpose                                       |
| --- | --------------------------------- | --------------------------------------------- |
| 1   | `SetCallsign`                     | JTAC callsign for radio menu                  |
| 2   | `SetFrequency`                    | Radio frequency for communication             |
| 3   | `FAC-Engage Group`                | Or FAC-Assign Group - Target designation task |
| 4   | `SetInvisible (optional)`         | Prevent JTAC from being killed                |
| 5   | `SetImmortal (optional)`          | Additional protection                         |
| 6   | `Option: Weapons Hold (optional)` | Prevent JTAC from engaging targets directly   |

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
                        ["id"] = "SetCallsign",
                        ["params"] = {
                            ["callname"] = 1,     -- JTAC callsign index
                            ["number"] = 1,       -- Flight number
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
                        ["id"] = "SetFrequency",
                        ["params"] = {
                            ["frequency"] = 133000000,  -- 133 MHz
                            ["modulation"] = 0,         -- 0 = AM
                            ["power"] = 10,
                        },
                    },
                },
            },
            [3] = {
                ["enabled"] = true,
                ["auto"] = false,
                ["id"] = "FAC_EngageGroup",
                ["number"] = 3,
                ["params"] = {
                    ["groupId"] = 600,            -- Target group ID
                    ["weaponType"] = 1073741822,  -- AUTO
                    ["designation"] = "Laser",    -- Designation type
                    ["datalink"] = true,          -- Enable datalink
                    ["priority"] = 0,
                },
            },
            [4] = {
                ["enabled"] = true,
                ["auto"] = false,
                ["id"] = "WrappedAction",
                ["number"] = 4,
                ["params"] = {
                    ["action"] = {
                        ["id"] = "SetInvisible",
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
                        ["id"] = "SetImmortal",
                        ["params"] = {
                            ["value"] = true,
                        },
                    },
                },
            },
            [6] = {
                ["enabled"] = true,
                ["auto"] = false,
                ["id"] = "WrappedAction",
                ["number"] = 6,
                ["params"] = {
                    ["action"] = {
                        ["id"] = "Option",
                        ["params"] = {
                            ["name"] = 0,    -- ROE
                            ["value"] = 4,   -- Weapons Hold
                        },
                    },
                },
            },
        },
    },
},
```

---

## UAV JTAC Setup

UAVs are more reliable JTACs because of their altitude. Unlike ground JTACs, you must set the aircraft task to AFAC and configure an orbit.

### Group Definition

```lua
[1] = {
    ["groupId"] = 550,
    ["name"] = "Reaper JTAC",
    ["task"] = "AFAC",              -- Critical: Set to AFAC, not Reconnaissance
    ["modulation"] = 0,
    ["communication"] = true,
    ["frequency"] = 133,
    ["start_time"] = 0,
    ["uncontrolled"] = false,
    ["hidden"] = false,
    ["x"] = -95000,
    ["y"] = 505000,
    ["units"] = {
        [1] = {
            ["unitId"] = 550,
            ["name"] = "Reaper-1",
            ["type"] = "MQ-9 Reaper",
            ["skill"] = "Excellent",
            ["x"] = -95000,
            ["y"] = 505000,
            ["alt"] = 3000,           -- 3 km altitude (~10,000 ft)
            ["alt_type"] = "BARO",
            ["speed"] = 60,           -- m/s (~120 knots)
            ["heading"] = 0,
            ["psi"] = 0,
            ["payload"] = {
                ["flare"] = 0,
                ["chaff"] = 0,
                ["fuel"] = 1800,
                ["gun"] = 0,
                ["pylons"] = {},       -- Empty for pure JTAC role
            },
            ["callsign"] = 550,
        },
    },
    ["route"] = {
        ["routeRelativeTOT"] = true,
        ["points"] = {
            [1] = {
                ["alt"] = 3000,
                ["type"] = "Turning Point",
                ["action"] = "Turning Point",
                ["x"] = -95000,
                ["y"] = 505000,
                ["speed"] = 60,
                ["speed_locked"] = true,
                ["ETA"] = 0,
                ["ETA_locked"] = true,
                ["task"] = {
                    ["id"] = "ComboTask",
                    ["params"] = {
                        ["tasks"] = {
                            -- UAV JTAC tasks
                        },
                    },
                },
            },
        },
    },
},
```

### Waypoint Tasks for UAV JTAC

UAV JTACs should have an orbit task to stay over the target area. Place the orbit within 5 km of targets at 2-3 km altitude for the best sensor performance.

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
                        ["id"] = "EPLRS",
                        ["params"] = {
                            ["value"] = true,
                            ["groupId"] = 550,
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
                        ["id"] = "SetCallsign",
                        ["params"] = {
                            ["callname"] = 1,
                            ["number"] = 1,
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
                            ["frequency"] = 133000000,
                            ["modulation"] = 0,
                            ["power"] = 10,
                        },
                    },
                },
            },
            [4] = {
                ["enabled"] = true,
                ["auto"] = false,
                ["id"] = "Orbit",
                ["number"] = 4,
                ["params"] = {
                    ["pattern"] = "Circle",
                    ["point"] = {
                        ["x"] = -95000,
                        ["y"] = 505000,
                    },
                    ["speed"] = 60,
                    ["altitude"] = 3000,
                },
            },
            [5] = {
                ["enabled"] = true,
                ["auto"] = false,
                ["id"] = "FAC_EngageGroup",
                ["number"] = 5,
                ["params"] = {
                    ["groupId"] = 600,
                    ["weaponType"] = 1073741822,
                    ["designation"] = "Laser",
                    ["datalink"] = true,
                    ["priority"] = 0,
                },
            },
        },
    },
},
```

### Delayed JTAC Activation

To have a UAV transit to the target area before activating as a JTAC:

1. Remove the FAC task from waypoint 0
2. Add the FAC task to the waypoint over the target area
3. The UAV flies its route normally, then starts acting as a JTAC when it reaches that waypoint

---

## FAC Task Types

DCS has two FAC task types:

### FAC-Engage Group

`FAC_EngageGroup` directs the JTAC to designate a specific enemy group. The JTAC cycles through the units in the group automatically.

```lua
{
    ["id"] = "FAC_EngageGroup",
    ["params"] = {
        ["groupId"] = 600,            -- Target group ID (required)
        ["weaponType"] = 1073741822,  -- AUTO
        ["designation"] = "Laser",    -- See designation types below
        ["datalink"] = true,          -- Share via Link-16
        ["priority"] = 0,             -- Lower = higher priority
    },
},
```

Use FAC-Engage Group in single-player missions, training scenarios, or when targets must be attacked in a specific order.

### FAC-Assign Group

`FAC_AssignGroup` allows dynamic target assignment. The JTAC designates targets in response to radio commands.

```lua
{
    ["id"] = "FAC_AssignGroup",
    ["params"] = {
        ["groupId"] = 600,
        ["weaponType"] = 1073741822,
        ["designation"] = "Laser",
        ["datalink"] = true,
    },
},
```

Use FAC-Assign Group in multiplayer missions where the order of targets can vary.

> ⚠️ In multiplayer, FAC-Assign Group may not work reliably when its units are activated by a trigger. For those units, use FAC-Engage Group with the "Visual" checkbox enabled.

---

## Designation Types

The `designation` parameter controls how the JTAC marks targets:

| Designation | Value          | Notes                                  |
| ----------- | -------------- | -------------------------------------- |
| Auto        | `"Auto"`       | JTAC selects best available method     |
| Laser       | `"Laser"`      | Laser designation (code 1688)          |
| IR Pointer  | `"IR-Pointer"` | Infrared pointer (night, NVG required) |
| WP          | `"WP"`         | White phosphorus smoke                 |
| WP + Laser  | `"WP + Laser"` | Smoke and laser simultaneously         |
| No Mark     | `"No"`         | Coordinates only, no marking           |

### Laser Codes

DCS JTACs use a fixed laser code of 1688. The Mission Editor has no setting for the JTAC laser code.

> ℹ️ For multiple JTACs with different laser codes, use a third-party script with configurable codes, such as JTAC Autolase or Ciribob's CTLD.

Configure your aircraft's laser-guided weapons to code 1688:

| Aircraft | Setting                                 |
| -------- | --------------------------------------- |
| A-10C    | Set LSS code to 1688                    |
| F-16C    | Set TGP laser code to 1688              |
| F/A-18C  | Set ATFLIR LST code to 1688             |
| AH-64D   | Set laser code to 1688 in LRFD settings |

---

## JTAC Callsigns

Ground JTAC callsigns use a different set than aircraft. The `callname` parameter indexes into this list:

| Index | Callsign  |
| ----- | --------- |
| 1     | Axeman    |
| 2     | Darknight |
| 3     | Warrior   |
| 4     | Pointer   |
| 5     | Eyeball   |
| 6     | Moonbeam  |
| 7     | Whiplash  |
| 8     | Finger    |
| 9     | Pinpoint  |
| 10    | Ferret    |
| 11    | Shaba     |
| 12    | Playboy   |
| 13    | Hammer    |
| 14    | Jaguar    |
| 15    | Deathstar |

---

## Recommended Radio Frequencies

| Frequency      | Use                    |
| -------------- | ---------------------- |
| 30.000 MHz FM  | JTAC Primary (FM band) |
| 133.000 MHz AM | JTAC Primary (AM band) |
| 134.000 MHz AM | JTAC Alternate         |
| 252.000 MHz AM | JTAC Tertiary          |

Ground units support both FM (30-88 MHz) and AM (110-150 MHz). For aircraft with separate FM and UHF radios, such as the A-10C, FM frequencies in the 30 MHz range often work well.

---

## JTAC Positioning

### Ground JTACs

Ground JTACs require line of sight to targets for laser and IR designation. Poor positioning is the most common cause of JTAC failure.

To place a ground JTAC:

- Put the JTAC at the same elevation as the targets or higher.
- Keep the JTAC within 2 km of the targets. Designation is unreliable at longer range.
- Do not place the JTAC behind hills or buildings, or in a depression.
- The engagement circle around the JTAC in the Mission Editor shows its designation range.

To keep a ground JTAC alive:

- Set `["visible"] = false` to hide the JTAC marker on the F10 map.
- Use the `SetInvisible` and `SetImmortal` actions, so enemy units do not kill the JTAC.
- Use `Option: Weapons Hold`, so the JTAC does not shoot at targets and reveal its position.

### UAV JTACs

UAV placement is more forgiving, but it has limits:

- Orbit within 5 km horizontal distance of the targets.
- Fly at 2-3 km altitude (6,500-10,000 ft), where the sensors work best.
- Fly the Reaper at about 120 knots. Designation is less stable at higher speed.

---

## Complete Ground JTAC Example

```lua
[1] = {
    ["groupId"] = 500,
    ["name"] = "Axeman",
    ["task"] = "Ground Nothing",
    ["start_time"] = 0,
    ["visible"] = false,
    ["hidden"] = false,
    ["x"] = -100000,
    ["y"] = 500000,
    ["units"] = {
        [1] = {
            ["unitId"] = 500,
            ["name"] = "Axeman-1",
            ["type"] = "M1045 HMMWV TOW",
            ["skill"] = "Excellent",
            ["x"] = -100000,
            ["y"] = 500000,
            ["heading"] = 0,
            ["playerCanDrive"] = false,
        },
    },
    ["route"] = {
        ["points"] = {
            [1] = {
                ["x"] = -100000,
                ["y"] = 500000,
                ["type"] = "Turning Point",
                ["action"] = "Off Road",
                ["speed"] = 0,
                ["ETA"] = 0,
                ["ETA_locked"] = true,
                ["formation_template"] = "",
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
                                        ["id"] = "SetCallsign",
                                        ["params"] = {
                                            ["callname"] = 1,
                                            ["number"] = 1,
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
                                        ["id"] = "SetFrequency",
                                        ["params"] = {
                                            ["frequency"] = 133000000,
                                            ["modulation"] = 0,
                                            ["power"] = 10,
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
                                        ["id"] = "SetInvisible",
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
                                        ["id"] = "Option",
                                        ["params"] = {
                                            ["name"] = 0,
                                            ["value"] = 4,
                                        },
                                    },
                                },
                            },
                            [6] = {
                                ["enabled"] = true,
                                ["auto"] = false,
                                ["id"] = "FAC_EngageGroup",
                                ["number"] = 6,
                                ["params"] = {
                                    ["groupId"] = 600,
                                    ["weaponType"] = 1073741822,
                                    ["designation"] = "Laser",
                                    ["datalink"] = true,
                                    ["priority"] = 0,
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

---

## CAS Procedure with JTAC

Once the JTAC is configured, players use the radio to receive target information and request designation.

### Radio Menu Flow

| #   | Step                       | What the Player Does                                          |
| --- | -------------------------- | ------------------------------------------------------------- |
| 1   | Contact JTAC               | Selects the JTAC in the radio menu                            |
| 2   | Check In                   | Checks in and declares playtime (15, 30, or 60 minutes)       |
| 3   | Request Tasking            | Requests tasking. The JTAC answers with a nine-line briefing. |
| 4   | Call "At IP"               | Reports reaching the Initial Point (IP)                       |
| 5   | Request "Laser On"         | Asks the JTAC to start lasing                                 |
| 6   | Call "Spot"                | Confirms that the targeting pod sees the laser spot           |
| 7   | Call "In from [direction]" | Announces the attack heading                                  |
| 8   | Receive "Cleared Hot"      | Receives clearance to release weapons                         |
| 9   | Report Weapon Release      | Reports the release, such as "Rifle" for a missile launch     |
| 10  | Call "Off [direction]"     | Reports egress                                                |

> ⚠️ You must make the "Laser On" and "Spot" calls for the JTAC to lase the target. Without these calls, the nine-line may report "No Mark" even if laser designation is configured.

---

## Multiple Target Groups

To have a JTAC designate multiple target groups in sequence, add multiple FAC tasks with different priorities:

```lua
[3] = {
    ["id"] = "FAC_EngageGroup",
    ["number"] = 3,
    ["params"] = {
        ["groupId"] = 600,         -- First priority target
        ["designation"] = "Laser",
        ["priority"] = 0,
    },
},
[4] = {
    ["id"] = "FAC_EngageGroup",
    ["number"] = 4,
    ["params"] = {
        ["groupId"] = 601,         -- Second priority target
        ["designation"] = "Laser",
        ["priority"] = 1,
    },
},
```

Lower priority numbers are engaged first. The JTAC moves to the next group when all units in the current group are destroyed or the group is deactivated.

---

## Checklist

Before finalizing JTAC setup:

- [ ] JTAC unit is an armed vehicle with optics (ground) or AFAC-capable aircraft (UAV)
- [ ] FAC task (FAC_EngageGroup or FAC_AssignGroup) is configured
- [ ] Target `groupId` references a valid enemy group
- [ ] Callsign is set via SetCallsign action
- [ ] Radio frequency is set via SetFrequency action
- [ ] Ground JTAC has line of sight to targets
- [ ] Ground JTAC is within 2 km of targets (for reliable laser)
- [ ] UAV JTAC orbits within 5 km of targets at 2-3 km altitude
- [ ] Laser code in aircraft is set to 1688
- [ ] SetInvisible/SetImmortal set if JTAC survivability is needed
- [ ] Weapons Hold set if JTAC should not engage targets directly

---

## Troubleshooting

### JTAC Not Appearing in Radio Menu

- Verify SetCallsign and SetFrequency actions are on the first waypoint
- Check that you are tuned to the correct frequency
- Check that the JTAC unit is alive and active
- For trigger-activated JTACs, the tasks may need to be re-applied after activation

### Nine-Line Reports "No Mark"

- The JTAC has no line of sight to the target. Move it to higher ground.
- The target is too far from the JTAC. Move the JTAC within 2 km.
- The player has not made the required radio calls ("At IP", "Laser On", "Spot").
- The designation is IR Pointer, but the mission is in daylight. The IR pointer is visible only at night with night vision goggles (NVG).

### Laser Not Acquired on TGP

- Confirm laser code is set to 1688 in your aircraft
- Verify you've called "Laser On" via radio menu
- Check that the JTAC has line of sight
- Point your targeting pod (TGP) at the target location from the nine-line

### JTAC Engaging Targets Directly

- Add the Weapons Hold option to the task list
- Set `["value"] = 4` for the ROE option (index 0)

### JTAC Killed During Mission

- Use SetInvisible and SetImmortal actions
- Position JTAC away from direct fire lanes
- For ground JTACs, use terrain masking from enemy positions

### UAV JTAC Not Responding

- Verify aircraft task is set to "AFAC", not "Reconnaissance"
- Check that the FAC task is on the correct waypoint
- Check that the orbit places the UAV within sensor range of targets

---

## See Also

- [Ground Units Reference](../units/ground.md) - Complete list of ground unit type strings
- [Aircraft Reference](../units/planes/index.md) - UAV specifications and capabilities
- [Communications Plan](./comm-plan.md) - Standard frequency allocations
- [Mission File Schema](../mission/mission-file-schema.md) - Full mission file structure reference
