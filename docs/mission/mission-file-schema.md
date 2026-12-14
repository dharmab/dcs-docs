# Mission File Schema

The `mission` file is a [Lua](https://www.lua.org/about.html) table that contains the complete mission definition. This page documents every top-level key and its nested structures.

> ⚠️ DCS fails to load a mission that omits a required key. Use `{}` for an unused required table, such as `goals` in a mission without scoring.

## Top-Level Keys

| Key                       | Type   | Required | Description                                                                  |
| ------------------------- | ------ | -------- | ---------------------------------------------------------------------------- |
| `coalition`               | table  | Yes      | Unit placement organized by coalition (blue/red/neutrals)                    |
| `coalitions`              | table  | Yes      | Country ID assignments to each coalition                                     |
| `currentKey`              | number | Yes      | Internal counter for generating unique IDs                                   |
| `date`                    | table  | No       | Mission date (Year, Month, Day)                                              |
| `descriptionBlueTask`     | string | Yes      | Dictionary key for blue coalition briefing text                              |
| `descriptionNeutralsTask` | string | No       | Dictionary key for neutral coalition briefing text                           |
| `descriptionRedTask`      | string | Yes      | Dictionary key for red coalition briefing text                               |
| `descriptionText`         | string | Yes      | Dictionary key for main mission description                                  |
| `drawings`                | table  | No       | F10 map drawings and annotations                                             |
| `failures`                | table  | No       | Aircraft system failure configurations                                       |
| `forcedOptions`           | table  | No       | Mission-enforced difficulty settings                                         |
| `goals`                   | table  | Yes      | Mission scoring goals and objectives                                         |
| `groundControl`           | table  | No       | Combined Arms role settings                                                  |
| `map`                     | table  | No       | Mission Editor map view settings                                             |
| `maxDictId`               | number | No       | Highest dictionary key ID used                                               |
| `pictureFileNameB`        | table  | No       | Briefing images for blue coalition                                           |
| `pictureFileNameN`        | table  | No       | Briefing images for neutral coalition                                        |
| `pictureFileNameR`        | table  | No       | Briefing images for red coalition                                            |
| `pictureFileNameServer`   | table  | No       | Briefing images for server (multiplayer)                                     |
| `requiredModules`         | table  | No       | List of required DLC modules                                                 |
| `result`                  | table  | Yes      | Mission result conditions and scoring                                        |
| `sortie`                  | string | No       | Dictionary key for mission sortie name                                       |
| `start_time`              | number | Yes      | Mission start time in seconds from midnight                                  |
| `theatre`                 | string | No       | Map/theatre name (e.g., "Syria", "Caucasus"). DCS loads Caucasus when absent |
| `trig`                    | table  | Yes      | Legacy trigger system (compiled actions)                                     |
| `triggers`                | table  | No       | Trigger zones defined in the mission                                         |
| `trigrules`               | table  | No       | Trigger rules with conditions and actions                                    |
| `version`                 | number | Yes      | Mission file format version                                                  |
| `weather`                 | table  | Yes      | Weather configuration                                                        |

---

## coalition

`coalition` contains the unit placements, organized by coalition. Each coalition has a bullseye, navigation points, and countries that contain groups.

```lua
coalition = {
    blue = {
        bullseye = { x = number, y = number },
        nav_points = { ... },
        country = { ... }
    },
    red = { ... },
    neutrals = { ... }
}
```

### coalition.[side].bullseye

`bullseye` is the coalition's bullseye reference point. Players, AI, and aircraft avionics give positions as a bearing and range from it.

| Field | Type   | Description                            |
| ----- | ------ | -------------------------------------- |
| `x`   | number | X coordinate (meters, map coordinates) |
| `y`   | number | Y coordinate (meters, map coordinates) |

### coalition.[side].nav_points

`nav_points` contains named navigation waypoints that the coalition's units can use.

| Field         | Type   | Description                                                       |
| ------------- | ------ | ----------------------------------------------------------------- |
| `type`        | string | Waypoint type (e.g., "Default")                                   |
| `comment`     | string | Description or label                                              |
| `callsignStr` | string | Display name for the waypoint                                     |
| `id`          | number | Unique waypoint ID                                                |
| `properties`  | table  | [Waypoint navigation properties](#waypoint-navigation-properties) |
| `x`           | number | X coordinate                                                      |
| `y`           | number | Y coordinate                                                      |
| `callsign`    | number | Numeric callsign (unsure of purpose)                              | <!-- TODO: QA - Verify the purpose of the numeric callsign field in nav_points --> |

### coalition.[side].country

`country` is an array of the countries in the coalition. Each country contains groups, organized by unit category.

| Field        | Type   | Description                                                                    |
| ------------ | ------ | ------------------------------------------------------------------------------ |
| `id`         | number | Country ID (DCS country enum)                                                  |
| `name`       | string | Country name                                                                   |
| `helicopter` | table  | `{ group = { ... } }`: array of [aircraft groups](#aircrafthelicopter-group)   |
| `plane`      | table  | `{ group = { ... } }`: array of [aircraft groups](#aircrafthelicopter-group)   |
| `vehicle`    | table  | `{ group = { ... } }`: array of [ground vehicle groups](#ground-vehicle-group) |
| `ship`       | table  | `{ group = { ... } }`: array of [ship groups](#ship-group)                     |
| `static`     | table  | `{ group = { ... } }`: array of [static object groups](#static-object-group)   |

Each category table has a single key, `group`, whose value is the array of groups. A category with no groups is omitted.

```lua
country = {
    [1] = {
        id = 80,
        name = "CJTF Blue",
        plane = {
            group = {
                [1] = { groupId = 1, name = "Viper-1", units = { ... }, route = { ... }, ... },
            },
        },
    },
}
```

---

## coalitions

`coalitions` maps country IDs to coalition sides. Each coalition is an array of numeric country IDs.

```lua
coalitions = {
    blue = { 21, 11, 8, 80, ... },
    red = { 18, 24, 27, 81, ... },
    neutrals = { 70, 83, 23, ... }
}
```

`neutrals` is optional. A country in neither `blue` nor `red` is neutral.

---

## date

`date` sets the mission date.

| Field   | Type   | Description         |
| ------- | ------ | ------------------- |
| `Year`  | number | Year (e.g., 2016)   |
| `Month` | number | Month (1-12)        |
| `Day`   | number | Day of month (1-31) |

---

## drawings

`drawings` contains the F10 map drawing layers and their visibility settings.

```lua
drawings = {
    options = { hiddenOnF10Map = { ... } },
    layers = { ... },
}
```

`options` has one field, `hiddenOnF10Map`.

### drawings.options.hiddenOnF10Map

`hiddenOnF10Map` sets which player roles see the drawings.

| Field                | Type  | Description                                                |
| -------------------- | ----- | ---------------------------------------------------------- |
| `Observer`           | table | Visibility by coalition for observers                      |
| `Instructor`         | table | Visibility by coalition for instructors                    |
| `ForwardObserver`    | table | Visibility by coalition for forward observers              |
| `ArtilleryCommander` | table | Visibility by coalition for artillery commanders           |
| `Spectrator`         | table | Visibility by coalition for spectators (note: typo in DCS) |
| `Pilot`              | table | Visibility by coalition for pilots                         |

Each role has sub-fields: `Neutral`, `Blue`, `Red` (boolean).

### drawings.layers

`layers` is an array of drawing layers, each with its visibility and objects. It is required when `drawings.options` is present, and ignored otherwise. It contains exactly the `Red`, `Blue`, `Neutral`, `Common`, and `Author` layers, in any order. The array index sets the layer order in the Mission Editor.

| Field     | Type    | Description                                                 |
| --------- | ------- | ----------------------------------------------------------- |
| `visible` | boolean | Whether layer is visible                                    |
| `name`    | string  | Layer name: `Red`, `Blue`, `Neutral`, `Common`, or `Author` |
| `objects` | table   | Array of drawing objects                                    |

```lua
["layers"] = {
    [1] = { ["visible"] = true, ["name"] = "Red", ["objects"] = {} },
    [2] = { ["visible"] = true, ["name"] = "Blue", ["objects"] = {} },
    [3] = { ["visible"] = true, ["name"] = "Neutral", ["objects"] = {} },
    [4] = { ["visible"] = true, ["name"] = "Common", ["objects"] = {} },
    [5] = { ["visible"] = true, ["name"] = "Author", ["objects"] = {} },
},
```

#### Drawing Object

Every drawing object has these fields:

| Field             | Type    | Description                                                      |
| ----------------- | ------- | ---------------------------------------------------------------- |
| `primitiveType`   | string  | `"Line"`, `"Polygon"`, `"TextBox"`, or `"Icon"`                  |
| `name`            | string  | Object name                                                      |
| `colorString`     | string  | Line or text color as an RGBA hex string, such as `"0xff0000ff"` |
| `mapX`            | number  | X position                                                       |
| `mapY`            | number  | Y position                                                       |
| `visible`         | boolean | Visibility flag                                                  |
| `layerName`       | string  | Name of the layer that contains the object                       |
| `hiddenOnPlanner` | boolean | Optional. Hidden in mission planner                              |

The remaining fields depend on `primitiveType` and `polygonMode`:

| Type and mode                       | Fields                                                                                                             |
| ----------------------------------- | ------------------------------------------------------------------------------------------------------------------ |
| `Line`                              | `lineMode` (`"segments"`, `"segment"`, `"free"`), `style`, `closed`, `thickness`, `points`                         |
| `Polygon`, `polygonMode = "circle"` | `style`, `thickness`, `radius`, `fillColorString`                                                                  |
| `Polygon`, `polygonMode = "oval"`   | `style`, `thickness`, `r1`, `r2` (semi-axes, meters), `angle`, `fillColorString`                                   |
| `Polygon`, `polygonMode = "rect"`   | `style`, `thickness`, `width`, `height` (meters), `angle`, `fillColorString`                                       |
| `Polygon`, `polygonMode = "free"`   | `style`, `thickness`, `points`, `fillColorString`                                                                  |
| `Polygon`, `polygonMode = "arrow"`  | `style`, `thickness`, `points`, `angle`, `length`, `fillColorString`                                               |
| `TextBox`                           | `text`, `font` (such as `"DejaVuLGCSansCondensed.ttf"`), `fontSize`, `borderThickness`, `angle`, `fillColorString` |
| `Icon`                              | `file` (icon image name, such as `"P91000021.png"`), `scale`, `angle`                                              |

`points` is an array of `{ x, y }` offsets from (`mapX`, `mapY`).

`angle` is a rotation in degrees.

`style` is a line pattern: `solid`, `solid2`, `dash`, `dot`, `dot2`, `dotdash`, `cross`, `square`, `triangle`, `strongpoint`, `wirefence`, or `boundry1` through `boundry5`.

```lua
{
    primitiveType = "Polygon", polygonMode = "free", name = "Polygon-1",
    layerName = "Blue", visible = true,
    mapX = -45551.8, mapY = -641828.2,
    colorString = "0x0000ffff", fillColorString = "0x0000ff80",
    style = "solid", thickness = 8,
    points = {
        [1] = { x = 0, y = 0 },
        [2] = { x = 2000, y = 500 },
        [3] = { x = 1000, y = -1500 },
    },
}
```

---

## failures

`failures` contains the failure settings for the player aircraft, keyed by failure ID. Each entry repeats its key in `id`.

Each aircraft type defines its own failure IDs, in the `Failures` list of its unit definition in the DCS install. For example, `CoreMods/aircraft/A-10/A-10C.lua` defines `asc`, `autopilot`, `hydro`, `l_engine`, and `r_engine`.

```lua
failures = {
    ["hydro"] = { id = "hydro", enable = false, prob = 100, hh = 0, mm = 0, mmint = 1 },
    ["l_engine"] = { id = "l_engine", enable = false, prob = 100, hh = 0, mm = 0, mmint = 1 },
}
```

| Field    | Type    | Description                                       |
| -------- | ------- | ------------------------------------------------- |
| `id`     | string  | Failure identifier (e.g., "Failure_Ctrl_Aileron") |
| `enable` | boolean | Whether failure is enabled                        |
| `prob`   | number  | Probability (0-100)                               |
| `hh`     | number  | Hours component of delay (unsure)                 | <!-- TODO: QA - Verify what the hh field represents in failure configuration -->    |
| `mm`     | number  | Minutes component of delay                        |
| `mmint`  | number  | Interval in minutes (unsure)                      | <!-- TODO: QA - Verify what the mmint field represents in failure configuration --> |

---

## forcedOptions

`forcedOptions` contains difficulty settings that the mission enforces over the player's own settings.

| Field                 | Type    | Description                         |
| --------------------- | ------- | ----------------------------------- |
| `fuel`                | boolean | Unlimited fuel                      |
| `weapons`             | boolean | Unlimited weapons                   |
| `immortal`            | boolean | Invulnerability                     |
| `easyFlight`          | boolean | Simplified flight model             |
| `easyRadar`           | boolean | Simplified radar                    |
| `easyCommunication`   | boolean | Simplified radio communication      |
| `radio`               | boolean | (Unsure - radio assistance)         | <!-- TODO: QA - Verify what the radio forced option controls --> |
| `geffect`             | string  | G-force effects ("realistic", etc.) |
| `externalViews`       | boolean | Allow external camera views         |
| `userMarks`           | boolean | Allow player map markers            |
| `optionsView`         | string  | F10 map view mode (see below)       |
| `civTraffic`          | string  | Civilian traffic density            |
| `accidental_failures` | boolean | Random system failures              |
| `wakeTurbulence`      | boolean | Wake turbulence effects             |
| `unrestrictedSATNAV`  | boolean | GPS always available                |

### forcedOptions.optionsView

| Value                | Mode name   | F10 map shows                                               |
| -------------------- | ----------- | ----------------------------------------------------------- |
| `optview_onlymap`    | Map Only    | No units                                                    |
| `optview_myaircraft` | My Aircraft | Only the player's own aircraft                              |
| `optview_allies`     | Fog of War  | Friendly units, plus enemy units the coalition has detected |
| `optview_onlyallies` | Allies Only | Friendly units only                                         |
| `optview_all`        | All         | Every unit                                                  |

The value names are misleading: `optview_allies` is Fog of War, not Allies Only. Under Fog of War, enemy radars that are always on, such as EWRs and SAM search radars, appear as soon as a friendly sensor detects them. To hide all enemy units, use `optview_onlyallies`.

---

## goals

`goals` is an array of mission scoring goals. [`result`](#result) contains the same goals compiled to Lua.

| Field       | Type   | Description                                                                                                 |
| ----------- | ------ | ----------------------------------------------------------------------------------------------------------- |
| `rules`     | table  | Array of [goal rules](#goal-rule). When every rule is true, the mission result for `side` is set to `score` |
| `side`      | string | Which side ("OFFLINE", "BLUE", "RED")                                                                       |
| `score`     | number | Mission result to set, from -100 to 100                                                                     |
| `predicate` | string | Always `"score"`                                                                                            |
| `comment`   | string | Description                                                                                                 |

### Goal Rule

A goal rule is a [trigger condition](#trigger-condition): a `predicate` plus that predicate's parameters. Common fields:

| Field           | Type   | Description                                 |
| --------------- | ------ | ------------------------------------------- |
| `coalitionlist` | string | Target coalition                            |
| `unitType`      | string | Unit type filter ("ALL", or specific type)  |
| `zone`          | number | Zone ID reference                           |
| `flag`          | string | Flag name to check                          |
| `predicate`     | string | Condition function (e.g., "c_flag_is_true") |

---

## groundControl

`groundControl` configures the Combined Arms roles.

| Field                    | Type    | Description                                                      |
| ------------------------ | ------- | ---------------------------------------------------------------- |
| `isPilotControlVehicles` | boolean | Whether pilots can control ground units                          |
| `passwords`              | table   | Password hashes per role and coalition, from `net.hash_password` |
| `roles`                  | table   | Slot counts per coalition for each role                          |

### Roles

- `artillery_commander`
- `instructor`
- `observer`
- `forward_observer`

`roles` and `passwords` are both keyed by role name. Each `roles` entry has `blue`, `red`, and `neutrals` slot counts (numbers). Each `passwords` entry maps `blue`, `red`, or `neutrals` to the string `net.hash_password` returns for that slot's password. A coalition with no password is absent.

```lua
groundControl = {
    isPilotControlVehicles = false,
    roles = {
        artillery_commander = { blue = 1, red = 0, neutrals = 0 },
        instructor = { blue = 0, red = 0, neutrals = 0 },
        observer = { blue = 0, red = 0, neutrals = 0 },
        forward_observer = { blue = 2, red = 0, neutrals = 0 },
    },
    passwords = {
        artillery_commander = { blue = "<hash>" },
        instructor = {},
        observer = {},
        forward_observer = {},
    },
}
```

---

## map

`map` contains the Mission Editor viewport settings. DCS does not use them at runtime.

| Field     | Type   | Description             |
| --------- | ------ | ----------------------- |
| `centerX` | number | Map center X coordinate |
| `centerY` | number | Map center Y coordinate |
| `zoom`    | number | Zoom level              |

---

## pictureFileNameB, pictureFileNameN, pictureFileNameR, pictureFileNameServer

These keys are arrays of `mapResource` keys for the briefing images shown to blue, neutral, red, and server (multiplayer) players. Each key names an image file through [`l10n/DEFAULT/mapResource`](miz-file-format.md#l10ndefaultmapresource).

```lua
pictureFileNameB = {
    [1] = "ResKey_ImageBriefing_395",
    [2] = "ResKey_ImageBriefing_396",
},
pictureFileNameR = {},
```

---

## requiredModules

The modules a player needs to load the mission, keyed by module name. Each value repeats its key. There is one entry for each module that provides a unit type in the mission, and the table is empty (`{}`) when every unit is from the core game.

```lua
requiredModules = {
    ["F-14B AI by Heatblur Simulations"] = "F-14B AI by Heatblur Simulations",
    ["WWII Armour and Technics"] = "WWII Armour and Technics",
},
```

---

## result

`result` contains the compiled scoring conditions.

```lua
result = {
    total = number,
    offline = { conditions = {}, actions = {}, func = {} },
    blue = { conditions = {}, actions = {}, func = {} },
    red = { conditions = {}, actions = {}, func = {} }
}
```

`total` is the number of goals. Each side table contains the [`goals`](#goals) for that side (`OFFLINE`, `BLUE`, or `RED`), compiled to Lua source strings. The three tables are keyed by goal index, so a side's tables skip the indices of other sides' goals.

| Field        | Type  | Description                                                                                    |
| ------------ | ----- | ---------------------------------------------------------------------------------------------- |
| `conditions` | table | Condition source per goal, such as `"return(c_flag_is_true(\"1\") )"`                          |
| `actions`    | table | Action source per goal, such as `"a_set_mission_result(100)"`                                  |
| `func`       | table | Per goal, `"if mission.result.blue.conditions[i]() then mission.result.blue.actions[i]() end"` |

A mission edited by hand must update `result` along with `goals`.

---

## triggers

`triggers` contains the trigger zones that spatial conditions use. The zones are in an array under `zones`:

```lua
triggers = {
    zones = {
        [1] = { zoneId = 1, name = "Target Area", type = 0, x = 0, y = 0, radius = 3000, ... },
    },
}
```

### Trigger Zone

| Field        | Type    | Description                                                   |
| ------------ | ------- | ------------------------------------------------------------- |
| `zoneId`     | number  | Unique zone ID                                                |
| `name`       | string  | Zone name                                                     |
| `type`       | number  | Zone type (0 = circle, 2 = polygon)                           |
| `x`          | number  | Center X coordinate                                           |
| `y`          | number  | Center Y coordinate                                           |
| `radius`     | number  | Radius for circular zones                                     |
| `verticies`  | table   | Array of {x, y} points for polygon zones                      |
| `color`      | table   | RGBA color array [R, G, B, A] (0-1 range)                     |
| `hidden`     | boolean | Hide zone on map                                              |
| `heading`    | number  | Zone heading (radians)                                        |
| `properties` | table   | Array of `{ key = string, value = string }` custom properties |

```lua
properties = {
    [1] = { key = "ROLE", value = "SAM" },
    [2] = { key = "VALUE", value = "" },
},
```

---

## trigrules

`trigrules` contains the triggers, each with its conditions and actions.

### Trigger Rule

| Field       | Type   | Description                                                             |
| ----------- | ------ | ----------------------------------------------------------------------- |
| `rules`     | table  | Array of [trigger conditions](#trigger-condition)                       |
| `eventlist` | string | Event that runs the check, such as `"shot"`; `""` to check continuously |
| `comment`   | string | Trigger name/description                                                |
| `predicate` | string | Trigger type (e.g., "triggerStart", "triggerOnce")                      |
| `actions`   | table  | Array of [trigger actions](#trigger-action)                             |
| `colorItem` | string | Optional Mission Editor list color, such as `"0x008000ff"`              |

### Trigger Condition

A condition is a `predicate` naming a condition function, plus that function's parameters as fields:

```lua
rules = {
    [1] = { predicate = "c_flag_is_true", flag = "1" },
    [2] = { predicate = "c_unit_in_zone", unit = 12, zone = 3 },
    [3] = { predicate = "or" },
    [4] = { predicate = "c_time_after", seconds = 600 },
},
```

The rules are joined with `and`. A `{ predicate = "or" }` rule splits them into `or` groups, so the rules above mean `(flag 1 and unit 12 in zone 3) or after 600 s`.

[Trigger Predicates](trigger-predicates.md#conditions) lists every condition and its fields.

### Trigger Action

An action is a `predicate` naming an action function, plus its parameters:

```lua
actions = {
    [1] = { predicate = "a_set_flag", flag = "2" },
    [2] = {
        predicate = "a_out_text_delay",
        text = "DictKey_ActionText_5", KeyDict_text = "DictKey_ActionText_5",
        seconds = 10, clearview = false, start_delay = 0,
    },
    [3] = { predicate = "a_do_script_file", file = "ResKey_Action_6" },
},
```

[Trigger Predicates](trigger-predicates.md#actions) lists every action and its fields.

### Common Predicates

The trigger types are:

- `triggerStart` - Runs once at mission start
- `triggerOnce` - Runs once when conditions are met
- `triggerContinious` - Runs every check while conditions are met (the spelling is DCS's)
- `triggerFront` - Runs each time the conditions change from false to true

Common action predicates:

- `a_set_flag` - Set a flag value
- `a_do_script` - Execute inline Lua script
- `a_do_script_file` - Execute Lua script from file
- `a_activate_group` - Activate a late-activated group
- `a_deactivate_group` - Deactivate a group
- `a_out_text_delay` - Display text message
- `a_radio_transmission` - Play radio audio
- `a_effect_smoke` - Create smoke effect
- `a_set_ATC_silent_mode` - Silence ATC
- `a_ai_task` - Assign AI task
- `a_set_flag_random` - Set flag to random value

---

## trig

`trig` is the compiled form of the triggers. It contains the same information as `trigrules`, as precompiled Lua strings.

Every table is indexed by trigger position in `trigrules`: entry `i` belongs to `trigrules[i]`. All values are Lua source strings, except in `flag`.

| Field           | Type  | Description                                                                                                                                                                                                            |
| --------------- | ----- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `conditions`    | table | One per trigger: its rules joined into one expression, such as `"return(c_time_after(2) )"`                                                                                                                            |
| `actions`       | table | One per trigger: its actions as calls, such as `"a_set_flag(\"1\");"`. A `triggerOnce` trigger's source ends by clearing its own `func` (or `events`) entry                                                            |
| `func`          | table | Repeated checks, `"if mission.trig.conditions[i]() then mission.trig.actions[i]() end"`. Contains every trigger with no `eventlist` except `triggerStart`, so indices skip. A `triggerFront` check also sets `flag[i]` |
| `funcStartup`   | table | The same check, for `triggerStart` triggers only                                                                                                                                                                       |
| `events`        | table | Keyed by event name (such as `"shot"` or `"mission start"`), then by trigger index: checks run on that event                                                                                                           |
| `flag`          | table | Array of booleans, one per trigger, all `true` in a saved mission. See below                                                                                                                                           |
| `custom`        | table | Array of extra Lua source strings. Usually empty                                                                                                                                                                       |
| `customStartup` | table | Array of extra Lua source strings run at startup. Usually empty                                                                                                                                                        |

A `triggerFront` trigger stores in `flag[i]` whether its conditions were true at the last check, and runs its actions only when they change from false to true. Since `flag[i]` starts as `true`, conditions that are already true at mission start don't fire the trigger.

The compiled strings refer to each other by trigger index, such as `mission.trig.conditions[i]`, so a mission edited by hand must update `trig` along with `trigrules`.

---

## weather

`weather` contains the mission's weather settings.

| Field             | Type    | Description                  |
| ----------------- | ------- | ---------------------------- |
| `atmosphere_type` | number  | Atmosphere model type        |
| `type_weather`    | number  | Weather type ID              |
| `name`            | string  | Weather preset name          |
| `modifiedTime`    | boolean | Whether time affects weather |

### weather.wind

`wind` sets the wind at three altitudes.

| Field      | Type  | Description                    |
| ---------- | ----- | ------------------------------ |
| `atGround` | table | Ground-level wind {speed, dir} |
| `at2000`   | table | Wind at 2000m {speed, dir}     |
| `at8000`   | table | Wind at 8000m {speed, dir}     |

Speed is in m/s, direction is in degrees (where wind is coming FROM).

### weather.clouds

| Field       | Type   | Description                          |
| ----------- | ------ | ------------------------------------ |
| `preset`    | string | Cloud preset name (e.g., "Preset16") |
| `base`      | number | Cloud base altitude (meters)         |
| `thickness` | number | Cloud layer thickness (meters)       |
| `density`   | number | Cloud density (0-10)                 |
| `iprecptns` | number | Precipitation type                   |

### weather.fog

| Field        | Type   | Description                |
| ------------ | ------ | -------------------------- |
| `thickness`  | number | Fog thickness (meters)     |
| `visibility` | number | Visibility in fog (meters) |

### weather.visibility

| Field      | Type   | Description                  |
| ---------- | ------ | ---------------------------- |
| `distance` | number | Visibility distance (meters) |

### weather.season

| Field         | Type   | Description           |
| ------------- | ------ | --------------------- |
| `temperature` | number | Temperature (Celsius) |

### weather.groundTurbulence

`groundTurbulence` is the ground turbulence intensity in meters per second.

### weather.halo

| Field    | Type   | Description                       |
| -------- | ------ | --------------------------------- |
| `preset` | string | Halo effect preset ("auto", etc.) |

### Additional Weather Fields

| Field          | Type    | Description                                                                       |
| -------------- | ------- | --------------------------------------------------------------------------------- |
| `enable_fog`   | boolean | Fog enabled                                                                       |
| `enable_dust`  | boolean | Dust storms enabled                                                               |
| `dust_density` | number  | Dust density                                                                      |
| `qnh`          | number  | QNH pressure (mmHg)                                                               |
| `cyclones`     | table   | Cyclone/storm definitions (legacy); should be an empty table `{}` in new missions |

> ℹ️ `cyclones` is part of the legacy weather system. New missions use weather presets and leave `cyclones` empty.

In older missions, `cyclones` is an array of pressure systems:

| Field             | Type   | Description                                                                                    |
| ----------------- | ------ | ---------------------------------------------------------------------------------------------- |
| `centerX`         | number | Center X coordinate                                                                            |
| `centerZ`         | number | Center east-west coordinate (the mission `y` axis)                                             |
| `pressure_excess` | number | Pressure offset at the center from normal; negative for a cyclone, positive for an anticyclone |
| `pressure_spread` | number | Radius of the system (meters)                                                                  |
| `ellipticity`     | number | Ellipticity of the system (1 when circular)                                                    |
| `rotation`        | number | Rotation angle of the system                                                                   |

---

## Group Schema

Groups are containers for one or more units that share a common route and task.

### Aircraft/Helicopter Group

| Field             | Type    | Description                                                                                                                                                                                                    |
| ----------------- | ------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `groupId`         | number  | Unique group ID                                                                                                                                                                                                |
| `name`            | string  | Group name                                                                                                                                                                                                     |
| `task`            | string  | Primary task (e.g., "AWACS", "CAS", "Refueling")                                                                                                                                                               |
| `units`           | table   | Array of unit definitions                                                                                                                                                                                      |
| `route`           | table   | Route with waypoints                                                                                                                                                                                           |
| `x`               | number  | Initial X position                                                                                                                                                                                             |
| `y`               | number  | Initial Y position                                                                                                                                                                                             |
| `hidden`          | boolean | Hidden on planning map                                                                                                                                                                                         |
| `hiddenOnPlanner` | boolean | Hidden in mission planner                                                                                                                                                                                      |
| `hiddenOnMFD`     | boolean | Hidden on MFD displays                                                                                                                                                                                         |
| `lateActivation`  | boolean | Requires trigger to spawn                                                                                                                                                                                      |
| `uncontrolled`    | boolean | Starts with engines off, no AI. Defaults to `false` when absent                                                                                                                                                |
| `start_time`      | number  | Spawn time offset (seconds)                                                                                                                                                                                    |
| `frequency`       | number  | Radio frequency (MHz)                                                                                                                                                                                          |
| `modulation`      | number  | Radio modulation (0=AM, 1=FM)                                                                                                                                                                                  |
| `communication`   | boolean | Radio enabled                                                                                                                                                                                                  |
| `radioSet`        | boolean | Use preset radio frequencies                                                                                                                                                                                   |
| `tasks`           | table   | The group's triggered actions: an array of [task entries](#task-entry) that the `a_ai_task` and `a_set_ai_task` [trigger actions](#trigger-action) run by number. Waypoint tasks are in `route.points[i].task` |

### Ground Vehicle Group

| Field            | Type    | Description                           |
| ---------------- | ------- | ------------------------------------- |
| `groupId`        | number  | Unique group ID                       |
| `name`           | string  | Group name                            |
| `task`           | string  | Primary task (e.g., "Ground Nothing") |
| `units`          | table   | Array of unit definitions             |
| `route`          | table   | Route with waypoints                  |
| `x`              | number  | Initial X position                    |
| `y`              | number  | Initial Y position                    |
| `visible`        | boolean | Visible on map                        |
| `hidden`         | boolean | Hidden from enemy                     |
| `uncontrollable` | boolean | Cannot be controlled                  |
| `taskSelected`   | boolean | (Unsure)                              | <!-- TODO: QA - Verify what the taskSelected field does for ground vehicle groups --> |
| `start_time`     | number  | Spawn time offset                     |

### Ship Group

| Field             | Type    | Description                                                                                                                                                      |
| ----------------- | ------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `groupId`         | number  | Unique group ID                                                                                                                                                  |
| `name`            | string  | Group name                                                                                                                                                       |
| `units`           | table   | Array of [ship units](#ship-unit)                                                                                                                                |
| `route`           | table   | [Route](#route) with waypoints                                                                                                                                   |
| `x`               | number  | Initial X position                                                                                                                                               |
| `y`               | number  | Initial Y position                                                                                                                                               |
| `visible`         | boolean | Visible on map                                                                                                                                                   |
| `hidden`          | boolean | Hidden from enemy                                                                                                                                                |
| `hiddenOnPlanner` | boolean | Hidden in mission planner                                                                                                                                        |
| `hiddenOnMFD`     | boolean | Hidden on MFD displays                                                                                                                                           |
| `uncontrollable`  | boolean | Cannot be controlled                                                                                                                                             |
| `lateActivation`  | boolean | Requires trigger to spawn                                                                                                                                        |
| `start_time`      | number  | Spawn time offset                                                                                                                                                |
| `tasks`           | table   | The group's triggered actions: an array of [task entries](#task-entry) that the `a_ai_task` and `a_set_ai_task` [trigger actions](#trigger-action) run by number |

### Static Object Group

| Field        | Type    | Description                                                                                   |
| ------------ | ------- | --------------------------------------------------------------------------------------------- |
| `groupId`    | number  | Unique group ID                                                                               |
| `name`       | string  | Group name                                                                                    |
| `units`      | table   | Array of static objects                                                                       |
| `x`          | number  | Position X                                                                                    |
| `y`          | number  | Position Y                                                                                    |
| `heading`    | number  | Heading (radians)                                                                             |
| `dead`       | boolean | Destroyed state                                                                               |
| `hidden`     | boolean | Hidden on map                                                                                 |
| `linkOffset` | boolean | The object is attached to a unit, such as a ship deck, at the offset in each unit's `offsets` |
| `route`      | table   | A single point; see below                                                                     |

A static group's `route` has one point, at the group's position. When `linkOffset` is set, the point's `linkUnit` is the `unitId` of the unit the object is attached to.

```lua
route = {
    points = {
        [1] = {
            x = 79786.32, y = 327453.85, alt = 0,
            type = "", action = "", name = "", formation_template = "", speed = 0,
            linkUnit = 761,
        },
    },
},
```

---

## Unit Schema

### Aircraft Unit

| Field             | Type   | Description                                                           |
| ----------------- | ------ | --------------------------------------------------------------------- |
| `unitId`          | number | Unique unit ID                                                        |
| `name`            | string | Unit name                                                             |
| `type`            | string | Aircraft type (e.g., "F/A-18C_hornet")                                |
| `skill`           | string | AI skill level                                                        |
| `x`               | number | Position X                                                            |
| `y`               | number | Position Y                                                            |
| `alt`             | number | Altitude (meters)                                                     |
| `alt_type`        | string | Altitude reference ("BARO" or "RADIO")                                |
| `speed`           | number | Speed (m/s)                                                           |
| `heading`         | number | Heading (radians)                                                     |
| `psi`             | number | Orientation angle (radians)                                           |
| `livery_id`       | string | Livery/skin name                                                      |
| `onboard_num`     | string | Aircraft tail number                                                  |
| `payload`         | table  | Weapons and stores configuration                                      |
| `callsign`        | table  | Callsign configuration                                                |
| `AddPropAircraft` | table  | Aircraft-specific properties; see [AddPropAircraft](#addpropaircraft) |

### Aircraft Skill Levels

- `"Average"`
- `"Good"`
- `"High"`
- `"Excellent"`
- `"Random"`
- `"Client"` - Player-controllable slot
- `"Player"` - Single-player slot

### payload

| Field       | Type   | Description                                                                                         |
| ----------- | ------ | --------------------------------------------------------------------------------------------------- |
| `pylons`    | table  | Weapon stations configuration                                                                       |
| `fuel`      | string | Internal fuel (kg, as string)                                                                       |
| `flare`     | number | Flare count                                                                                         |
| `chaff`     | number | Chaff count                                                                                         |
| `gun`       | number | Gun ammunition percentage                                                                           |
| `ammo_type` | number | Gun ammunition, as an index into the aircraft type's `ammo_type` list. Only for types that have one |

### payload.pylons

`pylons` is keyed by station number. Each entry names the store on that station by `CLSID`. An empty station has no entry, so the keys can skip.

| Field      | Type   | Description                                                                                                                                                                    |
| ---------- | ------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `CLSID`    | string | Store ID, such as `"{FBC29BFE-3D24-4C64-B81D-941239D12249}"` (R-73). The [aircraft pages](../units/planes/index.md) list the stores each pylon accepts                         |
| `settings` | table  | Optional store settings, keyed by setting name: fuzes (`NFP_fuze_type_nose`, `NFP_fuze_type_tail`), arming and function delays, `laser_code`, and other weapon-specific values |

```lua
pylons = {
    [1] = { CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}" }, -- R-73
    [3] = { CLSID = "{E8069896-8435-4B90-95C0-01A03AE6E400}" }, -- R-27ER
    [5] = { CLSID = "{2BEC576B-CDF5-4B7F-961F-B0FA4312B841}" }, -- Fuel tank
},
```

### AddPropAircraft

`AddPropAircraft` contains aircraft-specific settings, keyed by property ID, such as `{ HelmetMountedDevice = 1, VoiceCallsignLabel = "EN", STN_L16 = "00201" }`. Each aircraft type defines its own property IDs, value ranges, and defaults in the `AddPropAircraft` list of its unit definition (for example `CoreMods/aircraft/A-10/A-10C_2.lua` in the DCS install). A missing property takes its default.

### callsign

| Field  | Type   | Description                                     |
| ------ | ------ | ----------------------------------------------- |
| `[1]`  | number | Callsign group (1=Enfield, 2=Springfield, etc.) |
| `[2]`  | number | Flight number                                   |
| `[3]`  | number | Aircraft number in flight                       |
| `name` | string | Full callsign string (e.g., "Enfield11")        |

### Ground Vehicle Unit

| Field            | Type    | Description                         |
| ---------------- | ------- | ----------------------------------- |
| `unitId`         | number  | Unique unit ID                      |
| `name`           | string  | Unit name                           |
| `type`           | string  | Vehicle type (e.g., "M1A2")         |
| `skill`          | string  | AI skill level                      |
| `x`              | number  | Position X                          |
| `y`              | number  | Position Y                          |
| `heading`        | number  | Heading (radians)                   |
| `coldAtStart`    | boolean | Start with engines off              |
| `playerCanDrive` | boolean | Player can control in Combined Arms |

### Ship Unit

| Field        | Type   | Description                               |
| ------------ | ------ | ----------------------------------------- |
| `unitId`     | number | Unique unit ID                            |
| `name`       | string | Unit name                                 |
| `type`       | string | Ship type (e.g., "CVN_71")                |
| `skill`      | string | AI skill level                            |
| `x`          | number | Position X                                |
| `y`          | number | Position Y                                |
| `heading`    | number | Heading (radians)                         |
| `frequency`  | number | Radio frequency (Hz), such as `127500000` |
| `modulation` | number | Radio modulation (0=AM, 1=FM)             |
| `livery_id`  | string | Livery/skin name                          |

### Static Object Unit

| Field       | Type   | Description                    |
| ----------- | ------ | ------------------------------ |
| `unitId`    | number | Unique unit ID                 |
| `name`      | string | Unit name                      |
| `type`      | string | Object type                    |
| `category`  | string | Object category                |
| `x`         | number | Position X                     |
| `y`         | number | Position Y                     |
| `heading`   | number | Heading (radians)              |
| `livery_id` | string | Livery/skin name               |
| `rate`      | string | (Unsure - possibly spawn rate) | <!-- TODO: QA - Verify what the rate field means for static objects --> |

Static objects have no `skill`.

---

## Route Schema

Routes define the path and actions for a group.

### route

| Field              | Type    | Description                                            |
| ------------------ | ------- | ------------------------------------------------------ |
| `points`           | table   | Array of waypoints                                     |
| `spans`            | table   | (Ground units) Path drawn between waypoints; see below |
| `routeRelativeTOT` | boolean | Times relative to Time On Target                       |

### route.spans

`spans` is the drawn path of a ground group's route, with one entry per leg. `spans[i]` is the array of `{ x, y }` points from waypoint `i` to waypoint `i + 1`. A leg has just its two end points unless both waypoints are on road, in which case it follows the road or railroad path. The last entry repeats the final waypoint twice. Some older missions use `{ lat, long }` points instead.

```lua
spans = {
    [1] = { { x = -317122.3, y = 636294.8 }, { x = -317629.9, y = 634928.9 } },
    [2] = { { x = -317629.9, y = 634928.9 }, { x = -317629.9, y = 634928.9 } },
},
```

`spans` can be empty (`{}`).

### Waypoint

| Field                | Type    | Description                                                                                                                                                           |
| -------------------- | ------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `alt`                | number  | Altitude (meters)                                                                                                                                                     |
| `alt_type`           | string  | "BARO" or "RADIO"                                                                                                                                                     |
| `type`               | string  | Waypoint type ("Turning Point", "Land", etc.)                                                                                                                         |
| `action`             | string  | Action at waypoint                                                                                                                                                    |
| `x`                  | number  | Position X                                                                                                                                                            |
| `y`                  | number  | Position Y                                                                                                                                                            |
| `speed`              | number  | Ground speed toward this waypoint (m/s)                                                                                                                               |
| `speed_locked`       | boolean | `true`: the group flies the leg to this waypoint at `speed`. `false`: `speed` is calculated from the locked values on the route                                       |
| `ETA`                | number  | Arrival time at this waypoint, in seconds from mission start. The first waypoint's `ETA` is the group's spawn time                                                    |
| `ETA_locked`         | boolean | `true`: the group adjusts its speed to arrive at `ETA`. `false`: `ETA` is calculated from the locked values on the route. Every route needs at least one locked `ETA` |
| `formation_template` | string  | Formation name                                                                                                                                                        |
| `task`               | table   | [ComboTask](#combotask) of tasks to perform at or after this waypoint                                                                                                 |
| `properties`         | table   | [Waypoint navigation properties](#waypoint-navigation-properties)                                                                                                     |
| `airdromeId`         | number  | Airport ID (for takeoff/landing waypoints)                                                                                                                            |

### Waypoint Navigation Properties

Aircraft waypoints and [nav points](#coalitionsidenav_points) have these navigation fields. Aircraft that load the flight plan into their navigation system, such as the A-10C, use them. All are numbers.

| Field    | Default | Values                                                          |
| -------- | ------- | --------------------------------------------------------------- |
| `scale`  | `0`     | `0` ENROUTE, `1` TERMINAL, `2` APPROACH, `3` HIGH ACC, `4` none |
| `steer`  | `2`     | `0` TO FROM, `1` DIRECT, `2` TO TO, `3` none                    |
| `vnav`   | `1`     | `0` 2D, `1` 3D, `3` none                                        |
| `vangle` | `0`     | `0` COMPUTED, `1` ENTERED                                       |
| `angle`  | `0`     | Entered vertical angle, used when `vangle` is `1`               |

Waypoint `properties` can also have `addopt`, an array of extra options, which is usually empty.

### Waypoint Actions

- `"Turning Point"` - Standard waypoint
- `"Fly Over Point"` - Must fly directly over
- `"Landing"` - Land at airfield
- `"Takeoff"` - Take off from runway
- `"From Runway"` - Start on runway
- `"From Parking Area"` - Start at parking
- `"From Parking Area Hot"` - Start at parking with engines running
- `"Off Road"` - (Ground) Move off-road
- `"On Road"` - (Ground) Move on road

---

## Task Schema

Tasks define AI behaviors at waypoints.

### ComboTask

A `ComboTask` contains several tasks.

```lua
task = {
    id = "ComboTask",
    params = {
        tasks = { ... }
    }
}
```

### Task Entry

Each element of `params.tasks` (and of a group's `tasks`) wraps one task or action:

| Field     | Type    | Description                                                                                                                              |
| --------- | ------- | ---------------------------------------------------------------------------------------------------------------------------------------- |
| `number`  | number  | Position in the list, starting at 1                                                                                                      |
| `id`      | string  | Task ID, such as `"Orbit"` or `"WrappedAction"`                                                                                          |
| `params`  | table   | Parameters for that task ID; see [AI Tasks](../scripting/reference/ai/tasks.md) and [AI Commands](../scripting/reference/ai/commands.md) |
| `enabled` | boolean | `false` skips the task                                                                                                                   |
| `auto`    | boolean | `true` for a task generated from the group's main `task`                                                                                 |
| `key`     | string  | Optional. For a generated enroute task, the group task that generated it, such as `"CAP"`                                                |
| `name`    | string  | Optional label                                                                                                                           |

```lua
tasks = {
    [1] = {
        number = 1, id = "EngageTargets", enabled = true, auto = true, key = "CAP",
        params = { targetTypes = { "Air" }, priority = 0 },
    },
    [2] = {
        number = 2, id = "WrappedAction", enabled = true, auto = false,
        params = { action = { id = "SetInvisible", params = { value = true } } },
    },
},
```

### Common Task Types

| Task ID              | Description                   |
| -------------------- | ----------------------------- |
| `AWACS`              | Airborne early warning        |
| `Tanker`             | Air refueling                 |
| `Orbit`              | Orbit/hold pattern            |
| `CAP`                | Combat air patrol             |
| `CAS`                | Close air support             |
| `EngageTargets`      | Engage specified targets      |
| `FollowBigFormation` | Formation flying              |
| `Escort`             | Escort another group          |
| `WrappedAction`      | Container for a single action |
| `ControlledTask`     | Task with stop conditions     |

### WrappedAction

A `WrappedAction` wraps one action command.

```lua
{
    id = "WrappedAction",
    params = {
        action = {
            id = "SetInvisible",
            params = { value = true }
        }
    }
}
```

`action.params` depends on the action ID. [AI Commands](../scripting/reference/ai/commands.md) and [AI Options](../scripting/reference/ai/options.md) document each one.

### Common Actions

| Action ID        | Description               |
| ---------------- | ------------------------- |
| `SetInvisible`   | Make unit invisible to AI |
| `SetImmortal`    | Make unit invulnerable    |
| `ActivateBeacon` | Activate TACAN/beacon     |
| `EPLRS`          | Enable data link          |
| `Script`         | Execute Lua script        |
| `SetFrequency`   | Change radio frequency    |
| `SetCallsign`    | Change callsign           |

---

## Coordinate System

DCS uses a flat Cartesian coordinate system in meters, measured from a theatre-specific origin:

- `x` - North-South axis (positive = North)
- `y` - East-West axis (positive = East)
- `alt` - Altitude above sea level, a separate field

In Lua scripting, Vec2 uses the same `x` and `y` as the mission file. Vec3 adds altitude as `y` and moves east-west to `z`, so a mission `{x, y}` is the Vec3 `{x = x, y = alt, z = y}`.

Headings are in radians, clockwise from the `+x` (north) axis. The projection for each theatre is listed in [terrain-geodata](../../tools/terrain-geodata/README.md#coordinate-system).
