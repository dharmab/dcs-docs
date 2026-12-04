# SRS Channel Presets

Channel lists for the SRS radios in Flaming Cliffs aircraft, which have no in-game presets. Generated from the frequencies and SRS radios in `../comms.json` by `../generate_comms.py`.

| File              | Radio                         | Aircraft                                 |
| ----------------- | ----------------------------- | ---------------------------------------- |
| `anarc164uhf.txt` | AN/ARC-164 UHF (UHF-1, UHF-2) | F-15C, A-10A, others as expansion radio  |
| `r800.txt`        | R-800                         | Su-27, Su-33                             |
| `r862.txt`        | R-862                         | MiG-29A, MiG-29S, MiG-29G, Su-25, Su-25T |
| `r828.txt`        | R-828                         | Su-25, Su-25T                            |
| `anarc186vfm.txt` | AN/ARC-186(V) FM              | A-10A                                    |

The ARC-186(V) VHF radio has no file. SRS picks a radio's file by prefix match on the name with punctuation removed, so `anarc186v.txt` would also load into `anarc186vfm`.

## Server

Needs SRS 2.2.0.4 or later. `scripts/deploy_operation_infinity.py` does these steps, using the running SRS server's config, `--srs-config`, or `Server\server.cfg` in the SRS install folder. To do it by hand:

1. Copy the `.txt` files into a `Presets` folder next to `server.cfg`.
2. Set `SERVER_PRESETS_ENABLED=true` under `[General Settings]` in `server.cfg`.
3. Restart the server.

Players must opt in to server presets in their SRS client.

## Client

To use the files without server presets, copy them into the SRS client's presets folder (set in the client settings; defaults to the client's install folder).

See the [SRS wiki](https://github.com/ciribob/DCS-SimpleRadioStandalone/wiki/Presets) for details.
