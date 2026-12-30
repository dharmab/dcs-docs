-- Units of measure
--
-- Converts between SI units and aviation and maritime units, and between
-- radians and degrees.

-- Guard against multiple script loads
if _G.Measure then
    Logging:create("Measure").info("script already loaded")
    return
end

local DEGREES_PER_TURN = 360

---Units of measure. Scripts store quantities in SI units (meters, m/s, radians).
---Each field is one of its unit in SI: multiply to convert in, divide to
---convert out.
---
---```lua
---local altitude = 20000 * Measure.foot -- meters
---local legNm = legLength / Measure.nauticalMile
---```
---
---The `to` functions round to the nearest integer for display.
Measure = {}

Measure.foot = 0.3048
Measure.nauticalMile = 1852
Measure.minute = 60
Measure.hour = 60 * Measure.minute
Measure.knot = Measure.nauticalMile / Measure.hour
---One full turn in radians (2π)
Measure.tau = 2 * math.pi
---Standard gravity, m/s²
Measure.gravity = 9.81

---Convert meters to whole feet.
---@param meters number
---@return integer feet Rounded
function Measure.toFeet(meters)
    return math.floor(meters / Measure.foot + 0.5)
end

---Convert meters to whole nautical miles.
---@param meters number
---@return integer nauticalMiles Rounded
function Measure.toNauticalMiles(meters)
    return math.floor(meters / Measure.nauticalMile + 0.5)
end

---Convert meters per second to whole knots.
---@param metersPerSecond number
---@return integer knots Rounded
function Measure.toKnots(metersPerSecond)
    return math.floor(metersPerSecond / Measure.knot + 0.5)
end

---Round a heading to whole degrees in the aviation convention, where north is
---360, not 000.
---@param radians number Any angle; wrapped into one turn
---@return integer degrees Rounded, in [1, 360]
function Measure.toHeadingDegrees(radians)
    local degrees = math.floor(math.deg(radians) + 0.5) % DEGREES_PER_TURN
    local isNorth = degrees == 0
    if isNorth then
        return DEGREES_PER_TURN
    end
    return degrees
end

Logging:create("Measure").info("script loaded")
