# SRS Channel Presets

Channel lists for the SRS radios in Flaming Cliffs aircraft, which have no in-game presets, and the radios for SRS External AWACS Mode (EAM). Generated from the frequencies and SRS radios in `../comms.json` by `../generate_comms.py`.

| File              | Radio                         | Aircraft                                 |
| ----------------- | ----------------------------- | ---------------------------------------- |
| `anarc164uhf.txt` | AN/ARC-164 UHF (UHF-1, UHF-2) | F-15C, A-10A, others as expansion radio  |
| `r800.txt`        | R-800                         | Su-27, Su-33                             |
| `r862.txt`        | R-862                         | MiG-29A, MiG-29S, MiG-29G, Su-25, Su-25T |
| `r828.txt`        | R-828                         | Su-25, Su-25T                            |
| `anarc186vfm.txt` | AN/ARC-186(V) FM              | A-10A                                    |
| `eamuhf.txt`      | EAM UHF 1-8                   | EAM                                      |
| `eamfm.txt`       | EAM FM 1-2                    | EAM                                      |

The ARC-186(V) VHF radio has no file. SRS picks a radio's file by prefix match on the name with punctuation removed, so `anarc186v.txt` would also load into `anarc186vfm`.

## External AWACS Mode

`awacs-radios-custom.json` sets the EAM radios: an intercom, eight UHF radios, and two FM radios. Each radio starts on a different frequency, in this order: Krymsk Ground, Tower, and Radar, Stennis, Strike, then the Red 1, Blue 1, Green 1, Yellow 1, and Orange 1 tactical frequencies. The UHF radios monitor Guard.

The EAM channel lists are in the same order: ATC, Strike, tactical, then SkyEye, tankers, and Guard.

## Server

Needs SRS 2.2.0.4 or later for channel presets. `scripts/deploy_operation_infinity.py` does these steps, using the running SRS server's config, `--srs-config`, or `Server\server.cfg` in the SRS install folder. To do it by hand:

1. Copy the `.txt` files and `awacs-radios-custom.json` into a `Presets` folder next to `server.cfg`.
2. Set `SERVER_PRESETS_ENABLED=true` and `SERVER_EAM_RADIO_PRESET_ENABLED=true` under `[General Settings]` in `server.cfg`.
3. Restart the server.

Players must opt in to server channel presets in their SRS client. Server EAM radios are on by default in the client.

## Client

To use the files without server presets, copy the `.txt` files into the SRS client's presets folder (set in the client settings; defaults to the client's install folder). For the EAM radios, copy `awacs-radios-custom.json` into the client's install folder.

See the [SRS wiki](https://github.com/ciribob/DCS-SimpleRadioStandalone/wiki/Presets) for details.
