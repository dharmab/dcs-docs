# Operation Infinity

Operation Infinity is a DCS World mission for 1-12 players that generates a new battlefield each session.

## Overview

Operation Infinity is a sandbox mission that generates a fresh battlefield every time you play. Pick your difficulty, era, and how long you want to fly, and the mission builds a warzone with frontline firefights, air defenses, convoys, and enemy fighters tailored to your selections. Even with the same settings, exact enemy positions stay unpredictable.

Enemy positions, SAM placements, and patrol routes shift each session, so you can't memorize the threats. The number of enemy fighters also scales with player count and aircraft type. In the farther target areas, fighters may launch at groups of two or more players on their way in.

No briefings to sit through, no rigid objectives. Just pick an aircraft, get your coordinates, and go hunting.

## Setting

You're flying for ISAF against Erusean forces in the Caucasus. ISAF is launching air support, interdiction, and SEAD missions from its home airfield in support of ongoing ground operations. Erusea controls the airfields in the target areas.

## Variants

Each combination of a start and conditions is a separate mission file, named `Operation Infinity - <start> - <conditions>.miz`, e.g. `Operation Infinity - Vaziani - Dawn Clear.miz`. The server loads one at a time.

| Start   | ISAF Territory              | Direction of Attack     | Carrier        |
| ------- | --------------------------- | ----------------------- | -------------- |
| Krymsk  | Northwest, around Krymsk    | West to east            | CVN-74 Stennis |
| Vaziani | Southeast, around Tbilisi   | East to west            | None           |
| Batumi  | South coast, up to Kobuleti | South to north and east | CVN-74 Stennis |

| Conditions        | Season | Start Time                                                   | Weather                                              |
| ----------------- | ------ | ------------------------------------------------------------ | ---------------------------------------------------- |
| Day Partly Cloudy | Summer | 10:00                                                        | A few clouds                                         |
| Dawn Clear        | Summer | 30 minutes before sunrise, for about 45 minutes of low light | Clear skies                                          |
| Day Light Rain    | Summer | 10:00                                                        | Light rain from broken clouds with an 11,500 ft base |
| Winter Clear      | Winter | 10:00                                                        | Clear skies                                          |
| Winter Light Snow | Winter | 10:00                                                        | Light snow from broken clouds with a 9,800 ft base   |

## Available Aircraft

The following aircraft are available via Dynamic Spawn at the home airfield:

- F-4E Phantom II
- F-16C Viper
- F-15E Strike Eagle
- F-15C Eagle
- MiG-29A Fulcrum
- MiG-29A Fulcrum (FC)
- MiG-29S Fulcrum
- MiG-29G Fulcrum
- Su-27 Flanker
- Su-33 Flanker-D
- F/A-18C Hornet
- A-10C Warthog
- A-10A Warthog
- AJS37 Viggen
- Mirage 2000C
- Mirage F1
- F-14A Tomcat
- F-14B Tomcat
- F-14B(U) Tomcat
- JF-17 Thunder
- Su-25 Frogfoot
- Su-25T Frogfoot
- C-130J Super Hercules
- C-101EB Aviojet
- C-101CC Aviojet
- MB-339A
- L-39C Albatros
- L-39ZA Albatros

In missions with a carrier, the following aircraft can also spawn on CVN-74 John C. Stennis:

- F/A-18C Hornet
- F-14A Tomcat
- F-14B Tomcat
- F-14B(U) Tomcat

Weapons are effectively unlimited: each base has 1,000,000 of each type. By default, every weapon is available in every era. See [Era Weapon Restriction](#era-weapon-restriction).

## Communications Plan

Each aircraft has a radio preset card on its kneeboard:

- [F-4E Phantom II](comms/f-4e.md)
- [F-16C Viper](comms/f-16c.md)
- [F-15E Strike Eagle](comms/f-15e.md)
- [F-15C Eagle](comms/f-15c.md)
- [MiG-29A Fulcrum](comms/mig-29-fulcrum.md)
- [MiG-29A Fulcrum (FC)](comms/mig-29a.md)
- [MiG-29S Fulcrum](comms/mig-29s.md)
- [MiG-29G Fulcrum](comms/mig-29g.md)
- [Su-27 Flanker](comms/su-27.md)
- [Su-33 Flanker-D](comms/su-33.md)
- F/A-18C Hornet: [Shore](comms/fa-18c-shore.md), [Carrier](comms/fa-18c-carrier.md)
- [A-10C Warthog](comms/a-10c.md)
- [A-10A Warthog](comms/a-10a.md)
- [AJS37 Viggen](comms/ajs37.md)
- [Mirage 2000C](comms/m-2000c.md)
- [Mirage F1](comms/mirage-f1.md)
- F-14A Tomcat: [Shore](comms/f-14a-shore.md), [Carrier](comms/f-14a-carrier.md)
- F-14B Tomcat: [Shore](comms/f-14b-shore.md), [Carrier](comms/f-14b-carrier.md)
- F-14B(U) Tomcat: [Shore](comms/f-14bu-shore.md), [Carrier](comms/f-14bu-carrier.md)
- [JF-17 Thunder](comms/jf-17.md)
- [Su-25 Frogfoot](comms/su-25.md)
- [Su-25T Frogfoot](comms/su-25t.md)
- [C-130J Super Hercules](comms/c-130j.md)
- [C-101EB Aviojet](comms/c-101eb.md)
- [C-101CC Aviojet](comms/c-101cc.md)
- [MB-339A](comms/mb-339a.md)
- [L-39C Albatros](comms/l-39c.md)
- [L-39ZA Albatros](comms/l-39za.md)

The home airfield broadcasts ATIS on 254.9 MHz AM, preset 18 on the main radio. It plays only on cockpit radios, not in SRS or Flaming Cliffs aircraft.

Flaming Cliffs aircraft have no in-game presets. Their SRS radios can get the comm plan as named channels from the preset files in [srs-presets](srs-presets/README.md), which the SRS server pushes to players who opt in.

Controllers in SRS External AWACS Mode (EAM) get radios set to the C2, ATC, Strike, and tactical frequencies, with the comm plan as named channels. See [srs-presets](srs-presets/README.md).

## Difficulty Levels

The difficulty sets which enemies shoot back.

| Difficulty     | Ground Targets and Air Defenses | Interceptors          | Very Hard SAMs |
| -------------- | ------------------------------- | --------------------- | -------------- |
| Training (A2G) | Hold fire                       | None                  | Replaced       |
| Training (A2A) | Hold fire                       | Launch, but hold fire | Replaced       |
| Normal         | Shoot                           | Shoot                 | Replaced       |
| Hard           | Shoot                           | Shoot                 | Present        |

A very hard SAM has a long range, and most players can fly neither above its maximum altitude nor below its radar. The SA-10 and SA-11 are very hard SAMs. On every difficulty except Hard, an SA-2 replaces each SA-10, and an SA-6 replaces each SA-11.

The SA-5 also counts as very hard, although you can fly under it: its missile cannot engage below about 1,000 ft. It appears on Hard in the 1960s-1970s era, and only in the areas marked in [Target Selection](#target-selection). In the other areas it could reach the tanker tracks, so an SA-2 replaces it there.

On the training difficulties, SAM sites leave their radars on, so you can practice finding and attacking them.

## Eras

The era sets the ground units, air defenses, and interceptors.

| Era           | Theme                | SAM Sites                            | Interceptors                                        | Interceptor Missiles                   |
| ------------- | -------------------- | ------------------------------------ | --------------------------------------------------- | -------------------------------------- |
| 1960s-1970s   | 1960s to mid-1970s   | SA-2, SA-3, SA-5, SA-6, SA-8         | MiG-21, F-5E, F-4E, Mirage F1                       | Early infrared and semi-active radar   |
| 1980s         | 1970s to early 1990s | SA-2, SA-3, SA-6, SA-8, SA-10, SA-11 | MiG-23, MiG-25, MiG-29A, F-16A, Mirage 2000C, Su-27 | Infrared and semi-active radar         |
| Post Cold War | 1990s to 2000s       | SA-6, SA-10, SA-11, SA-15            | MiG-29S, F-16C, F/A-18C, F-15C, Su-27, J-11A        | Infrared, semi-active and active radar |

ISAF ground forces use US equipment. Erusean ground forces mix Soviet, French, and German designs, including the Leopard 1, which Italy also used. The table lists the main types. Trucks and other support vehicles are similar in every era.

| Era           | ISAF Ground Units                    | Erusean Armor                                                                             | Erusean Artillery              | Erusean Short-Range Air Defenses                           |
| ------------- | ------------------------------------ | ----------------------------------------------------------------------------------------- | ------------------------------ | ---------------------------------------------------------- |
| 1960s-1970s   | M60, M113, M163 Vulcan               | Leopard 1, T-55, Marder, BMP-1, BTR-60                                                    | 2S1, 2S3, BM-21                | ZU-23, S-60, ZSU-57-2, ZSU-23-4, SA-9                      |
| 1980s         | M1 Abrams, M2 Bradley, M163 Vulcan   | Leopard 1, Leopard 2A4, T-72B, T-80B, Marder, BMP-1, BMP-2, BTR-70, BTR-80                | 2S1, 2S3, BM-21, BM-27         | ZU-23, ZSU-23-4, Gepard, SA-9, SA-13, Roland, SA-18        |
| Post Cold War | M1 Abrams, M2 Bradley, M6 Linebacker | T-72B, Leclerc, Leopard 2A5 and 2A6, T-80U, T-90 (uncommon), Marder, BMP-2, BMP-3, BTR-80 | 2S3, 2S19, BM-21, BM-27, BM-30 | ZU-23, ZSU-23-4, Gepard, SA-9, SA-13, SA-19, Roland, SA-18 |

> ℹ️ In the areas without the SA-5, Normal and Hard are the same in the 1960s-1970s era.

## Era Weapon Restriction

To remove weapons that are newer than the era from the home airfield and the carrier, choose F10 → Mission Settings → Restrict Weapons → Era Approximate Weapons. Choose it first, because the settings lock once a difficulty, an era, and a target are selected.

| Era           | Removed Weapons                                                                                                                                                                                                                     |
| ------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1960s-1970s   | All-aspect infrared missiles, later semi-active radar missiles, infrared and laser-guided air-to-surface missiles, later anti-radiation and anti-ship missiles, later cluster and runway bombs, and everything removed in the 1980s |
| 1980s         | Active radar missiles except the AIM-54, imaging infrared air-to-air missiles, satellite-guided bombs, glide weapons, guided and sensor-fuzed cluster bombs, laser-guided rockets, and modern Chinese air-to-surface missiles       |
| Post Cold War | None                                                                                                                                                                                                                                |

Older weapons stay available in later eras. In the 1980s, the JF-17 keeps the PL-5EII as a stand-in for older infrared missiles. The restriction does not cover aircraft, targeting pods, or other equipment. An aircraft that is already armed when the settings lock keeps its weapons until it rearms.

## Target Selection

Choose the target area in one of two ways. Select Target by Duration picks a random area for the chosen playtime. Select Target Aerodrome picks the area directly.

From Krymsk:

| Area                         | Playtime         | SA-5 |
| ---------------------------- | ---------------- | ---- |
| Maykop Area                  | 45 minutes       | No   |
| Gudauta/Sukhumi Area         | 45 or 90 minutes | No   |
| Kobuleti/Senaki/Kutaisi Area | 90 minutes       | Yes  |
| Mozdok Area                  | 180 minutes      | Yes  |
| Tbilisi/Vaziani Area         | 180 minutes      | Yes  |

From Vaziani:

| Area                 | Playtime         | SA-5 |
| -------------------- | ---------------- | ---- |
| Mozdok Area          | 45 minutes       | No   |
| Senaki/Kutaisi Area  | 45 or 90 minutes | No   |
| Gudauta/Sukhumi Area | 90 minutes       | No   |
| Maykop Area          | 180 minutes      | Yes  |
| Krymsk Area          | 180 minutes      | Yes  |

From Batumi:

| Area                 | Playtime         | SA-5 |
| -------------------- | ---------------- | ---- |
| Senaki/Kutaisi Area  | 45 minutes       | No   |
| Gudauta/Sukhumi Area | 45 or 90 minutes | No   |
| Tbilisi/Vaziani Area | 90 minutes       | No   |
| Mozdok Area          | 90 minutes       | No   |
| Maykop Area          | 90 minutes       | No   |
| Krymsk Area          | 180 minutes      | Yes  |

> ℹ️ From Batumi, the shore-based tankers do not fly for the Senaki/Kutaisi area, which is only about 50 nm away. The carrier's recovery tanker is still available.

Use tanker support for the 180-minute areas.

## Map Hints

The F10 map marks each target aerodrome and the forward edge of the battle area (FEBA). Red circles mark artillery batteries, supply depots, encampments, repair points, and fuel storage. Orange circles labelled ARMOR mark where Erusean platoons are massed on the front. Each target is somewhere inside its circle, but not at the center. A circle is removed once its targets are destroyed. Patrols, convoys, and air defenses are not marked.

At a supply depot, the trucks are the target, and the rest of the compound is scenery. At encampments and repair points, the vehicles and soldiers are the target. Some targets have short-range air defenses nearby.

## Support Assets

Three tankers fly racetracks between the home airfield and the target area. Each hot leg points toward the target area and ends at the tanker's ARCP (Air Refueling Control Point), where the tanker turns onto the return leg. Once a region is selected, the mission info lists each tanker's ARCP as bearing/range from the home airfield and the hot leg heading:

- KC-135 "Texaco" (boom) at 20,000 ft, 270.5 MHz, TACAN 100X
- KC-135MPRS "Arco" (basket) at 18,000 ft, 270.1 MHz, TACAN 101X
- KC-135 "Shell" (slow boom for A-10s) at 15,000 ft, 270.7 MHz, TACAN 102X

In missions with a carrier, its strike group operates in the Black Sea about 50 nm from the home airfield: CVN-74 John C. Stennis with a Ticonderoga-class cruiser, two Arleigh Burke-class destroyers, and an Oliver Hazard Perry-class frigate. The carrier steams into the wind for about 25 knots over the deck, turning back downwind when it reaches the edge of its operating area. An SH-60B plane guard helicopter flies off the carrier's starboard side.

- The carrier uses 254.7 MHz AM, TACAN 74X (STN), ICLS 4, and Link 4 336.0 MHz, and has ACLS.
- The S-3B "Arco 2-1" (basket recovery tanker) flies a racetrack 8 nm from the carrier's into-wind leg, usually on the shore side, with the hot leg running with the carrier, at 8,000 ft, on 270.3 MHz and TACAN 103X.

Every aircraft with presets has C2 (255.7 MHz) on preset 3. Aircraft that spawn on the Stennis have the carrier on preset 4 and Center, Tower, and Ground on presets 5-7, in the order a diverting pilot calls them. Shore-based aircraft have Ground, Tower, and Center on 4-6, in departure order, and the carrier on 7. Presets 8-9 are the tankers your aircraft can refuel from.

An E-3A AWACS "Magic" flies a track beside the tankers' at 30,000 ft with EPLRS datalink enabled. It is datalink only, with no voice. SkyEye GCI also uses the callsign Magic and has voice on 255.3 MHz, 124.1 VHF, and 32.1 FM.

## Multiplayer Notes

- Settings lock for everyone once a difficulty, an era, and a target are selected.
- Players can respawn without limit.
- Players who join late receive the target coordinates automatically.
- There are no AI wingmen. Friendly AI is ground forces only.
