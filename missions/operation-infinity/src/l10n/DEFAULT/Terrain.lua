-- Terrain validation
--
-- Validates candidate ground unit positions. A position is rejected if it is
-- in forest or water, near buildings or other scenery objects, or on ground
-- with excessive slope or roughness. Also places convoys and checkpoints on
-- roads.

-- Guard against multiple script loads
if _G.Terrain then
    Logging:create("Terrain").info("script already loaded")
    return
end

---Terrain validation utilities for ground unit placement.
Terrain = {}

---Terrain checks for a group center. Unset limits use `Terrain.config` defaults.
---@class TerrainOptions
---@field maxSlope? number Radians
---@field maxRoughness? number Meters standard deviation
---@field maxRoadDistance? number Meters; nil means no road requirement
---@field ignoreScenery? boolean True for units placed on a road
---@field minRoadDistance? number Meters every unit must be from a road (`Terrain:findValidLayout` only)
---@field maxUnitSlope? number Radians under every unit (`Terrain:findValidLayout` only)
---@field landCoverClearance? number Meters around every unit that must be clear of forest and water (`Terrain:findValidLayout` only)

---@class RoadColumnPosition: Vec2
---@field heading number Radians

Terrain.config = {
    defaultMaxSlope = math.rad(15), -- Radians
    defaultMaxRoughness = 5, -- Meters standard deviation
    maxSearchAttempts = 20, -- Attempts to find valid position; land cover rejects most bad points cheaply
    sampleRadius = 50, -- Meters for slope sampling
    unitSampleRadius = 8, -- Meters for slope sampling around a single object, about half a tent's length
    sceneryClearance = 100, -- Meters around a position that must be free of buildings and other scenery
    roadProbeDistance = 60, -- Meters from a road point to probe for the road's direction
    roadProbeDirections = 8, -- Evenly spaced probes when looking for the road's direction
    maxRoadSnapDistance = 5000, -- Meters a road-bound group may move from its anchor to the nearest road
}

local log = Logging:create("Terrain")

---Rejected positions for one check in a failed search.
---@class TerrainRejection
---@field count integer Positions the check rejected
---@field closest? number Measured value nearest the limit, for checks that measure one

---Record a rejected position under the check that rejected it, for search
---failure log lines. Every measured check fails above its limit, so the
---lowest value is the closest to passing.
---@param rejections table<string, TerrainRejection>
---@param reason string?
---@param measured number?
local function countRejection(rejections, reason, measured)
    local key = reason or "unknown"
    local rejection = rejections[key] or { count = 0 }
    rejection.count = rejection.count + 1
    -- A missing road measures math.huge, which JSON cannot encode
    local isFinite = measured ~= nil and measured < math.huge
    local isClosest = isFinite and (rejection.closest == nil or measured < rejection.closest)
    if isClosest then
        -- One decimal place is enough to compare with the limit
        rejection.closest = math.floor(measured * 10 + 0.5) / 10
    end
    rejections[key] = rejection
end

---Limits of the measured checks, for search failure log lines.
---@param options TerrainOptions
---@return table<string, number>
local function searchLimits(options)
    local maxSlope = options.maxSlope or Terrain.config.defaultMaxSlope
    return {
        maxSlopeDegrees = math.floor(math.deg(maxSlope) * 10 + 0.5) / 10,
        maxRoughness = options.maxRoughness or Terrain.config.defaultMaxRoughness,
        maxRoadDistance = options.maxRoadDistance,
        minRoadDistance = options.minRoadDistance,
        maxUnitSlopeDegrees = options.maxUnitSlope and (math.floor(math.deg(options.maxUnitSlope) * 10 + 0.5) / 10)
            or nil,
        landCoverClearance = options.landCoverClearance,
    }
end

---Decoded land cover mask rows, keyed by row index.
---@type table<integer, integer[]>
local landCoverRows = {}

---Decode a land cover mask row, caching the result. The row is a list of
---cumulative run ends. Odd runs are open ground and even runs are blocked.
---@param rowIndex integer
---@return integer[]
local function getLandCoverRow(rowIndex)
    local row = landCoverRows[rowIndex]
    if row then
        return row
    end

    row = {}
    local columnEnd = 0
    for runLength in TerrainData.rows[rowIndex]:gmatch("%d+") do
        columnEnd = columnEnd + tonumber(runLength)
        row[#row + 1] = columnEnd
    end
    landCoverRows[rowIndex] = row
    return row
end

---Check the generated land cover mask (TerrainData.lua) for forest, water, or
---ground off the terrain mesh. DCS scripting cannot detect forest, so this is
---the only forest check. Positions outside the mask are not blocked.
---@param pos Vec2
---@return boolean
function Terrain:isBlockedLandCover(pos)
    if not TerrainData then
        return false
    end

    local rowIndex = math.floor((TerrainData.northX - pos.x) / TerrainData.cellSize) + 1
    local column = math.floor((pos.y - TerrainData.westZ) / TerrainData.cellSize) + 1
    if rowIndex < 1 or rowIndex > #TerrainData.rows or column < 1 or column > TerrainData.columns then
        return false
    end

    -- Binary search for the first run that ends at or after this column
    local row = getLandCoverRow(rowIndex)
    local low, high = 1, #row
    while low < high do
        local middle = math.floor((low + high) / 2)
        if row[middle] >= column then
            high = middle
        else
            low = middle + 1
        end
    end
    return low % 2 == 0
end

---Check for buildings, bridges, power line towers and other scenery objects
---near a position. The land cover "town" class only says buildings are likely,
---so buildings are checked here at runtime instead.
---@param pos Vec2
---@param radius? number Meters (default `config.sceneryClearance`)
---@return boolean
function Terrain:hasSceneryNearby(pos, radius)
    radius = radius or self.config.sceneryClearance

    local heightOk, height = pcall(land.getHeight, { x = pos.x, y = pos.y })
    if not heightOk then
        log.warning("terrain API failed", {
            api = "land.getHeight",
            pos = Logging.position(pos),
            reason = tostring(height),
        })
        return true
    end

    local found = false
    local volume = {
        id = world.VolumeType.SPHERE,
        params = {
            point = { x = pos.x, y = height, z = pos.y },
            radius = radius,
        },
    }
    local searchOk, searchErr = pcall(world.searchObjects, Object.Category.SCENERY, volume, function()
        found = true
        return false
    end)
    if not searchOk then
        log.warning("terrain API failed", {
            api = "world.searchObjects",
            pos = Logging.position(pos),
            reason = tostring(searchErr),
        })
        return true
    end
    return found
end

---Calculate maximum slope around a position by sampling SLOPE_SAMPLES points
---on a circle.
---@param center Vec2
---@param sampleRadius? number Meters (default `config.sampleRadius`)
---@return number slope Radians; math.huge if height sampling failed
function Terrain:calculateMaxSlope(center, sampleRadius)
    local SLOPE_SAMPLES = 8

    sampleRadius = sampleRadius or self.config.sampleRadius

    local centerOk, centerHeight = pcall(land.getHeight, { x = center.x, y = center.y })
    if not centerOk then
        log.warning("terrain API failed", {
            api = "land.getHeight",
            pos = Logging.position(center),
            reason = tostring(centerHeight),
        })
        return math.huge
    end

    local maxSlope = 0
    local samples = 0

    for i = 1, SLOPE_SAMPLES do
        local samplePos = Spatial:pointAt(center, i * Measure.tau / SLOPE_SAMPLES, sampleRadius)

        local ok, sampleHeight = pcall(land.getHeight, samplePos)
        if not ok then
            log.warning("terrain API failed", {
                api = "land.getHeight",
                pos = Logging.position(samplePos),
                reason = tostring(sampleHeight),
            })
        else
            samples = samples + 1
            local heightDiff = math.abs(sampleHeight - centerHeight)
            local slope = math.atan(heightDiff / sampleRadius)
            if slope > maxSlope then
                maxSlope = slope
            end
        end
    end

    if samples == 0 then
        return math.huge
    end

    return maxSlope
end

---Check if surface type is valid for ground units: LAND or ROAD.
---@param pos Vec2
---@return boolean
function Terrain:isValidSurfaceType(pos)
    local ok, surfaceType = pcall(land.getSurfaceType, { x = pos.x, y = pos.y })
    if not ok then
        log.warning("terrain API failed", {
            api = "land.getSurfaceType",
            pos = Logging.position(pos),
            reason = tostring(surfaceType),
        })
        return false
    end

    -- Accept LAND and ROAD, reject WATER, SHALLOW_WATER
    return surfaceType == land.SurfaceType.LAND or surfaceType == land.SurfaceType.ROAD
end

---Calculate terrain roughness as the standard deviation of heights on a grid
---(see ROUGHNESS_GRID_STEPS).
---@param center Vec2
---@param checkRadius? number Meters (default `config.sampleRadius`)
---@return number roughness Meters; math.huge if sampling failed
function Terrain:calculateTerrainRoughness(center, checkRadius)
    -- Samples a square grid of (2 * ROUGHNESS_GRID_STEPS + 1)² heights,
    -- ROUGHNESS_GRID_STEPS steps out from the center to the check radius
    local ROUGHNESS_GRID_STEPS = 2
    -- Fewer successful height samples than this means roughness is unknown
    local MIN_ROUGHNESS_SAMPLES = 5

    checkRadius = checkRadius or self.config.sampleRadius
    local step = checkRadius / ROUGHNESS_GRID_STEPS

    local heights = {}
    local sum = 0

    for dx = -ROUGHNESS_GRID_STEPS, ROUGHNESS_GRID_STEPS do
        for dy = -ROUGHNESS_GRID_STEPS, ROUGHNESS_GRID_STEPS do
            local samplePos = {
                x = center.x + dx * step,
                y = center.y + dy * step,
            }
            local ok, h = pcall(land.getHeight, samplePos)
            if not ok then
                log.warning("terrain API failed", {
                    api = "land.getHeight",
                    pos = Logging.position(samplePos),
                    reason = tostring(h),
                })
            else
                heights[#heights + 1] = h
                sum = sum + h
            end
        end
    end

    if #heights < MIN_ROUGHNESS_SAMPLES then
        return math.huge
    end

    -- Calculate standard deviation
    local mean = sum / #heights
    local variance = 0
    for _, h in ipairs(heights) do
        variance = variance + (h - mean) ^ 2
    end
    variance = variance / #heights

    return math.sqrt(variance)
end

---Calculate the distance from `pos` to the nearest road.
---@param pos Vec2
---@return number distance Meters; math.huge if there is no road
function Terrain:getDistanceToNearestRoad(pos)
    local roadPos = self:snapToRoad(pos)
    if not roadPos then
        return math.huge
    end
    return Spatial:getDistance2D(pos, roadPos)
end

---Check land cover, surface type, slope, roughness, road distance, and scenery
---at a group center.
---@param center Vec2
---@param options? TerrainOptions
---@return boolean valid
---@return string? reason Check that rejected the position: `landCover`, `surfaceType`, `slope`, `roughness`, `roadDistance`, or `scenery`
---@return number? measured For `slope` (degrees), `roughness` (meters standard deviation), and `roadDistance` (meters), the value that failed the check
function Terrain:isValidTerrainForUnits(center, options)
    options = options or {}
    local maxSlope = options.maxSlope or self.config.defaultMaxSlope
    local maxRoughness = options.maxRoughness or self.config.defaultMaxRoughness
    local maxRoadDistance = options.maxRoadDistance -- nil means no road requirement
    local ignoreScenery = options.ignoreScenery -- true for units placed on a road

    -- Check land cover first; it is a table lookup and rejects about half the map
    if self:isBlockedLandCover(center) then
        return false, "landCover"
    end

    if not self:isValidSurfaceType(center) then
        return false, "surfaceType"
    end

    local slope = self:calculateMaxSlope(center)
    if slope > maxSlope then
        return false, "slope", math.deg(slope)
    end

    local roughness = self:calculateTerrainRoughness(center)
    if roughness > maxRoughness then
        return false, "roughness", roughness
    end

    if maxRoadDistance then
        local roadDist = self:getDistanceToNearestRoad(center)
        if roadDist > maxRoadDistance then
            return false, "roadDistance", roadDist
        end
    end

    -- Check buildings last; it searches the world
    if not ignoreScenery and self:hasSceneryNearby(center) then
        return false, "scenery"
    end

    return true, nil
end

---Check a single unit's position for forest, water, and off-mesh ground.
---Slope, roughness, and scenery are checked once at the group center.
---@param pos Vec2
---@return boolean
function Terrain:isValidUnitPosition(pos)
    return not self:isBlockedLandCover(pos) and self:isValidSurfaceType(pos)
end

---Check every unit with `Terrain:isValidUnitPosition`.
---@param units Vec2[]
---@return boolean
function Terrain:areValidUnitPositions(units)
    for _, unit in ipairs(units) do
        if not self:isValidUnitPosition(unit) then
            return false
        end
    end
    return true
end

---Check the land cover mask on a circle of LAND_COVER_CLEARANCE_SAMPLES points
---around every position. A unit on open ground next to a forest cell fails.
---@param positions Vec2[]
---@param clearance number Meters
---@return boolean
function Terrain:areClearOfLandCover(positions, clearance)
    local LAND_COVER_CLEARANCE_SAMPLES = 8
    for _, pos in ipairs(positions) do
        for i = 1, LAND_COVER_CLEARANCE_SAMPLES do
            local samplePos = Spatial:pointAt(pos, i * Measure.tau / LAND_COVER_CLEARANCE_SAMPLES, clearance)
            if self:isBlockedLandCover(samplePos) then
                return false
            end
        end
    end
    return true
end

---Check the ground under every unit is no steeper than maxSlope within
---`config.unitSampleRadius`. The group center check samples 50 m out, so it
---misses a local slope under one object.
---@param units Vec2[]
---@param maxSlope number Radians
---@return boolean
function Terrain:areOnFlatGround(units, maxSlope)
    for _, unit in ipairs(units) do
        if self:calculateMaxSlope(unit, self.config.unitSampleRadius) > maxSlope then
            return false
        end
    end
    return true
end

---Check every position is at least minDistance from the nearest road.
---@param positions Vec2[]
---@param minDistance number Meters
---@return boolean
function Terrain:areClearOfRoads(positions, minDistance)
    for _, pos in ipairs(positions) do
        if self:getDistanceToNearestRoad(pos) < minDistance then
            return false
        end
    end
    return true
end

---Snap a position to the nearest road.
---@param pos Vec2
---@return Vec2? roadPos nil if there is no road
function Terrain:snapToRoad(pos)
    local ok, roadX, roadY = pcall(land.getClosestPointOnRoads, "roads", pos.x, pos.y)
    if not ok then
        log.warning("terrain API failed", {
            api = "land.getClosestPointOnRoads",
            pos = Logging.position(pos),
            reason = tostring(roadX),
        })
        return nil
    end
    if not roadX then
        return nil
    end
    return { x = roadX, y = roadY }
end

---Find a valid point on a road within radius and lay out a group there with
---buildUnits. Road points skip the scenery check: roads are clear of buildings,
---and bridges over rivers are rejected by the land cover mask.
---@generic T: Vec2
---@param center Vec2
---@param radius number Meters
---@param buildUnits fun(roadPos: Vec2): T[]
---@param maxAttempts? integer Default `config.maxSearchAttempts`
---@return Vec2? roadPos nil if no road point fits every unit
---@return T[]? units
function Terrain:findRoadLayout(center, radius, buildUnits, maxAttempts)
    maxAttempts = maxAttempts or self.config.maxSearchAttempts
    local options = { ignoreScenery = true }
    local rejections = {}

    ---Try snapping `testPos` to a road and laying out units there.
    ---@param testPos Vec2
    ---@return Vec2? roadPos
    ---@return Vec2[]? units
    ---@return string? reason
    ---@return number? measured
    local function tryRoadAttempt(testPos)
        local roadPos = self:snapToRoad(testPos)
        if not roadPos then
            return nil, nil, "noRoad"
        end
        local valid, reason, measured = self:isValidTerrainForUnits(roadPos, options)
        if not valid then
            return nil, nil, reason, measured
        end
        local units = buildUnits(roadPos)
        if not units or #units == 0 then
            return nil, nil, "noLayout"
        end
        if not self:areValidUnitPositions(units) then
            return nil, nil, "unitPositions"
        end
        return roadPos, units
    end

    for attempt = 0, maxAttempts do
        local testPos = attempt == 0 and center or Spatial:randomPointInRadius(center, radius)
        local roadPos, units, reason, measured = tryRoadAttempt(testPos)
        if roadPos and units then
            return roadPos, units
        end
        countRejection(rejections, reason, measured)
    end

    log.debug("road search failed", {
        center = Logging.position(center),
        radius = math.floor(radius),
        attempts = maxAttempts + 1,
        limits = searchLimits(options),
        rejections = rejections,
    })
    return nil
end

---Get the unit vector along the road at a road point.
---@param roadPos Vec2
---@return Vec2? direction nil if the road is too short
function Terrain:getRoadDirection(roadPos)
    local probe = self.config.roadProbeDistance
    local best, bestLength = nil, 0

    local directions = self.config.roadProbeDirections
    local startAngle = math.random() * Measure.tau
    for i = 1, directions do
        local angle = startAngle + i * Measure.tau / directions
        local snapped = self:snapToRoad(Spatial:pointAt(roadPos, angle, probe))
        if snapped then
            local dx, dy = snapped.x - roadPos.x, snapped.y - roadPos.y
            local length = math.sqrt(dx * dx + dy * dy)
            if length > bestLength then
                best, bestLength = { x = dx / length, y = dy / length }, length
            end
        end
    end

    -- A probe that snaps back near the start crossed the road instead of following it
    if bestLength < probe / 2 then
        return nil
    end
    return best
end

---Get positions and headings for a column of vehicles following a road from a
---road point. Each step snaps to the road, so the column follows curves.
---@param start Vec2 Road point
---@param count integer
---@param spacing number Meters
---@return RoadColumnPosition[] column Fewer than count positions if the road ends
function Terrain:getRoadColumn(start, count, spacing)
    local direction = self:getRoadDirection(start)
    if not direction then
        return {}
    end

    local column = {}
    local current = start
    for i = 1, count do
        column[i] = { x = current.x, y = current.y, heading = math.atan2(direction.y, direction.x) }
        if i == count then
            break
        end

        local nextPos = self:snapToRoad({
            x = current.x + direction.x * spacing,
            y = current.y + direction.y * spacing,
        })
        if not nextPos then
            break
        end
        local dx, dy = nextPos.x - current.x, nextPos.y - current.y
        local length = math.sqrt(dx * dx + dy * dy)
        if length < spacing / 2 then
            break -- Road ended or turned back
        end
        direction = { x = dx / length, y = dy / length }
        current = nextPos
    end
    return column
end

---Search center, then random points within radius, for a position that
---passes `Terrain:isValidTerrainForUnits` and accept.
---@generic T
---@param center Vec2
---@param radius number Meters
---@param options TerrainOptions
---@param maxAttempts integer
---@param accept fun(pos: Vec2): T?, string? Returns a value to keep, or nil and the reason to reject the position
---@return Vec2? pos
---@return T? accepted
local function searchPositions(center, radius, options, maxAttempts, accept)
    local rejections = {}
    for attempt = 0, maxAttempts do
        local testPos = attempt == 0 and center or Spatial:randomPointInRadius(center, radius)
        local valid, reason, measured = Terrain:isValidTerrainForUnits(testPos, options)
        if valid then
            local accepted
            accepted, reason = accept(testPos)
            if accepted then
                return testPos, accepted
            end
        end
        countRejection(rejections, reason, measured)
    end

    log.debug("terrain search failed", {
        center = Logging.position(center),
        radius = math.floor(radius),
        attempts = maxAttempts + 1,
        limits = searchLimits(options),
        rejections = rejections,
    })
    return nil
end

---Find a valid position within radius.
---@param center Vec2
---@param radius number Meters
---@param options? TerrainOptions
---@param maxAttempts? integer Default `config.maxSearchAttempts`
---@return Vec2? pos nil if none found
function Terrain:findValidPosition(center, radius, options, maxAttempts)
    local pos = searchPositions(center, radius, options or {}, maxAttempts or self.config.maxSearchAttempts, function()
        return true
    end)
    return pos
end

---Find a valid position within radius and lay out a group there with
---buildUnits. The group center gets the full `Terrain:isValidTerrainForUnits`
---check and every unit gets `Terrain:isValidUnitPosition`, so spread-out groups
---such as SAM sites do not put units in forest or water.
---
---With `options.maxRoadDistance`, the search starts from the road point nearest
---center and covers only maxRoadDistance around it. A random center is
---usually kilometers from a road, so searching around it rarely finds a
---position close enough. Returns nil if the nearest road is more than
---`config.maxRoadSnapDistance` from center.
---
---With `options.minRoadDistance`, every unit must also be at least that far
---from a road, so a group near a road is not parked on it.
---
---With `options.maxUnitSlope`, the ground under every unit must be no steeper
---than that angle in radians (`Terrain:areOnFlatGround`). Statics do not tilt with
---the ground, so on a slope they float on one side and sink on the other.
---
---With `options.landCoverClearance`, the land cover mask must also be clear
---that far around every unit (`Terrain:areClearOfLandCover`). Artillery uses
---this so trees at a forest edge do not block the guns' fire.
---
---buildUnits returns nil when it cannot lay out the group around pos, and the
---search tries the next position.
---@generic T: Vec2
---@param center Vec2
---@param radius number Meters
---@param buildUnits fun(pos: Vec2): T[]?
---@param options? TerrainOptions
---@param maxAttempts? integer Default `config.maxSearchAttempts`
---@return Vec2? pos nil if no position fits
---@return T[]? units
function Terrain:findValidLayout(center, radius, buildUnits, options, maxAttempts)
    options = options or {}
    if options.maxRoadDistance then
        local roadPos = self:snapToRoad(center)
        if not roadPos then
            log.debug("road snap failed", { reason = "noRoad", center = Logging.position(center) })
            return nil
        end
        local roadDistance = Spatial:getDistance2D(center, roadPos)
        local roadIsReachable = roadDistance <= self.config.maxRoadSnapDistance
        if not roadIsReachable then
            log.debug("road snap failed", {
                reason = "roadTooFar",
                center = Logging.position(center),
                roadDistance = math.floor(roadDistance),
                maxRoadSnapDistance = self.config.maxRoadSnapDistance,
            })
            return nil
        end
        center = roadPos
        radius = math.min(radius, options.maxRoadDistance)
    end
    return searchPositions(center, radius, options, maxAttempts or self.config.maxSearchAttempts, function(pos)
        local units = buildUnits(pos)
        if not units then
            return nil, "noLayout"
        end
        if not self:areValidUnitPositions(units) then
            return nil, "unitPositions"
        end
        if options.minRoadDistance and not self:areClearOfRoads(units, options.minRoadDistance) then
            return nil, "unitsOnRoad"
        end
        if options.maxUnitSlope and not self:areOnFlatGround(units, options.maxUnitSlope) then
            return nil, "unitSlope"
        end
        if options.landCoverClearance and not self:areClearOfLandCover(units, options.landCoverClearance) then
            return nil, "unitLandCoverClearance"
        end
        return units
    end)
end

if TerrainData then
    log.info("land cover loaded", {
        theatre = TerrainData.theatre,
        rows = #TerrainData.rows,
    })
else
    log.warning("land cover missing")
end

log.info("script loaded")
