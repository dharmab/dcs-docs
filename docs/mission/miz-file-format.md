# MIZ File Format

A MIZ file is a DCS World mission. It is a ZIP archive containing the files that define the mission.

## Archive Contents

### mission

The `mission` file is a [Lua](https://www.lua.org/about.html) table that contains the main mission data. See [Mission File Schema](mission-file-schema.md).

The mission file defines:

| Data              | Contents                                                                                                                                                    |
| ----------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Date and time     | The mission date (`date`) and start time                                                                                                                    |
| Weather           | Wind speeds and directions at multiple altitudes, cloud coverage and presets, fog, visibility, temperature, and atmospheric conditions                      |
| Theatre           | The map name (also stored separately in the `theatre` file)                                                                                                 |
| Coalitions        | The `coalition` table contains the blue (typically NATO/Western) and red (typically OPFOR) sides, each with their own countries and units                   |
| Countries         | Within each coalition, countries contain groups of units organized by category (plane, helicopter, vehicle, ship, static)                                   |
| Groups and units  | Each group contains one or more units with properties like position, type, skill level, loadout, callsign, and waypoints                                    |
| Triggers          | A trigger system with conditions and actions that drive mission scripting. Triggers reference dictionary keys and resource keys for text and embedded files |
| Navigation points | Named waypoints that can be referenced by units and triggers                                                                                                |
| Ground control    | Settings for Combined Arms roles like artillery commander and forward observer                                                                              |

Trigger actions can embed Lua scripts.

### theatre

The `theatre` file is a plain text file that contains the map (theatre) name, such as "Caucasus", "Nevada", "PersianGulf", or "Syria". The top-level `theatre` key in the [`mission`](mission-file-schema.md) table has the same value. The `theatre` file is optional. DCS loads the terrain named by `mission.theatre` and does not read the `theatre` file.

### warehouses

The `warehouses` file is a Lua table that contains the supply levels for each warehouse. Warehouses are airbases, FARPs, and other points where aircraft rearm and refuel. Each entry sets quantities of fuel, ammunition, weapons, and other supplies. The structure varies by theatre, since maps have different default airbases and warehouses.

```lua
warehouses = {
    airports = {
        [15] = { coalition = "BLUE", ... },   -- keyed by airdrome ID
    },
    warehouses = {
        [726] = { coalition = "blue", ... },  -- keyed by unitId of a FARP, ship, or warehouse static
    },
}
```

`airports` has an entry for every airdrome on the theatre.

#### Warehouse Entry

`airports[id]` and `warehouses[unitId]` entries have the same fields.

| Field                 | Type    | Description                                                                                              |
| --------------------- | ------- | -------------------------------------------------------------------------------------------------------- |
| `coalition`           | string  | Owning coalition: `"BLUE"`, `"RED"`, or `"NEUTRAL"` (any case)                                           |
| `unlimitedAircrafts`  | boolean | Ignore the `aircrafts` stock                                                                             |
| `unlimitedFuel`       | boolean | Ignore the fuel stock                                                                                    |
| `unlimitedMunitions`  | boolean | Ignore the `weapons` stock                                                                               |
| `OperatingLevel_Air`  | number  | Minimum aircraft stock, in percent                                                                       |
| `OperatingLevel_Eqp`  | number  | Minimum munitions stock, in percent                                                                      |
| `OperatingLevel_Fuel` | number  | Minimum fuel stock, in percent                                                                           |
| `jet_fuel`            | table   | `{ InitFuel = number }`: initial jet fuel, in tons                                                       |
| `gasoline`            | table   | `{ InitFuel = number }`: initial aviation gasoline, in tons                                              |
| `methanol_mixture`    | table   | `{ InitFuel = number }`: initial MW50 water-methanol mixture, in tons                                    |
| `diesel`              | table   | `{ InitFuel = number }`: initial diesel, in tons                                                         |
| `speed`               | number  | Resupply convoy speed (m/s)                                                                              |
| `periodicity`         | number  | Resupply interval (minutes)                                                                              |
| `size`                | number  | Resupply size                                                                                            |
| `suppliers`           | table   | Array of `{ Id = number, type = "airports" \| "warehouses" }`, naming the entries that resupply this one |
| `aircrafts`           | table   | `{ planes = { [type] = Stock }, helicopters = { [type] = Stock } }`, keyed by unit type name             |
| `weapons`             | table   | Array of `{ wsType = { n, n, n, n }, initialAmount = number }`                                           |
| `dynamicSpawn`        | boolean | Enables dynamic spawn at the warehouse                                                                   |
| `allowHotStart`       | boolean | Lets dynamic-spawn players choose a hot or cold start                                                    |
| `dynamicCargo`        | boolean | Enables dynamic cargo                                                                                    |
| `voip`                | boolean | A setting for DCS's built-in VoIP                                                                        |

`aircrafts` and `weapons` are empty tables when the warehouse has no stock list, such as when `unlimitedAircrafts` or `unlimitedMunitions` is set.

#### Aircraft Stock

| Field           | Type    | Description                                                                                            |
| --------------- | ------- | ------------------------------------------------------------------------------------------------------ |
| `wsType`        | table   | Four-number type ID, such as `{ 1, 1, 1, 275 }` for the F-16C. The sim counts an entry without it as 0 |
| `initialAmount` | number  | Number of airframes                                                                                    |
| `unlimited`     | boolean | Unlimited airframes of this type                                                                       |
| `linkDynTempl`  | number  | `groupId` of the dynamic spawn template group used for this type. Absent when not linked               |

### options

The `options` file is a Lua table that contains mission difficulty settings that can override the player's options. It also contains leftover global options from whoever last saved the mission, including graphics settings and username. DCS ignores most of this extra data. The `options` file is optional.

The file is a copy of the options of the player who last saved the mission (`Saved Games/DCS/Config/options.lua`), with `playerName` set to that player's callsign. To force settings on players, use the [`forcedOptions`](mission-file-schema.md#forcedoptions) table in `mission` instead.

| Field           | Type   | Description                                                                              |
| --------------- | ------ | ---------------------------------------------------------------------------------------- |
| `playerName`    | string | Callsign of the player who saved the mission                                             |
| `difficulty`    | table  | Gameplay settings, keyed by option name (`fuel`, `immortal`, `labels`, `optionsView`, …) |
| `graphics`      | table  | Graphics settings                                                                        |
| `miscellaneous` | table  | Miscellaneous settings                                                                   |
| `sound`         | table  | Sound settings                                                                           |
| `views`         | table  | Camera settings                                                                          |
| `VR`            | table  | VR settings                                                                              |
| `plugins`       | table  | Per-module settings, keyed by module name                                                |
| `format`        | number | Options file format version                                                              |

The sections match the player's `options.lua`, and their keys and defaults are in `MissionEditor/data/scripts/options.lua` in the DCS install.

### l10n Directory

The `l10n` directory contains localized resources. Most missions have one language and only a `DEFAULT` subdirectory.

#### l10n/DEFAULT/dictionary

The `dictionary` file is a Lua table that maps dictionary keys to their text. Keys follow naming conventions like `DictKey_ActionText_112` or `DictKey_descriptionBlueTask_3`. The mission file references these keys, and DCS resolves them at runtime. The dictionary contains briefing text, radio transmissions, trigger messages, and other localized strings.

#### l10n/DEFAULT/mapResource

The `mapResource` file is a Lua table that maps resource keys to the filenames of embedded assets. Keys follow naming conventions like `ResKey_Action_6` or `ResKey_ImageBriefing_428`. Triggers refer to resources with `getValueResourceByKey()`.

#### Embedded Assets

Audio, image, and script files are stored directly in the `l10n/DEFAULT` directory. When referenced from Lua scripts, paths may include virtual directories (e.g., `AUDIO/ELT.ogg`) that DCS maps to the actual file locations at runtime. <!-- TODO: MISSING - Document the complete mapping of virtual directory paths to actual file locations within the MIZ archive -->

Common asset types include:

| Asset Type        | Uses                                                           |
| ----------------- | -------------------------------------------------------------- |
| Audio files (OGG) | Radio transmissions, ATIS recordings, ambient sounds           |
| Images (JPG/PNG)  | Briefing images, kneeboard pages, mission patches, UI elements |
| Lua scripts       | Community frameworks (MIST, MOOSE) and custom mission scripts  |

## Working with MIZ Files

MIZ files can be extracted and repacked with standard archive tools, so programs can edit mission data without the Mission Editor.

When you repack a MIZ file, check that:

1. `mission`, `theatre`, `warehouses`, and `options` are at the root of the archive.
2. The `l10n` directory structure is unchanged.
3. The archive tool adds no extra compression metadata, which could confuse DCS.

<!-- TODO: QA - Verify specific compression settings required when repacking MIZ files (compression level, method, store vs deflate) -->
