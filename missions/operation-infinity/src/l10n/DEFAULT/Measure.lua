-- Guard against multiple script loads
if _G.MeasureLoaded then
    env.info("[Measure] Script already loaded, skipping")
    return
end
_G.MeasureLoaded = true

local DEGREES_PER_TURN = 360
local SECONDS_PER_MINUTE = 60
local MINUTES_PER_HOUR = 60
local SECONDS_PER_HOUR = MINUTES_PER_HOUR * SECONDS_PER_MINUTE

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
Measure.kilometer = 1000
Measure.nauticalMile = 1852
Measure.minute = SECONDS_PER_MINUTE
Measure.hour = SECONDS_PER_HOUR
Measure.knot = Measure.nauticalMile / Measure.hour
---One full turn in radians (2π)
Measure.tau = 2 * math.pi
---Standard gravity, m/s²
Measure.gravity = 9.81

---@param meters number
---@return integer feet Rounded
function Measure.toFeet(meters)
    return math.floor(meters / Measure.foot + 0.5)
end

---@param meters number
---@return integer nauticalMiles Rounded
function Measure.toNauticalMiles(meters)
    return math.floor(meters / Measure.nauticalMile + 0.5)
end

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

env.info("[Measure] Loaded successfully")
