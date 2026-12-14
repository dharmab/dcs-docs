# Operation Infinity

A dynamic mission generator for DCS World supporting 1-12 players.

## Overview

Operation Infinity is a sandbox mission that generates a fresh battlefield every time you play. Pick your difficulty and how long you want to fly, and the mission builds a warzone with frontline firefights, air defenses, convoys, and enemy fighters tailored to your selections. Even with the same settings, exact enemy positions stay unpredictable.

Enemy positions, SAM placements, and patrol routes shift each session, so you can't memorize the threats. The number of enemy fighters also scales with player count and aircraft type.

No briefings to sit through, no rigid objectives. Just pick an aircraft, get your coordinates, and go hunting.

## Setting

You're flying for ISAF against Erusean forces. ISAF holds the northwest corner of the Caucasus map (Anapa/Krymsk), while Erusea controls Tbilisi, Mozdok, and various military airfields throughout the region. ISAF is launching air support, interdiction, and SEAD missions in support of ongoing ground operations.

## Available Aircraft

The following aircraft are available via Dynamic Spawn at Krymsk:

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

The following aircraft can also spawn on the carrier CVN-74 John C. Stennis:

- F/A-18C Hornet
- F-14A Tomcat
- F-14B Tomcat
- F-14B(U) Tomcat

The warehouse is configured for unlimited weapons.

## Communications Plan

Each aircraft's preset card is a page on its kneeboard. Per-aircraft preset cards:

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

Flaming Cliffs aircraft have no in-game presets. Their SRS radios can get the comm plan as named channels from the preset files in [srs-presets](srs-presets/README.md), pushed by the SRS server or installed by each player.

Controllers in SRS External AWACS Mode (EAM) get radios set to the C2, ATC, Strike, and tactical frequencies, with the comm plan as named channels. See [srs-presets](srs-presets/README.md).

## Difficulty Levels

**Very Easy (Training):** Ground targets only. Nothing shoots back. Good for learning aircraft systems.

**Easy:** Erusea 2004 equipment. Light defenses including AAA, MANPADS, and a few standalone SAMs. Enemy fighters carry IR missiles only.

**Normal:** Erusea 2004/2005 mix. Proper air defense network with EWRs, SA-2, SA-3, SA-6, and SHORAD systems. Enemy fighters carry semi-active radar missiles.

**Hard:** Erusea 2005 equipment. Layered IADS with SA-10, SA-11, and coordinated radar coverage. Enemy fighters carry active radar missiles.

## Target Selection

Choose the target area in one of two ways. **Select Target by Duration** picks a random area for the chosen playtime. **Select Target Aerodrome** picks the area directly.

| Area                         | Playtime         |
| ---------------------------- | ---------------- |
| Maykop Area                  | 45 minutes       |
| Gudauta/Sukhumi Area         | 45 or 90 minutes |
| Kobuleti/Senaki/Kutaisi Area | 90 minutes       |
| Mozdok Area                  | 180 minutes      |
| Tbilisi/Vaziani Area         | 180 minutes      |

**45 Minutes (Western Caucasus):** Short transit, quick action.

**90 Minutes (Central Caucasus):** Medium transit time.

**180 Minutes (Eastern Caucasus):** Long transit, tanker support recommended.

## Map Hints

The F10 map marks each target aerodrome, the FEBA, and red circles around artillery batteries, supply depots, encampments, repair points, and fuel storage. Each circle has its target somewhere inside it, but not at the center, and is removed once the target is destroyed. Orange circles labelled ARMOR show the general area where Erusean platoons are massed on the front; each holds the whole buildup, not centered on it, and is removed once every platoon in it is destroyed. Patrols, convoys, and air defenses are not marked.

Every target area has at least three artillery batteries and one supply depot. Batteries are Soviet self-propelled guns 3-8 nm (5-15 km) behind the frontline, or rocket launchers (Grad, Uragan, Smerch) up to 16 nm (30 km) back. A supply depot is a compound near a road: four to eight parked trucks with tents, a fuel dump, ammo stores, and sometimes a watch tower. The trucks are the target; the rest is scenery.

Each target area also has one or two encampments and one or two repair points, placed near a road like depots. An encampment is a headquarters: a command post truck and staff car beside an office container, a row of tents, and three to six trucks and light vehicles. A repair point is 2-4 nm (4-7 km) behind the frontline: tanks lined up for repair with their crews, trucks, and stacks of spare parts and ammunition. The vehicles and soldiers are the target.

On Easy and above, about half the batteries, depots, encampments, and repair points have one or two SHORAD vehicles (AAA or short-range SAMs) within about 1 nm (2 km).

## Support Assets

Three tankers fly anchored tracks between Krymsk and the target area. Each hot leg points toward the target area and ends at the tanker's ARCP (Air Refueling Control Point), where the tanker turns left onto the return leg. Once a region is selected, the mission info lists each tanker's ARCP as bearing/range from Krymsk and the hot leg heading:

- **KC-135 "Texaco"** (boom) at 20,000 ft, 270.5 MHz, TACAN 100X
- **KC-135MPRS "Arco"** (basket) at 18,000 ft, 270.1 MHz, TACAN 101X
- **KC-135 "Shell"** (slow boom for A-10s) at 15,000 ft, 270.7 MHz, TACAN 102X

A carrier strike group operates in the Black Sea about 50 nm southwest of Krymsk: CVN-74 John C. Stennis with a Ticonderoga-class cruiser, two Arleigh Burke-class destroyers, and an Oliver Hazard Perry-class frigate. The carrier steams into the wind for about 25 knots over the deck, turning back downwind when it reaches the edge of its operating area. An SH-60B plane guard helicopter flies off the carrier's starboard side.

- **Carrier:** 254.7 MHz AM, TACAN 74X (STN), ICLS 4, Link 4 336.0 MHz, ACLS
- **S-3B "Arco 2-1"** (basket recovery tanker): flies an anchored track beside the carrier's into-wind leg on the shore side, with the hot leg running with the carrier and the turns away from it, at 8,000 ft, 270.3 MHz, TACAN 103X

Every aircraft with presets has C2 (255.7 MHz) on preset 3. Aircraft that spawn on the Stennis have the carrier on preset 4 and Krymsk Center, Tower, and Ground on presets 5-7, in the order a diverting pilot calls them. Krymsk aircraft have Ground, Tower, and Center on 4-6, in departure order, and the carrier on 7. Presets 8-9 hold the tankers your aircraft can refuel from.

An E-3A AWACS "Magic" orbits northwest of Krymsk at 30,000 ft with EPLRS datalink enabled. It is datalink only, with no voice. SkyEye GCI also uses the callsign Magic and has voice on 255.3 MHz, 124.1 VHF, and 32.1 FM.

## Multiplayer Notes

- First player to select settings locks them for everyone
- Unlimited respawns
- Late joiners receive target coordinates automatically
- No AI wingmen (ground forces only)
