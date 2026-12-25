# Unit

A Unit object is a controllable unit: an aircraft, helicopter, ground vehicle, ship, or armed structure.

Inherits from: [Object](object.md)

`Unit.getByName("name")` (Mission Editor name) and `group:getUnits()` return Unit objects, and `event.initiator` contains the unit that caused an event.

The `Unit.Category` enum defines the unit categories:

```lua
Unit.Category = {
    AIRPLANE = 0,
    HELICOPTER = 1,
    GROUND_UNIT = 2,
    SHIP = 3,
    STRUCTURE = 4
}
```

The `unit:getCategory()` method returns `Object.Category.UNIT`. To get the unit type (airplane, helicopter, etc.), use [`unit:getCategoryEx()`](object.md#objectgetcategoryex) or `unit:getDesc().category`. Both return a value from `Unit.Category`.

## Unit.getByName

```lua
Unit Unit.getByName(string name)
```

The `Unit.getByName` function is a static function that returns a unit by its Mission Editor name.

**Parameters:**

- `name` (string): The unit's name as defined in the Mission Editor.

**Returns:** A Unit object, or nil if the unit is not found or has been destroyed.

```lua
local player = Unit.getByName("Player F-16")
if player then
    env.info("Player aircraft found")
end
```

## Unit.getDescByName

```lua
table Unit.getDescByName(string typeName)
```

The `Unit.getDescByName` function is a static function that returns the description table of a unit type. The mission does not need to contain an object of that type. The table is the same as the one that [`object:getDesc()`](object.md#objectgetdesc) returns.

**Parameters:**

- `typeName` (string): The type name, such as `"A-10C"`.

**Returns:** A description table. If the type is unknown, the table has an empty `displayName` and a `life` of 0.

```lua
local desc = Unit.getDescByName("A-10C")
if desc.attributes["Battle airplanes"] then
    env.info("Maximum fuel: " .. desc.fuelMassMax .. " kg")
end
```

A type that has a description may still fail to spawn.

## unit:isActive

```lua
boolean unit:isActive()
```

The `unit:isActive` method returns whether the unit is active. Units with late activation are inactive until activated by a trigger.

**Returns:** True if the unit is active, or false otherwise.

```lua
if not unit:isActive() then
    unit:getGroup():activate()
end
```

## unit:getPlayerName

```lua
string unit:getPlayerName()
```

The `unit:getPlayerName` method returns the player's name if this unit is controlled by a human.

**Returns:** The player name as a string, or nil for AI units.

```lua
local playerName = unit:getPlayerName()
if playerName then
    env.info("Controlled by: " .. playerName)
end
```

## unit:getID

```lua
number unit:getID()
```

The `unit:getID` method returns the unit's unique numeric ID.

**Returns:** The unit ID as a number.

## unit:getNumber

```lua
number unit:getNumber()
```

The `unit:getNumber` method returns the unit's position number within its group. The numbering is 1-based.

**Returns:** The position in the group as a number.

```lua
local num = unit:getNumber()
if num == 1 then
    env.info("This is the flight lead")
end
```

## unit:getGroup

```lua
Group unit:getGroup()
```

The `unit:getGroup` method returns the group this unit belongs to.

**Returns:** A Group object.

```lua
local group = unit:getGroup()
local groupName = group:getName()
```

## unit:getCallsign

```lua
string unit:getCallsign()
```

The `unit:getCallsign` method returns the unit's callsign.

**Returns:** The callsign as a string, such as "Enfield11".

```lua
local callsign = unit:getCallsign()
trigger.action.outText(callsign .. ", cleared hot", 5)
```

## unit:getLife

```lua
number unit:getLife()
```

The `unit:getLife` method returns the unit's current hit points. Units with a life value less than 1 are considered dead. Ground units that are on fire but have not yet exploded return 0.

**Returns:** The current hit points as a number.

There is no supported `unit:setLife()` method. See [Restore Unit Life](../../../recipes/restore-unit-life.md) for trigger-command and delete-and-recreate workarounds.

```lua
local life = unit:getLife()
local maxLife = unit:getDesc().life
local healthPercent = (life / maxLife) * 100
```

## unit:getLife0

```lua
number unit:getLife0()
```

The `unit:getLife0` method returns the unit's initial (maximum) hit points. It is the same as `unit:getDesc().life`.

**Returns:** The initial hit points as a number.

There is no supported setter for unit life. See [Restore Unit Life](../../../recipes/restore-unit-life.md) for trigger-command and delete-and-recreate workarounds.

## unit:getFuel

```lua
number unit:getFuel()
```

The `unit:getFuel` method returns the unit's fuel level as a fraction of internal fuel capacity. Ground vehicles and ships always return 1. Aircraft with external tanks can return values above 1.0.

**Returns:** The fuel fraction as a number from 0.0 to 1.0 or higher. Values above 1.0 indicate external tanks are present.

```lua
local fuel = unit:getFuel()
if fuel < 0.2 then
    trigger.action.outText("Bingo fuel!", 10)
end
```

## unit:getAmmo

```lua
table unit:getAmmo()
```

The `unit:getAmmo` method returns detailed ammunition information.

**Returns:** An array of ammo entries. Each entry contains a `count` field and a `desc` field with the weapon description.

```lua
local ammo = unit:getAmmo()
for _, wpn in ipairs(ammo or {}) do
    env.info(wpn.desc.displayName .. ": " .. wpn.count)
end
```

## unit:getController

```lua
Controller unit:getController()
```

The `unit:getController` method returns the unit's AI controller. Aircraft can be controlled per unit. For ground units and ships, use the group controller.

**Returns:** A Controller object.

```lua
local controller = unit:getController()
controller:setOption(AI.Option.Air.id.ROE, AI.Option.Air.val.ROE.WEAPON_FREE)
```

## unit:getSensors

```lua
table unit:getSensors()
```

The `unit:getSensors` method returns information about the unit's sensors, such as radar and IRST. For a ground unit, the method returns the sensors of the first unit in the group instead.

**Returns:** A table that maps each `Unit.SensorType` value to an array of sensors, or nil if there are no sensors.

> ⚠️ For a ground unit, the result may describe a different unit. For example, if a group contains a search radar followed by a truck, `truck:getSensors()` returns the radar's sensors. If the truck is first, `radar:getSensors()` returns nil. To check whether a ground unit is a radar, use [`unit:hasAttribute`](object.md#objecthasattribute) with `"SAM SR"` (search radar), `"SAM TR"` (tracking radar), or `"EWR"` (early warning radar).

## unit:hasSensors

```lua
boolean unit:hasSensors(number sensorType, number subcategory)
```

The `unit:hasSensors` method returns whether the unit has a kind of sensor. For a ground unit, the method checks the first unit in the group instead.

**Parameters:**

- `sensorType` (number): Optional. A value from `Unit.SensorType`. If omitted, the method checks for any sensor.
- `subcategory` (number): Optional. A value from `Unit.OpticType` for optical sensors, or from `Unit.RadarType` for radars.

**Returns:** True if the unit that the method checks has the sensor, or false otherwise.

> ⚠️ For a ground unit, the result may describe a different unit. For example, if a group contains a search radar followed by a truck, `truck:hasSensors(Unit.SensorType.RADAR)` returns true. If the truck is first, `radar:hasSensors(Unit.SensorType.RADAR)` returns false. To check whether a ground unit is a radar, use [`unit:hasAttribute`](object.md#objecthasattribute) with `"SAM SR"` (search radar), `"SAM TR"` (tracking radar), or `"EWR"` (early warning radar).

These enums define the sensor types and subcategories:

```lua
Unit.SensorType = {
    OPTIC = 0,
    RADAR = 1,
    IRST = 2, -- Infrared search and track
    RWR = 3   -- Radar warning receiver
}

Unit.OpticType = {
    TV = 0,
    LLTV = 1, -- Low-light TV
    IR = 2
}

Unit.RadarType = {
    AS = 0, -- Air search
    SS = 1  -- Surface search
}
```

This example checks whether a unit has an air search radar:

```lua
if unit:hasSensors(Unit.SensorType.RADAR, Unit.RadarType.AS) then
    env.info(unit:getName() .. " has an air search radar")
end
```

## unit:getRadar

```lua
boolean, Object unit:getRadar()
```

The `unit:getRadar` method returns the radar status and current target.

**Returns:** Two values: a boolean indicating whether the radar is on, and the target Object or nil if no target is locked.

```lua
local radarOn, target = unit:getRadar()
if radarOn and target then
    env.info("Radar locked onto: " .. target:getName())
end
```

## unit:enableEmission

```lua
nil unit:enableEmission(boolean enable)
```

The `unit:enableEmission` method enables or disables radar and radio emissions for the unit.

**Parameters:**

- `enable` (boolean): Set to true to enable emissions, or false to disable.

```lua
unit:enableEmission(false)
```

## unit:getDrawArgumentValue

```lua
number unit:getDrawArgumentValue(number argument)
```

The `unit:getDrawArgumentValue` method returns the current value of an animation argument on the unit's 3D model. Animation arguments are numbered positions of moving parts, such as doors, landing gear, and gun barrels. To find the number for a part, open the model in the DCS Model Viewer.

**Parameters:**

- `argument` (number): The animation argument number.

**Returns:** A number from -1 to 1, or 0 if the model does not have the argument.

```lua
-- Argument 43 is the left gunner door on the UH-1H
local leftDoorIsOpen = huey:getDrawArgumentValue(43) == 1
```

## unit:getNearestCargos

```lua
table unit:getNearestCargos()
```

The `unit:getNearestCargos` method returns the friendly cargo objects near a helicopter, sorted by distance.

**Returns:** An array of cargo objects. The array is empty for an airplane. The method returns nil for a ground unit.

## unit:getDescentCapacity

```lua
number unit:getDescentCapacity()
```

The `unit:getDescentCapacity` method returns how many infantry the unit can transport.

**Returns:** The number of infantry, or 0 if the unit cannot transport infantry.

## See Also

- [object](object.md) - Base class methods
- [group](group.md) - Group class
- [controller](controller.md) - AI control interface
- [events](../events/events.md) - Unit-related events
