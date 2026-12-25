# StaticObject

A StaticObject is a non-moving object placed in the mission, such as a building, cargo, or decoration.

Inherits from: [Object](object.md)

`StaticObject.getByName("name")` and `coalition.getStaticObjects(coalitionID)` (all static objects of a coalition) return StaticObject objects.

## StaticObject.getByName

```lua
StaticObject StaticObject.getByName(string name)
```

The `StaticObject.getByName` function is a static function that returns a static object by name.

**Parameters:**

- `name` (string): The object's name as defined in the Mission Editor.

**Returns:** A StaticObject, or nil if the object is not found.

## StaticObject.getDescByName

```lua
table StaticObject.getDescByName(string typeName)
```

The `StaticObject.getDescByName` function is a static function that returns the description table of a static object type. The mission does not need to contain an object of that type. The table is the same as the one that [`object:getDesc()`](object.md#objectgetdesc) returns.

**Parameters:**

- `typeName` (string): The type name, such as `"uh1h_cargo"`.

**Returns:** A description table. If the type is unknown, the table has an empty `displayName` and a `life` of 0.

## staticObject:getLife

```lua
number staticObject:getLife()
```

The `staticObject:getLife` method returns the object's current hit points.

**Returns:** The current hit points as a number.

## staticObject:getCargoWeight

```lua
number staticObject:getCargoWeight()
```

The `staticObject:getCargoWeight` method returns the mass of a cargo object.

**Returns:** The mass in kilograms.

```lua
local crate = StaticObject.getByName("Cargo Crate")
if crate and crate:getCategory() == Object.Category.CARGO then
    env.info("Cargo mass: " .. crate:getCargoWeight() .. " kg")
end
```

## staticObject:getCargoDisplayName

```lua
string staticObject:getCargoDisplayName()
```

The `staticObject:getCargoDisplayName` method returns the name and weight of a cargo object as text.

**Returns:** A string such as `"Cargo 1 2207.2 lb"`.

## staticObject:getDrawArgumentValue

```lua
number staticObject:getDrawArgumentValue(number argument)
```

The `staticObject:getDrawArgumentValue` method returns the current value of an animation argument on the object's 3D model. Animation arguments are numbered positions of moving parts, such as doors. To find the number for a part, open the model in the DCS Model Viewer.

**Parameters:**

- `argument` (number): The animation argument number.

**Returns:** A number from -1 to 1, or 0 if the model does not have the argument.

## See Also

- [object](object.md) - Base class methods
- [coalition](../singletons/coalition.md) - Static object spawning and queries
