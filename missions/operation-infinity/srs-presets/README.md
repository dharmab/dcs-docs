# SRS Channel Presets

Flaming Cliffs aircraft have no mission radio presets, so in SRS their radios start with no channels. These files give each of their SRS radios the Operation Infinity comm plan as named channels. Players pick a channel in the SRS overlay instead of typing frequencies.

The files are generated from [`../comms.json`](../comms.json) by [`../generate_srs_presets.py`](../generate_srs_presets.py). Don't edit them by hand.

## Files

| File              | SRS radio                               | Aircraft                                                                  | Channels                         |
| ----------------- | --------------------------------------- | ------------------------------------------------------------------------- | -------------------------------- |
| `anarc164uhf.txt` | AN/ARC-164 UHF (F-15C: UHF-1 and UHF-2) | F-15C, A-10A; expansion radio on MiG-29A/S/G, Su-25, Su-25T, Su-27, Su-33 | All UHF channels                 |
| `r800.txt`        | R-800                                   | Su-27, Su-33                                                              | All UHF channels, Civil Guard    |
| `r862.txt`        | R-862                                   | MiG-29A, MiG-29S, MiG-29G, Su-25, Su-25T                                  | All UHF channels, Civil Guard    |
| `r828.txt`        | R-828                                   | Su-25, Su-25T                                                             | Magic FM, Yellow 1-5, Orange 1-5 |
| `anarc186vfm.txt` | AN/ARC-186(V) FM                        | A-10A                                                                     | Magic FM, Yellow 1-5, Orange 1-5 |

Expansion radios exist only when the SRS server enables them.

Two radios get no file:

- **AN/ARC-186(V) VHF** (A-10A; expansion radio on F-15C and MiG-29s): SRS would also load its file into the A-10A's AN/ARC-186(V) FM (see [How SRS matches files](#how-srs-matches-files)), and the comm plan has only Magic VHF and Civil Guard for it. These aircraft all have a UHF radio for Magic.
- **R-864 HF** (Su-27, Su-33): the comm plan has no HF frequencies.

## Server Setup

Requires SRS 2.2.0.4 or later.[^wiki]

1. Copy the `.txt` files into a `Presets` folder next to the SRS server's config file (`server.cfg`, or the file passed with `-cfg=`).[^server]
2. In `server.cfg`, under `[General Settings]`, set `SERVER_PRESETS_ENABLED=true`. The server UI calls this Server Channel Presets. It is off by default.[^server]
3. Restart the SRS server.

Each player has to opt in to server channel presets in their SRS client. When they do, their channel lists show the server's presets.[^wiki]

## Client Setup

Without server presets, each player can copy the files into their SRS client's presets folder. That is the folder set in the client's settings, or the client's working directory (usually its install folder) if none is set.[^client] SRS loads a radio's file when the radio appears. The overlay's reload button reloads the list.[^wiki]

## How SRS Matches Files

SRS reduces radio names and file names to lowercase letters and digits. It loads the first `.txt` file whose reduced name is a prefix of the radio's reduced name.[^client] That is why:

- `anarc164uhf.txt` also covers the F-15C's AN/ARC-164 UHF-1 and UHF-2.
- A file for AN/ARC-186(V) (`anarc186v.txt`) would also match AN/ARC-186(V) FM (`anarc186vfm`). `generate_srs_presets.py` refuses to write a file whose name is a prefix of another listed radio.

Radio names come from the SRS export modules for each aircraft.[^modules]

## File Format

One channel per line as `NAME|MHz`, for example `STRIKE|255.1`.[^client] Each file lists the comm plan frequencies its radio can tune, in comm plan order. Magic's VHF and FM copies appear only on radios that cannot tune Magic on UHF.

## Updating

Edit `../comms.json`, then from the mission directory run:

```sh
uv run python generate_srs_presets.py
```

`make check-srs-presets` (part of `make check`) fails if a file is stale. After updating, copy the files to the server again.

[^wiki]: [SRS wiki: Presets](https://github.com/ciribob/DCS-SimpleRadioStandalone/wiki/Presets)

[^server]: SRS source: `Common/Settings/ServerChannelPresetHelper.cs` and `Common/Settings/Setting/ServerSettingsKeys.cs` in [DCS-SimpleRadioStandalone](https://github.com/ciribob/DCS-SimpleRadioStandalone)

[^client]: SRS source: `DCS-SR-Client/Settings/RadioChannels/FilePresetChannelsStore.cs` in [DCS-SimpleRadioStandalone](https://github.com/ciribob/DCS-SimpleRadioStandalone)

[^modules]: SRS source: `Scripts/DCS-SRS/Scripts/DCS-SRS-Modules/` (`A10A.lua`, `F15C.lua`, `MiG29.lua`, `Su25.lua`, `Su27.lua`) in [DCS-SimpleRadioStandalone](https://github.com/ciribob/DCS-SimpleRadioStandalone)
