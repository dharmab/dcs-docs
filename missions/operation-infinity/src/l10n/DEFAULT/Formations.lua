-- Ground unit formations
--
-- Arranges ground groups in line, wedge, echelon left, or echelon right
-- formation, with random variation in unit spacing. Unit counts per type vary,
-- so groups of the same type differ in composition.

-- Guard against multiple script loads
if _G.Formations then
    Logging:create("Formations").info("script already loaded")
    return
end

---Formation generators and unit positioning logic.
Formations = {}

---A count of units of one type in a template.
---@class TemplateEntry
---@field type string DCS unit type
---@field count integer

---A ground unit placed on the map, before it is spawned.
---@class PlacedUnit: VirtualUnit
---@field heading number Radians clockwise from north
---@field skill string

---@enum FormationType
Formations.FormationType = {
    LINE = "LINE",
    WEDGE = "WEDGE",
    ECHELON_LEFT = "ECHELON_LEFT",
    ECHELON_RIGHT = "ECHELON_RIGHT",
}

---Unit randomization settings. `Formations:randomizeTemplate` accepts overrides.
Formations.config = {
    countVariance = 0.3, -- +/-30% unit count variation
    missingUnitChance = 0.1, -- 10% chance each unit is "missing"
    substitutionChance = 0.3, -- 30% chance for unit type substitution
}

local DEFAULT_SPACING_METERS = 30

local log = Logging:create("Formations")

---Get relative positions for a formation, in the platoon's frame:
---x is forward along the facing, y is to the right. `Formations:rotatePosition`
---maps this frame onto the map (x north, y east, heading clockwise from north).
---Unknown formation types are laid out as LINE.
---@param unitCount integer
---@param formationType FormationType|string
---@param spacing? number Meters between units (default DEFAULT_SPACING_METERS)
---@param widthMultiplier? number Multiplier for formation width (default 1.0)
---@return Vec2[]
function Formations:getFormationPositions(unitCount, formationType, spacing, widthMultiplier)
    -- Echelon units step back this fraction of the spacing for each step sideways
    local ECHELON_DEPTH_FACTOR = 0.7

    spacing = spacing or DEFAULT_SPACING_METERS
    widthMultiplier = widthMultiplier or 1.0
    local positions = {}

    if unitCount <= 0 then
        return positions
    end

    if formationType == self.FormationType.LINE then
        -- Units spread perpendicular to facing direction
        local startOffset = -((unitCount - 1) * spacing) / 2
        for i = 1, unitCount do
            positions[#positions + 1] = {
                x = 0,
                y = startOffset + (i - 1) * spacing,
            }
        end
    elseif formationType == self.FormationType.WEDGE then
        -- Arrow/vee shape with lead unit at front
        positions[#positions + 1] = { x = 0, y = 0 } -- Lead unit
        for i = 2, unitCount do
            local row = math.ceil((i - 1) / 2)
            local side = ((i - 1) % 2 == 0) and 1 or -1
            positions[#positions + 1] = {
                x = -row * spacing,
                y = side * row * spacing * widthMultiplier,
            }
        end
    elseif formationType == self.FormationType.ECHELON_LEFT then
        -- Each unit behind and to the left of the one before
        for i = 1, unitCount do
            positions[#positions + 1] = {
                x = -(i - 1) * spacing * ECHELON_DEPTH_FACTOR,
                y = -(i - 1) * spacing * widthMultiplier,
            }
        end
    elseif formationType == self.FormationType.ECHELON_RIGHT then
        -- Each unit behind and to the right of the one before
        for i = 1, unitCount do
            positions[#positions + 1] = {
                x = -(i - 1) * spacing * ECHELON_DEPTH_FACTOR,
                y = (i - 1) * spacing * widthMultiplier,
            }
        end
    else
        log.warning("unknown formation type", {
            formationType = tostring(formationType),
            fallback = self.FormationType.LINE,
        })
        return self:getFormationPositions(unitCount, self.FormationType.LINE, spacing, widthMultiplier)
    end

    return positions
end

---Rotate a relative position by heading.
---@param relPos Vec2
---@param heading number Radians
---@return Vec2
function Formations:rotatePosition(relPos, heading)
    local cosHeading = math.cos(heading)
    local sinHeading = math.sin(heading)
    return {
        x = relPos.x * cosHeading - relPos.y * sinHeading,
        y = relPos.x * sinHeading + relPos.y * cosHeading,
    }
end

---Pick a random ground formation type.
---@return FormationType
function Formations:getRandomFormationType()
    local types = {
        self.FormationType.LINE,
        self.FormationType.WEDGE,
        self.FormationType.ECHELON_LEFT,
        self.FormationType.ECHELON_RIGHT,
    }
    return types[math.random(#types)]
end

---Randomize a template by varying counts and potentially removing units.
---At least one unit remains.
---
---`options.skipSubstitutions` keeps unit types unchanged, for homogenous
---compositions. `options.config` overrides `Formations.config`.
---@param template TemplateEntry[]
---@param options? { skipSubstitutions?: boolean, config?: { countVariance: number, missingUnitChance: number, substitutionChance: number } }
---@return TemplateEntry[]
function Formations:randomizeTemplate(template, options)
    options = options or {}
    local cfg = options.config or self.config
    local variance = cfg.countVariance
    local missingChance = cfg.missingUnitChance
    local result = {}

    for _, def in ipairs(template) do
        -- Chance each unit definition is "missing" (casualties/detachments)
        if math.random() >= missingChance then
            -- Vary count within +/-variance of base
            local baseCount = def.count
            local minCount = math.max(1, math.floor(baseCount * (1 - variance)))
            local maxCount = math.ceil(baseCount * (1 + variance))
            local newCount = math.random(minCount, maxCount)

            -- Apply unit type substitution (unless skipped for homogenous units like artillery)
            local unitType = def.type
            if not options.skipSubstitutions and UnitTemplates then
                unitType = UnitTemplates:getSubstitute(def.type, cfg.substitutionChance)
            end

            result[#result + 1] = {
                type = unitType,
                count = newCount,
            }
        end
    end

    -- Ensure at least one unit remains
    if #result == 0 and #template > 0 then
        local def = template[1]
        result[#result + 1] = {
            type = def.type,
            count = 1,
        }
    end

    return result
end

---Build platoon units from a template with formation and positioning.
---
---`options.formation` defaults to a random formation and `options.facing` to a
---random heading in radians. `options.spacing` is meters between units (default
---DEFAULT_SPACING_METERS). `options.widthMultiplier` scales formation width
---(default 1.0). Each unit is moved by a random jitter between
---`options.jitterMin` and `options.jitterMax` meters (default
---DEFAULT_JITTER_MIN_METERS and DEFAULT_JITTER_MAX_METERS).
---@param template TemplateEntry[]
---@param center Vec2
---@param options? { formation?: FormationType, facing?: number, spacing?: number, widthMultiplier?: number, jitterMin?: number, jitterMax?: number }
---@return PlacedUnit[]
function Formations:buildPlatoonUnits(template, center, options)
    -- Random offset of each unit from its formation slot (min/max meters),
    -- large enough to see from aircraft altitude
    local DEFAULT_JITTER_MIN_METERS = 10
    local DEFAULT_JITTER_MAX_METERS = 15
    -- Max deviation of each unit's heading from the platoon's facing
    local UNIT_HEADING_VARIANCE_RADIANS = math.rad(10)

    options = options or {}
    local formation = options.formation or self:getRandomFormationType()
    local facing = options.facing or (math.random() * Measure.tau)
    local spacing = options.spacing or DEFAULT_SPACING_METERS
    local widthMultiplier = options.widthMultiplier or 1.0
    local jitterMin = options.jitterMin or DEFAULT_JITTER_MIN_METERS
    local jitterMax = options.jitterMax or DEFAULT_JITTER_MAX_METERS

    -- Count total units
    local totalUnits = 0
    for _, def in ipairs(template) do
        totalUnits = totalUnits + def.count
    end

    -- Get formation positions
    local formationPositions = self:getFormationPositions(totalUnits, formation, spacing, widthMultiplier)

    local units = {}
    local unitIndex = 1

    for _, def in ipairs(template) do
        for _ = 1, def.count do
            local formPos = formationPositions[unitIndex] or { x = 0, y = 0 }
            local slot = Spatial:offsetPoint(center, facing, formPos.x, formPos.y)
            local pos = Spatial:randomPointInRing(slot, jitterMin, jitterMax)

            units[#units + 1] = {
                type = def.type,
                x = pos.x,
                y = pos.y,
                heading = facing + Spatial:randomSigned(UNIT_HEADING_VARIANCE_RADIANS),
                -- Ground AI below "High" is ineffective; lower skills miss
                -- consistently and fail to engage targets at realistic ranges
                skill = "High",
            }
            unitIndex = unitIndex + 1
        end
    end

    return units
end

---Find the nearest unserved unit after `fromIndex` in `units[1..unitCount]`.
---@param units PlacedUnit[]
---@param served table<integer, boolean>
---@param fromIndex integer
---@param unitCount integer
---@return PlacedUnit? partner
local function findNearestUnserved(units, served, fromIndex, unitCount)
    local unit = units[fromIndex]
    local partner, partnerDistance
    for j = fromIndex + 1, unitCount do
        if not served[j] then
            local distance = Spatial:getDistance2D(unit, units[j])
            if not partnerDistance or distance < partnerDistance then
                partner, partnerDistance = units[j], distance
            end
        end
    end
    return partner
end

---Append trucks of `options.truckType` to `units` until every unit is within
---`options.maxDistance` of one. Each truck is placed `options.rearOffset`
---meters behind (against `options.facing`) the first unit not yet in reach, or
---behind the midpoint of that unit and its nearest unserved neighbor when both
---stay in reach.
---@param units PlacedUnit[] Modified in place
---@param options { truckType: string, facing: number, maxDistance: number, rearOffset: number }
---@return integer trucks Number of trucks added
function Formations:addAmmoTrucks(units, options)
    local truckType = options.truckType
    local facing = options.facing
    local maxDistance = options.maxDistance
    local rearOffset = options.rearOffset
    local unitCount = #units
    local served = {}
    local trucks = 0

    for i = 1, unitCount do
        if not served[i] then
            local unit = units[i]
            local truckPos = Spatial:pointAt(unit, facing, -rearOffset)

            local partner = findNearestUnserved(units, served, i, unitCount)
            if partner then
                local midpoint = Spatial:centroid({ unit, partner })
                local shared = Spatial:pointAt(midpoint, facing, -rearOffset)
                local reachesUnit = Spatial:getDistance2D(shared, unit) <= maxDistance
                local reachesPartner = Spatial:getDistance2D(shared, partner) <= maxDistance
                if reachesUnit and reachesPartner then
                    truckPos = shared
                end
            end

            local truck = {
                type = truckType,
                x = truckPos.x,
                y = truckPos.y,
                heading = facing,
                skill = "High",
            }
            units[#units + 1] = truck
            trucks = trucks + 1
            for j = i, unitCount do
                if Spatial:getDistance2D(truck, units[j]) <= maxDistance then
                    served[j] = true
                end
            end
        end
    end

    return trucks
end

log.info("script loaded")
