# SAM Site Deployment Guide

This recipe places Surface-to-Air Missile (SAM) sites by editing the mission [Lua](https://www.lua.org/about.html) file. It covers how each system is composed, which radars it depends on, and where to place it.

> ⚠️ Most SAM systems need several vehicles. A launcher usually needs a tracking radar, and the radar may need a search radar or command post. A launcher alone does not work.

## Overview

A complete SAM site requires:

| Component               | Role                                                        |
| ----------------------- | ----------------------------------------------------------- |
| Launchers               | Fire the missiles at targets                                |
| Tracking Radar (TR/STR) | Guides missiles to targets                                  |
| Search Radar (SR)       | Detects targets and provides early warning (often optional) |
| Command Post (CP)       | Coordinates battery operations (system-dependent)           |

## Mission File Structure

Ground units are placed in `coalition.[side].country[n].vehicle.group`. Each group contains the units that form one SAM battery.

```lua
["coalition"] = {
    ["red"] = {
        ["country"] = {
            [1] = {
                ["id"] = 81,  -- CJTF Red
                ["name"] = "CJTF Red",
                ["vehicle"] = {
                    ["group"] = {
                        [1] = {
                            -- SAM group definition here
                        },
                    },
                },
            },
        },
    },
},
```

## General Placement Principles

### Separation and Survivability

- Separate radars from launchers, so that one weapon cannot destroy the entire battery.
- Place early warning radars several kilometers from the main battery.
- Avoid symmetrical layouts. Real sites are irregular, and an irregular site is harder to attack.
- Use terrain masking to protect radars from low-level attack.

### Layered Defense

- Long-range systems (SA-10, SA-5, Patriot) engage distant, high-altitude targets.
- Medium-range systems (SA-11, SA-6, Hawk) cover the gap against maneuvering aircraft.
- Short-range systems (SA-15, SA-19, SA-8) protect against low-level aircraft, cruise missiles, and HARMs.
- Layer systems so their coverage overlaps with no gaps.

### Terrain Considerations

- Place radars on high ground to extend the radar horizon.
- Place every SAM and SHORAD unit on flat ground (under 10° slope, and as close to level as possible under radars) because radars tilt with the terrain. Place land-based EWRs on ground with a slope of 1° or less.
- Do not place systems in valleys, where terrain blocks their radar coverage.
- Identify the low-level routes that aircraft can use to approach under terrain cover.

---

## Russian / Soviet-Origin Systems

### SA-2 (S-75 Dvina)

The SA-2 defends fixed sites, such as airfields, cities, and strategic facilities, against medium- and high-altitude aircraft. It is poor against low-level penetration.

Unit type strings:

| Component       | Type ID         | Role                               |
| --------------- | --------------- | ---------------------------------- |
| SM-90 Launcher  | `S_75M_Volhov`  | Launcher (1 missile)               |
| SNR-75 Fan Song | `SNR_75V`       | Tracking radar                     |
| P-19 Flat Face  | `p-19 s-125 sr` | Search radar                       |
| RD-75 Amazonka  | `RD_75`         | Radio direction finding (optional) |

A battery contains:

- 1× P-19 Flat Face (search radar, in the same group)
- 1× SNR-75 Fan Song (tracking radar)
- 6× SM-90 Launchers

Include the P-19. Forum reports disagree on whether the SNR-75 can acquire targets without a search radar in DCS, and ED hasn't said. Without one, the site may never fire.

To lay out the battery:

- Place the Fan Song at the center of the site.
- Arrange six launchers in a circular "flower" pattern, 1–2 km from the radar.
- Place the P-19 at the site, a few hundred meters from the Fan Song.
- Deploy the site on flat terrain with a clear radar horizon.

Example group definition:

```lua
[1] = {
    ["groupId"] = 200,
    ["name"] = "SA-2 Battery",
    ["task"] = "Ground Nothing",
    ["start_time"] = 0,
    ["visible"] = false,
    ["hidden"] = false,
    ["x"] = -100000,
    ["y"] = 500000,
    ["units"] = {
        [1] = {
            ["unitId"] = 200,
            ["name"] = "SA-2-SR",
            ["type"] = "p-19 s-125 sr",
            ["skill"] = "High",
            ["x"] = -100300,  -- 300 m south
            ["y"] = 500000,
            ["heading"] = 0,
            ["playerCanDrive"] = false,
        },
        [2] = {
            ["unitId"] = 201,
            ["name"] = "SA-2-STR",
            ["type"] = "SNR_75V",
            ["skill"] = "High",
            ["x"] = -100000,
            ["y"] = 500000,
            ["heading"] = 0,
            ["playerCanDrive"] = false,
        },
        [3] = {
            ["unitId"] = 202,
            ["name"] = "SA-2-LN1",
            ["type"] = "S_75M_Volhov",
            ["skill"] = "High",
            ["x"] = -98500,  -- 1.5 km north
            ["y"] = 500000,
            ["heading"] = 3.14159,  -- Facing south toward radar
            ["playerCanDrive"] = false,
        },
        [4] = {
            ["unitId"] = 203,
            ["name"] = "SA-2-LN2",
            ["type"] = "S_75M_Volhov",
            ["skill"] = "High",
            ["x"] = -98940,  -- 1.5 km northeast
            ["y"] = 501060,
            ["heading"] = 3.93,  -- Facing southwest
            ["playerCanDrive"] = false,
        },
        -- Continue pattern for remaining 4 launchers...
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
                        ["tasks"] = {},
                    },
                },
            },
        },
    },
},
```

---

### SA-3 (S-125 Neva)

The SA-3 defends fixed sites at medium altitude and has limited low-altitude capability.

Unit type strings:

| Component        | Type ID         | Role                  |
| ---------------- | --------------- | --------------------- |
| 5P73 Launcher    | `5p73 s-125 ln` | Launcher (4 missiles) |
| SNR-125 Low Blow | `snr s-125 tr`  | Tracking radar        |
| P-19 Flat Face   | `p-19 s-125 sr` | Search radar          |

A battery contains:

- 1× SNR-125 Low Blow (tracking radar)
- 4× 5P73 Launchers
- 1× P-19 Flat Face (search radar, recommended)

To lay out the battery:

- Place the Low Blow at the center.
- Place the four launchers in a square or shallow arc, 500–1500 m from the radar.
- Place the P-19 search radar several kilometers away.
- SA-3 sites are often layered inside SA-2 or SA-5 coverage.

---

### SA-5 (S-200 Angara)

The SA-5 defends a large area against high-altitude aircraft and cruise missiles at long range.

Unit type strings:

| Component             | Type ID          | Role                       |
| --------------------- | ---------------- | -------------------------- |
| 5P72 Launcher         | `S-200_Launcher` | Launcher (1 large missile) |
| RPC 5N62V Square Pair | `RPC_5N62V`      | Tracking radar             |
| P-14 Tall King        | `P14_SR`         | Search radar               |
| 19J6                  | `RLS_19J6`       | Search radar (alternate)   |

A battery contains:

- 1× RPC 5N62V Square Pair (tracking radar)
- 1× P-14 or 19J6 (search radar)
- Up to 12× 5P72 Launchers

To lay out the battery:

- Place the Square Pair at the center, with the search radar nearby but separate.
- Space the launchers widely, 2–5 km apart, in arcs or clusters.
- Treat the site as a fixed installation, and protect it with short-range SAMs.
- The SA-5's long range makes it a priority SEAD target.

---

### SA-6 (2K12 Kub)

The SA-6 is a mobile medium-range SAM system designed to defend against low- and medium-altitude aircraft.

Unit type strings:

| Component           | Type ID        | Role                        |
| ------------------- | -------------- | --------------------------- |
| 2P25 TEL            | `Kub 2P25 ln`  | Launcher (3 missiles)       |
| 1S91 Straight Flush | `Kub 1S91 str` | Combined search/track radar |

A battery contains:

- 1× 1S91 Straight Flush (radar)
- 4× 2P25 TELs
- 1× P-19 EWR (optional)

To lay out the battery:

- Place the Straight Flush at the center.
- Place the TELs 500–1500 m away, with a clear line of sight to the radar.
- The SA-6 suits frontline and maneuver warfare scenarios.
- The battery is mobile and can relocate after engagements to avoid SEAD.

---

### SA-8 (9K33 Osa)

The SA-8 is a short-range mobile SAM system designed to defend against low-flying aircraft, helicopters, and cruise missiles.

Unit type strings:

| Component | Type ID       | Role                               |
| --------- | ------------- | ---------------------------------- |
| 9A33 TLAR | `Osa 9A33 ln` | Self-contained launcher with radar |

A battery contains:

- 4× 9A33 TLARs
- 1× Command vehicle (optional)
- 1× P-19 EWR (optional)

To lay out the battery:

- Disperse the TLARs 1–3 km apart.
- The battery needs no fixed center, because each TLAR has its own search and tracking radar and operates on its own.
- The SA-8 suits convoy escort and point defense.

---

### SA-10 (S-300PS)

The SA-10 defends a large area against aircraft, HARMs, and cruise missiles at long range.

Unit type strings:

| Component         | Type ID                 | Role                           |
| ----------------- | ----------------------- | ------------------------------ |
| 5P85C TEL         | `S-300PS 5P85C ln`      | Launcher (4 missiles, truck)   |
| 5P85D TEL         | `S-300PS 5P85D ln`      | Launcher (4 missiles, trailer) |
| 30N6 Flap Lid     | `S-300PS 5H63C 30H6_tr` | Tracking radar                 |
| 40B6M             | `S-300PS 40B6M tr`      | Tracking radar (alternate)     |
| 40B6MD Clam Shell | `S-300PS 40B6MD sr`     | Search radar                   |
| 64H6E Big Bird    | `S-300PS 64H6E sr`      | Search radar (alternate)       |
| 54K6              | `S-300PS 54K6 cp`       | Command post                   |

A battery contains:

- 1× Flap Lid (tracking radar)
- 1× Clam Shell or Big Bird (search radar)
- 4–8× TELs (mix of 5P85C and 5P85D)
- 1× 54K6 Command post

To lay out the battery:

- Place the Flap Lid at the center.
- Disperse the TELs 1–3 km around the radar.
- Place the search radar several kilometers away. One search radar can support several batteries.
- Always protect the site with short-range air defense (SHORAD), such as the SA-15 or SA-19.

Example group definition:

```lua
[1] = {
    ["groupId"] = 300,
    ["name"] = "SA-10 Battery",
    ["task"] = "Ground Nothing",
    ["start_time"] = 0,
    ["visible"] = false,
    ["hidden"] = false,
    ["x"] = -150000,
    ["y"] = 550000,
    ["units"] = {
        [1] = {
            ["unitId"] = 300,
            ["name"] = "SA-10-TR",
            ["type"] = "S-300PS 5H63C 30H6_tr",
            ["skill"] = "High",
            ["x"] = -150000,  -- Flap Lid at the center
            ["y"] = 550000,
            ["heading"] = 0,  -- Facing the threat to the north
            ["playerCanDrive"] = false,
        },
        [2] = {
            ["unitId"] = 301,
            ["name"] = "SA-10-SR",
            ["type"] = "S-300PS 40B6MD sr",
            ["skill"] = "High",
            ["x"] = -154000,  -- 4 km south, behind the battery
            ["y"] = 550000,
            ["heading"] = 0,
            ["playerCanDrive"] = false,
        },
        [3] = {
            ["unitId"] = 302,
            ["name"] = "SA-10-CP",
            ["type"] = "S-300PS 54K6 cp",
            ["skill"] = "High",
            ["x"] = -150103,  -- 300 m west-southwest
            ["y"] = 549718,
            ["heading"] = 0,
            ["playerCanDrive"] = false,
        },
        [4] = {
            ["unitId"] = 303,
            ["name"] = "SA-10-LN1",
            ["type"] = "S-300PS 5P85C ln",
            ["skill"] = "High",
            ["x"] = -148590,  -- 1.5 km north-northeast
            ["y"] = 550513,
            ["heading"] = 0,
            ["playerCanDrive"] = false,
        },
        [5] = {
            ["unitId"] = 304,
            ["name"] = "SA-10-LN2",
            ["type"] = "S-300PS 5P85C ln",
            ["skill"] = "High",
            ["x"] = -150752,  -- 2.2 km east-southeast
            ["y"] = 552067,
            ["heading"] = 0,
            ["playerCanDrive"] = false,
        },
        [6] = {
            ["unitId"] = 305,
            ["name"] = "SA-10-LN3",
            ["type"] = "S-300PS 5P85D ln",
            ["skill"] = "High",
            ["x"] = -151128,  -- 1.2 km south-southwest
            ["y"] = 549590,
            ["heading"] = 0,
            ["playerCanDrive"] = false,
        },
        [7] = {
            ["unitId"] = 306,
            ["name"] = "SA-10-LN4",
            ["type"] = "S-300PS 5P85D ln",
            ["skill"] = "High",
            ["x"] = -149111,  -- 2.6 km west-northwest
            ["y"] = 547557,
            ["heading"] = 0,
            ["playerCanDrive"] = false,
        },
    },
    ["route"] = {
        ["points"] = {
            [1] = {
                ["x"] = -150000,
                ["y"] = 550000,
                ["type"] = "Turning Point",
                ["action"] = "Off Road",
                ["speed"] = 0,
                ["ETA"] = 0,
                ["ETA_locked"] = true,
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

### SA-11 (9K37 Buk)

The SA-11 is a mobile medium-range SAM system designed to defend against aircraft, HARMs, and cruise missiles.

Unit type strings:

| Component         | Type ID                | Role                        |
| ----------------- | ---------------------- | --------------------------- |
| 9A310M1 TELAR     | `SA-11 Buk LN 9A310M1` | Launcher with onboard radar |
| 9S470M1           | `SA-11 Buk CC 9S470M1` | Command post                |
| 9S18M1 Snow Drift | `SA-11 Buk SR 9S18M1`  | Search radar                |

A battery contains:

- 4–6× 9A310M1 TELARs
- 1× 9S18M1 Snow Drift (search radar)
- 1× 9S470M1 Command post

To lay out the battery:

- Disperse the TELARs in a loose formation, 1–2 km apart.
- Place the Snow Drift near the center, but not next to a TELAR.
- The SA-11 is most effective when it is repositioned often.
- Each TELAR can engage on its own with its own radar.

---

### SA-13 (9K35 Strela-10)

The SA-13 is a very short-range IR-guided SAM system designed to defend against helicopters and low-flying aircraft.

Unit type strings:

| Component    | Type ID       | Role               |
| ------------ | ------------- | ------------------ |
| 9A35M3 TELAR | `Strela-10M3` | IR-guided launcher |

A battery contains:

- 4–6× Strela-10M3 TELARs
- 1× Command vehicle (optional)

To lay out the battery:

- Disperse the TELARs loosely around the defended asset.
- Use terrain masking and ambush positions.
- The SA-13 suits the innermost layer of a defense.
- Its passive IR guidance emits no radar signal, so targets get no radar warning.

---

### SA-15 (9K330 Tor)

The SA-15 is a high-end SHORAD SAM system designed to defend against aircraft, cruise missiles, and HARMs.

Unit type strings:

| Component | Type ID      | Role                               |
| --------- | ------------ | ---------------------------------- |
| 9A331     | `Tor 9A331`  | Self-contained launcher with radar |
| Tor-M2    | `CHAP_TorM2` | Improved variant                   |

A battery contains:

- 4× Tor TLARs
- 1× Command vehicle (optional)

To lay out the battery:

- Spread the TLARs 500 m–2 km apart. Each vehicle operates on its own.
- The SA-15's main role is protecting SA-10 and SA-11 sites from HARMs.
- Its fast reaction time makes it effective against cruise missiles.

---

### SA-19 (2S6 Tunguska)

The SA-19 has guns and missiles and provides point defense against low-level aircraft, helicopters, and missiles.

Unit type strings:

| Component    | Type ID        | Role                        |
| ------------ | -------------- | --------------------------- |
| 2S6 Tunguska | `2S6 Tunguska` | Combined gun/missile system |

A battery contains:

- 4× 2S6 Tunguska
- 1× Command vehicle (optional)

To lay out the battery:

- Disperse the vehicles close to the defended asset, with overlapping coverage.
- The guns reach about 3 km and the missiles about 8 km.
- In high-threat areas, mix radar and electro-optical (EO) engagements.

---

### Pantsir-S1 (SA-22)

The Pantsir-S1 protects strategic SAM sites (S-300/S-400) against cruise missiles and aircraft at short range.

Unit type strings:

| Component  | Type ID          | Role                        |
| ---------- | ---------------- | --------------------------- |
| Pantsir-S1 | `CHAP_PantsirS1` | Combined gun/missile system |

A battery contains:

- 2–4× Pantsir-S1

To lay out the battery:

- Position the vehicles to protect high-value SAM radars, with overlapping fields of fire.
- The 20 km missile range gives a buffer against standoff weapons.

---

### ZSU-23-4 (Shilka)

The ZSU-23-4 is a short-range anti-aircraft gun system designed to defend against low, slow targets.

Unit type strings:

| Component       | Type ID           | Role             |
| --------------- | ----------------- | ---------------- |
| ZSU-23-4 Shilka | `ZSU-23-4 Shilka` | Radar-guided AAA |

A battery contains:

- 4× ZSU-23-4 Shilka
- 1× Command vehicle (optional)

To lay out the battery:

- Place the vehicles in a ring around the defended asset, with overlapping fields of fire.
- The ZSU-23-4 is vulnerable to standoff weapons.
- It is effective only against low, slow targets within about 2.5 km.

---

## US-Origin Systems

### MIM-23 Hawk

The Hawk is a medium-range SAM system designed to defend against medium- and high-altitude aircraft and cruise missiles.

Unit type strings:

| Component      | Type ID     | Role                              |
| -------------- | ----------- | --------------------------------- |
| M192 Launcher  | `Hawk ln`   | Launcher (3 missiles)             |
| AN/MPQ-46 TR   | `Hawk tr`   | Tracking radar (illuminator)      |
| AN/MPQ-50 SR   | `Hawk sr`   | Search radar                      |
| AN/MPQ-55 CWAR | `Hawk cwar` | Continuous wave acquisition radar |
| PCP            | `Hawk pcp`  | Platoon Command Post              |

A battery contains:

- 1× Hawk PCP (command post)
- 2× AN/MPQ-50 SR or AN/MPQ-55 CWAR (or both)
- 2× AN/MPQ-46 TR (tracking radars)
- 6× M192 Launchers

To lay out the battery:

- Place the command post at a protected central location.
- Position the tracking radars to cover the threat axis.
- Place the launchers in arcs 1–2 km from the tracking radars.
- Offset the search radars from the tracking radars.

---

### MIM-104 Patriot

The Patriot is a long-range SAM system designed to defend against aircraft, cruise missiles, and HARMs.

Unit type strings:

| Component      | Type ID       | Role                              |
| -------------- | ------------- | --------------------------------- |
| M901 Launcher  | `Patriot ln`  | Launcher (4 missiles)             |
| AN/MPQ-53 STR  | `Patriot str` | Search/track radar (phased array) |
| ECS            | `Patriot ECS` | Engagement Control Station        |
| EPP-III        | `Patriot EPP` | Electric Power Plant              |
| ICC            | `Patriot cp`  | Information Coordination Central  |
| AMG AN/MRC-137 | `Patriot AMG` | Communications relay              |

A battery contains:

- 1× AN/MPQ-53 STR (radar)
- 1× ECS (engagement control)
- 1× ICC (command post)
- Up to 8× M901 Launchers
- 1× EPP (power, optional in DCS)
- 1× AMG (comms, optional in DCS)

To lay out the battery:

- The radar scans a limited sector, so orient it toward the threat axis.
- Cluster the launchers 500 m–2 km from the radar.
- Protect the command elements, but keep them within cable range.
- Always support the site with SHORAD, such as the Avenger or Chaparral.

Example group definition:

```lua
[1] = {
    ["groupId"] = 400,
    ["name"] = "Patriot Battery",
    ["task"] = "Ground Nothing",
    ["start_time"] = 0,
    ["visible"] = false,
    ["hidden"] = false,
    ["x"] = -200000,
    ["y"] = 600000,
    ["units"] = {
        [1] = {
            ["unitId"] = 400,
            ["name"] = "Patriot-ICC",
            ["type"] = "Patriot cp",
            ["skill"] = "High",
            ["x"] = -200000,
            ["y"] = 600000,
            ["heading"] = 0,
            ["playerCanDrive"] = false,
        },
        [2] = {
            ["unitId"] = 401,
            ["name"] = "Patriot-ECS",
            ["type"] = "Patriot ECS",
            ["skill"] = "High",
            ["x"] = -200100,
            ["y"] = 600100,
            ["heading"] = 0,
            ["playerCanDrive"] = false,
        },
        [3] = {
            ["unitId"] = 402,
            ["name"] = "Patriot-STR",
            ["type"] = "Patriot str",
            ["skill"] = "High",
            ["x"] = -200000,
            ["y"] = 600300,
            ["heading"] = 0,  -- Facing north (threat axis)
            ["playerCanDrive"] = false,
        },
        [4] = {
            ["unitId"] = 403,
            ["name"] = "Patriot-LN1",
            ["type"] = "Patriot ln",
            ["skill"] = "High",
            ["x"] = -199200,
            ["y"] = 600500,
            ["heading"] = 0,
            ["playerCanDrive"] = false,
        },
        [5] = {
            ["unitId"] = 404,
            ["name"] = "Patriot-LN2",
            ["type"] = "Patriot ln",
            ["skill"] = "High",
            ["x"] = -200800,
            ["y"] = 600500,
            ["heading"] = 0,
            ["playerCanDrive"] = false,
        },
        [6] = {
            ["unitId"] = 405,
            ["name"] = "Patriot-LN3",
            ["type"] = "Patriot ln",
            ["skill"] = "High",
            ["x"] = -199200,
            ["y"] = 601200,
            ["heading"] = 0,
            ["playerCanDrive"] = false,
        },
        [7] = {
            ["unitId"] = 406,
            ["name"] = "Patriot-LN4",
            ["type"] = "Patriot ln",
            ["skill"] = "High",
            ["x"] = -200800,
            ["y"] = 601200,
            ["heading"] = 0,
            ["playerCanDrive"] = false,
        },
    },
    ["route"] = {
        ["points"] = {
            [1] = {
                ["x"] = -200000,
                ["y"] = 600000,
                ["type"] = "Turning Point",
                ["action"] = "Off Road",
                ["speed"] = 0,
                ["ETA"] = 0,
                ["ETA_locked"] = true,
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

### NASAMS

NASAMS is a medium-range SAM system that fires networked AIM-120 AMRAAM missiles.

Unit type strings:

| Component       | Type ID                | Role                     |
| --------------- | ---------------------- | ------------------------ |
| LCHR (AIM-120B) | `NASAMS_LN_B`          | Launcher                 |
| LCHR (AIM-120C) | `NASAMS_LN_C`          | Launcher                 |
| AN/MPQ-64F1     | `NASAMS_Radar_MPQ64F1` | Sentinel search radar    |
| FDC             | `NASAMS_Command_Post`  | Fire Distribution Center |

A battery contains:

- 1× FDC (command post)
- 1× AN/MPQ-64F1 (radar)
- 4–6× LCHR Launchers

To lay out the battery:

- Place the FDC at a protected central location.
- Position the radar for the best coverage.
- The launchers are networked, so they can be widely dispersed.
- The missiles use active radar homing and are fire-and-forget.

---

### M48 Chaparral

The Chaparral is a short-range SAM system that fires adapted AIM-9 Sidewinder missiles.

Unit type strings:

| Component     | Type ID         | Role               |
| ------------- | --------------- | ------------------ |
| M48 Chaparral | `M48 Chaparral` | IR-guided launcher |

A battery contains:

- 4× M48 Chaparral

To lay out the battery:

- Disperse the vehicles evenly around the defended asset.
- The missiles are IR-guided, so targets get no radar warning.
- The Chaparral is limited against fast, maneuvering jets.

---

### M1097 Avenger

The Avenger is a short-range mobile SAM system that fires Stinger missiles.

Unit type strings:

| Component     | Type ID         | Role                      |
| ------------- | --------------- | ------------------------- |
| M1097 Avenger | `M1097 Avenger` | Stinger launcher on HMMWV |

A battery contains:

- 4–6× M1097 Avenger

To lay out the battery:

- The Avenger is mobile and can escort convoys.
- Disperse the vehicles around the defended asset.
- The Stinger missiles are IR-guided, so targets get no radar warning.

---

### M163 VADS

The M163 is an anti-aircraft gun system for close-in defense against low, slow aircraft.

Unit type strings:

| Component   | Type ID       | Role                     |
| ----------- | ------------- | ------------------------ |
| M163 Vulcan | `M163 Vulcan` | 20mm Gatling gun on M113 |

A battery contains:

- 4× M163 Vulcan

To lay out the battery:

- Disperse the vehicles evenly around the defended unit, with clear fields of fire.
- The M163 does not depend on a central radar.
- It is effective only at very short range, about 1.5 km.

---

### M6 Linebacker

The Linebacker provides air defense for armored formations.

Unit type strings:

| Component     | Type ID         | Role                          |
| ------------- | --------------- | ----------------------------- |
| M6 Linebacker | `M6 Linebacker` | Bradley with Stinger missiles |

A battery contains:

- 2–4× M6 Linebacker per armored company

To lay out the battery:

- Integrate the Linebackers with armored formations. They provide those formations' own air defense.

---

## Other Systems

### Rapier

Rapier is a British short-range SAM system with optical and radar tracking.

Unit type strings:

| Component       | Type ID                           | Role                  |
| --------------- | --------------------------------- | --------------------- |
| Launcher        | `rapier_fsa_launcher`             | Launcher (4 missiles) |
| Blindfire TR    | `rapier_fsa_blindfire_radar`      | Tracking radar        |
| Optical Tracker | `rapier_fsa_optical_tracker_unit` | Optical tracking      |

A battery contains:

- 1× Blindfire radar
- 1× Optical tracker
- 4× Launchers

To lay out the battery:

- Place the Blindfire radar at the center for all-weather operation.
- Place the optical tracker next to or near the radar.
- Place the launchers 200–500 m from the radar.

---

### IRIS-T SLM

IRIS-T SLM is a modern German medium-range SAM system with IR-guided missiles.

Unit type strings:

| Component | Type ID             | Role               |
| --------- | ------------------- | ------------------ |
| Launcher  | `CHAP_IRISTSLM_LN`  | Vertical launcher  |
| STR       | `CHAP_IRISTSLM_STR` | Search/track radar |
| C2        | `CHAP_IRISTSLM_CP`  | Command post       |

A battery contains:

- 1× C2 (command post)
- 1× STR (radar)
- 3–4× Launchers

To lay out the battery:

- Orient the radar toward the threat axis.
- Disperse the launchers 500 m–1 km apart.
- The IR seeker is immune to radar jamming.

---

### HQ-7 (FM-80/90)

The HQ-7 is a Chinese short-range mobile SAM system.

Unit type strings:

| Component | Type ID       | Role                               |
| --------- | ------------- | ---------------------------------- |
| TELAR     | `HQ-7_LN_SP`  | Self-contained launcher with radar |
| SR        | `HQ-7_STR_SP` | Search radar (optional)            |

A battery contains:

- 3–4× HQ-7 TELARs
- 1× HQ-7 SR (optional)

To lay out the battery:

- The TELARs can operate on their own.
- The search radar extends the detection range.
- Employ the HQ-7 like the SA-8. Its range is shorter.

---

### Roland ADS

Roland is a Franco-German short-range mobile SAM system.

Unit type strings:

| Component  | Type ID      | Role                    |
| ---------- | ------------ | ----------------------- |
| Roland ADS | `Roland ADS` | Self-contained launcher |

A battery contains:

- 4× Roland ADS

To lay out the battery:

- Disperse the vehicles around the defended asset. Each vehicle operates on its own.
- The engagement range is about 6 km.

---

## Early Warning Radars

Early warning radars extend detection range and cue SAM batteries. Place them several kilometers from SAM sites so one weapon can't kill both.

| Radar          | Type ID         | Notes                    |
| -------------- | --------------- | ------------------------ |
| 1L13 EWR       | `1L13 EWR`      | Soviet long-range search |
| P-19 Flat Face | `p-19 s-125 sr` | Soviet medium-range      |
| P-14 Tall King | `P14_SR`        | Soviet long-range        |
| 55G6 EWR       | `55G6 EWR`      | Modern Russian           |
| AN/FPS-117     | `FPS-117`       | US long-range            |
| AN/TPS-80      | `AN/TPS-80`     | US G/ATOR                |

Place land-based early warning radars on flat ground with a slope of no more than 1 degree ([DCS newsletter, 4 December 2026](https://www.digitalcombatsimulator.com/en/news/newsletters/b5b8154ebfdbf2d180f8a039e4761aab/)). To check the slope in the Mission Editor, compare terrain heights about 50 m apart around the position: a 1 degree slope rises about 0.9 m over 50 m.

Assign the `EWR` en-route task to each early warning radar group and set its `ALARM_STATE` option to `RED`. Add both to the group's first waypoint:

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
                        ["id"] = "Option",
                        ["params"] = {
                            ["name"] = 9,  -- ALARM_STATE
                            ["value"] = 2, -- RED
                        },
                    },
                },
            },
            [2] = {
                ["enabled"] = true,
                ["auto"] = false,
                ["id"] = "EWR",
                ["number"] = 2,
                ["params"] = {},
            },
        },
    },
},
```

---

## Integrated Air Defense System (IADS) Example

A realistic IADS layers multiple systems:

```
Outer Layer (50+ km):
  └── SA-10 Battery (long-range)
  └── SA-5 Battery (very long-range, high altitude)

Middle Layer (20-50 km):
  └── SA-11 Battery (medium-range, mobile)
  └── Hawk Battery (medium-range)

Inner Layer (0-20 km):
  └── SA-15 Tor (protecting SA-10 radar)
  └── SA-19 Tunguska (point defense)
  └── SA-8 Osa (mobile gap filler)

Point Defense (0-5 km):
  └── ZSU-23-4 Shilka (AAA)
  └── SA-13 Strela-10 (IR ambush)
  └── MANPADS teams

Early Warning:
  └── 1L13 EWR (offset 10+ km)
  └── P-19 radar (offset 5+ km)
```

> ℹ️ Missions often leave out the outer layer (SA-5, SA-10 at long range). DCS lacks the strategic assets (B-52s, cruise missiles, dedicated SEAD packages) and operational scale needed to counter these systems realistically. Very long-range SAMs tend to engage players before they can respond, which is frustrating. For SEAD/DEAD missions, consider making the middle layer the longest-range threat.
>
> Cold War systems (SA-2, SA-3, SA-5, SA-6, SA-8) often make for better gameplay than modern systems, even in modern settings. Their longer radar scan times, slower missiles, and exploitable limitations leave players more opportunities to maneuver against them. Many real conflicts still involve these systems, so including them remains plausible.

### IADS Emission Control Script

The following standalone script runs emission control for a layered IADS. Each SAM battery must remain a single group containing its search radar, tracking radar, command post, and launchers (splitting radars and launchers across separate groups prevents DCS from sharing tracks inside the battery).

The script discovers groups at startup by name prefix:

- `EWR-` for early warning radar groups (for example, `EWR-North`, `EWR-South`), which radiate continuously.
- `SAM-` for long- and medium-range SAM batteries under emission control (for example, `SAM-SA10-North`, `SAM-SA6-1`).
- SHORAD groups use any other name so DCS's default AI controls them without emission control.

Each `SAM-` site is evaluated against four rules, in priority order:

1. ARM defense: tracks hostile anti-radiation missiles (`Weapon.GuidanceType.RADAR_PASSIVE`) from `S_EVENT_SHOT`. When an ARM's horizontal flight path points within a 15-degree cone of a site and its time to impact drops below a random 30-60 second threshold, the site shuts down for a random 60-180 second dark period.
2. Missile guidance: keeps the site radiating while any of its own missiles remain in flight.
3. EWR cueing: turns the site on when a live friendly EWR detects a hostile aircraft within 75% of the site's maximum launcher range (`LAUNCHER_RANGES`), and holds emission for 20 seconds after the last cue so brief radar dropouts do not flicker the site.
4. Autonomous fallback: if no friendly EWR is alive within 250 km, the site pulses its radar on for 10-20 seconds every 90-240 seconds, holding the pulse open while its own radar tracks a hostile aircraft within 50% of maximum range.

```lua
---Emission control for an integrated air defense system (IADS). Early warning
---radars (prefixed "EWR-") stay on continuously, while SAM batteries (prefixed
---"SAM-") stay dark until cued, keep radiating while guiding their own
---missiles, shut down against incoming anti-radiation missiles (ARMs), and
---fall back to autonomous radar pulses if nearby EWRs are destroyed.
IADS = {}

---@class IADSEWR
---@field name string
---@field coalitionID integer
---@field center Vec2
---@field alive boolean

---@class IADSSite
---@field name string
---@field coalitionID integer
---@field center Vec2
---@field maxRange number Meters
---@field cueRange number Meters
---@field autonomousRange number Meters
---@field alive boolean
---@field emitting boolean
---@field missiles Weapon[]
---@field lastCueTime number
---@field darkUntil number
---@field autonomous boolean
---@field pulseOnUntil? number
---@field nextPulseTime number

---@class TrackedARM
---@field weapon Weapon
---@field coalitionID integer Coalition that fired the ARM
---@field rolls table<IADSSite, number> Shutdown ETA rolled per site
---@field triggered table<IADSSite, boolean>

---Launcher engagement ranges in meters, by unit type name. A SAM group's
---maxRange is the longest launcher range found among its units, or
---`IADS.config.defaultMaxRange` if none match.
---@type table<string, number>
local LAUNCHER_RANGES = {
    ["S_75M_Volhov"] = 43000,         -- SA-2
    ["5p73 s-125 ln"] = 18000,        -- SA-3
    ["S-200_Launcher"] = 255000,      -- SA-5
    ["Kub 2P25 ln"] = 25000,          -- SA-6
    ["S-300PS 5P85C ln"] = 120000,    -- SA-10
    ["S-300PS 5P85D ln"] = 120000,    -- SA-10
    ["SA-11 Buk LN 9A310M1"] = 50000, -- SA-11
    ["Hawk ln"] = 45000,              -- MIM-23 Hawk
    ["Patriot ln"] = 100000,          -- MIM-104 Patriot
    ["NASAMS_LN_B"] = 15000,          -- NASAMS
    ["NASAMS_LN_C"] = 15000,          -- NASAMS
}

IADS.config = {
    ewrPrefix = "EWR-",
    samPrefix = "SAM-",
    defaultMaxRange = 40000,
    updateInterval = 10,
    armUpdateInterval = 2,
    ewrDetectionRange = 250000,    -- Site runs autonomously with no friendly EWR this close
    cueRangeFraction = 0.75,       -- Turn on when a cued target enters this fraction of maxRange
    autonomousRangeFraction = 0.5, -- Hold an autonomous pulse while tracking inside this fraction
    cueHoldTime = 20,              -- Seconds to stay on after the last EWR cue
    autonomousTrackHoldTime = 20,
    armCone = math.rad(15),        -- Half-angle around an ARM's horizontal velocity vector
    armMinSpeed = 50,              -- m/s
    armShutdownETAMin = 30,
    armShutdownETAMax = 60,
    darkPeriodMin = 60,
    darkPeriodMax = 180,
    pulseOnMin = 10,
    pulseOnMax = 20,
    pulseOffMin = 90,
    pulseOffMax = 240,
}

IADS.state = {
    ---@type IADSEWR[]
    ewrs = {},
    ---@type IADSSite[]
    samSites = {},
    ---@type table<string, IADSSite>
    sitesByName = {},
    ---@type TrackedARM[]
    trackedARMs = {},
    armLoopRunning = false,
}

---@param a number
---@param b number
---@return number
local function randomBetween(a, b)
    return a + math.random() * (b - a)
end

---@param a Vec2
---@param b Vec2
---@return number
local function distance2D(a, b)
    local dx = a.x - b.x
    local dy = a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

---@param name string
---@return Group?
local function getLiveGroup(name)
    local group = Group.getByName(name)
    if not group or not group:isExist() or group:getSize() == 0 then
        return nil
    end
    return group
end

---@param group Group
---@return Vec2?
local function getGroupCenter(group)
    local units = group:getUnits()
    if #units == 0 then
        return nil
    end
    local sumX, sumY, count = 0, 0, 0
    for _, unit in ipairs(units) do
        if unit:isExist() then
            local p = unit:getPoint()
            sumX = sumX + p.x
            sumY = sumY + p.z
            count = count + 1
        end
    end
    if count == 0 then
        return nil
    end
    return { x = sumX / count, y = sumY / count }
end

---@param group Group
---@return number maxRange Meters
local function getSiteMaxRange(group)
    local maxRange = 0
    for _, unit in ipairs(group:getUnits()) do
        if unit:isExist() then
            local range = LAUNCHER_RANGES[unit:getTypeName()]
            if range and range > maxRange then
                maxRange = range
            end
        end
    end
    if maxRange > 0 then
        return maxRange
    end
    return IADS.config.defaultMaxRange
end

---Check whether a detected object is an aircraft hostile to `friendlyCoalition`.
---`getDetectedTargets` also returns weapons, whose `getDesc().category` can
---match a `Unit.Category` integer, so check `Object.Category.UNIT` first.
---@param object Unit|Weapon|nil
---@param friendlyCoalition integer
---@return boolean
local function isHostileAircraft(object, friendlyCoalition)
    if not object or not object:isExist() then
        return false
    end
    if object:getCategory() ~= Object.Category.UNIT then
        return false
    end
    local objectCoalition = object:getCoalition()
    local isHostile = objectCoalition ~= friendlyCoalition and objectCoalition ~= coalition.side.NEUTRAL
    if not isHostile then
        return false
    end
    local unitCategory = object:getDesc().category
    return unitCategory == Unit.Category.AIRPLANE or unitCategory == Unit.Category.HELICOPTER
end

---Turn a SAM site's radars on or off when its emission state changes.
---@param site IADSSite
---@param active boolean
---@param reason string
function IADS:setEmission(site, active, reason)
    if site.emitting == active then
        return
    end
    local group = getLiveGroup(site.name)
    if not group then
        return
    end
    group:enableEmission(active)
    site.emitting = active
    env.info(string.format("[IADS] %s emission %s (%s)", site.name, active and "ON" or "OFF", reason))
end

---Start a dark period during which a SAM site keeps its radars off.
---@param site IADSSite
---@param now number
function IADS:startDarkPeriod(site, now)
    local darkUntil = now + randomBetween(self.config.darkPeriodMin, self.config.darkPeriodMax)
    if darkUntil > site.darkUntil then
        site.darkUntil = darkUntil
    end
    self:setEmission(site, false, "ARM defense")
end

---Check one ARM in flight against every opposing live SAM site. Uses horizontal
---velocity because lofting ARMs pitch up early in flight.
---@param arm TrackedARM
---@param now number
function IADS:checkARM(arm, now)
    local pos = arm.weapon:getPoint()
    local vel = arm.weapon:getVelocity()
    local speed = math.sqrt(vel.x * vel.x + vel.z * vel.z)
    if speed < self.config.armMinSpeed then
        return
    end
    local cosCone = math.cos(self.config.armCone)

    for _, site in ipairs(self.state.samSites) do
        local isOpposing = site.coalitionID ~= arm.coalitionID
        if site.alive and isOpposing then
            local dx = site.center.x - pos.x
            local dy = site.center.y - pos.z
            local dist = math.sqrt(dx * dx + dy * dy)
            if dist > 0 then
                local cosAngle = (dx * vel.x + dy * vel.z) / (dist * speed)
                if cosAngle >= cosCone then
                    local eta = dist / speed
                    local roll = arm.rolls[site]
                    if not roll then
                        local r = math.random()
                        local spread = self.config.armShutdownETAMax - self.config.armShutdownETAMin
                        roll = self.config.armShutdownETAMin + spread * (1 - r * r)
                        arm.rolls[site] = roll
                    end
                    if not arm.triggered[site] and eta <= roll then
                        arm.triggered[site] = true
                        self:startDarkPeriod(site, now)
                    end
                end
            end
        end
    end
end

---Update tracked ARMs while any remain in flight.
---@param time number
---@return number? nextTime
function IADS:updateARMs(_, time)
    local remaining = {}
    for _, arm in ipairs(self.state.trackedARMs) do
        if arm.weapon:isExist() then
            remaining[#remaining + 1] = arm
            self:checkARM(arm, time)
        end
    end
    self.state.trackedARMs = remaining
    if #remaining == 0 then
        self.state.armLoopRunning = false
        return nil
    end
    return time + self.config.armUpdateInterval
end

---Track an incoming ARM and start the fast ARM check loop if needed.
---@param weapon Weapon
---@param coalitionID integer
function IADS:trackARM(weapon, coalitionID)
    self.state.trackedARMs[#self.state.trackedARMs + 1] = {
        weapon = weapon,
        coalitionID = coalitionID,
        rolls = {},
        triggered = {},
    }
    if not self.state.armLoopRunning then
        self.state.armLoopRunning = true
        timer.scheduleFunction(function(_, t)
            return IADS:updateARMs(_, t)
        end, nil, timer.getTime() + self.config.armUpdateInterval)
    end
end

---Drop missiles from `site.missiles` that are no longer in flight.
---@param site IADSSite
local function pruneMissiles(site)
    local remaining = {}
    for _, weapon in ipairs(site.missiles) do
        if weapon:isExist() then
            remaining[#remaining + 1] = weapon
        end
    end
    site.missiles = remaining
end

---Collect hostile aircraft positions detected by live EWRs, grouped by the
---EWR's coalition.
---@return table<integer, Vec2[]> targetsByCoalition
function IADS:getEWRTargets()
    ---@type table<integer, Vec2[]>
    local byCoalition = {}
    ---@type table<integer, table<integer, boolean>>
    local seen = {}

    for _, ewr in ipairs(self.state.ewrs) do
        if ewr.alive then
            local group = getLiveGroup(ewr.name)
            if not group then
                ewr.alive = false
                env.info("[IADS] EWR destroyed: " .. ewr.name)
            else
                local list = byCoalition[ewr.coalitionID] or {}
                byCoalition[ewr.coalitionID] = list
                local seenIDs = seen[ewr.coalitionID] or {}
                seen[ewr.coalitionID] = seenIDs

                local detections = group:getController():getDetectedTargets(Controller.Detection.RADAR)
                for _, detection in ipairs(detections or {}) do
                    local obj = detection.object
                    if isHostileAircraft(obj, ewr.coalitionID) then
                        local id = obj:getID()
                        if not seenIDs[id] then
                            seenIDs[id] = true
                            local p = obj:getPoint()
                            list[#list + 1] = { x = p.x, y = p.z }
                        end
                    end
                end
            end
        end
    end
    return byCoalition
end

---@param site IADSSite
---@param targets Vec2[]?
---@return boolean
local function hasTargetInCueRange(site, targets)
    for _, target in ipairs(targets or {}) do
        if distance2D(target, site.center) <= site.cueRange then
            return true
        end
    end
    return false
end

---@param site IADSSite
---@return boolean
function IADS:hasLiveEWRNear(site)
    for _, ewr in ipairs(self.state.ewrs) do
        local sameCoalition = ewr.coalitionID == site.coalitionID
        if ewr.alive and sameCoalition and distance2D(ewr.center, site.center) <= self.config.ewrDetectionRange then
            return true
        end
    end
    return false
end

---@param site IADSSite
---@param group Group
---@return boolean
local function ownRadarHasTarget(site, group)
    local detections = group:getController():getDetectedTargets(Controller.Detection.RADAR)
    for _, detection in ipairs(detections or {}) do
        local obj = detection.object
        if isHostileAircraft(obj, site.coalitionID) then
            local p = obj:getPoint()
            if distance2D({ x = p.x, y = p.z }, site.center) <= site.autonomousRange then
                return true
            end
        end
    end
    return false
end

---Pulse a SAM site autonomously when it has no live EWR in range, holding the
---radar on while its own radar tracks a hostile aircraft.
---@param site IADSSite
---@param group Group
---@param now number
function IADS:updateAutonomousPulse(site, group, now)
    if site.pulseOnUntil then
        if now < site.pulseOnUntil then
            self:setEmission(site, true, "autonomous pulse")
            return
        end
        if ownRadarHasTarget(site, group) then
            site.pulseOnUntil = now + self.config.autonomousTrackHoldTime
            self:setEmission(site, true, "autonomous track")
            return
        end
        site.pulseOnUntil = nil
        site.nextPulseTime = now + randomBetween(self.config.pulseOffMin, self.config.pulseOffMax)
        self:setEmission(site, false, "pulse complete")
        return
    end

    if now >= site.nextPulseTime then
        local pulseEnd = now + randomBetween(self.config.pulseOnMin, self.config.pulseOnMax)
        site.pulseOnUntil = pulseEnd
        self:setEmission(site, true, "autonomous pulse")
        timer.scheduleFunction(function(_, t)
            if site.pulseOnUntil == pulseEnd then
                IADS:evaluateSite(site, t, nil)
            end
            return nil
        end, nil, pulseEnd)
        return
    end

    self:setEmission(site, false, "between pulses")
end

---Apply the four emission rules to a single SAM site in priority order.
---@param site IADSSite
---@param now number
---@param cuedTargets Vec2[]?
function IADS:evaluateSite(site, now, cuedTargets)
    if not site.alive then
        return
    end
    local group = getLiveGroup(site.name)
    if not group then
        site.alive = false
        site.emitting = false
        env.info("[IADS] SAM site destroyed: " .. site.name)
        return
    end

    -- 1. ARM dark period
    if now < site.darkUntil then
        self:setEmission(site, false, "ARM dark period")
        return
    end

    -- 2. Keep guiding own missiles in flight
    pruneMissiles(site)
    if #site.missiles > 0 then
        self:setEmission(site, true, "guiding missile")
        return
    end

    -- 3. EWR cueing with hysteresis
    if hasTargetInCueRange(site, cuedTargets) then
        site.lastCueTime = now
    end
    if now - site.lastCueTime < self.config.cueHoldTime then
        self:setEmission(site, true, "EWR cue")
        return
    end

    -- 4. Autonomous pulsing when no friendly EWR is in range
    local autonomous = not self:hasLiveEWRNear(site)
    if autonomous ~= site.autonomous then
        site.autonomous = autonomous
        if autonomous then
            site.pulseOnUntil = nil
            site.nextPulseTime = now + randomBetween(self.config.pulseOffMin, self.config.pulseOffMax)
        end
    end
    if autonomous then
        self:updateAutonomousPulse(site, group, now)
        return
    end

    self:setEmission(site, false, "no cue")
end

---Main update loop: read EWR detections and evaluate every SAM site.
---@param time number
---@return number nextTime
function IADS:update(_, time)
    local targetsByCoalition = self:getEWRTargets()
    for _, site in ipairs(self.state.samSites) do
        self:evaluateSite(site, time, targetsByCoalition[site.coalitionID])
    end
    return time + self.config.updateInterval
end

IADS.eventHandler = {}

---Record ARM launches and SAM missile launches from S_EVENT_SHOT.
---@param event table
function IADS.eventHandler:onEvent(event)
    if event.id ~= world.event.S_EVENT_SHOT or not event.weapon or not event.initiator then
        return
    end
    if event.weapon:getDesc().guidance == Weapon.GuidanceType.RADAR_PASSIVE then
        IADS:trackARM(event.weapon, event.initiator:getCoalition())
        return
    end
    local group = event.initiator:getGroup()
    local site = group and IADS.state.sitesByName[group:getName()]
    if site then
        site.missiles[#site.missiles + 1] = event.weapon
        IADS:setEmission(site, true, "guiding missile")
    end
end

---Discover EWR and SAM groups by prefix, set both to RED alarm state, turn SAM
---site emissions off, and start the event handler and update loop.
function IADS:init()
    for _, coalitionID in ipairs({ coalition.side.RED, coalition.side.BLUE }) do
        for _, group in ipairs(coalition.getGroups(coalitionID, Group.Category.GROUND) or {}) do
            if group:isExist() then
                local name = group:getName()
                local center = getGroupCenter(group)
                if center and string.find(name, self.config.ewrPrefix, 1, true) == 1 then
                    group:getController():setOption(
                        AI.Option.Ground.id.ALARM_STATE,
                        AI.Option.Ground.val.ALARM_STATE.RED
                    )
                    group:enableEmission(true)
                    self.state.ewrs[#self.state.ewrs + 1] = {
                        name = name,
                        coalitionID = coalitionID,
                        center = center,
                        alive = true,
                    }
                elseif center and string.find(name, self.config.samPrefix, 1, true) == 1 then
                    local maxRange = getSiteMaxRange(group)
                    group:getController():setOption(
                        AI.Option.Ground.id.ALARM_STATE,
                        AI.Option.Ground.val.ALARM_STATE.RED
                    )
                    group:enableEmission(false)
                    ---@type IADSSite
                    local site = {
                        name = name,
                        coalitionID = coalitionID,
                        center = center,
                        maxRange = maxRange,
                        cueRange = maxRange * self.config.cueRangeFraction,
                        autonomousRange = maxRange * self.config.autonomousRangeFraction,
                        alive = true,
                        emitting = false,
                        missiles = {},
                        lastCueTime = -math.huge,
                        darkUntil = 0,
                        autonomous = false,
                        pulseOnUntil = nil,
                        nextPulseTime = 0,
                    }
                    self.state.samSites[#self.state.samSites + 1] = site
                    self.state.sitesByName[name] = site
                end
            end
        end
    end

    env.info(string.format("[IADS] Initialized %d EWR and %d SAM groups", #self.state.ewrs, #self.state.samSites))
    world.addEventHandler(self.eventHandler)
    timer.scheduleFunction(function(_, t)
        return IADS:update(_, t)
    end, nil, timer.getTime() + 5)
end

IADS:init()
```

Example group setup:

| Group Name      | Units                                    | Role                              |
| --------------- | ---------------------------------------- | --------------------------------- |
| `EWR-North`     | 1L13 EWR                                 | Always-on early warning           |
| `EWR-South`     | 55G6 EWR                                 | Always-on early warning           |
| `SAM-SA10-1`    | Big Bird, Clam Shell, Flap Lid, CP, TELs | Complete SA-10 battery under IADS |
| `SAM-SA6-North` | Straight Flush, 2P25 TELs                | Complete SA-6 battery under IADS  |
| `SHORAD-SA15-1` | Tor 9A331                                | Point defense (default DCS AI)    |

To customize the script:

- Add modded or custom launcher unit types to `LAUNCHER_RANGES`, or adjust `defaultMaxRange`
- Adjust `cueRangeFraction` (default `0.75`) to make SAMs ambush closer or engage earlier
- Adjust `armShutdownETAMin` / `armShutdownETAMax` and `darkPeriodMin` / `darkPeriodMax` to tune how aggressively sites shut down against HARMs
- Adjust `pulseOnMin` / `pulseOnMax` and `pulseOffMin` / `pulseOffMax` to change autonomous search exposure after EWRs are destroyed

---

## Skill Levels

SAM effectiveness varies with skill level:

| Skill         | Behavior                             |
| ------------- | ------------------------------------ |
| `"Average"`   | Slower reaction, more likely to miss |
| `"Good"`      | Standard performance                 |
| `"High"`      | Fast reaction, accurate              |
| `"Excellent"` | Near-perfect performance             |

For challenging SEAD missions, use `"High"` or `"Excellent"`. For training scenarios, use `"Average"` or `"Good"`.

---

## Checklist

Before finalizing your SAM deployment:

- [ ] All required components present (launchers need radars)
- [ ] Radars and launchers in same group
- [ ] Components within operational range of each other
- [ ] Search radar present (if required by system)
- [ ] Command post present (if required by system)
- [ ] EWR offset from main battery
- [ ] EWR on ground with a slope of 1 degree or less
- [ ] `EWR` en-route task assigned and `ALARM_STATE` set to `RED` on each EWR group
- [ ] SHORAD protecting long-range systems
- [ ] Radar oriented toward expected threat axis
- [ ] Terrain provides good radar horizon
- [ ] Unique `groupId` and `unitId` values
- [ ] Unique unit names

---

## Troubleshooting

### SAM Not Engaging Targets

- Verify all required components are present in the same group
- Check that tracking radar is present and functional
- Check that targets are within engagement envelope (altitude, range)
- Verify group is not set to weapons hold (check ROE)

### SAM Destroyed Too Easily

- Spread units further apart
- Add SHORAD protection for long-range systems
- Relocate radars to less exposed positions
- Add decoy emitters if available

### Inconsistent Detection

- Add early warning radar to extend detection range
- Check that radar has clear line of sight (no terrain masking)
- Check that search radar is properly linked

---

## See Also

- [Ground Units Reference](../units/ground.md) - Complete list of ground unit type strings
- [Mission File Schema](../mission/mission-file-schema.md) - Full mission file structure reference
- [Simulator Scripting Engine](../scripting/simulator-scripting-engine.md) - Dynamic SAM control via scripting
