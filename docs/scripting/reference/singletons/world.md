# world

The world singleton contains functions that register event handlers and search for objects. [Events](../events/events.md) describes the events that handlers receive.

Functions that accept search volumes with coordinate parameters (such as `searchObjects` and `removeJunk`) may fail or return wrong results for coordinates outside the map. Wrap calls with computed positions in `pcall()`.

## world.addEventHandler

```lua
nil world.addEventHandler(table handler)
```

The `world.addEventHandler` function registers an event handler to receive game events. The handler must be a table with an `onEvent` function.

**Parameters:**

- `handler` (table): A table containing an `onEvent(self, event)` function.

```lua
local deathLogger = {}

function deathLogger:onEvent(event)
    if event.id == world.event.S_EVENT_DEAD then
        local unit = event.initiator
        if unit then
            env.info(unit:getName() .. " was destroyed")
        end
    end
end

world.addEventHandler(deathLogger)
```

Handler behavior:

- Calling `world.addEventHandler` again with the same table has no effect: its `onEvent` still runs once per event.
- The order in which handlers run is not defined.
- An error raised in one handler prevents the event from being delivered to any handlers that have not yet run. DCS calls all handlers in a single loop, and an error in one `onEvent` terminates that loop. To protect other scripts' handlers, catch errors inside your own `onEvent` with `pcall`, as below.

```lua
function deathLogger:onEvent(event)
    local ok, err = pcall(function()
        -- handler body
    end)
    if not ok then
        env.error("deathLogger: " .. tostring(err))
    end
end
```

## world.removeEventHandler

```lua
nil world.removeEventHandler(table handler)
```

The `world.removeEventHandler` function unregisters a previously registered event handler.

**Parameters:**

- `handler` (table): The same handler table that was passed to `world.addEventHandler`.

## world.getPlayer

```lua
Unit world.getPlayer()
```

The `world.getPlayer` function returns the player's unit in single-player missions. In multiplayer, use `coalition.getPlayers()`.

**Returns:** The player's Unit object, or nil in multiplayer.

## world.getAirbases

```lua
table world.getAirbases(number coalitionID)
```

The `world.getAirbases` function returns all airbases belonging to a coalition. The returned list includes airports, FARPs, and carrier ships.

**Parameters:**

- `coalitionID` (number): Optional. If provided, the function returns only airbases for that coalition.

**Returns:** An array of Airbase objects.

```lua
local blueAirbases = world.getAirbases(coalition.side.BLUE)
for i, airbase in ipairs(blueAirbases) do
    env.info("Blue airbase: " .. airbase:getName())
end
```

## world.searchObjects

```lua
nil world.searchObjects(number objectCategory, table searchVolume, function handler)
```

The `world.searchObjects` function searches for objects within a 3D volume and calls a handler function for each object found.

**Parameters:**

- `objectCategory` (number): The category of objects to search for, from the `Object.Category` enum. Valid values are UNIT, WEAPON, STATIC, BASE, SCENERY, and CARGO.
- `searchVolume` (table): A table that defines the search area. The table must have an `id` field specifying the volume type and a `params` field containing the volume parameters.
- `handler` (function): A function called for each found object. Return true from the handler to continue searching, or false to stop.

The `world.VolumeType` enum defines the available volume types:

```lua
world.VolumeType = {
    SEGMENT = 0,
    BOX = 1,
    SPHERE = 2,
    PYRAMID = 3
}
```

```lua
local searchVolume = {
    id = world.VolumeType.SPHERE,
    params = {
        point = {x = 100000, y = 0, z = 200000},
        radius = 5000
    }
}

local foundUnits = {}
world.searchObjects(Object.Category.UNIT, searchVolume, function(foundObject)
    table.insert(foundUnits, foundObject)
    return true
end)
```

## world.removeJunk

```lua
number world.removeJunk(table searchVolume)
```

The `world.removeJunk` function removes debris and wreckage within a volume.

**Parameters:**

- `searchVolume` (table): The area to clear. This table uses the same format as the `searchVolume` parameter of `world.searchObjects`.

**Returns:** The number of objects removed.

```lua
local clearZone = {
    id = world.VolumeType.SPHERE,
    params = {
        point = airbase:getPoint(),
        radius = 2000
    }
}
local removed = world.removeJunk(clearZone)
env.info("Removed " .. removed .. " debris objects")
```

## world.getMarkPanels

```lua
table world.getMarkPanels()
```

The `world.getMarkPanels` function returns all map markers currently visible.

**Returns:** An array of marker tables with these fields:

- `idx` (number): Marker ID.
- `time` (number): Creation time.
- `initiator`: The Unit that created the marker.
- `coalition` (number): Coalition that can see the marker, or -1 for all.
- `groupID` (number): Group that can see the marker, or -1 for all.
- `text` (string): Marker text.
- `pos` (Vec3): Marker position.

## world.weather

The `world.weather` table contains functions that read and change fog during the mission. The [weather recipe](../../../recipes/weather-time.md#fog) describes how fog affects AI.

### world.weather.getFogThickness

```lua
number world.weather.getFogThickness()
```

The `world.weather.getFogThickness` function returns the current fog thickness.

**Returns:** The fog thickness in meters, or 0 if there is no fog.

### world.weather.setFogThickness

```lua
nil world.weather.setFogThickness(number thickness)
```

The `world.weather.setFogThickness` function sets the fog thickness immediately and cancels any fog animation.

**Parameters:**

- `thickness` (number): Thickness in meters above sea level, from 100 to 5000. A value of 0 removes the fog. After you set 5000, `getFogThickness` returns 4200.

### world.weather.getFogVisibilityDistance

```lua
number world.weather.getFogVisibilityDistance()
```

The `world.weather.getFogVisibilityDistance` function returns the current visibility in fog.

**Returns:** The visibility in fog at sea level in meters, or 0 if there is no fog.

### world.weather.setFogVisibilityDistance

```lua
nil world.weather.setFogVisibilityDistance(number visibility)
```

The `world.weather.setFogVisibilityDistance` function sets the visibility in fog immediately.

**Parameters:**

- `visibility` (number): Visibility at sea level in meters, from 100 to 100000. A value of 0 removes the fog.

### world.weather.setFogAnimation

```lua
nil world.weather.setFogAnimation(table keys)
```

The `world.weather.setFogAnimation` function changes the fog gradually over time.

**Parameters:**

- `keys` (table): An array of `{time, visibility, thickness}` keys. An empty table cancels the animation and keeps the current fog.
  - `time` (number): Seconds after the function call. Each key's time must be later than the previous key's.
  - `visibility` (number): Visibility at sea level in meters, from 100 to 100000. A value of 0 removes the fog.
  - `thickness` (number): Thickness in meters above sea level, from 100 to 5000. A value of 0 removes the fog.

DCS changes the fog steadily from one key to the next. The change to the first key starts from the current fog, unless the first key's `time` is 0.

```lua
world.weather.setFogAnimation({
    { 1800, 1000, 300 },  -- Thicken over the first 30 minutes
    { 5400, 1000, 300 },  -- Hold for an hour
    { 7200, 0, 0 },       -- Clear over the last 30 minutes
})
```

## See Also

- [events](../events/events.md) - Event system and event types
- [object](../classes/object.md) - Object categories and base class
- [coalition](coalition.md) - Coalition-specific object queries
- [airbase](../classes/airbase.md) - Airbase objects
