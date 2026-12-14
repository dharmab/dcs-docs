# Standardized Communications Plan

This recipe defines a standard radio frequency plan and preset layout for DCS World missions. Players use the frequencies in the cockpit radios and in [SimpleRadio Standalone (SRS)](https://github.com/ciribob/DCS-SimpleRadioStandalone), a voice radio client for DCS.

Most frequencies are in the military UHF band (225.0-399.975 MHz AM), because every aircraft with mission presets has at least one radio that tunes it. Some modules have additional radios that cannot use the full UHF band:

- The F-16C's COMM2 (ARC-222) tunes only VHF AM and FM.
- The A-10C and A-10C II each have an ARC-186 FM radio. The A-10C also has an ARC-186 VHF AM radio, which the A-10C II replaces with the ARC-210.
- The AH-64D, OH-58D, CH-47F, and C-130J have VHF and FM radios that cannot tune UHF, alongside their UHF radio.
- The F-4E's auxiliary radio only receives, and tunes only 265.0-284.9 MHz.

The plan includes VHF and FM alternates for GCI and FM flight tactical frequencies for these radios. [Aircraft Radio Compatibility](#aircraft-radio-compatibility) lists every module's radios.

## Frequency Allocation Table

| Purpose                                     | Frequency (MHz) | Notes                                                                          |
| ------------------------------------------- | --------------- | ------------------------------------------------------------------------------ |
| **Air Traffic Control (ATC)**               |                 |                                                                                |
| Tower                                       | 254.1           | Tower and traffic pattern control                                              |
| Ground                                      | 254.3           | Taxi and ground movement. Optional, for multiple controllers.                  |
| Radar                                       | 254.5           | Departure, approach, and flight following. Optional, for multiple controllers. |
| Carrier                                     | 254.7           | Marshal, approach, and landing signal officer (LSO)                            |
| **Strike Coordination**                     |                 |                                                                                |
| Strike                                      | 255.1           | Package-wide coordination                                                      |
| **Flight Tactical**                         |                 |                                                                                |
| Red 1                                       | 260.1           | Flight internal                                                                |
| Red 2                                       | 260.3           | Flight internal                                                                |
| Red 3                                       | 260.5           | Flight internal                                                                |
| Red 4                                       | 260.7           | Flight internal                                                                |
| Red 5                                       | 260.9           | Flight internal                                                                |
| Blue 1                                      | 261.1           | Flight internal                                                                |
| Blue 2                                      | 261.3           | Flight internal                                                                |
| Blue 3                                      | 261.5           | Flight internal                                                                |
| Blue 4                                      | 261.7           | Flight internal                                                                |
| Blue 5                                      | 261.9           | Flight internal                                                                |
| Green 1                                     | 262.1           | Flight internal                                                                |
| Green 2                                     | 262.3           | Flight internal                                                                |
| Green 3                                     | 262.5           | Flight internal                                                                |
| Green 4                                     | 262.7           | Flight internal                                                                |
| Green 5                                     | 262.9           | Flight internal                                                                |
| **Flight Tactical (FM)**                    |                 | A-10 and helicopter flights                                                    |
| Yellow 1                                    | 30.1 FM         | Flight internal                                                                |
| Yellow 2                                    | 30.3 FM         | Flight internal                                                                |
| Yellow 3                                    | 30.5 FM         | Flight internal                                                                |
| Yellow 4                                    | 30.7 FM         | Flight internal                                                                |
| Yellow 5                                    | 30.9 FM         | Flight internal                                                                |
| Orange 1                                    | 31.1 FM         | Flight internal                                                                |
| Orange 2                                    | 31.3 FM         | Flight internal                                                                |
| Orange 3                                    | 31.5 FM         | Flight internal                                                                |
| Orange 4                                    | 31.7 FM         | Flight internal                                                                |
| Orange 5                                    | 31.9 FM         | Flight internal                                                                |
| **Tanker Operations**                       |                 |                                                                                |
| Basket                                      | 270.1           | KC-135 MPRS (multi-point refueling system), probe and drogue                   |
| Recovery                                    | 270.3           | S-3B carrier tanker                                                            |
| Fighter Boom                                | 270.5           | KC-135 boom for fighters                                                       |
| Heavy Boom                                  | 270.7           | KC-135 boom for heavy or slow receivers                                        |
| **Ground-Controlled Intercept (GCI)**       |                 |                                                                                |
| GCI UHF                                     | 255.3           | Primary GCI frequency                                                          |
| GCI VHF                                     | 124.1 VHF       | VHF alternate                                                                  |
| GCI FM                                      | 32.1 FM         | FM alternate                                                                   |
| In-Game AWACS                               | 255.5           | Reserved. Do not preset. See [Radio Presets](#radio-presets).                  |
| C2                                          | 255.7           | Command and control (C2) by human controllers on SRS                           |
| **Joint Terminal Attack Controller (JTAC)** |                 |                                                                                |
| JTAC 1                                      | 32.3 FM         | Forward air controller                                                         |
| JTAC 2                                      | 32.5 FM         | Forward air controller                                                         |
| JTAC 3                                      | 32.7 FM         | Forward air controller                                                         |
| JTAC 4                                      | 32.9 FM         | Forward air controller                                                         |
| **Reserved**                                |                 |                                                                                |
| Military Guard                              | 243.0           | Military emergency frequency                                                   |
| Civil Guard                                 | 121.5 VHF       | International emergency frequency                                              |
| Aux Reserved                                | 265.0-284.9     | Compatible with the F-4E auxiliary radio                                       |

## Design Rationale

Frequencies are grouped by function. Within a group, frequencies are 0.2 MHz apart (254.1, 254.3, 254.5), which makes them easy to remember and tune. The gaps between groups leave room to add frequencies.

ATC frequencies are in the 254 MHz range. Strike, GCI, and C2 frequencies are in the 255 MHz range. Fighter flight tactical frequencies are in the 260-263 MHz range. Tanker frequencies are in the 270 MHz range. The 265.0-284.9 MHz range is reserved for future expansion.

FM frequencies (30-88 MHz) are for A-10 and helicopter flights. These aircraft have an FM radio alongside UHF, so a flight can talk internally on FM and keep its UHF radio on strike coordination, JTAC, and package traffic. Aircraft with only UHF radios cannot monitor FM, so mixed packages should coordinate on UHF.

The plan avoids guard (243.0 MHz military, 121.5 MHz civil). The UHF frequencies stay inside the 225-400 MHz band that all DCS military aircraft support. The plan also avoids 250-252 MHz, because many airfields on the Syria, Caucasus, Nevada, and other maps use ATC frequencies in that range.

## Aircraft Radio Compatibility

The table lists each aircraft's radios, one per line, with tuning range and preset count. The values are read from each type's `panelRadio` table in [Quaggles' DCS Lua Datamine](https://github.com/Quaggles/dcs-lua-datamine) (`_G/db/Units/Planes/Plane/<type>.lua`) or in the installed `CoreMods/aircraft` directory.

In a mission, a unit's `Radio` table is indexed in `panelRadio` order. Each radio line starts with this index. Each `Radio[n]` entry has parallel `channels` (MHz) and `modulations` (0 = AM, 1 = FM) arrays.

If a radio's `panelRadio` channels set `editableName = true`, its `Radio[n]` entry also takes a `channelsNames` array of preset names, such as `[1] = "STRIKE"`. The Mission Editor writes this array beside `channels`. In DCS 2.9.27, only the A-10C II ARC-210 sets `editableName`.

| Aircraft (type)                 | Radios (index: radio, range in MHz, presets)                                                                                                                                                                                        |
| ------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| F-4E-45MC                       | 1: ARC-164 UHF, 225-399.95, **18**<br>2: auxiliary receiver (receive only), 265-284.9, 20                                                                                                                                           |
| F-16C_50                        | 1: COMM1 ARC-164 UHF, 225-399.975, 20<br>2: COMM2 ARC-222, AM 116-155.975 + FM 30-87.975, 20                                                                                                                                        |
| FA-18C_hornet                   | 1: COMM1 ARC-210, 30-399.975, 20<br>2: COMM2 ARC-210, 30-399.975, 20                                                                                                                                                                |
| F-15ESE                         | 1: UHF Radio 1, 225-399.975, 20<br>2: V/UHF Radio 2, 30-399.975, 40                                                                                                                                                                 |
| F-14A-135-GR<br>F-14B<br>F-14BU | 1: ARC-159 UHF (pilot), 225-399.975, 20<br>2: ARC-182 V/UHF (RIO), 30-399.975, 30                                                                                                                                                   |
| A-10C                           | 1: ARC-186 VHF AM, 116-151.975, 20<br>2: ARC-164 UHF, 225-399.975, 20<br>3: ARC-186 FM, 30-87.995, 20                                                                                                                               |
| A-10C_2                         | 1: ARC-210, FM 30-87.975 + AM 108-135.995 + AM/FM 136-155.995 (FM default) + FM 156-173.975 + AM/FM 225-399.975 (AM default), 25, named presets (`editableName`)<br>2: ARC-164 UHF, 225-399.975, 20<br>3: ARC-186 FM, 30-87.995, 20 |
| M-2000C                         | 1: UHF, 225-400, 20<br>2: V/UHF, 118-400, 20                                                                                                                                                                                        |
| Mirage-F1CE                     | 1: TRAP-136 V/UHF, 118-399.975, 20<br>2: TRAP-137B UHF, 225-399.975, 20                                                                                                                                                             |
| JF-17                           | 1: one preset list shared by COMM1 and COMM2, 30-399.975, 20                                                                                                                                                                        |
| MiG-29 Fulcrum                  | 1: R-862 V/UHF, 100-149.975 + 220-399.975, 20 (cockpit channels 0-19)<br>2: ARK-19 ADF                                                                                                                                              |
| AJS37                           | 1: FR 22, AM 103-400, 47: Group 100-139 (indices 1-40), Special 1-3, E, F, G, H Guard 121.5 (indices 41-47)                                                                                                                         |
| C-130J-30                       | 1: UHF-1/2, 225-399.975, 20<br>2: VHF-1/2, AM 108-200.975 + FM 30-87.975 and 156-173.975, 10                                                                                                                                        |
| C-101EB                         | 1: ARC-164 UHF, 225-399.975, 20                                                                                                                                                                                                     |
| C-101CC                         | 1: V/TVU-740 V/UHF, 118-399.975, 21                                                                                                                                                                                                 |
| MB-339A                         | 1: ARC-150 UHF, 225-399.975, 20<br>2: SRT-651/N, 30-87.975 + 108-155.975 + 225-399.975, 30 (cockpit channels 0-29)                                                                                                                  |
| L-39C<br>L-39ZA                 | 1: R-832M V/UHF, 118-140 + 220-390, 20 (cockpit channels 0-19)                                                                                                                                                                      |
| AV8BNA                          | 1: V/UHF Radio 1, 30-400, 26<br>2: V/UHF Radio 2, 30-400, 26<br>3: V/UHF RCS Presets, 30                                                                                                                                            |
| AH-64D_BLK_II                   | 1: ARC-186 VHF AM, 108-151.975, 10<br>2: ARC-164 UHF, 225-399.975, 10<br>3 and 4: ARC-201D FM, 30-87.975, 10                                                                                                                        |
| OH58D                           | 1: UHF AM, 225-399.975, 20<br>2: VHF AM, 116-151.975, 20<br>3 and 4: VHF FM, 30-87.975, 21[^oh58d]                                                                                                                                  |
| CH-47Fbl1                       | 1: ARC-186, FM 30-87.975 + AM 108-151.975, 20<br>2: ARC-164 UHF, 225-399.975, 20<br>3: ARC-201D FM, 30-87.975, 10                                                                                                                   |
| UH-1H                           | 1: UHF, 20[^uh1h]                                                                                                                                                                                                                   |

The Flaming Cliffs 2024 aircraft (A-10A, F-15C, MiG-29A, MiG-29S, MiG-29G, Su-25, Su-25T, Su-27, and Su-33) have no `panelRadio`, so missions cannot set their presets. With SRS, players tune UHF, VHF, and FM radios in the SRS overlay.

Not yet verified against the datamine:

| Aircraft          | Radio 1        | Radio 2        | Radio 3 |
| ----------------- | -------------- | -------------- | ------- |
| Mi-24P Hind       | 100.0-399.9 AM | 20.0-59.975 FM | —       |
| Ka-50 Black Shark | 100.0-399.9 AM | 20.0-59.9 FM   | —       |

[^oh58d]: Index 1 of the OH-58D's UHF and VHF AM radios is the manual (M) channel, and indices 2-20 are cockpit channels 1-19. On the FM radios, index 1 is cue (C), 2 is M, and 3-21 are channels 1-19. Read from `panelRadio` in the installed `CoreMods/aircraft/OH-58D/OH58D.lua`.

[^uh1h]: The UH-1H has no `panelRadio` in the install. Mission Editor saves in the installed missions give it one 20-channel UHF radio (ARC-51BX).

Every jet above except the Flaming Cliffs types has at least one 225-400 MHz radio, so an all-UHF main preset list works in all of them. Some of their other radios cannot tune UHF, such as the F-16's COMM2 and the ARC-186 radios in the A-10C and A-10C II. For these radios, [SkyEye](https://github.com/dharmab/skyeye), a GCI bot that talks to players over SRS, also listens on 124.1 VHF and 32.1 FM.

SRS channel preset files can give the Flaming Cliffs radios named channels. Each file covers one SRS radio, and the SRS server can push the files to players. [`missions/operation-infinity/srs-presets/README.md`](../../missions/operation-infinity/srs-presets/README.md) contains a complete set, the server setup, and the file matching rules.

## Radio Presets

Use one main-radio layout in every aircraft. The F-4E's primary radio has 18 presets, so cap the layout at 18 channels. Otherwise, the F-4E loses the channels after 18. Fill the layout in this order:

1. Strike
2. SkyEye GCI
3. C2
4. ATC: Tower, Ground, Radar. Human controllers use these on SRS.
5. Carrier
6. Tankers
7. Flight tactical, in the remaining slots

If the channels do not fit, drop flight tactical channels first.

Do not preset the In-Game AWACS frequency. DCS AI AWACS voice calls are poor, so set AI AWACS to datalink only (`communication = false`, see [awacs-setup.md](awacs-setup.md)). SkyEye is the voice GCI.

Use the second radio for SkyEye, so players talk on radio 1 and listen to GCI on radio 2. Radios start on channel 1, and players rarely change channels before they need to, so put SkyEye on channel 1 of every second radio. Each radio has one SkyEye preset.

- On a second radio that can tune UHF, use the main list with Strike and SkyEye swapped: SkyEye UHF on 1, Strike on 2, and main channels 3-20 on the same numbers.
- On a VHF/FM-only radio, put SkyEye on channel 1: 124.1 VHF if the radio tunes VHF, otherwise 32.1 FM. Follow it with the FM flight tactical channels.

Dynamic spawn templates apply their presets only at a base whose warehouse stock links the template with `linkDynTempl`. See [player-slots.md](player-slots.md).

### Multiple Bases and Tanker Types

Two blocks of the list can vary between aircraft. Every other channel keeps its number across the package.

- **Home block:** with more than one player base, give each base's templates the ATC channels in the same slots. Put the home base first in departure order (Ground, Tower, Radar). Put the other base next in the order a diverting pilot calls them (Radar, Tower, Ground).
- **Tanker block:** give each aircraft only the tankers its refueling system can use (boom or probe). Give every receiver type the same number of tanker slots. Otherwise, the channels after the block shift.

[`missions/operation-infinity/AGENTS.md`](../../missions/operation-infinity/AGENTS.md) contains a complete worked layout for Operation Infinity.
