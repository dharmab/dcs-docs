# Object

The Object class is the abstract base class of all physical objects in the game world. Scripts use its subclasses, such as Unit, Weapon, and StaticObject.

The `Object.Category` enum defines the object categories:

```lua
Object.Category = {
    UNIT = 1,
    WEAPON = 2,
    STATIC = 3,
    BASE = 4,
    SCENERY = 5,
    CARGO = 6
}
```

## object:isExist

```lua
boolean object:isExist()
```

The `object:isExist` method returns whether the object currently exists in the mission. Destroyed objects do not exist. Check `isExist()` before calling methods on a stored reference, since the object may have been destroyed since.

**Returns:** True if the object exists, or false otherwise.

```lua
local unit = Unit.getByName("Target 1")
if unit and unit:isExist() then
    local pos = unit:getPoint()
end
```

## object:destroy

```lua
nil object:destroy()
```

The `object:destroy` method destroys the object, removing it from the mission. Units are removed instantly, with no death animation or explosion.

```lua
local debris = StaticObject.getByName("wreckage")
if debris then
    debris:destroy()
end
```

## object:getCategory

```lua
number object:getCategory()
```

The `object:getCategory` method returns the object's category from the `Object.Category` enum.

**Returns:** A category enum value.

```lua
local cat = object:getCategory()
if cat == Object.Category.UNIT then
    env.info("This is a unit")
end
```

`getCategory()` returns the same value for every object of a class. To get a category within the class, such as airplane or helicopter, use `getCategoryEx()`.

## object:getCategoryEx

```lua
number object:getCategoryEx()
```

The `getCategoryEx` method returns the object's category within its class. The classes in the table below have this method. StaticObject does not.

**Returns:** A number equal to one of the values in the enum for the object's class. For example, the method returns `1` for a helicopter, which is the value of `Unit.Category.HELICOPTER`.

| Class   | Enum               | Example Return Value             |
| ------- | ------------------ | -------------------------------- |
| Unit    | `Unit.Category`    | `1` (`Unit.Category.HELICOPTER`) |
| Airbase | `Airbase.Category` | `2` (`Airbase.Category.SHIP`)    |
| Weapon  | `Weapon.Category`  | `3` (`Weapon.Category.BOMB`)     |

The return value for a Weapon has not been verified in DCS.

```lua
if unit:getCategoryEx() == Unit.Category.HELICOPTER then
    env.info("This is a helicopter")
end
```

## object:getTypeName

```lua
string object:getTypeName()
```

The `object:getTypeName` method returns the object's type name as used in the mission file, such as "F-16C_50" or "SA-11 Buk LN 9A310M1".

**Returns:** The type name as a string.

```lua
local typeName = unit:getTypeName()
env.info("Unit type: " .. typeName)
```

## object:getDesc

```lua
table object:getDesc()
```

The `object:getDesc` method returns a description table for the object type. Its contents vary by object type.

**Returns:** A description table that contains at minimum the `life` and `box` fields.

```lua
local desc = unit:getDesc()
env.info("Max life: " .. desc.life)
```

## object:hasAttribute

```lua
boolean object:hasAttribute(string attributeName)
```

The `object:hasAttribute` method checks if the object has a specific attribute, such as "Air", "Ground Units", or "SAM related".

**Parameters:**

- `attributeName` (string): The attribute to check for.

**Returns:** True if the object has the attribute, or false otherwise.

`object:getAttributes()` returns the whole attributes table (`getDesc().attributes`), which can be `nil`.

```lua
if unit:hasAttribute("SAM related") then
    env.info("This is a SAM unit")
end
```

## object:getName

```lua
string object:getName()
```

The `object:getName` method returns the object's unique name as defined in the Mission Editor.

**Returns:** The object name as a string.

```lua
local name = unit:getName()
trigger.action.outText(name .. " has been spotted", 10)
```

## object:getPoint

```lua
Vec3 object:getPoint()
```

The `object:getPoint` method returns the object's position in 3D space.

**Returns:** A Vec3 containing the x, y (altitude), and z coordinates.

```lua
local pos = unit:getPoint()
local altitude = pos.y
env.info("Altitude: " .. altitude .. " meters")
```

## object:getPosition

```lua
Position3 object:getPosition()
```

The `object:getPosition` method returns the object's position and orientation.

**Returns:** A Position3 table with `p` (the position) and `x`, `y`, `z` (the orientation vectors).

```lua
local pos = unit:getPosition()
local heading = math.atan2(pos.x.z, pos.x.x)
```

## object:getVelocity

```lua
Vec3 object:getVelocity()
```

The `object:getVelocity` method returns the object's velocity vector.

**Returns:** A Vec3 containing the velocity in meters per second for each axis.

```lua
local vel = unit:getVelocity()
local speed = math.sqrt(vel.x^2 + vel.y^2 + vel.z^2)
env.info("Speed: " .. speed .. " m/s")
```

## object:inAir

```lua
boolean object:inAir()
```

The `object:inAir` method returns whether the object is airborne.

**Returns:** True if the object is in the air, or false if the object is on the ground.

```lua
if unit:inAir() then
    env.info("Aircraft is flying")
else
    env.info("Aircraft is on the ground")
end
```

## object:getCoalition

```lua
number object:getCoalition()
```

The `object:getCoalition` method returns the object's coalition.

> ℹ️ Only Unit, StaticObject, Weapon, and Airbase objects have this method.

**Returns:** A coalition value from `coalition.side`. The value is 0 for neutral, 1 for red, or 2 for blue.

```lua
if unit:getCoalition() == coalition.side.BLUE then
    env.info("Friendly unit")
end
```

## object:getCountry

```lua
number object:getCountry()
```

The `object:getCountry` method returns the object's country.

> ℹ️ Only Unit, StaticObject, Weapon, and Airbase objects have this method.

**Returns:** A country ID from the `country.id` enum.

```lua
local countryID = unit:getCountry()
```

## See Also

- [unit](unit.md) - Unit class (extends Object)
- [static-object](static-object.md) - Static object class (extends Object)
- [weapon](weapon.md) - Weapon class (extends Object)
- [airbase](airbase.md) - Airbase class (extends Object)
- [Coalition Enums](../enums/coalition.md) - Coalition and country identifiers
- [Coordinate Types](../types/coordinates.md) - Vec3 and Position3 coordinate systems
