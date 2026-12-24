# Road Base Setup (WIP)

This recipe sets up a road base: a stretch of highway where fixed-wing players can spawn, take off, land, rearm, and refuel.

> ⚠️ This recipe is a work in progress. We have not run any part of it in DCS. It is based on the DCS manual, other projects' source code, and forum reports. See [Not Verified in Game](#not-verified-in-game) before you use it in a mission.

DCS has no road base object. There are two ways to make one:

| Method           | When to Use It                                                |
| ---------------- | ------------------------------------------------------------- |
| Built-in strip   | The map has a highway strip that DCS treats as an airfield    |
| Custom road base | Any other straight road, using an Invisible FARP per aircraft |

A FARP (Forward Arming and Refueling Point) is a landing pad with its own warehouse. The Invisible FARP is a FARP without a visible model.

## Built-In Highway Strips

These strips are airfields with a runway and parking slots. Set the coalition, warehouse, and player slots as described in [Player Slots](player-slots.md).

| Map              | Strip                 | Airdrome ID | Parking Slots |
| ---------------- | --------------------- | ----------- | ------------- |
| Kola             | Vuojarvi              | 4           | 10            |
| Cold War Germany | Adelsheim             | 52          | 4             |
| Cold War Germany | Perwenitz             | 125         | 11            |
| Cold War Germany | Sittensen             | 131         | 7             |
| Cold War Germany | Sprendlingen          | 135         | 7             |
| Cold War Germany | Thurland              | 136         | 4             |
| Cold War Germany | Zollschen             | 137         | 5             |
| Cold War Germany | Ahlhorn Highway Strip | 167         | 4             |

The IDs and slot counts are from pydcs.[^pydcs-terrain] The list may be incomplete.

The manual states that rearming and refueling at an airfield do not require support vehicles.[^manual-farp]

## Custom Road Base

This layout is based on the road bases that DCS Retribution generates.[^retribution-generator]

### Choose the Road

Pick a straight, flat stretch of road. Check it in the Mission Editor's 3D view for lamp posts, signs, and barriers. A road without obstacles is better than one you have to clear. See [Clearing Obstacles](#clearing-obstacles).

### Place the Pads

Place one Invisible FARP for each aircraft. Each one has a single parking spot.[^datamine-farp] Space the pads 300 ft (91 m) apart, as the Retribution wiki recommends.[^retribution-wiki]

In the mission file, the pad is a [static object](../mission/mission-file-schema.md#static-object-group) in the `Heliports` category. This example is on a road that runs east:

```lua
-- In coalition.blue.country[n].static.group
[1] = {
    ["groupId"] = 200,
    ["name"] = "Road Base Pad 1",
    ["x"] = -200000,
    ["y"] = 500000,
    ["heading"] = 1.5708,  -- Radians. Same direction as the road.
    ["dead"] = false,
    ["units"] = {
        [1] = {
            ["unitId"] = 726,
            ["name"] = "Road Base Pad 1",
            ["type"] = "Invisible FARP",
            ["category"] = "Heliports",
            ["shape_name"] = "invisiblefarp",
            ["x"] = -200000,
            ["y"] = 500000,
            ["heading"] = 1.5708,
            ["heliport_frequency"] = 127.5,
            ["heliport_modulation"] = 0,
            ["heliport_callsign_id"] = 1,
        },
    },
    ["route"] = {
        ["points"] = {
            [1] = { ["x"] = -200000, ["y"] = 500000 },
        },
    },
},
```

### Stock the Warehouse

Give each pad an entry in the `warehouses` file, keyed by the pad's `unitId`. See [Warehouse Entry](../mission/miz-file-format.md#warehouse-entry) for the fields.

```lua
["warehouses"] = {
    [726] = {
        ["coalition"] = "BLUE",
        ["unlimitedFuel"] = true,
        ["unlimitedMunitions"] = true,
        -- other fields as for an airfield
    },
},
```

### Add Support Units

A FARP provides a service only when a matching unit is within 150 m of its center.[^manual-farp] The units must belong to the coalition that uses the road base.

| Service      | Blue Vehicle        | Red Vehicle                          | Static Object, Either Side |
| ------------ | ------------------- | ------------------------------------ | -------------------------- |
| Rearming     | `M 818`             | `Ural-375`, `GAZ-66`, `KAMAZ Truck`  | `FARP Ammo Dump Coating`   |
| Refueling    | `M978 HEMTT Tanker` | `ATMZ-5`, `ATZ-10`                   | `FARP Fuel Depot`          |
| Ground power | `M 818`             | `Ural-4320 APA-5D`, `ZiL-131 APA-80` | None                       |
| ATC          | `Hummer`            | `SKP-11`                             | `FARP CP Blindage`         |

Retribution places the units 35 m to the right of the pad, clear of the aircraft's wings and the road. For the example pad:

| Unit         | X         | Y        | Position                     |
| ------------ | --------- | -------- | ---------------------------- |
| Fuel         | `-200035` | `500000` | 35 m right                   |
| Ammunition   | `-200035` | `499990` | 35 m right, then 10 m behind |
| Ground power | `-200035` | `499980` | 35 m right, then 20 m behind |

### Add Player Slots

Add a [Client slot](player-slots.md#traditional-multiplayer-slots-example) for each aircraft, at the pad's position and heading. In the Mission Editor, set waypoint 1 to Takeoff from Ground or Takeoff from Ground Hot. In the mission file, waypoint 1 links to the pad with `linkUnit` and `helipadId`:

```lua
[1] = {
    ["type"] = "TakeOffGround",       -- or "TakeOffGroundHot"
    ["action"] = "From Ground Area",  -- or "From Ground Area Hot"
    ["linkUnit"] = 726,               -- unitId of the Invisible FARP
    ["helipadId"] = 726,
    ["x"] = -200000,
    ["y"] = 500000,
    -- other waypoint fields
},
```

Retribution always uses a hot start for the F-5E and M-2000C. It also uses one for the F-14, F-86F, MiG-15bis, and C-101CC when there is no ground power truck.[^retribution-spawner]

Use Client slots instead of dynamic spawn for jets. Dynamic spawn may offer only helicopters at a FARP.

> ℹ️ Do not start AI jets at a custom road base. The Retribution wiki states that, because of a DCS limitation, AI flights from road bases always start in the air.[^retribution-wiki]

### Prevent Loss of Service

An enemy ground unit near a FARP makes it contested, and a contested FARP provides no service. VEAF measured this on Syria in December 2026. One infantryman contested an Invisible FARP from 1,500 m away, but not from 3,000 m.[^veaf-contested]

Turn off automatic capture to keep the pad in service:

```lua
Airbase.getByName("Road Base Pad 1"):autoCapture(false)
```

After this call, ground units no longer capture the pad. See [`airbase:autoCapture`](../scripting/reference/classes/airbase.md#airbaseautocapture).

## Clearing Obstacles

There are three ways to remove lamp posts and other obstacles.

### Invisible FARPs

The Retribution wiki states that placing a FARP clears scenery around it.[^retribution-wiki] Its changelog recommends this method for multiplayer.[^retribution-changelog]

### Trigger Action

SCENERY REMOVE OBJECTS ZONE removes scenery in a trigger zone. In the mission file it is `a_remove_scene_objects(zone, objects_mask)`. The mask is `0` for everything, `1` for trees, and `2` for objects.

> ⚠️ This action is unreliable in multiplayer. The server and each client load their own copy of the map, and bug reports state that objects removed on the host remain for clients. See [Trigger Actions](../mission-editor.md#trigger-actions).

Do not use it to remove forest. In October 2026, VEAF found that it removed no trees on Caucasus and the Mariana Islands, in single player.[^veaf-forest]

### Script

`world.searchObjects` finds lamp posts. A VEAF search near Kutaisi returned 39 light poles.[^veaf-trees] This script calls `destroy()` on scenery whose type name matches a pattern:

```lua
-- Lowercase parts of type names. Run once with an empty table, then copy names from dcs.log.
local TYPE_PATTERNS = {}

local zone = trigger.misc.getZone("Road Base")
local volume = {
    id = world.VolumeType.SPHERE,
    params = {
        point = {
            x = zone.point.x,
            y = land.getHeight({ x = zone.point.x, y = zone.point.z }),
            z = zone.point.z,
        },
        radius = zone.radius,
    },
}

local matches = {}
world.searchObjects(Object.Category.SCENERY, volume, function(object)
    local typeName = object:getTypeName()
    env.info("Road base scenery: " .. typeName)
    for _, pattern in ipairs(TYPE_PATTERNS) do
        if typeName:lower():find(pattern, 1, true) then
            matches[#matches + 1] = object
            break
        end
    end
    return true
end)

for _, object in ipairs(matches) do
    object:destroy()
end
```

`world.removeJunk` does not help. It removes craters and wreckage.

## Not Verified in Game

We have verified nothing in this recipe in DCS. The tables list what each claim is based on and how to test it. Remove a row after testing it, and correct the recipe if the test fails.

### Built-In Strip Tests

| Claim                                               | Basis                               | Test                                                  |
| --------------------------------------------------- | ----------------------------------- | ----------------------------------------------------- |
| Each listed strip has working parking starts        | pydcs data                          | Spawn a jet at each strip and taxi to the runway      |
| A strip rearms and refuels without support vehicles | Manual's general rule for airfields | Land at a strip with no vehicles and request both     |
| Dynamic spawn offers jets at a strip                | Assumed, because it is an airfield  | Set `dynamicSpawn = true` and check the spawn list    |
| The list of strips is complete                      | None                                | Check the airfields on each map in the Mission Editor |

### Custom Road Base Tests

| Claim                                                    | Basis                                                                                                                                                                | Test                                                                         |
| -------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------- |
| The Lua examples load                                    | Assembled from pydcs and Retribution source                                                                                                                          | Pack a mission with them and open it in the Mission Editor and in DCS        |
| Jets can start with Takeoff from Ground                  | Retribution source; the manual lists no aircraft restriction, but our [Mission Editor Guide](../mission-editor.md#aircraft-waypoints) says helicopters and VTOL only | Check the waypoint types offered for a jet, then cold start and hot start it |
| Jets rearm and refuel at an Invisible FARP               | Retribution uses it; forum reports conflict, and some fail only in multiplayer                                                                                       | Land, then request both, in single player and as a multiplayer client        |
| The support units provide each service to jets           | 2020 manual, which describes FARPs for helicopters                                                                                                                   | Remove one unit at a time and request its service                            |
| `Hummer` is the vehicle the manual calls "M1025 HMMWV"   | Assumed                                                                                                                                                              | Contact ATC at a pad with only a `Hummer`                                    |
| `M 818` provides ground power                            | 2020 manual; Retribution uses the Russian APA trucks instead                                                                                                         | Cold start an F-14 with only an `M 818`                                      |
| 300 ft spacing and a 35 m offset are enough              | Retribution; the spacing advice is for helicopter pads                                                                                                               | Taxi, take off, and land with every pad occupied                             |
| Aircraft can turn around and take off again              | None                                                                                                                                                                 | Land, taxi back to a pad, and take off                                       |
| Dynamic spawn does not offer jets at a FARP              | Summary of a community wiki page that we could not open                                                                                                              | Set `dynamicSpawn = true`, stock a jet, and check the spawn list             |
| A contested FARP provides no service to jets             | VEAF measurement with a Ka-50                                                                                                                                        | Repeat with a jet and one enemy infantryman 500 m away                       |
| `autoCapture(false)` works on a pad placed in the editor | VEAF measurement on a FARP created by a script                                                                                                                       | Repeat with a pad from the Mission Editor                                    |

### Obstacle Clearing Tests

Run each test on a dedicated server with one client connected at mission start and another that joins later. Compare what both clients see, and drive into the position of a removed lamp post.

| Claim                                                | Basis                                                                                              | Test                                                  |
| ---------------------------------------------------- | -------------------------------------------------------------------------------------------------- | ----------------------------------------------------- |
| An Invisible FARP removes lamp posts for all clients | Retribution wiki and changelog; the radius is unknown                                              | Place a pad beside a lamp post and measure the radius |
| The trigger action removes lamp posts                | Retribution uses it on road bases                                                                  | Use mask `2` on a road with lamp posts                |
| The trigger action still fails for clients           | Forum bug reports that are several years old                                                       | Same test                                             |
| The script runs, and `destroy()` removes lamp posts  | Conflicting: the Hoggit Wiki lists scenery as supported and also notes an old bug[^hoggit-destroy] | Run the script and check for errors in `dcs.log`      |

## See Also

- [Player Slots](player-slots.md) - Client slots, dynamic spawn, and start types
- [Airbase](../scripting/reference/classes/airbase.md) - Scripting functions for airfields and FARPs

[^pydcs-terrain]: pydcs airport data for [Cold War Germany](https://github.com/pydcs/dcs/blob/c6e16c862faf8063daff190a2495f3d3f60ad11e/dcs/terrain/germany/airports.py) and [Kola](https://github.com/pydcs/dcs/blob/c6e16c862faf8063daff190a2495f3d3f60ad11e/dcs/terrain/kola/airports.py).

[^manual-farp]: [DCS User Manual (2020)](https://www.digitalcombatsimulator.com/upload/iblock/ed6/87v22jwd1xh51i3rgki944xsf503istq/DCS_User_Manual_EN_2020.pdf), "Notes regarding airbase and FARP ground vehicle support equipment," pages 313-314.

[^retribution-generator]: `GroundSpawnRoadbaseGenerator` in Retribution's [`tgogenerator.py`](https://github.com/dcs-retribution/dcs-retribution/blob/c9e152de70a13da21619ca36ccb1b55953e22f06/game/missiongenerator/tgogenerator.py). Retribution assigns the pad to a neutral country and sets the owner only in the pad's warehouse, so that the pad does not affect its capture triggers.

[^retribution-spawner]: `_generate_at_cp_ground_spawn` in Retribution's [`flightgroupspawner.py`](https://github.com/dcs-retribution/dcs-retribution/blob/c9e152de70a13da21619ca36ccb1b55953e22f06/game/missiongenerator/aircraft/flightgroupspawner.py).

[^retribution-wiki]: Retribution wiki: [Custom Campaigns](https://github.com/dcs-retribution/dcs-retribution/wiki/Custom-campaigns) and [Mission Generator Settings](https://github.com/dcs-retribution/dcs-retribution/wiki/Mission-Generator-settings).

[^retribution-changelog]: [Retribution changelog](https://github.com/dcs-retribution/dcs-retribution/blob/c9e152de70a13da21619ca36ccb1b55953e22f06/changelog.md), version 1.2.0.

[^datamine-farp]: [`Invisible FARP.lua`](https://github.com/Quaggles/dcs-lua-datamine/blob/057822e31f599443da0b0fd74f0922034d638a1d/_G/db/Units/Heliports/Heliport/Invisible%20FARP.lua) in Quaggles' DCS Lua Datamine, `numParking = 1`.

[^veaf-contested]: `enemy-ground-unit-near-a-farp-stops-its-service` in VEAF's [`known-limitations.yaml`](https://github.com/VEAF/VEAF-Mission-Creation-Tools/blob/2596948b5e222e3afd1f0a1bff2284271d99186e/src/python/veaf-tools/veaf_libs/data/known-limitations.yaml).

[^veaf-forest]: `scenery-remove-objects-zone-leaves-the-forest` in the same VEAF file.

[^veaf-trees]: `searchobjects-finds-no-trees` in the same VEAF file.

[^hoggit-destroy]: [DCS func destroy](https://wiki.hoggitworld.com/view/DCS_func_destroy) on the Hoggit Wiki.
