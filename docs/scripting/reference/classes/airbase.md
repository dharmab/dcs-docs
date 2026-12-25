# Airbase

An Airbase object is an airport, a FARP (Forward Arming and Refueling Point), or a ship with a flight deck.

Inherits from: [Object](object.md)

`Airbase.getByName("name")`, `coalition.getAirbases(coalitionID)` (all airbases of a coalition), and `world.getAirbases()` (all airbases) return Airbase objects.

The `Airbase.Category` enum defines the airbase categories:

```lua
Airbase.Category = {
    AIRDROME = 0,
    HELIPAD = 1,
    SHIP = 2
}
```

The `airbase:getCategory()` method returns `Object.Category.BASE`. Use [`airbase:getCategoryEx()`](object.md#objectgetcategoryex) or `airbase:getDesc().category` to get a value from `Airbase.Category`.

## Airbase.getByName

```lua
Airbase Airbase.getByName(string name)
```

The `Airbase.getByName` function is a static function that returns an airbase by name.

**Parameters:**

- `name` (string): The airbase name, such as "Batumi" or "CVN-74 John C. Stennis".

**Returns:** An Airbase object, or nil if the airbase is not found.

```lua
local batumi = Airbase.getByName("Batumi")
local pos = batumi:getPoint()
```

## airbase:getID

```lua
number airbase:getID()
```

The `airbase:getID` method returns the airbase's mission ID. For an airdrome, this is the `airdromeId` that route points use, such as 16 for Maykop-Khanskaya on Caucasus.

**Returns:** The ID as a number.

## airbase:getCallsign

```lua
string airbase:getCallsign()
```

The `airbase:getCallsign` method returns the airbase's radio callsign.

**Returns:** The callsign as a string.

## airbase:getUnit

```lua
Unit airbase:getUnit(number index)
```

The `airbase:getUnit` method returns the ship unit for ship-based airbases.

**Parameters:**

- `index` (number): The unit index, typically 1.

**Returns:** A Unit object for ships, or nil for ground airbases.

## airbase:getParking

```lua
table airbase:getParking(boolean available)
```

The `airbase:getParking` method returns parking spot information.

**Parameters:**

- `available` (boolean): Optional. If true, the method returns only unoccupied spots.

**Returns:** An array of parking spot tables with these fields:

- `Term_Index` (number): The spot's ID. Use it as a unit's `parking` value when you spawn an aircraft. On a ship, several spots can have the ID `-1`.
- `Term_Type` (number): The kind of spot. See the table below.
- `vTerminalPos` (Vec3): The spot's position. On a ship, the position is relative to the ship.
- `fDistToRW` (number): Distance in meters to the takeoff position of the active runway.
- `Term_Index_0` (number) and `TO_AC` (boolean): Undocumented.

| `Term_Type` | Spot                                                                                                      |
| ----------- | --------------------------------------------------------------------------------------------------------- |
| `16`        | Spawn point on a runway                                                                                   |
| `40`        | Helicopters only                                                                                          |
| `68`        | Hardened aircraft shelter, airplanes only                                                                 |
| `72`        | Airplanes only, open or sheltered                                                                         |
| `100`       | Small shelter                                                                                             |
| `104`       | Open air, airplanes and helicopters. Sizes vary, and an aircraft as large as a B-52 or C-130 may not fit. |

The meanings of `68` and `100` are the ones that the Hoggit Wiki lists.[^term-type] They have not been verified in DCS.

```lua
local spots = airbase:getParking(true)
for _, spot in ipairs(spots) do
    env.info("Available spot: " .. spot.Term_Index)
end
```

### Spawning Aircraft on a Parking Spot

To spawn an aircraft on a parking spot with [`coalition.addGroup`](../singletons/coalition.md#coalitionaddgroup), set the unit's `parking` field to the spot's `Term_Index` and link the first waypoint to the airbase.

```lua
local OPEN_AIR = 104

local airbase = Airbase.getByName("Batumi")
local spot
if airbase then
    for _, candidate in ipairs(airbase:getParking(true)) do
        if candidate.Term_Type == OPEN_AIR then
            spot = candidate
            break
        end
    end
end

if spot then
    -- vTerminalPos is a Vec3, so its z is the unit's y
    local x, y, alt = spot.vTerminalPos.x, spot.vTerminalPos.z, spot.vTerminalPos.y
    coalition.addGroup(country.id.CJTF_BLUE, Group.Category.AIRPLANE, {
        name = "Ramp Hawg",
        task = "CAS",
        units = {
            {
                name = "Ramp Hawg 1",
                type = "A-10C",
                skill = AI.Skill.HIGH,
                x = x,
                y = y,
                alt = alt,
                alt_type = "BARO",
                speed = 0,
                heading = 0,
                parking = spot.Term_Index,
                payload = { pylons = {}, fuel = 5029, flare = 60, chaff = 60, gun = 100 },
                callsign = { 1, 1, 1, name = "Enfield11" },
            },
        },
        route = {
            points = {
                {
                    type = "TakeOffParking",
                    action = "From Parking Area",
                    airdromeId = airbase:getID(),
                    x = x,
                    y = y,
                    alt = alt,
                    alt_type = "BARO",
                    speed = 0,
                },
            },
        },
    })
end
```

### Spawning Aircraft on a Ship

When an aircraft spawns on a carrier or other ship, DCS can choose the deck spot. Let DCS choose instead of using `getParking`, which can list a spot as available when a static object is blocking it.

To spawn an aircraft this way, change these fields in the example above:

- In the aircraft's unit table, set `x` and `y` to the ship's position and omit `parking` and `alt`.
- In the first waypoint, replace `airdromeId` with `linkUnit` and `helipadId`. Set both to the ship's ID, which `airbase:getID()` returns.

> ⚠️ An aircraft silently fails to spawn if the ship's [warehouse](warehouse.md) does not have that aircraft in stock. A ship spawned by a script starts with an empty warehouse.

To add aircraft to the ship's stock, call [`warehouse:setItem`](warehouse.md#warehousesetitem) before you spawn them:

```lua
local ship = Airbase.getByName("Carrier")
if ship then
    ship:getWarehouse():setItem("FA-18C_hornet", 10)
end
```

## airbase:getRunways

```lua
table airbase:getRunways()
```

The `airbase:getRunways` method returns runway information.

**Returns:** An array of runway tables with these fields:

- `Name` (number): The runway number, such as `8`. It may not match the runway number painted on the map.
- `course` (number): The runway's heading in radians, with the sign reversed. Multiply it by `-1` to get the heading.
- `position` (Vec3): The center of the runway.
- `length` (number): Length in meters.
- `width` (number): Width in meters.

```lua
for _, runway in ipairs(airbase:getRunways()) do
    local heading = math.deg(-runway.course) % 360
    env.info(string.format("Runway %s: heading %.0f, %.0f m long", runway.Name, heading, runway.length))
end
```

## airbase:getRadioSilentMode

```lua
boolean airbase:getRadioSilentMode()
```

The `airbase:getRadioSilentMode` method returns whether the airbase's radio is silenced.

**Returns:** True if the radio is silent, or false otherwise.

## airbase:setRadioSilentMode

```lua
nil airbase:setRadioSilentMode(boolean silent)
```

The `airbase:setRadioSilentMode` method enables or disables the airbase's radio.

**Parameters:**

- `silent` (boolean): Set to true to silence the radio, or false to enable it.

## airbase:setCoalition

```lua
nil airbase:setCoalition(number coalitionID)
```

The `airbase:setCoalition` method changes the airbase's coalition, effectively capturing it.

**Parameters:**

- `coalitionID` (number): The new coalition from `coalition.side`.

```lua
airbase:setCoalition(coalition.side.BLUE)
```

## airbase:autoCapture

```lua
nil airbase:autoCapture(boolean enable)
```

The `airbase:autoCapture` method enables or disables automatic capture when ground forces are nearby.

**Parameters:**

- `enable` (boolean): Set to true to enable auto-capture, or false to disable.

## airbase:autoCaptureIsOn

```lua
boolean airbase:autoCaptureIsOn()
```

The `airbase:autoCaptureIsOn` method returns whether auto-capture is enabled.

**Returns:** True if auto-capture is on, or false otherwise.

## airbase:getWarehouse

```lua
Warehouse airbase:getWarehouse()
```

The `airbase:getWarehouse` method returns the warehouse that contains the airbase's stock of aircraft, weapons, and fuel.

**Returns:** A [Warehouse](warehouse.md) object.

## See Also

- [object](object.md) - Base class methods
- [coalition](../singletons/coalition.md) - Airbase queries by coalition
- [world](../singletons/world.md) - World airbase queries

[^term-type]: Hoggit Wiki, [DCS func getParking](https://wiki.hoggitworld.com/view/DCS_func_getParking).
