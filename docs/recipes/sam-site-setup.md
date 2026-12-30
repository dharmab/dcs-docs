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

### Basic IADS Script

The following script runs emission control for a layered IADS. Early warning radars stay on continuously to detect threats. Search radars pulse at intervals when the EWRs detect hostiles in the general area. Track radars turn on only when targets are within engagement range.

[`IADS.lua`](../../missions/operation-infinity/src/l10n/DEFAULT/IADS.lua) in Operation Infinity is a larger script for the same purpose. It controls whole SAM groups (rather than splitting search and track radars), shuts sites down for a random dark period when an anti-radiation missile is aimed at them, keeps sites radiating while their own missiles are in flight, adds delayed low-altitude ground observer ("spy") cues, and falls back to autonomous pulsing when no live EWR is nearby. It depends on other scripts in that mission, so you cannot copy it into another mission on its own.

The script finds groups by these name prefixes:

- `EWR-` for early warning radars (e.g., `EWR-North`, `EWR-South`)
- `SAM-Search-` for search radar groups (e.g., `SAM-Search-SA10`, `SAM-Search-Hawk`)
- `SAM-Track-` for tracking/engagement groups (e.g., `SAM-Track-SA10`, `SAM-Track-SA11`)

```lua
---Emission control for a layered IADS. Groups are found by name prefix.
local IADS = {
    -- Group name prefixes
    ewrPrefix = "EWR-",
    searchPrefix = "SAM-Search-",
    trackPrefix = "SAM-Track-",
    
    -- Detection ranges (meters)
    searchActivationRange = 80000,  -- 80 km - activate search radars
    trackActivationRange = 40000,   -- 40 km - activate track radars
    
    -- Timing (seconds)
    updateInterval = 10,            -- How often to check threats
    searchPulseOn = 15,             -- Search radar on duration
    searchPulseOff = 45,            -- Search radar off duration
    
    -- State tracking
    ewrGroups = {},
    searchGroups = {},
    trackGroups = {},
    searchRadarsOn = false,
    trackRadarsOn = false,
    lastSearchPulse = 0,
}

---Finds the IADS groups, turns on the EWRs, and turns off the SAM radars.
function IADS:init()
    -- Find all groups matching our prefixes
    for _, coalitionID in pairs({coalition.side.RED, coalition.side.BLUE}) do
        local groups = coalition.getGroups(coalitionID, Group.Category.GROUND)
        for _, group in ipairs(groups or {}) do
            if group:isExist() then
                local name = group:getName()
                if string.find(name, self.ewrPrefix) == 1 then
                    table.insert(self.ewrGroups, group)
                elseif string.find(name, self.searchPrefix) == 1 then
                    table.insert(self.searchGroups, group)
                elseif string.find(name, self.trackPrefix) == 1 then
                    table.insert(self.trackGroups, group)
                end
            end
        end
    end
    
    env.info(string.format("IADS initialized: %d EWR, %d Search, %d Track groups",
        #self.ewrGroups, #self.searchGroups, #self.trackGroups))
    
    -- EWRs always on
    self:setGroupsEmission(self.ewrGroups, true)
    
    -- SAMs start cold
    self:setGroupsEmission(self.searchGroups, false)
    self:setGroupsEmission(self.trackGroups, false)
    
    -- Set all SAMs to RED alert state (ready to fire when radar on)
    self:setGroupsAlarmState(self.searchGroups, AI.Option.Ground.val.ALARM_STATE.RED)
    self:setGroupsAlarmState(self.trackGroups, AI.Option.Ground.val.ALARM_STATE.RED)
end

---@param groups Group[]
---@param enable boolean
function IADS:setGroupsEmission(groups, enable)
    for _, group in ipairs(groups) do
        if group:isExist() then
            group:enableEmission(enable)
        end
    end
end

---@param groups Group[]
---@param state integer A value of AI.Option.Ground.val.ALARM_STATE
function IADS:setGroupsAlarmState(groups, state)
    for _, group in ipairs(groups) do
        if group:isExist() then
            local controller = group:getController()
            controller:setOption(AI.Option.Ground.id.ALARM_STATE, state)
        end
    end
end

---Returns the horizontal distance from an EWR to the closest hostile target
---that the EWRs detect.
---@return number range Meters. math.huge if no target is detected
function IADS:getClosestHostileRange()
    local closestRange = math.huge
    
    for _, ewrGroup in ipairs(self.ewrGroups) do
        if ewrGroup:isExist() then
            local controller = ewrGroup:getController()
            local targets = controller:getDetectedTargets(Controller.Detection.RADAR)
            
            for _, target in ipairs(targets or {}) do
                local obj = target.object
                if obj and obj:isExist() and obj:getCategory() == Object.Category.UNIT then
                    local unitCategory = obj:getDesc().category
                    local isAircraft = unitCategory == Unit.Category.AIRPLANE
                        or unitCategory == Unit.Category.HELICOPTER
                    -- Check if target is a hostile aircraft (getDetectedTargets also returns weapons)
                    local targetCoalition = obj:getCoalition()
                    local ewrCoalition = ewrGroup:getCoalition()
                    
                    if isAircraft and targetCoalition ~= ewrCoalition and targetCoalition ~= coalition.side.NEUTRAL then
                        -- Calculate distance from EWR to target
                        local ewrPos = ewrGroup:getUnit(1):getPoint()
                        local targetPos = obj:getPoint()
                        local dx = targetPos.x - ewrPos.x
                        local dz = targetPos.z - ewrPos.z
                        local range = math.sqrt(dx * dx + dz * dz)
                        
                        if range < closestRange then
                            closestRange = range
                        end
                    end
                end
            end
        end
    end
    
    return closestRange
end

---Turns the track radars on or off and pulses the search radars, based on
---the closest hostile range. Called by timer.scheduleFunction.
---@param time number Model time
---@return number nextTime Model time of the next update
function IADS:update(_, time)
    local closestHostile = self:getClosestHostileRange()
    
    -- Track radar control - activate when hostiles in engagement range
    if closestHostile <= self.trackActivationRange then
        if not self.trackRadarsOn then
            env.info("IADS: Track radars ACTIVE - hostile within " .. 
                math.floor(closestHostile / 1000) .. " km")
            self:setGroupsEmission(self.trackGroups, true)
            self.trackRadarsOn = true
        end
    else
        if self.trackRadarsOn then
            env.info("IADS: Track radars OFF - no immediate threat")
            self:setGroupsEmission(self.trackGroups, false)
            self.trackRadarsOn = false
        end
    end
    
    -- Search radar control - pulse when hostiles detected at medium range
    if closestHostile <= self.searchActivationRange then
        -- Hostiles in area - use pulsing pattern
        local timeSinceLastPulse = time - self.lastSearchPulse
        
        if self.searchRadarsOn then
            -- Currently on, check if time to turn off
            if timeSinceLastPulse >= self.searchPulseOn then
                env.info("IADS: Search radars pulsing OFF")
                self:setGroupsEmission(self.searchGroups, false)
                self.searchRadarsOn = false
                self.lastSearchPulse = time
            end
        else
            -- Currently off, check if time to turn on
            if timeSinceLastPulse >= self.searchPulseOff then
                env.info("IADS: Search radars pulsing ON - hostile at " .. 
                    math.floor(closestHostile / 1000) .. " km")
                self:setGroupsEmission(self.searchGroups, true)
                self.searchRadarsOn = true
                self.lastSearchPulse = time
            end
        end
    else
        -- No hostiles detected - ensure search radars are off
        if self.searchRadarsOn then
            env.info("IADS: Search radars OFF - area clear")
            self:setGroupsEmission(self.searchGroups, false)
            self.searchRadarsOn = false
        end
    end
    
    -- Reschedule next update
    return time + self.updateInterval
end

-- Start the IADS
IADS:init()
timer.scheduleFunction(function(_, time) return IADS:update(_, time) end, nil, timer.getTime() + 5)
```

The script controls each kind of group differently:

1. EWR groups (prefixed `EWR-`) stay on for the whole mission.

2. Search radar groups (prefixed `SAM-Search-`) pulse on/off when EWRs detect hostiles within 80 km. The default pattern is 15 seconds on, 45 seconds off. The pulses reduce exposure to SEAD aircraft, and the site still tracks the threat.

3. Track radar groups (prefixed `SAM-Track-`) turn on when hostiles come within 40 km, so the site can engage.

Example group setup:

| Group Name        | Units                      | Role                    |
| ----------------- | -------------------------- | ----------------------- |
| `EWR-North`       | 1L13 EWR                   | Always-on early warning |
| `EWR-South`       | 55G6 EWR                   | Always-on early warning |
| `SAM-Search-SA10` | Big Bird (64N6E)           | Pulsing search radar    |
| `SAM-Track-SA10`  | Clam Shell, Flap Lid, TELs | Engagement group        |
| `SAM-Search-Hawk` | AN/MPQ-50                  | Pulsing search radar    |
| `SAM-Track-Hawk`  | AN/MPQ-46, Launchers       | Engagement group        |

To customize the script:

- Adjust `searchActivationRange` and `trackActivationRange` for different threat levels
- Modify `searchPulseOn` and `searchPulseOff` to change radar exposure time
- Add ARM evasion by enabling `EVASION_OF_ARM` option on track groups:

```lua
controller:setOption(AI.Option.Ground.id.EVASION_OF_ARM, true)
```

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
