# coalition

The coalition singleton contains functions to query and spawn groups and static objects.

Functions that accept coordinate parameters for spawning (such as `addGroup`, `addStaticObject`, and `addRefPoint`) may fail or return wrong results for coordinates outside the map. Wrap calls with computed positions in `pcall()`.

## coalition.addGroup

```lua
Group coalition.addGroup(number countryID, number groupCategory, table groupData)
```

The `coalition.addGroup` function spawns a group of any unit type into the mission.

You must add a delay before accessing the group's controller after spawning, because issuing tasks immediately can crash the game. If a group or unit name matches an existing object, the game destroys the existing object. You cannot spawn aircraft with skill "Client" but can use "Player" in single-player, which destroys the current player aircraft. Spawn FARPs with `groupCategory = -1`.

**Parameters:**

- `countryID` (number): The country ID from the `country.id` enum.
- `groupCategory` (number): The category from `Group.Category`. Valid values are AIRPLANE, HELICOPTER, GROUND, SHIP, and TRAIN.
- `groupData` (table): The complete group definition. See the structure below.

**Returns:** The spawned Group object.

The `groupData` table has the following structure:

```lua
groupData = {
    name = string,
    task = string,
    units = {
        [1] = {
            name = string,
            type = string,
            x = number,
            y = number,
            alt = number,
            alt_type = string,
            speed = number,
            payload = table,
            callsign = table
        },
    },
    groupId = number,
    start_time = number,
    lateActivation = boolean,
    hidden = boolean,
    hiddenOnMFD = boolean,
    route = table,
    uncontrolled = boolean,
}
```

Required group fields:

- `name` (string): Unique group name.
- `task` (string): Main task, such as `"Ground Nothing"`, `"CAP"`, or `"CAS"`.
- `units` (table): Array of unit definitions.

Required unit fields:

- `name` (string): Unique unit name.
- `type` (string): Unit type, such as `"M1A2"` or `"F-16C_50"`.
- `x` (number): North-south position, positive north.
- `y` (number): East-west position, positive east (Vec2 convention).

Aircraft units also require:

- `alt` (number): Altitude in meters.
- `alt_type` (string): `"BARO"` or `"RADIO"`.
- `speed` (number): Speed in m/s.
- `payload` (table): Weapons and fuel.
- `callsign` (table): `name_index`, `number`, and `flight_number`.

Optional group fields:

- `groupId` (number): Group ID. Generated if omitted.
- `start_time` (number): Spawn delay in seconds; 0 is immediate.
- `lateActivation` (boolean): Wait for a trigger to activate.
- `hidden` (boolean): Hide from the F10 map.
- `hiddenOnMFD` (boolean): Hide from aircraft MFDs.
- `route` (table): Waypoints and tasks.
- `uncontrolled` (boolean): Aircraft only. Spawn inactive.

```lua
local groupData = {
    name = "Reinforcement Tank",
    task = "Ground Nothing",
    units = {
        [1] = {
            name = "Tank 1",
            type = "M1A2",
            x = -288585,
            y = 616314,
            heading = 0,
            skill = "Average",
        },
    },
}

local newGroup = coalition.addGroup(country.id.CJTF_BLUE, Group.Category.GROUND, groupData)

timer.scheduleFunction(function()
    local controller = newGroup:getController()
end, nil, timer.getTime() + 1)
```

## coalition.addStaticObject

```lua
StaticObject coalition.addStaticObject(number countryID, table staticData)
```

The `coalition.addStaticObject` function spawns a static object into the mission.

**Parameters:**

- `countryID` (number): The country ID from the `country.id` enum.
- `staticData` (table): The static object definition.

**Returns:** The spawned StaticObject.

```lua
local staticData = {
    name = "Cargo Crate",
    type = "uh1h_cargo",
    x = -288000,
    y = 616000,
    heading = 0,
}

coalition.addStaticObject(country.id.CJTF_BLUE, staticData)
```

## coalition.getGroups

```lua
table coalition.getGroups(number coalitionID, number groupCategory)
```

The `coalition.getGroups` function returns all groups belonging to a coalition.

**Parameters:**

- `coalitionID` (number): The coalition from `coalition.side`.
- `groupCategory` (number): Optional. If provided, the function filters the results by `Group.Category`.

**Returns:** An array of Group objects.

```lua
local redAircraft = coalition.getGroups(coalition.side.RED, Group.Category.AIRPLANE)
for _, group in ipairs(redAircraft) do
    env.info("Red aircraft group: " .. group:getName())
end
```

## coalition.getStaticObjects

```lua
table coalition.getStaticObjects(number coalitionID)
```

The `coalition.getStaticObjects` function returns all static objects belonging to a coalition.

**Parameters:**

- `coalitionID` (number): The coalition from `coalition.side`.

**Returns:** An array of StaticObject objects.

## coalition.getPlayers

```lua
table coalition.getPlayers(number coalitionID)
```

The `coalition.getPlayers` function returns all human player units in a coalition.

**Parameters:**

- `coalitionID` (number): The coalition from `coalition.side`.

**Returns:** An array of Unit objects containing only player-controlled units.

```lua
local bluePlayers = coalition.getPlayers(coalition.side.BLUE)
for _, player in ipairs(bluePlayers) do
    local name = player:getPlayerName()
    env.info("Blue player: " .. (name or "Unknown"))
end
```

## coalition.getAirbases

```lua
table coalition.getAirbases(number coalitionID)
```

The `coalition.getAirbases` function returns all airbases belonging to a coalition.

**Parameters:**

- `coalitionID` (number): The coalition from `coalition.side`.

**Returns:** An array of Airbase objects.

## coalition.getServiceProviders

```lua
table coalition.getServiceProviders(number coalitionID, number serviceType)
```

The `coalition.getServiceProviders` function returns groups providing a specific service.

**Parameters:**

- `coalitionID` (number): The coalition from `coalition.side`.
- `serviceType` (number): The service type from the `coalition.service` enum. Valid values are ATC (0), AWACS (1), TANKER (2), and FAC (3).

**Returns:** An array of Group objects providing the specified service.

```lua
local tankers = coalition.getServiceProviders(coalition.side.BLUE, coalition.service.TANKER)
```

## coalition.addRefPoint

```lua
nil coalition.addRefPoint(number coalitionID, table refPoint)
```

The `coalition.addRefPoint` function adds a reference point (such as a bullseye or custom waypoint) for a coalition.

**Parameters:**

- `coalitionID` (number): The coalition from `coalition.side`.
- `refPoint` (table): The reference point definition. This table must contain a `callsign` field (a string) and a `point` field (a Vec3).

## coalition.getRefPoints

```lua
table coalition.getRefPoints(number coalitionID)
```

The `coalition.getRefPoints` function returns all reference points for a coalition.

**Parameters:**

- `coalitionID` (number): The coalition from `coalition.side`.

**Returns:** A table of reference points indexed by callsign.

## coalition.getMainRefPoint

```lua
Vec3 coalition.getMainRefPoint(number coalitionID)
```

The `coalition.getMainRefPoint` function returns the main bullseye position for a coalition.

**Parameters:**

- `coalitionID` (number): The coalition from `coalition.side`.

**Returns:** The bullseye position as a Vec3.

```lua
local bullseye = coalition.getMainRefPoint(coalition.side.BLUE)
env.info("Blue bullseye at: " .. bullseye.x .. ", " .. bullseye.z)
```

## coalition.getCountryCoalition

```lua
number coalition.getCountryCoalition(number countryID)
```

The `coalition.getCountryCoalition` function returns which coalition a country belongs to.

**Parameters:**

- `countryID` (number): The country ID from the `country.id` enum.

**Returns:** The coalition from `coalition.side`.

## See Also

- [Coalition Enums](../enums/coalition.md) - Coalition and country identifiers
- [group](../classes/group.md) - Group objects and categories
- [static-object](../classes/static-object.md) - Static object class
- [airbase](../classes/airbase.md) - Airbase objects
- [unit](../classes/unit.md) - Unit objects
