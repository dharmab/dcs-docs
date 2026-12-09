-- Guard against multiple script loads
if _G.FormationsLoaded then
    env.info("[Formations] Script already loaded, skipping")
    return
end
_G.FormationsLoaded = true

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

local log = Logging:create("Formations")

---Get relative positions for a formation, in the platoon's frame:
---x is forward along the facing, y is to the right. `Formations:rotatePosition`
---maps this frame onto the map (x north, y east, heading clockwise from north).
---Unknown formation types are laid out as LINE.
---@param unitCount integer
---@param formationType FormationType|string
---@param spacing? number Meters between units (default 30)
---@param widthMultiplier? number Multiplier for formation width (default 1.0)
---@return Vec2[]
function Formations:getFormationPositions(unitCount, formationType, spacing, widthMultiplier)
    spacing = spacing or 30
    widthMultiplier = widthMultiplier or 1.0
    local positions = {}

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
                x = -(i - 1) * spacing * 0.7,
                y = -(i - 1) * spacing * widthMultiplier,
            }
        end
    elseif formationType == self.FormationType.ECHELON_RIGHT then
        -- Each unit behind and to the right of the one before
        for i = 1, unitCount do
            positions[#positions + 1] = {
                x = -(i - 1) * spacing * 0.7,
                y = (i - 1) * spacing * widthMultiplier,
            }
        end
    else
        -- Default to line if unknown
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

---Get a random formation type based on position within a sector.
---Center positions use LINE or WEDGE, side positions use WEDGE or ECHELON.
---@param numPairs integer Number of platoon pairs in the sector
---@param pairIndex integer Index of this pair, from 1
---@return FormationType
function Formations:getFormationTypeByPosition(numPairs, pairIndex)
    local isCenter = false

    if numPairs == 1 then
        -- Single pair is always center
        isCenter = true
    elseif numPairs == 2 then
        -- First pair is center, second is side
        isCenter = (pairIndex == 1)
    else
        -- For 3+ pairs, middle index is center
        local middleIndex = math.ceil(numPairs / 2)
        isCenter = (pairIndex == middleIndex)
    end

    if isCenter then
        -- Center formations: LINE (horizontal) or WEDGE (vee)
        local centerTypes = {
            self.FormationType.LINE,
            self.FormationType.WEDGE,
        }
        return centerTypes[math.random(#centerTypes)]
    else
        -- Side formations: WEDGE (vee) or ECHELON
        local sideTypes = {
            self.FormationType.WEDGE,
            self.FormationType.ECHELON_LEFT,
            self.FormationType.ECHELON_RIGHT,
        }
        return sideTypes[math.random(#sideTypes)]
    end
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
        if math.random() > missingChance then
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
---random heading in radians. `options.spacing` is meters between units (default 30).
---`options.widthMultiplier` scales formation width (default 1.0). Each unit is moved
---by a random jitter between `options.jitterMin` and `options.jitterMax` meters
---(default 10 and 15).
---@param template TemplateEntry[]
---@param center Vec2
---@param options? { formation?: FormationType, facing?: number, spacing?: number, widthMultiplier?: number, jitterMin?: number, jitterMax?: number }
---@return PlacedUnit[]
function Formations:buildPlatoonUnits(template, center, options)
    options = options or {}
    local formation = options.formation or self:getRandomFormationType()
    local facing = options.facing or (math.random() * Measure.tau)
    local spacing = options.spacing or 30
    local widthMultiplier = options.widthMultiplier or 1.0
    local jitterMin = options.jitterMin or 10
    local jitterMax = options.jitterMax or 15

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
        for c = 1, def.count do
            local formPos = formationPositions[unitIndex] or { x = 0, y = 0 }

            -- Rotate position to face the correct direction
            local rotatedPos = self:rotatePosition(formPos, facing)

            -- Add random jitter (10-15m, visible from aircraft altitude)
            local jitterAmount = jitterMin + math.random() * (jitterMax - jitterMin)
            local jitterAngle = math.random() * Measure.tau
            local jitterX = jitterAmount * math.cos(jitterAngle)
            local jitterY = jitterAmount * math.sin(jitterAngle)

            -- Add heading variance (+/-10 degrees from facing)
            local headingVariance = (math.random() - 0.5) * math.rad(20)
            local unitHeading = facing + headingVariance

            units[#units + 1] = {
                type = def.type,
                x = center.x + rotatedPos.x + jitterX,
                y = center.y + rotatedPos.y + jitterY,
                heading = unitHeading,
                -- Ground AI below "High" is ineffective; lower skills miss
                -- consistently and fail to engage targets at realistic ranges
                skill = "High",
            }
            unitIndex = unitIndex + 1
        end
    end

    return units
end

---Append trucks of truckType to units until every unit is within maxDistance
---of one. Each truck is placed rearOffset meters behind (against facing) the first
---unit not yet in reach, or behind the midpoint of that unit and its nearest
---unserved neighbor when both stay in reach.
---@param units PlacedUnit[] Modified in place
---@param truckType string
---@param facing number Radians
---@param maxDistance number Meters
---@param rearOffset number Meters
---@return integer trucks Number of trucks added
function Formations:addAmmoTrucks(units, truckType, facing, maxDistance, rearOffset)
    local behindX = -math.cos(facing) * rearOffset
    local behindY = -math.sin(facing) * rearOffset
    local unitCount = #units
    local served = {}
    local trucks = 0

    for i = 1, unitCount do
        if not served[i] then
            local unit = units[i]
            local truck = {
                type = truckType,
                x = unit.x + behindX,
                y = unit.y + behindY,
                heading = facing,
                skill = "High",
            }

            local partner, partnerDistance
            for j = i + 1, unitCount do
                if not served[j] then
                    local distance = Spatial:getDistance2D(unit, units[j])
                    if not partnerDistance or distance < partnerDistance then
                        partner, partnerDistance = units[j], distance
                    end
                end
            end
            if partner then
                local shared = {
                    x = (unit.x + partner.x) / 2 + behindX,
                    y = (unit.y + partner.y) / 2 + behindY,
                }
                local reachesBoth = Spatial:getDistance2D(shared, unit) <= maxDistance
                    and Spatial:getDistance2D(shared, partner) <= maxDistance
                if reachesBoth then
                    truck.x, truck.y = shared.x, shared.y
                end
            end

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

env.info("[Formations] Loaded successfully")
