# Warehouse

A Warehouse object is the stock of aircraft, weapons, equipment, and fuel at an airbase, FARP, or ship, or inside a cargo crate. Scripts use it to read and change the supplies available to aircraft that rearm and refuel there. The mission's [`warehouses` file](../../../mission/miz-file-format.md#warehouses) sets the starting stock.

[`airbase:getWarehouse()`](airbase.md#airbasegetwarehouse), `Warehouse.getByName("name")`, and `Warehouse.getCargoAsWarehouse(cargo)` return Warehouse objects.

```lua
local airbase = Airbase.getByName("Batumi")
if airbase then
    local warehouse = airbase:getWarehouse()
    warehouse:addItem("weapons.missiles.AIM_54C_Mk47", 10)
    warehouse:setLiquidAmount(0, 50000) -- 50,000 kg of jet fuel
end
```

## Item Names

Methods that take an `item` accept either of these:

- A type name string, such as `"weapons.missiles.AIM_54C_Mk47"` for a weapon or `"A-10C"` for an aircraft.
- A `wsType` table of four numbers, such as `{4, 4, 7, 322}`. DCS updates can change the fourth number, so prefer the name.

[`Warehouse.getResourceMap()`](#warehousegetresourcemap) returns the names and their `wsType` tables.

## Liquid Types

Methods that take a `liquidType` accept one of these numbers. Amounts are in kilograms.

| Liquid Type | Liquid                                                           |
| ----------- | ---------------------------------------------------------------- |
| `0`         | Jet fuel                                                         |
| `1`         | Aviation gasoline                                                |
| `2`         | MW50, a water-methanol mixture injected into some piston engines |
| `3`         | Diesel                                                           |

## Warehouse.getByName

```lua
Warehouse Warehouse.getByName(string name)
```

The `Warehouse.getByName` function is a static function that returns a warehouse by name.

**Parameters:**

- `name` (string): The warehouse name. An airbase name does not work. Which names do work has not been verified. To get the warehouse of an airbase, use [`airbase:getWarehouse()`](airbase.md#airbasegetwarehouse).

**Returns:** A Warehouse object, or nil if the warehouse is not found.

## Warehouse.getCargoAsWarehouse

```lua
Warehouse Warehouse.getCargoAsWarehouse(StaticObject cargo)
```

The `Warehouse.getCargoAsWarehouse` function is a static function that returns the warehouse inside a cargo crate. Use it to set what the crate contains.

**Parameters:**

- `cargo` (StaticObject): The cargo crate.

**Returns:** A Warehouse object.

```lua
local crate = StaticObject.getByName("Static Ammo-2-1")
if crate then
    local contents = Warehouse.getCargoAsWarehouse(crate)
    contents:setItem("weapons.bombs.GBU_31", 20)
end
```

## Warehouse.getResourceMap

```lua
table Warehouse.getResourceMap()
```

The `Warehouse.getResourceMap` function is a static function that returns the `wsType` of every object type in DCS, including aircraft, vehicles, and weapons. Use it to find an item's name, or to find the `wsType` that a stock entry in the mission's [`warehouses` file](../../../mission/miz-file-format.md#warehouse-entry) needs.

**Returns:** A table that maps each type name to its `wsType` table. Some types, such as shells and static objects, have the `wsType` `{0, 0, 0, 0}`.

```lua
local resourceMap = Warehouse.getResourceMap()

-- Log the wsType of the F-16C
local wsType = resourceMap["F-16C_50"]
if wsType then
    env.info("F-16C_50: " .. table.concat(wsType, ", "))
end

-- Log the name of every missile
for name in pairs(resourceMap) do
    if string.find(name, "weapons.missiles.", 1, true) then
        env.info(name)
    end
end
```

## warehouse:getInventory

```lua
table warehouse:getInventory()
```

The `warehouse:getInventory` method returns everything in the warehouse.

**Returns:** A table with these fields. When aircraft or weapons are unlimited, their table is empty. When fuel is unlimited, `liquids` still lists amounts.

- `aircraft` (table): Maps each aircraft type name to its count.
- `weapon` (table): Maps each weapon or equipment name to its count.
- `liquids` (table): Maps each [liquid type](#liquid-types) number to its amount in kilograms.

For example, the method can return this table:

```lua
{
    aircraft = {
        ["A-10C"] = 4,
    },
    weapon = {
        ["weapons.missiles.AIM_54C_Mk47"] = 7,
    },
    liquids = {
        [0] = 50500, -- Jet fuel
        [1] = 102000, -- Aviation gasoline
        [2] = 103000, -- MW50
        [3] = 104000, -- Diesel
    },
}
```

This example logs the count of each weapon:

```lua
local inventory = warehouse:getInventory()
for name, count in pairs(inventory.weapon) do
    env.info(name .. ": " .. count)
end
```

## warehouse:getItemCount

```lua
number warehouse:getItemCount(string|table item)
```

The `warehouse:getItemCount` method returns how many of an item are in the warehouse.

**Parameters:**

- `item` (string or table): The [item name](#item-names) or `wsType`.

**Returns:** The count as a number.

## warehouse:setItem

```lua
nil warehouse:setItem(string|table item, number count)
```

The `warehouse:setItem` method sets how many of an item are in the warehouse.

**Parameters:**

- `item` (string or table): The [item name](#item-names) or `wsType`.
- `count` (number): The new count.

## warehouse:addItem

```lua
nil warehouse:addItem(string|table item, number count)
```

The `warehouse:addItem` method adds to the count of an item.

**Parameters:**

- `item` (string or table): The [item name](#item-names) or `wsType`.
- `count` (number): How many to add.

## warehouse:removeItem

```lua
nil warehouse:removeItem(string|table item, number count)
```

The `warehouse:removeItem` method subtracts from the count of an item. The count does not go below 0.

**Parameters:**

- `item` (string or table): The [item name](#item-names) or `wsType`.
- `count` (number): How many to remove.

## warehouse:getLiquidAmount

```lua
number warehouse:getLiquidAmount(number liquidType)
```

The `warehouse:getLiquidAmount` method returns how much of a liquid is in the warehouse.

**Parameters:**

- `liquidType` (number): The [liquid type](#liquid-types): `0` for jet fuel, `1` for aviation gasoline, `2` for MW50, or `3` for diesel.

**Returns:** The amount in kilograms.

## warehouse:setLiquidAmount

```lua
nil warehouse:setLiquidAmount(number liquidType, number amount)
```

The `warehouse:setLiquidAmount` method sets how much of a liquid is in the warehouse.

**Parameters:**

- `liquidType` (number): The [liquid type](#liquid-types): `0` for jet fuel, `1` for aviation gasoline, `2` for MW50, or `3` for diesel.
- `amount` (number): The new amount in kilograms.

## warehouse:addLiquid

```lua
nil warehouse:addLiquid(number liquidType, number amount)
```

The `warehouse:addLiquid` method adds to the amount of a liquid.

**Parameters:**

- `liquidType` (number): The [liquid type](#liquid-types): `0` for jet fuel, `1` for aviation gasoline, `2` for MW50, or `3` for diesel.
- `amount` (number): The amount to add in kilograms.

## warehouse:removeLiquid

```lua
nil warehouse:removeLiquid(number liquidType, number amount)
```

The `warehouse:removeLiquid` method subtracts from the amount of a liquid.

**Parameters:**

- `liquidType` (number): The [liquid type](#liquid-types): `0` for jet fuel, `1` for aviation gasoline, `2` for MW50, or `3` for diesel.
- `amount` (number): The amount to remove in kilograms.

## warehouse:getOwner

```lua
Airbase warehouse:getOwner()
```

The `warehouse:getOwner` method returns the object that the warehouse belongs to.

**Returns:** An Airbase object, or a StaticObject if the warehouse is inside a cargo crate.

## See Also

- [airbase](airbase.md) - Airbase class
- [static-object](static-object.md) - Cargo crates
- [Warehouse entries in the mission file](../../../mission/miz-file-format.md#warehouse-entry) - Starting stock
