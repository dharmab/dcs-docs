# Standardized Communications Plan

This document defines a standard frequency plan for DCS World missions. All frequencies are in the UHF military band (225.0-399.975 MHz AM) so that aircraft with limited tuning ranges can use them, such as the F-4E Phantom II (225.0-399.95 MHz primary, 265.0-284.9 MHz auxiliary) and F-16C Viper (225.0-399.975 MHz on COM1).

## Frequency Allocation Table

| Purpose                  | Frequency (MHz) | Notes                                                                                                                        |
| ------------------------ | --------------- | ---------------------------------------------------------------------------------------------------------------------------- |
| **ATC & Navigation**     |                 |                                                                                                                              |
| Tower                    | 254.1           | Tower and traffic pattern control                                                                                            |
| Ground                   | 254.3           | Taxi and ground movement (optional, for multiple controllers)                                                                |
| Radar                    | 254.5           | Departure, approach, and flight following (optional, for multiple controllers)                                               |
| Carrier                  | 254.7           | Marshal, approach, and LSO                                                                                                   |
| **Strike Coordination**  |                 |                                                                                                                              |
| Strike                   | 255.1           | Package-wide coordination                                                                                                    |
| **Flight Tactical**      |                 |                                                                                                                              |
| Red 1                    | 260.1           | Flight internal                                                                                                              |
| Red 2                    | 260.3           | Flight internal                                                                                                              |
| Red 3                    | 260.5           | Flight internal                                                                                                              |
| Red 4                    | 260.7           | Flight internal                                                                                                              |
| Red 5                    | 260.9           | Flight internal                                                                                                              |
| Blue 1                   | 261.1           | Flight internal                                                                                                              |
| Blue 2                   | 261.3           | Flight internal                                                                                                              |
| Blue 3                   | 261.5           | Flight internal                                                                                                              |
| Blue 4                   | 261.7           | Flight internal                                                                                                              |
| Blue 5                   | 261.9           | Flight internal                                                                                                              |
| Green 1                  | 262.1           | Flight internal                                                                                                              |
| Green 2                  | 262.3           | Flight internal                                                                                                              |
| Green 3                  | 262.5           | Flight internal                                                                                                              |
| Green 4                  | 262.7           | Flight internal                                                                                                              |
| Green 5                  | 262.9           | Flight internal                                                                                                              |
| **Flight Tactical (FM)** |                 |                                                                                                                              | _A-10, helicopters_ |
| Yellow 1                 | 30.1 FM         | Flight internal                                                                                                              |
| Yellow 2                 | 30.3 FM         | Flight internal                                                                                                              |
| Yellow 3                 | 30.5 FM         | Flight internal                                                                                                              |
| Yellow 4                 | 30.7 FM         | Flight internal                                                                                                              |
| Yellow 5                 | 30.9 FM         | Flight internal                                                                                                              |
| Orange 1                 | 31.1 FM         | Flight internal                                                                                                              |
| Orange 2                 | 31.3 FM         | Flight internal                                                                                                              |
| Orange 3                 | 31.5 FM         | Flight internal                                                                                                              |
| Orange 4                 | 31.7 FM         | Flight internal                                                                                                              |
| Orange 5                 | 31.9 FM         | Flight internal                                                                                                              |
| **Tanker Operations**    |                 |                                                                                                                              |
| Basket                   | 270.1           | KC-135 MPRS probe & drogue                                                                                                   |
| Recovery                 | 270.3           | S-3B carrier tanker                                                                                                          |
| Fighter Boom             | 270.5           | KC-135 boom for fighters                                                                                                     |
| Heavy Boom               | 270.7           | KC-135 boom for heavy or slow receivers                                                                                      |
| **GCI / AWACS**          |                 |                                                                                                                              |
| GCI UHF                  | 255.3           | Primary GCI frequency                                                                                                        |
| GCI VHF                  | 124.1 VHF       | VHF alternate                                                                                                                |
| GCI FM                   | 32.1 FM         | FM alternate                                                                                                                 |
| In-Game AWACS            | 255.5           | Reserved. DCS AI AWACS radio calls are poor; keep AI AWACS for datalink only (`communication = false`) and don't preset this |
| **JTAC**                 |                 |                                                                                                                              |
| JTAC 1                   | 32.3 FM         | Forward air controller                                                                                                       |
| JTAC 2                   | 32.5 FM         | Forward air controller                                                                                                       |
| JTAC 3                   | 32.7 FM         | Forward air controller                                                                                                       |
| JTAC 4                   | 32.9 FM         | Forward air controller                                                                                                       |
| **Reserved**             |                 |                                                                                                                              |
| Military Guard           | 243.0           | Military emergency frequency                                                                                                 |
| Civil Guard              | 121.5 VHF       | International emergency frequency                                                                                            |
| Aux Reserved             | 265.0-284.9     | Compatible with F-4E aux radio                                                                                               |

## Design Rationale

The plan uses whole and half MHz values, which are easy to remember and tune. Frequencies are grouped by function, with gaps between groups to allow expansion.

ATC frequencies are grouped in the 254 MHz range. Strike and GCI frequencies use the 255 MHz range. Fighter flight tactical frequencies use the 260-263 MHz range. Tanker frequencies use the 270 MHz range. The 265.0-284.9 MHz range is reserved for future expansion.

FM frequencies (30-88 MHz) are allocated for A-10 and helicopter flights. These aircraft have three radios, including an FM radio, so using FM for internal flight communication leaves their UHF radio free for strike coordination, JTAC, and package traffic. Aircraft with only UHF radios cannot monitor FM, so mixed packages should coordinate on UHF.

All frequencies avoid guard (243.0 MHz military, 121.5 MHz civil) and stay inside the 225-400 MHz band that all DCS military aircraft support. The plan avoids 250-252 MHz because many airfields on the Syria, Caucasus, Nevada, and other maps use ATC frequencies in that range.

## Aircraft Radio Compatibility

Ranges and preset counts below come from each type's `panelRadio` table in Quaggles' DCS Lua Datamine (`_G/db/Units/Planes/Plane/<type>.lua`) or in the installed `CoreMods/aircraft`. The `Radio` table in a mission unit is indexed in `panelRadio` order, which is the "Mission index" column. Each `Radio[n]` entry has parallel `channels` (MHz) and `modulations` (0 = AM, 1 = FM) arrays. Radios whose `panelRadio` channels set `editableName = true` (in DCS 2.9.27, only the A-10C II ARC-210) also take a `channelsNames` array of preset names (`[1] = "STRIKE"`), which the Mission Editor writes beside `channels`.

| Aircraft (type)                                                                            | Mission index: radio, range, presets                                                                              |
| ------------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------------------- |
| F-4E-45MC                                                                                  | [1] ARC-164 UHF 225-399.95, **18**; [2] aux receiver 265-284.9, 20                                                |
| F-16C_50                                                                                   | [1] COMM1 ARC-164 UHF 225-399.975, 20; [2] COMM2 ARC-222 VHF AM 116-155.975 + FM 30-87.975 (no UHF), 20           |
| FA-18C_hornet                                                                              | [1] COMM1 ARC-210 30-399.975, 20; [2] COMM2 ARC-210 30-399.975, 20                                                |
| F-15ESE                                                                                    | [1] UHF Radio 1 225-399.975, 20; [2] V/UHF Radio 2 30-399.975, 40                                                 |
| F-14A-135-GR / F-14B / F-14BU                                                              | [1] ARC-159 UHF 225-399.975 (pilot), 20; [2] ARC-182 V/UHF 30-399.975 (RIO), 30                                   |
| A-10C_2                                                                                    | [1] ARC-210 30-399.975, 25; [2] ARC-164 UHF 225-399.975, 20; [3] ARC-186 FM 30-87.995, 20                         |
| M-2000C                                                                                    | [1] UHF 225-400, 20; [2] V/UHF 118-400, 20                                                                        |
| Mirage-F1CE                                                                                | [1] TRAP-136 V/UHF 118-399.975, 20; [2] TRAP-137B UHF 225-399.975, 20                                             |
| JF-17                                                                                      | [1] one 20-preset list shared by COMM1 and COMM2, both 30-399.975                                                 |
| MiG-29 Fulcrum                                                                             | [1] R-862 V/UHF 100-149.975 + 220-399.975, 20 (cockpit channels 0-19); [2] ARK-19 ADF                             |
| AJS37                                                                                      | [1] FR 22 103-400 AM, 47: Group 100-139 (indices 1-40), Special 1-3, E, F, G, H Guard 121.5 (indices 41-47)       |
| C-130J-30                                                                                  | [1] UHF-1/2 225-399.975, 20; [2] VHF-1/2 AM 108-200.975 + FM 30-87.975 and 156-173.975, 10                        |
| C-101EB                                                                                    | [1] ARC-164 UHF 225-399.975, 20                                                                                   |
| C-101CC                                                                                    | [1] V/TVU-740 V/UHF 118-399.975, 21                                                                               |
| MB-339A                                                                                    | [1] ARC-150 UHF 225-399.975, 20; [2] SRT-651/N 30-87.975, 108-155.975, 225-399.975, 30 (cockpit channels 0-29)    |
| L-39C / L-39ZA                                                                             | [1] R-832M V/UHF 118-140 + 220-390, 20 (cockpit channels 0-19)                                                    |
| AV8BNA                                                                                     | [1] V/UHF Radio 1 30-400, 26; [2] V/UHF Radio 2 30-400, 26; [3] V/UHF RCS Presets, 30                             |
| AH-64D_BLK_II                                                                              | [1] ARC-186 VHF AM 108-151.975, 10; [2] ARC-164 UHF 225-399.975, 10; [3] and [4] ARC-201D FM 30-87.975, 10        |
| OH58D                                                                                      | [1] UHF AM 225-399.975, 20; [2] VHF AM 116-151.975, 20; [3] and [4] VHF FM 30-87.975, 21[^oh58d]                  |
| CH-47Fbl1                                                                                  | [1] ARC-186 VHF FM 30-87.975 + AM 108-151.975, 20; [2] ARC-164 UHF 225-399.975, 20; [3] ARC-201D FM 30-87.975, 10 |
| UH-1H                                                                                      | [1] UHF, 20[^uh1h]                                                                                                |
| A-10A, F-15C, MiG-29A, MiG-29S, MiG-29G, Su-25, Su-25T, Su-27, Su-33 (Flaming Cliffs 2024) | No `panelRadio`; mission presets are not possible. With SRS, players tune UHF/VHF/FM radios in the SRS overlay.   |

Not yet verified against the datamine:

| Aircraft          | Radio 1        | Radio 2        | Radio 3 |
| ----------------- | -------------- | -------------- | ------- |
| Mi-24P Hind       | 100.0-399.9 AM | 20.0-59.975 FM | —       |
| Ka-50 Black Shark | 100.0-399.9 AM | 20.0-59.9 FM   | —       |

[^oh58d]: Index 1 of the OH-58D's UHF and VHF AM radios is the manual (M) channel, and indices 2-20 are cockpit channels 1-19. On the FM radios, index 1 is cue (C), 2 is M, and 3-21 are channels 1-19. From `panelRadio` in the installed `CoreMods/aircraft/OH-58D/OH58D.lua`.

[^uh1h]: The UH-1H has no `panelRadio` in the install. Mission Editor saves in the installed missions give it one 20-channel UHF radio (ARC-51BX).

Every jet above except the Flaming Cliffs types has at least one 225-400 MHz radio, so an all-UHF main preset list works everywhere. The constraints are the second radios: F-16 COMM2 and the A-10's ARC-186 cannot tune UHF, which is why SkyEye also listens on 124.1 VHF and 32.1 FM.

The Flaming Cliffs radios can still get named channels from SRS channel preset files, one per SRS radio, which the SRS server can push to players. `missions/operation-infinity/srs-presets/README.md` has a complete set with the server setup and the file matching rules.

## Radio Presets

Use one main-radio layout in every aircraft, capped at 18 channels for the F-4E. Fill it in priority order: Strike, SkyEye GCI, the ATC frequencies (Tower, Ground, Radar; they're used by human controllers on SRS), Carrier, tankers, then flight tactical with whatever slots remain. Drop interflight channels before anything above them. Don't preset an in-game AI AWACS voice frequency; it is kept only for datalink, and voice GCI is SkyEye.

Use the second radio for SkyEye ("radio 1 to talk, radio 2 on GCI"). Radios start on channel 1, and players rarely change channels before they need to, so put SkyEye on channel 1 of every second radio. On a second radio that can tune UHF, use the main list with Strike and SkyEye swapped: SkyEye UHF on 1, Strike on 2, and main channels 3-20 on the same numbers. Put one SkyEye preset on each radio. On a VHF/FM-only radio, put SkyEye on channel 1: 124.1 VHF if it tunes VHF, otherwise 32.1 FM. Follow it with the FM flight tactical channels. Dynamic spawn templates only apply their presets at a base whose warehouse stock links the template with `linkDynTempl` (see [player-slots.md](player-slots.md)).

### Multiple Bases and Tanker Types

The list can vary in two blocks while every other channel keeps its number across the package:

- **Home block:** with more than one player base, give each base's templates the ATC channels in the same slots, with the home base first. Put the other base's Tower and Radar next, since they matter most for a divert.
- **Tanker block:** give each aircraft only the tankers its refueling system can use (boom or probe). Every receiver type needs the same number of tanker slots, so the channels after the block don't shift.

Operation Infinity (`missions/operation-infinity/AGENTS.md`) has a complete worked layout.

A-10 and helicopter flights should use FM for internal flight communication, leaving UHF free for strike coordination, JTAC, and other package traffic.
