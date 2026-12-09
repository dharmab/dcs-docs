-- Guard against multiple script loads
if _G.BattlefieldGenerationLoaded then
    env.info("[BattlefieldGeneration] Script already loaded, skipping")
    return
end
_G.BattlefieldGenerationLoaded = true

---All spawning logic for ground units. Functions follow the order of the
---generation sequence in OperationInfinity.lua: frontline, behind-lines
---targets, approach route targets, SAM sites, EWRs, and airbase SHORAD. Each
---step starts with its batched entry point. Frontline fire control, which runs
---after generation, is last.
BattlefieldGeneration = {}

-- Constants used by more than one function. Constants used by one function
-- are declared in it.

local CONVOY_ROAD_SEARCH_RADIUS_METERS = 200
local PATROL_SEARCH_RADIUS_METERS = 150
local PATROL_SPACING_METERS = 25

-- ED recommends placing land-based EWRs on ground with a slope of no more
-- than 1 degree (DCS newsletter, 4 December 2026)
local EWR_MAX_SLOPE_DEGREES = 1
-- EWRs are 10-40 km from a target aerodrome
local EWR_MIN_DISTANCE_METERS = 10000
local EWR_MAX_DISTANCE_METERS = 40000

local log = Logging:create("BattlefieldGeneration")

---Get the distance from pos to the nearest target already placed by
---placeWithRetries.
---@param pos Vec2
---@return number distance Meters; math.huge if there is none
local function distanceToNearestPlacedTarget(pos)
    local nearest = math.huge
    for _, other in ipairs(OperationInfinity.state.battlefield.placedTargets) do
        nearest = math.min(nearest, Spatial:getDistance2D(pos, other))
    end
    return nearest
end

---Call place(anchor) with a new anchor from pickAnchor() until place returns
---a position at least MIN_TARGET_SEPARATION_METERS from every earlier target.
---In a cramped region where no try gets that far, falls back to the position
---farthest from its nearest target. Records the position as a placed target.
---@generic T
---@param pickAnchor fun(): Vec2
---@param place fun(anchor: Vec2): Vec2?, T[]?
---@param isApproachRoute? boolean True for approach route targets
---@return Vec2? pos nil if no try found a position
---@return T[]? units
local function placeWithRetries(pickAnchor, place, isApproachRoute)
    -- Anchor points tried per target group. The layout search only covers a
    -- few hundred meters around each anchor, and anchors near the coast or in
    -- forest often have no valid ground in that radius.
    local PLACEMENT_ATTEMPTS = 8
    -- Closest two targets should be to each other. Cramped regions such as
    -- Gudauta may fall back to closer spacing.
    local MIN_TARGET_SEPARATION_METERS = 1000

    local fallbackPos, fallbackUnits
    local fallbackDistance = -1
    for _ = 1, PLACEMENT_ATTEMPTS do
        local pos, units = place(pickAnchor())
        if pos then
            local distance = distanceToNearestPlacedTarget(pos)
            if distance >= MIN_TARGET_SEPARATION_METERS then
                fallbackPos, fallbackUnits, fallbackDistance = pos, units, distance
                break
            end
            if distance > fallbackDistance then
                fallbackPos, fallbackUnits, fallbackDistance = pos, units, distance
            end
        end
    end
    if not fallbackPos then
        return nil
    end
    if fallbackDistance < MIN_TARGET_SEPARATION_METERS then
        log(
            "Crowded placement at ("
            .. math.floor(fallbackPos.x)
            .. ", "
            .. math.floor(fallbackPos.y)
            .. "): "
            .. math.floor(fallbackDistance)
            .. " m from the nearest target"
        )
    end
    local placed = OperationInfinity.state.battlefield.placedTargets
    placed[#placed + 1] = { x = fallbackPos.x, y = fallbackPos.y, isApproachRoute = isApproachRoute == true }
    return fallbackPos, fallbackUnits
end

---@param aerodromes Vec2[]
---@param minDist number Meters
---@param maxDist number Meters
---@return Vec2 pos Random point minDist-maxDist from a random aerodrome in the list
local function randomPointNearRandomAerodrome(aerodromes, minDist, maxDist)
    local aerodrome = aerodromes[math.random(#aerodromes)]
    return Spatial:randomPointInRing(aerodrome, minDist, maxDist)
end

---Build a logistics convoy as a column following the road from a road point.
---@param roadPos Vec2
---@return PlacedUnit[] units Empty if the road direction cannot be found; fewer units than the template if the road ends
local function buildRoadConvoyUnits(roadPos)
    local CONVOY_SPACING_METERS = 20

    local template = Formations:randomizeTemplate(UnitTemplates.LogisticsConvoy)
    local unitCount = 0
    for _, def in ipairs(template) do
        unitCount = unitCount + def.count
    end

    local column = Terrain:getRoadColumn(roadPos, unitCount, CONVOY_SPACING_METERS)
    local units = {}
    for _, def in ipairs(template) do
        for _ = 1, def.count do
            local slot = column[#units + 1]
            if not slot then
                return units
            end
            units[#units + 1] = {
                type = def.type,
                x = slot.x,
                y = slot.y,
                heading = slot.heading,
                skill = "High",
            }
        end
    end
    return units
end

---Generation step 1: the frontline. Skipped in regions with the noFrontline
---spawn constraint.
---@param onComplete? fun()
function BattlefieldGeneration:generateFrontlineBatched(onComplete)
    -- Check if this region has noFrontline constraint (e.g., Tbilisi deep strike)
    local constraints = OperationInfinity.state.battlefield.spawnConstraints
    if constraints and constraints.noFrontline then
        log("Skipping frontline generation - noFrontline constraint active (deep strike zone)")
        if onComplete then
            onComplete()
        end
        return
    end

    -- Generate the coherent frontline (all platoons along a single line)
    self:generateFrontline()

    if onComplete then
        onComplete()
    end
end

---Roll the sine waves for the frontline's bend.
---@param frontlineConfig table `OperationInfinity.config.frontline`
---@return { amplitude: number, wavelength: number, phase: number }[] curve Meters, meters, and radians
local function randomFrontlineCurve(frontlineConfig)
    local curve = {}
    for i = 1, frontlineConfig.curveWaveCount do
        local amplitudeRange = frontlineConfig.curveAmplitudeMax - frontlineConfig.curveAmplitudeMin
        local wavelengthRange = frontlineConfig.curveWavelengthMax - frontlineConfig.curveWavelengthMin
        curve[i] = {
            amplitude = frontlineConfig.curveAmplitudeMin + math.random() * amplitudeRange,
            wavelength = frontlineConfig.curveWavelengthMin + math.random() * wavelengthRange,
            phase = math.random() * Measure.tau,
        }
    end
    return curve
end

---Get how far the frontline curve lies toward the enemy (along approachDir)
---from the frontline center.
---@param along number Meters on the frontline axis
---@return number depth Meters
function BattlefieldGeneration:frontlineDepthAt(along)
    local depth = 0
    for _, wave in ipairs(OperationInfinity.state.battlefield.frontline.curve) do
        depth = depth + wave.amplitude * math.sin(Measure.tau * along / wave.wavelength + wave.phase)
    end
    return depth
end

---Get the unit vector across the frontline curve toward the enemy.
---@param along number Meters on the frontline axis
---@return Vec2
function BattlefieldGeneration:frontlineNormalAt(along)
    local frontline = OperationInfinity.state.battlefield.frontline
    local slope = 0
    for _, wave in ipairs(frontline.curve) do
        local angularFrequency = Measure.tau / wave.wavelength
        slope = slope + wave.amplitude * angularFrequency * math.cos(angularFrequency * along + wave.phase)
    end
    -- The tangent is axis + slope * approachDir; the normal is the tangent
    -- rotated toward approachDir
    local normal = {
        x = frontline.approachDir.x - slope * frontline.axis.x,
        y = frontline.approachDir.y - slope * frontline.axis.y,
    }
    local length = math.sqrt(normal.x * normal.x + normal.y * normal.y)
    return { x = normal.x / length, y = normal.y / length }
end

---@param pos Vec2
---@return number distance Meters pos is behind the frontline curve on the Erusean side; negative is in front
function BattlefieldGeneration:distanceBehindFrontline(pos)
    local frontline = OperationInfinity.state.battlefield.frontline
    local dx = pos.x - frontline.center.x
    local dy = pos.y - frontline.center.y
    local along = dx * frontline.axis.x + dy * frontline.axis.y
    local depth = dx * frontline.approachDir.x + dy * frontline.approachDir.y
    return depth - self:frontlineDepthAt(along)
end

---Lay out a curved frontline across the approach from Krymsk to the target
---aerodromes, and generate platoons and SHORAD along it.
function BattlefieldGeneration:generateFrontline()
    local config = OperationInfinity.config
    local state = OperationInfinity.state

    -- Calculate target centroid (center of all target aerodromes)
    local aerodromes = state.battlefield.targetAerodromes
    local centroid = { x = 0, y = 0 }
    for _, aerodrome in ipairs(aerodromes) do
        centroid.x = centroid.x + aerodrome.x
        centroid.y = centroid.y + aerodrome.y
    end
    centroid.x = centroid.x / #aerodromes
    centroid.y = centroid.y / #aerodromes

    -- Calculate approach direction from Krymsk to target centroid
    local approachDir = Spatial:getDirection(OperationInfinity.state.homeAirbase, centroid)

    -- Frontline axis is perpendicular to approach direction (rotate 90 degrees)
    local frontlineAxis = { x = -approachDir.y, y = approachDir.x }

    -- Frontline center: positioned between player base and targets
    -- Use constraints if available, otherwise use battlefieldDistance
    local constraints = state.battlefield.spawnConstraints
    local frontlineDistance
    if constraints and constraints.minDistance and constraints.maxDistance then
        frontlineDistance = (constraints.minDistance + constraints.maxDistance) / 2
    else
        frontlineDistance = (config.battlefieldDistance.min + config.battlefieldDistance.max) / 2
    end

    -- Position frontline at specified distance from target centroid, toward player
    local frontlineCenter = {
        x = centroid.x - approachDir.x * frontlineDistance,
        y = centroid.y - approachDir.y * frontlineDistance,
    }

    -- Store frontline geometry in state
    local frontline = state.battlefield.frontline
    frontline.center = frontlineCenter
    frontline.axis = frontlineAxis
    frontline.approachDir = approachDir
    frontline.curve = randomFrontlineCurve(config.frontline)

    -- Determine number of platoons
    local numPlatoons = math.random(config.frontline.platoonCountMin, config.frontline.platoonCountMax)

    log("Generating frontline with " .. numPlatoons .. " platoons")
    log("Frontline center: (" .. math.floor(frontlineCenter.x) .. ", " .. math.floor(frontlineCenter.y) .. ")")

    -- Roll every gap first so the line can be centered on frontlineCenter
    local offsets = { 0 }
    for i = 2, numPlatoons do
        local spacing = math.random(config.frontline.platoonSpacingMin, config.frontline.platoonSpacingMax)
        offsets[i] = offsets[i - 1] + spacing
    end
    local halfLength = offsets[numPlatoons] / 2

    for i = 1, numPlatoons do
        local along = offsets[i] - halfLength
        local depth = self:frontlineDepthAt(along) + Spatial:randomSigned(config.frontline.wobbleMax)

        local initialPos = {
            x = frontlineCenter.x + frontlineAxis.x * along + approachDir.x * depth,
            y = frontlineCenter.y + frontlineAxis.y * along + approachDir.y * depth,
        }

        -- Engage across the curve's local normal, skewed by a random angle
        local normal = self:frontlineNormalAt(along)
        local skew = Spatial:randomSigned(config.frontline.engagementSkewMax)
        local engageAngle = math.atan2(normal.y, normal.x) + skew
        local engageDir = { x = math.cos(engageAngle), y = math.sin(engageAngle) }

        -- Search for valid flat terrain
        local validPos = Terrain:findValidPosition(initialPos, config.frontline.terrainSearchRadius)

        if validPos then
            self:generateFrontlinePlatoon(validPos, i, engageDir)
            -- Store ISAF position for FEBA visualization
            frontline.isafPositions[#frontline.isafPositions + 1] = {
                x = validPos.x,
                y = validPos.y,
                engageDir = engageDir,
            }
            log("Platoon " .. i .. " at (" .. math.floor(validPos.x) .. ", " .. math.floor(validPos.y) .. ")")
        else
            log(
                "Skipping platoon "
                .. i
                .. " - no valid terrain at ("
                .. math.floor(initialPos.x)
                .. ", "
                .. math.floor(initialPos.y)
                .. ")"
            )
        end
    end

    -- Generate SHORAD positions along the frontline (behind enemy lines)
    self:generateFrontlineSHORAD()
end

---Generate an immortal, invisible ISAF platoon that fires at a group of
---Erusea platoons across the frontline.
---@param position Vec2 Frontline position between the two sides
---@param index integer
---@param engageDir Vec2 Unit vector from the ISAF platoon toward the Erusea platoons
function BattlefieldGeneration:generateFrontlinePlatoon(position, index, engageDir)
    -- Search radius around each platoon position, and around each extra
    -- Erusea platoon spread out from the first
    local PLATOON_SEARCH_RADIUS_METERS = 100
    local ENEMY_SPREAD_SEARCH_RADIUS_METERS = 50
    -- Enemy platoons after the first are spread at this range of factors of
    -- frontline.enemySpreadRadius
    local ENEMY_SPREAD_MIN_FACTOR = 0.5
    local ENEMY_SPREAD_FACTOR_RANGE = 1.5
    local PLATOON_WIDTH_MULTIPLIER = 2.5
    local FIRE_OFFSET_RADIUS_METERS = 50
    local FIRE_EXPENDITURE_QUANTITY = 200
    -- Ammo trucks: meters behind the units they serve, and the farthest a
    -- served unit may be. Trucks rearm units within about 100 m
    -- (docs/recipes/ground-firefight.md); the gap leaves room for drift.
    local PLATOON_AMMO_TRUCK_REAR_OFFSET_METERS = 25
    local PLATOON_AMMO_TRUCK_REACH_METERS = 80

    local config = OperationInfinity.config
    local state = OperationInfinity.state

    -- Randomized engagement distance (300-1000m)
    local engageDist = math.random(config.frontline.engagementDistanceMin, config.frontline.engagementDistanceMax)

    -- ISAF position (friendly side, toward Krymsk)
    local isafPos = {
        x = position.x - engageDir.x * (engageDist / 2),
        y = position.y - engageDir.y * (engageDist / 2),
    }

    -- Erusea position (enemy side, toward targets)
    local eruseaPos = {
        x = position.x + engageDir.x * (engageDist / 2),
        y = position.y + engageDir.y * (engageDist / 2),
    }

    -- Find valid terrain for Erusea platoon
    local eruseaValidPos = Terrain:findValidPosition(eruseaPos, PLATOON_SEARCH_RADIUS_METERS)
    if not eruseaValidPos then
        log("Skipping Erusea platoon " .. index .. " - no valid terrain")
        return
    end

    -- Select formation
    local formation = Formations:getRandomFormationType()

    -- Find valid terrain for the ISAF platoon, facing the Erusea platoon
    local isafTemplate = Formations:randomizeTemplate(UnitTemplates.ISAFPlatoon)
    local isafValidPos, isafUnits = Terrain:findValidLayout(isafPos, PLATOON_SEARCH_RADIUS_METERS, function(candidate)
        local facing = math.atan2(eruseaValidPos.y - candidate.y, eruseaValidPos.x - candidate.x)
        local units = Formations:buildPlatoonUnits(isafTemplate, candidate, {
            formation = formation,
            facing = facing,
            widthMultiplier = PLATOON_WIDTH_MULTIPLIER,
        })
        Formations:addAmmoTrucks(
            units,
            UnitTemplates.ISAFAmmoTruck,
            facing,
            PLATOON_AMMO_TRUCK_REACH_METERS,
            PLATOON_AMMO_TRUCK_REAR_OFFSET_METERS
        )
        return units
    end)
    if not isafValidPos or not isafUnits then
        log("Skipping ISAF platoon " .. index .. " - no valid terrain")
        return
    end

    -- Direction from the ISAF platoon to the Erusea platoon, for fire offsets
    local fireDir = Spatial:getDirection(isafValidPos, eruseaValidPos)
    local dirX, dirY = fireDir.x, fireDir.y
    local fireOffset = config.frontline.fireOffset

    -- Build multiple Erusea platoons
    local numEruseaPlatoons = math.random(config.frontline.enemyPlatoonsMin, config.frontline.enemyPlatoonsMax)
    local diff = state.difficulty
    local spreadRadius = config.frontline.enemySpreadRadius
    local eruseaGroups = {}

    for e = 1, numEruseaPlatoons do
        -- The first platoon searches around the Erusea position, the rest
        -- spread out from it
        local eruseaSearchPos, eruseaSearchRadius = eruseaValidPos, PLATOON_SEARCH_RADIUS_METERS
        if e > 1 then
            local spreadAngle = math.random() * Measure.tau
            local spreadDistance = spreadRadius * (ENEMY_SPREAD_MIN_FACTOR + math.random() * ENEMY_SPREAD_FACTOR_RANGE)
            eruseaSearchPos = Spatial:pointAt(eruseaValidPos, spreadAngle, spreadDistance)
            eruseaSearchRadius = ENEMY_SPREAD_SEARCH_RADIUS_METERS
        end

        local baseEruseaTemplate = UnitTemplates.EruseaPlatoon[diff] or UnitTemplates.EruseaPlatoon.Normal
        local eruseaTemplate = Formations:randomizeTemplate(baseEruseaTemplate)
        local eruseaSpreadPos, eruseaUnits = Terrain:findValidLayout(
            eruseaSearchPos,
            eruseaSearchRadius,
            function(candidate)
                local facing = math.atan2(isafValidPos.y - candidate.y, isafValidPos.x - candidate.x)
                local units = Formations:buildPlatoonUnits(eruseaTemplate, candidate, {
                    formation = formation,
                    facing = facing,
                    widthMultiplier = PLATOON_WIDTH_MULTIPLIER,
                })
                -- Without resupply the platoon runs dry partway through its
                -- FireAtPoint task and stops shooting
                Formations:addAmmoTrucks(
                    units,
                    UnitTemplates.AmmoTruck,
                    facing,
                    PLATOON_AMMO_TRUCK_REACH_METERS,
                    PLATOON_AMMO_TRUCK_REAR_OFFSET_METERS
                )
                return units
            end
        )

        if eruseaSpreadPos and eruseaUnits then
            -- Invisible so the ISAF platoon cannot target it: WEAPON_HOLD does
            -- not stop ground units from engaging targets while a FireAtPoint
            -- task runs. Players still see and attack it, and its air defense
            -- still engages aircraft.
            eruseaGroups[#eruseaGroups + 1] = Virtualization:registerGroup({
                name = "Erusea-F" .. index .. "-" .. e,
                center = eruseaSpreadPos,
                units = eruseaUnits,
                countryId = country.id.CJTF_RED,
                category = Group.Category.GROUND,
            }, {
                immortal = false,
                invisible = true,
                fireAtPoint = {
                    x = isafValidPos.x - dirX * fireOffset,
                    y = isafValidPos.y - dirY * fireOffset,
                    radius = FIRE_OFFSET_RADIUS_METERS,
                    expendQty = FIRE_EXPENDITURE_QUANTITY,
                },
            })
        else
            log("Skipping Erusea platoon " .. index .. "-" .. e .. " - no valid terrain")
        end
    end

    -- ISAF group is scenery: immortal and invisible, firing past the Erusea
    -- platoons so players get the kills. With no Erusea platoons it is
    -- still placed for ambiance but holds fire.
    local fireAtPoint
    if #eruseaGroups > 0 then
        fireAtPoint = {
            x = eruseaValidPos.x + dirX * fireOffset,
            y = eruseaValidPos.y + dirY * fireOffset,
            radius = FIRE_OFFSET_RADIUS_METERS,
            expendQty = FIRE_EXPENDITURE_QUANTITY,
        }
    else
        log("ISAF platoon " .. index .. " has no Erusea platoons; it will not fire")
    end

    -- The Erusea platoons facing one ISAF platoon form one buildup on the
    -- F10 map; see OperationInfinity:addEnemyConcentration
    if #eruseaGroups > 0 then
        local concentrations = state.battlefield.frontline.enemyConcentrations
        concentrations[#concentrations + 1] = { groups = eruseaGroups }
    end

    local isafGroup = Virtualization:registerGroup({
        name = "ISAF-F" .. index,
        center = isafValidPos,
        units = isafUnits,
        countryId = country.id.CJTF_BLUE,
        category = Group.Category.GROUND,
    }, {
        immortal = true,
        invisible = true,
        holdFire = true,
        fireAtPoint = fireAtPoint,
    })
    -- updateFireTargets ceases fire once all of these are destroyed
    if isafGroup then
        isafGroup.fireTargets = eruseaGroups
    end
end

---Place invisible SHORAD groups behind the Erusea lines, near every second
---frontline platoon.
function BattlefieldGeneration:generateFrontlineSHORAD()
    -- Meters behind the Erusea lines (base plus or minus variance)
    local SHORAD_OFFSET_BASE_METERS = 1000
    local SHORAD_OFFSET_VARIANCE_METERS = 500
    local FRONTLINE_SHORAD_SEARCH_RADIUS_METERS = 200

    local config = OperationInfinity.config
    local state = OperationInfinity.state

    -- Generate SHORAD along the frontline, positioned behind enemy lines
    local diff = state.difficulty
    local shoradTemplate = UnitTemplates.SHORAD[diff]

    if not shoradTemplate or #shoradTemplate == 0 then
        return
    end

    local positions = state.battlefield.frontline.isafPositions

    -- Place SHORAD near every 2nd or 3rd platoon position
    local shoradIndex = 0
    for i = 1, #positions, 2 do
        shoradIndex = shoradIndex + 1
        local pos = positions[i]
        local engageDir = pos.engageDir

        -- Position SHORAD behind Erusean lines
        local offsetDist = SHORAD_OFFSET_BASE_METERS + Spatial:randomSigned(SHORAD_OFFSET_VARIANCE_METERS)
        local shoradPos = {
            x = pos.x + engageDir.x * offsetDist,
            y = pos.y + engageDir.y * offsetDist,
        }

        local template = Formations:randomizeTemplate(shoradTemplate)
        local formation = Formations:getRandomFormationType()
        local validPos, units = Terrain:findValidLayout(shoradPos, FRONTLINE_SHORAD_SEARCH_RADIUS_METERS,
            function(candidate)
                return Formations:buildPlatoonUnits(template, candidate, {
                    formation = formation,
                    facing = math.atan2(-engageDir.y, -engageDir.x),
                })
            end)
        if validPos and units then
            -- Invisible so ISAF platoons in gun range cannot target it, like
            -- the Erusea platoons
            Virtualization:registerGroup({
                name = "SHORAD-F" .. shoradIndex,
                center = validPos,
                units = units,
                countryId = country.id.CJTF_RED,
                category = Group.Category.GROUND,
            }, { invisible = true })
        end
    end
end

---Get a random anchor for a behind-lines target near one of the target aerodromes.
---@return Vec2
local function randomBehindLinesAnchor()
    local battlefield = OperationInfinity.state.battlefield
    local aerodromes = battlefield.targetAerodromes
    local aerodrome = aerodromes[math.random(#aerodromes)]
    return OperationInfinity:randomPointNearAerodrome(aerodrome, battlefield.spawnConstraints)
end

---Get a random point on the line from a target aerodrome to a few miles behind
---a random frontline platoon, so depots spread across the Erusean rear area.
---@return Vec2
local function randomRearAreaAnchor()
    local battlefield = OperationInfinity.state.battlefield
    local frontline = battlefield.frontline
    local rearOffsetRange = OperationInfinity.config.behindLines.depotRearOffset

    local aerodromes = battlefield.targetAerodromes
    local aerodrome = aerodromes[math.random(#aerodromes)]
    local platoon = frontline.isafPositions[math.random(#frontline.isafPositions)]
    local rearOffset = Spatial:randomBetween(rearOffsetRange[1], rearOffsetRange[2])
    local rearEnd = {
        x = platoon.x + frontline.approachDir.x * rearOffset,
        y = platoon.y + frontline.approachDir.y * rearOffset,
    }

    local fraction = math.random()
    return {
        x = aerodrome.x + fraction * (rearEnd.x - aerodrome.x),
        y = aerodrome.y + fraction * (rearEnd.y - aerodrome.y),
    }
end

---Get a random point behind a frontline platoon, toward the Erusean side,
---spread sideways by up to ARTILLERY_LATERAL_SPREAD_METERS.
---@param platoon { x: number, y: number, engageDir: Vec2 } Entry in `frontline.isafPositions`
---@param rearOffsetRange number[] { min, max } meters
---@return Vec2
local function randomArtilleryAnchor(platoon, rearOffsetRange)
    -- Max sideways offset of a battery from the line through the platoon it
    -- shells, so batteries on one platoon do not stack up
    local ARTILLERY_LATERAL_SPREAD_METERS = 2000

    local rearOffset = Spatial:randomBetween(rearOffsetRange[1], rearOffsetRange[2])
    local lateral = Spatial:randomSigned(ARTILLERY_LATERAL_SPREAD_METERS)
    local dir = platoon.engageDir
    return {
        x = platoon.x + dir.x * rearOffset - dir.y * lateral,
        y = platoon.y + dir.y * rearOffset + dir.x * lateral,
    }
end

---Roll whether a new artillery battery or compound gets a SHORAD escort
---(see generateTargetSHORAD). The target gives up one gun or vehicle to keep
---the unit count about the same. Escorts on the frontline side stay as far
---behind the frontline as artillery, out of ISAF direct fire.
---@return boolean hasSHORAD Always false on difficulties with no SHORAD units
local function rollTargetSHORAD()
    local TARGET_SHORAD_CHANCE = 0.5

    local template = UnitTemplates.SHORAD[OperationInfinity.state.difficulty]
    return template ~= nil and #template > 0 and math.random() < TARGET_SHORAD_CHANCE
end

---Place and register a SHORAD escort named "SHORAD-<targetName>" within
---TARGET_SHORAD_DISTANCE_METERS of a target. Its vehicles are drawn at random
---from the difficulty's UnitTemplates.SHORAD types.
---@param targetName string
---@param center Vec2 Target position
local function generateTargetSHORAD(targetName, center)
    -- Escort size (min/max vehicles) and distance (min/max meters) from the target
    local TARGET_SHORAD_UNITS = { 1, 2 }
    local TARGET_SHORAD_DISTANCE_METERS = { 500, 2000 }
    local TARGET_SHORAD_PLACEMENT_ATTEMPTS = 6
    local TARGET_SHORAD_SEARCH_RADIUS_METERS = 200

    local state = OperationInfinity.state
    local types = UnitTemplates.SHORAD[state.difficulty]
    local template = {}
    for _ = 1, math.random(TARGET_SHORAD_UNITS[1], TARGET_SHORAD_UNITS[2]) do
        template[#template + 1] = { type = types[math.random(#types)].type, count = 1 }
    end

    local hasFrontline = #state.battlefield.frontline.isafPositions > 0
    local minBehindFrontline = OperationInfinity.config.behindLines.artilleryMinBehindFrontline
    local distRange = TARGET_SHORAD_DISTANCE_METERS
    for _ = 1, TARGET_SHORAD_PLACEMENT_ATTEMPTS do
        local anchor = Spatial:randomPointInRing(center, distRange[1], distRange[2])
        local facing = math.random() * Measure.tau
        local pos, units = Terrain:findValidLayout(anchor, TARGET_SHORAD_SEARCH_RADIUS_METERS, function(candidate)
            return Formations:buildPlatoonUnits(template, candidate, { facing = facing })
        end)
        local tooCloseToFront = pos ~= nil
            and hasFrontline
            and BattlefieldGeneration:distanceBehindFrontline(pos) < minBehindFrontline
        if pos and units and not tooCloseToFront then
            local name = "SHORAD-" .. targetName
            local vGroup = Virtualization:registerGroup({
                name = name,
                center = pos,
                units = units,
                countryId = country.id.CJTF_RED,
                category = Group.Category.GROUND,
            }, {
                immortal = false,
                invisible = false,
            })
            if vGroup then
                log("Generated " .. name .. " with " .. #units .. " units")
            end
            return
        end
    end
    log("Skipping SHORAD-" .. targetName .. " - no valid terrain")
end

---Generation step 2: behind-lines targets (convoys, artillery, patrols,
---supply depots, encampments, repair points, and in deep strike regions, fuel
---storage), in batches.
---Required targets are placed first, before the unit budget can run out.
---@param onComplete? fun()
function BattlefieldGeneration:generateBehindLinesTargetsBatched(onComplete)
    -- Every battlefield gets the minimum artillery count and one supply
    -- depot. Each try searches several anchors; the required ones get this
    -- many tries.
    local REQUIRED_TARGET_TRIES = 5

    local config = OperationInfinity.config
    local state = OperationInfinity.state

    -- Check if this is a deep strike zone (noFrontline)
    local constraints = state.battlefield.spawnConstraints
    local isDeepStrike = constraints and constraints.noFrontline
    local cfg = isDeepStrike and config.deepStrike or config.behindLines

    -- Calculate all counts upfront
    local numConvoys = math.random(cfg.convoyCount[1], cfg.convoyCount[2])
    local numArtillery = math.random(cfg.artilleryCount[1], cfg.artilleryCount[2])
    local numPatrols = math.random(cfg.patrolCount[1], cfg.patrolCount[2])

    local numDepots = math.random(cfg.depotCount[1], cfg.depotCount[2])
    local numEncampments = math.random(cfg.encampmentCount[1], cfg.encampmentCount[2])
    local numRepairPoints = math.random(cfg.repairPointCount[1], cfg.repairPointCount[2])
    -- Deep strike adds fuel tanks
    local numFuelTanks = isDeepStrike and math.random(cfg.fuelTankCount[1], cfg.fuelTankCount[2]) or 0

    -- Every battlefield has at least the minimum artillery count and one
    -- depot, so players always have batteries to hunt
    local requiredArtillery = math.max(cfg.artilleryCount[1], 1)
    numDepots = math.max(numDepots, 1)

    -- Build work items array. The required artillery and Depot-1 are added
    -- after the shuffle.
    local workItems = {}
    for i = 1, numConvoys do
        workItems[#workItems + 1] = { type = "convoy", index = i }
    end
    for i = requiredArtillery + 1, numArtillery do
        workItems[#workItems + 1] = { type = "artillery", index = i }
    end
    for i = 1, numPatrols do
        workItems[#workItems + 1] = { type = "patrol", index = i }
    end
    for i = 2, numDepots do
        workItems[#workItems + 1] = { type = "depot", index = i }
    end
    for i = 1, numEncampments do
        workItems[#workItems + 1] = { type = "encampment", index = i }
    end
    for i = 1, numRepairPoints do
        workItems[#workItems + 1] = { type = "repair", index = i }
    end
    for i = 1, numFuelTanks do
        workItems[#workItems + 1] = { type = "fuel", index = i }
    end

    -- Shuffle so that if the unit budget runs out, the skipped groups are a
    -- random mix instead of every group of the last type
    for i = #workItems, 2, -1 do
        local j = math.random(i)
        workItems[i], workItems[j] = workItems[j], workItems[i]
    end

    -- Required targets go first, before the unit budget can run out
    local orderedItems = {}
    for i = 1, requiredArtillery do
        orderedItems[#orderedItems + 1] = { type = "artillery", index = i, required = true }
    end
    orderedItems[#orderedItems + 1] = { type = "depot", index = 1, required = true }
    for _, item in ipairs(workItems) do
        orderedItems[#orderedItems + 1] = item
    end
    workItems = orderedItems

    local logMsg = "Generating "
        .. (isDeepStrike and "deep strike" or "behind-lines")
        .. " targets (batched): "
        .. numConvoys
        .. " convoys, "
        .. numArtillery
        .. " artillery, "
        .. numPatrols
        .. " patrols, "
        .. numDepots
        .. " depots, "
        .. numEncampments
        .. " encampments, "
        .. numRepairPoints
        .. " repair points"
    if isDeepStrike then
        logMsg = logMsg .. ", " .. numFuelTanks .. " fuel tanks"
    end
    log(logMsg)

    BatchScheduler:processArray({
        array = workItems,
        callback = function(item)
            if item.type == "convoy" then
                BattlefieldGeneration:generateConvoy(item.index)
            elseif item.type == "artillery" or item.type == "depot" then
                local generate = BattlefieldGeneration.generateSupplyDepot
                if item.type == "artillery" then
                    generate = BattlefieldGeneration.generateArtilleryBattery
                end
                local tries = item.required and REQUIRED_TARGET_TRIES or 1
                local placed = false
                for _ = 1, tries do
                    placed = generate(BattlefieldGeneration, item.index)
                    if placed then
                        break
                    end
                end
                if item.required and not placed then
                    log("WARNING: Could not place required " .. item.type .. " after " .. tries .. " tries")
                end
            elseif item.type == "encampment" then
                BattlefieldGeneration:generateEncampment(item.index)
            elseif item.type == "repair" then
                BattlefieldGeneration:generateRepairPoint(item.index)
            elseif item.type == "patrol" then
                BattlefieldGeneration:generatePatrolGroup(item.index)
            elseif item.type == "fuel" then
                BattlefieldGeneration:generateFuelStorage(item.index)
            end
        end,
        onComplete = function()
            if onComplete then
                onComplete()
            end
        end,
    })
end

---Place a convoy on a road, in a column following it.
---@param index integer
function BattlefieldGeneration:generateConvoy(index)
    local pos, units = placeWithRetries(randomBehindLinesAnchor, function(anchor)
        return Terrain:findRoadLayout(anchor, CONVOY_ROAD_SEARCH_RADIUS_METERS, buildRoadConvoyUnits)
    end)
    if not pos or not units then
        log("Skipping Convoy-" .. index .. " - no valid road")
        return
    end

    Virtualization:registerGroup({
        name = "Convoy-" .. index,
        center = pos,
        units = units,
        countryId = country.id.CJTF_RED,
        category = Group.Category.GROUND,
    }, {
        immortal = false,
        invisible = false,
    })
end

---Place an artillery battery behind a frontline platoon, firing at it, or near
---a target aerodrome in regions without a frontline.
---@param index integer
---@return boolean placed True if the battery was placed and registered
function BattlefieldGeneration:generateArtilleryBattery(index)
    -- Fire target: up to this far (meters, each axis) from the platoon it
    -- shells, with the FireAtPoint radius and rounds to expend
    local ARTILLERY_FIRE_TARGET_SPREAD_METERS = 250
    local ARTILLERY_FIRE_RADIUS_METERS = 100
    local ARTILLERY_EXPEND_QUANTITY = 500
    local ARTILLERY_SEARCH_RADIUS_METERS = 300
    local ARTILLERY_MAX_SLOPE_DEGREES = 8
    local ARTILLERY_SPACING_METERS = 40
    -- A battery's distance to its fire target stays this far inside its
    -- range, leaving room for the spread of the gun line and the target circle
    local ARTILLERY_RANGE_MARGIN_METERS = 500
    -- Meters behind the gun line for the ammo truck row, close enough for the
    -- trucks to rearm the guns
    local AMMO_TRUCK_ROW_OFFSET_METERS = 60
    -- A battery that gives up a gun for its SHORAD escort keeps at least this many
    local MIN_GUNS_AFTER_SHORAD = 2

    local state = OperationInfinity.state

    -- Find a frontline position to fire at
    local frontlinePositions = state.battlefield.frontline.isafPositions
    local fireTarget = nil
    local targetPos = nil
    local randomFacing = math.random() * Measure.tau

    if #frontlinePositions > 0 then
        targetPos = frontlinePositions[math.random(#frontlinePositions)]
        fireTarget = {
            x = targetPos.x + Spatial:randomSigned(ARTILLERY_FIRE_TARGET_SPREAD_METERS),
            y = targetPos.y + Spatial:randomSigned(ARTILLERY_FIRE_TARGET_SPREAD_METERS),
            radius = ARTILLERY_FIRE_RADIUS_METERS,
            expendQty = ARTILLERY_EXPEND_QUANTITY,
        }
    end

    -- Artillery batteries are homogenous - no unit type substitution. Guns
    -- vary in count but are never missing, so a battery always has guns.
    local battery = UnitTemplates:getRandomArtilleryBattery()
    local gunConfig = {
        countVariance = Formations.config.countVariance,
        missingUnitChance = 0,
    }
    local guns = Formations:randomizeTemplate(battery.guns, { skipSubstitutions = true, config = gunConfig })
    local escort = Formations:randomizeTemplate(battery.escort, { skipSubstitutions = true })
    local lineTemplate = {}
    local gunCount = 0
    for _, def in ipairs(guns) do
        lineTemplate[#lineTemplate + 1] = def
        gunCount = gunCount + def.count
    end
    -- A battery with a SHORAD escort gives up one gun for it
    local hasSHORAD = rollTargetSHORAD()
    local lastGuns = lineTemplate[#lineTemplate]
    if hasSHORAD and gunCount > MIN_GUNS_AFTER_SHORAD and lastGuns.count > 1 then
        lastGuns.count = lastGuns.count - 1
        gunCount = gunCount - 1
    end
    for _, def in ipairs(escort) do
        lineTemplate[#lineTemplate + 1] = def
    end

    -- With a frontline, the battery is battery.rearOffset behind the platoon
    -- it shells: in range, and out of the ISAF platoons' direct fire.
    -- Without one, it is anywhere near a target aerodrome.
    ---@return Vec2
    local function pickAnchor()
        if targetPos then
            return randomArtilleryAnchor(targetPos, battery.rearOffset)
        end
        return randomBehindLinesAnchor()
    end
    local minBehindFrontline = OperationInfinity.config.behindLines.artilleryMinBehindFrontline
    local minRange = battery.range[1] + ARTILLERY_RANGE_MARGIN_METERS
    local maxRange = battery.range[2] - ARTILLERY_RANGE_MARGIN_METERS

    ---Lay out the gun line facing the fire target, with its ammo trucks.
    ---@param candidate Vec2
    ---@return PlacedUnit[]
    local function buildBatteryUnits(candidate)
        -- Face toward the target
        local facing = randomFacing
        if fireTarget then
            facing = math.atan2(fireTarget.y - candidate.y, fireTarget.x - candidate.x)
        end
        local units = Formations:buildPlatoonUnits(lineTemplate, candidate, {
            formation = Formations.FormationType.LINE,
            facing = facing,
            spacing = ARTILLERY_SPACING_METERS,
        })
        -- One ammo truck behind the midpoint of each group of
        -- GunsPerAmmoTruck guns. Guns are first in the line template.
        local behindX = -math.cos(facing) * AMMO_TRUCK_ROW_OFFSET_METERS
        local behindY = -math.sin(facing) * AMMO_TRUCK_ROW_OFFSET_METERS
        local perTruck = UnitTemplates.GunsPerAmmoTruck
        for first = 1, gunCount, perTruck do
            local last = math.min(first + perTruck - 1, gunCount)
            local sumX, sumY = 0, 0
            for i = first, last do
                sumX = sumX + units[i].x
                sumY = sumY + units[i].y
            end
            local servedGuns = last - first + 1
            units[#units + 1] = {
                type = UnitTemplates.AmmoTruck,
                x = sumX / servedGuns + behindX,
                y = sumY / servedGuns + behindY,
                heading = facing,
                skill = "High",
            }
        end
        return units
    end

    -- Artillery needs flatter terrain
    local layoutOptions = { maxSlope = ARTILLERY_MAX_SLOPE_DEGREES }
    local pos, units = placeWithRetries(pickAnchor, function(anchor)
        local candidatePos, candidateUnits =
            Terrain:findValidLayout(anchor, ARTILLERY_SEARCH_RADIUS_METERS, buildBatteryUnits, layoutOptions)
        if not candidatePos or not fireTarget then
            return candidatePos, candidateUnits
        end
        local tooCloseToFront = BattlefieldGeneration:distanceBehindFrontline(candidatePos) < minBehindFrontline
        local targetDistance = Spatial:getDistance2D(candidatePos, fireTarget)
        local outOfRange = targetDistance < minRange or targetDistance > maxRange
        if tooCloseToFront or outOfRange then
            return nil
        end
        return candidatePos, candidateUnits
    end)
    if not pos or not units then
        log("Skipping Artillery-" .. index .. " (" .. battery.name .. ") - no valid flat terrain")
        return false
    end

    local vGroup = Virtualization:registerGroup({
        name = "Artillery-" .. index,
        center = pos,
        units = units,
        countryId = country.id.CJTF_RED,
        category = Group.Category.GROUND,
    }, {
        immortal = false,
        invisible = false,
        fireAtPoint = fireTarget,
        hint = "ARTILLERY",
    })
    if not vGroup then
        return false
    end
    log("Generated Artillery-" .. index .. " (" .. battery.name .. ")")
    if hasSHORAD then
        generateTargetSHORAD("Artillery-" .. index, pos)
    end
    return true
end

---Place a random scattered patrol near a target aerodrome.
---@param index integer
function BattlefieldGeneration:generatePatrolGroup(index)
    -- Get a random scattered patrol type for variety
    local template, patrolType = UnitTemplates:getRandomScatteredPatrol()
    local patrolHeading = math.random() * Measure.tau

    -- Choose formation based on patrol type
    local formation = Formations.FormationType.LINE
    if patrolType == "TankPatrol" or patrolType == "APCPatrol" then
        formation = Formations:getRandomFormationType()
    end

    local pos, units = placeWithRetries(randomBehindLinesAnchor, function(anchor)
        return Terrain:findValidLayout(anchor, PATROL_SEARCH_RADIUS_METERS, function(candidate)
            return Formations:buildPlatoonUnits(template, candidate, {
                formation = formation,
                facing = patrolHeading,
                spacing = PATROL_SPACING_METERS,
            })
        end)
    end)
    if not pos or not units then
        log("Skipping Patrol-" .. index .. " - no valid terrain")
        return
    end

    -- Use patrol type in group name for variety
    local groupName = patrolType .. "-" .. index

    Virtualization:registerGroup({
        name = groupName,
        center = pos,
        units = units,
        countryId = country.id.CJTF_RED,
        category = Group.Category.GROUND,
    }, {
        immortal = false,
        invisible = false,
    })

    log("Generated " .. patrolType .. " at (" .. math.floor(pos.x) .. ", " .. math.floor(pos.y) .. ")")
end

---@generic T
---@param list T[]
---@return T[] copy Shuffled copy of list
local function shuffled(list)
    local copy = {}
    for i, value in ipairs(list) do
        copy[i] = value
    end
    for i = #copy, 2, -1 do
        local j = math.random(i)
        copy[i], copy[j] = copy[j], copy[i]
    end
    return copy
end

---Roll vehicles for a compound (see `UnitTemplates.SupplyDepot`): every
---fixedVehicles entry, then poolCount random types from vehicleTypes in random
---vehicleSlots.
---@param template CompoundTemplate
---@param poolCount integer
---@return { type: string, forward: number, right: number }[] vehicles Layout entries
local function rollCompoundVehicles(template, poolCount)
    local vehicles = {}
    for _, def in ipairs(template.fixedVehicles) do
        local unitType = UnitTemplates:getSubstitute(def.type)
        vehicles[#vehicles + 1] = { type = unitType, forward = def.forward, right = def.right }
    end
    local types = shuffled(template.vehicleTypes)
    local slots = shuffled(template.vehicleSlots)
    for i = 1, poolCount do
        vehicles[#vehicles + 1] = { type = types[i].type, forward = slots[i].forward, right = slots[i].right }
    end
    return vehicles
end

---A vehicle or static in a compound layout.
---@class CompoundLayoutEntry: PlacedUnit
---@field static? table The static's entry in the compound template's statics; nil for vehicles

---Lay out the vehicles and statics of a compound at center, with its entrance
---toward the nearest road.
---@param template CompoundTemplate
---@param center Vec2
---@param mirror integer 1, or -1 to flip the layout left to right
---@param vehicles { type: string, forward: number, right: number }[] From rollCompoundVehicles
---@return CompoundLayoutEntry[]
local function buildCompoundLayout(template, center, mirror, vehicles)
    -- Random offset of each compound object from its layout slot, and of its heading
    local COMPOUND_POSITION_JITTER_METERS = 1.5
    local COMPOUND_HEADING_JITTER_RADIANS = math.rad(8)

    local facing = math.random() * Measure.tau
    local roadPos = Terrain:snapToRoad(center)
    if roadPos then
        facing = math.atan2(roadPos.y - center.y, roadPos.x - center.x)
    end

    local layout = {}
    ---Add a layout entry at def's slot, rotated to the compound's facing, with
    ---position and heading jitter.
    ---@param def { type: string, forward: number, right: number }
    ---@param static? table Static definition, or nil for a vehicle
    local function place(def, static)
        local jitter = Spatial:randomPointInRadius({ x = 0, y = 0 }, COMPOUND_POSITION_JITTER_METERS)
        local slot = { x = def.forward + jitter.x, y = mirror * def.right + jitter.y }
        local offset = Formations:rotatePosition(slot, facing)
        layout[#layout + 1] = {
            type = def.type,
            x = center.x + offset.x,
            y = center.y + offset.y,
            heading = facing + Spatial:randomSigned(COMPOUND_HEADING_JITTER_RADIANS),
            skill = "High",
            static = static,
        }
    end
    for _, def in ipairs(vehicles) do
        place(def, nil)
    end
    for _, def in ipairs(template.statics) do
        if not def.chance or math.random() < def.chance then
            place(def, def)
        end
    end
    return layout
end

---Spawn a compound's decoration statics. They are not virtualized: statics
---have no AI, and they stay as scenery after the vehicles are destroyed.
---@param compoundName string
---@param statics CompoundLayoutEntry[] Entries with static set
local function spawnCompoundStatics(compoundName, statics)
    for i, entry in ipairs(statics) do
        local def = entry.static
        local ok, result = pcall(coalition.addStaticObject, country.id.CJTF_RED, {
            name = compoundName .. "-Static-" .. i,
            type = def.type,
            category = def.category,
            shape_name = def.shape,
            x = entry.x,
            y = entry.y,
            heading = entry.heading,
            canCargo = false,
            dead = false,
        })
        if not ok or not result then
            log("WARNING: Could not spawn " .. def.type .. " at " .. compoundName .. ": " .. tostring(result))
        end
    end
end

---Options for generateCompound.
---@class CompoundOptions
---@field template CompoundTemplate Such as `UnitTemplates.SupplyDepot`
---@field name string Group name
---@field label string Name in log lines
---@field hint string F10 map hint label
---@field pickAnchor fun(): Vec2 Returns a random anchor point
---@field minBehindFrontline number Meters the compound stays behind the frontline, when there is one

---Place and register a compound target (supply depot, encampment, or repair
---point) beside a road.
---@param options CompoundOptions
---@return boolean placed True if the compound was placed and registered
local function generateCompound(options)
    -- Compounds are near a road. Each compound rolls how far from the road
    -- point it searches (min/max meters) and how far every vehicle and static
    -- must be from the road, so some compounds are beside the road and others
    -- back from it.
    local COMPOUND_MAX_ROAD_DISTANCE_METERS = { 100, 250 }
    local COMPOUND_ROAD_CLEARANCE_METERS = { 15, 30 }
    local COMPOUND_MAX_SLOPE_DEGREES = 8
    -- Steepest ground under any one compound vehicle or static. Tents and other
    -- statics stay upright, so on steeper ground they clip into the hillside.
    local COMPOUND_MAX_UNIT_SLOPE_DEGREES = 4

    local state = OperationInfinity.state
    local template = options.template
    local hasFrontline = #state.battlefield.frontline.isafPositions > 0

    local mirror = math.random() < 0.5 and -1 or 1
    local poolCount = math.random(template.vehicleCount[1], template.vehicleCount[2])
    -- A compound with a SHORAD escort gives up one vehicle for it
    local hasSHORAD = rollTargetSHORAD()
    if hasSHORAD then
        poolCount = poolCount - 1
    end
    local vehicles = rollCompoundVehicles(template, poolCount)
    ---@param candidate Vec2
    ---@return CompoundLayoutEntry[]
    local function buildLayout(candidate)
        return buildCompoundLayout(template, candidate, mirror, vehicles)
    end
    -- Compounds are on flat ground beside a road, not on it
    local maxRoadDistance = math.random(COMPOUND_MAX_ROAD_DISTANCE_METERS[1], COMPOUND_MAX_ROAD_DISTANCE_METERS[2])
    local layoutOptions = {
        maxSlope = COMPOUND_MAX_SLOPE_DEGREES,
        maxUnitSlope = COMPOUND_MAX_UNIT_SLOPE_DEGREES,
        maxRoadDistance = maxRoadDistance,
        minRoadDistance = math.random(COMPOUND_ROAD_CLEARANCE_METERS[1], COMPOUND_ROAD_CLEARANCE_METERS[2]),
    }

    local pos, layout = placeWithRetries(options.pickAnchor, function(anchor)
        local candidatePos, candidateLayout =
            Terrain:findValidLayout(anchor, maxRoadDistance, buildLayout, layoutOptions)
        -- Snapping to a road can move a compound toward the front
        local tooCloseToFront = candidatePos ~= nil
            and hasFrontline
            and BattlefieldGeneration:distanceBehindFrontline(candidatePos) < options.minBehindFrontline
        if tooCloseToFront then
            return nil
        end
        return candidatePos, candidateLayout
    end)
    if not pos or not layout then
        log("Skipping " .. options.name .. " - no valid terrain")
        return false
    end

    local units, statics = {}, {}
    for _, entry in ipairs(layout) do
        if entry.static then
            statics[#statics + 1] = entry
        else
            units[#units + 1] = entry
        end
    end

    local vGroup = Virtualization:registerGroup({
        name = options.name,
        center = pos,
        units = units,
        countryId = country.id.CJTF_RED,
        category = Group.Category.GROUND,
    }, {
        immortal = false,
        invisible = false,
        hint = options.hint,
    })
    if not vGroup then
        return false
    end
    spawnCompoundStatics(options.name, statics)

    local position = math.floor(pos.x) .. ", " .. math.floor(pos.y)
    log("Generated " .. options.label .. " at (" .. position .. ") with " .. #statics .. " statics")
    if hasSHORAD then
        generateTargetSHORAD(options.name, pos)
    end
    return true
end

---Get a random anchor for a rear-area compound. With a frontline, compounds
---spread across the rear area up to a few miles behind it. Without one, they
---are near a target aerodrome.
---@return Vec2
local function randomCompoundAnchor()
    -- Without a frontline, compounds are this far (min/max meters) from a target aerodrome
    local COMPOUND_AERODROME_DISTANCE_METERS = { 5000, 20000 }

    local battlefield = OperationInfinity.state.battlefield
    if #battlefield.frontline.isafPositions > 0 then
        return randomRearAreaAnchor()
    end
    local range = COMPOUND_AERODROME_DISTANCE_METERS
    return randomPointNearRandomAerodrome(battlefield.targetAerodromes, range[1], range[2])
end

---Place a supply depot beside a road in the rear area.
---@param index integer
---@return boolean placed True if the depot was placed and registered
function BattlefieldGeneration:generateSupplyDepot(index)
    return generateCompound({
        template = UnitTemplates.SupplyDepot,
        name = "Depot-" .. index,
        label = "supply depot",
        hint = "SUPPLY DEPOT",
        pickAnchor = randomCompoundAnchor,
        minBehindFrontline = OperationInfinity.config.behindLines.depotRearOffset[1],
    })
end

---Place an encampment beside a road in the rear area.
---@param index integer
---@return boolean placed True if the encampment was placed and registered
function BattlefieldGeneration:generateEncampment(index)
    return generateCompound({
        template = UnitTemplates.Encampment,
        name = "Encampment-" .. index,
        label = "encampment",
        hint = "ENCAMPMENT",
        pickAnchor = randomCompoundAnchor,
        minBehindFrontline = OperationInfinity.config.behindLines.depotRearOffset[1],
    })
end

---Place a repair point beside a road. With a frontline, repair points are
---close behind it, where damaged tanks come back to. Without one, they are
---placed like depots.
---@param index integer
---@return boolean placed True if the repair point was placed and registered
function BattlefieldGeneration:generateRepairPoint(index)
    local config = OperationInfinity.config.behindLines
    local frontlinePositions = OperationInfinity.state.battlefield.frontline.isafPositions
    ---@return Vec2
    local function pickAnchor()
        if #frontlinePositions > 0 then
            local platoon = frontlinePositions[math.random(#frontlinePositions)]
            return randomArtilleryAnchor(platoon, config.repairPointRearOffset)
        end
        return randomCompoundAnchor()
    end
    return generateCompound({
        template = UnitTemplates.RepairPoint,
        name = "RepairPoint-" .. index,
        label = "repair point",
        hint = "REPAIR POINT",
        pickAnchor = pickAnchor,
        minBehindFrontline = config.artilleryMinBehindFrontline,
    })
end

---Place fuel trucks on flat ground near a road, near a target aerodrome.
---@param index integer
function BattlefieldGeneration:generateFuelStorage(index)
    -- ATZ fuel trucks (min/max count) in a line near a road, this far
    -- (min/max meters) from a target aerodrome
    local FUEL_TRUCK_COUNT = { 4, 6 }
    local FUEL_STORAGE_AERODROME_DISTANCE_METERS = { 3000, 15000 }
    local FUEL_TRUCK_SPACING_METERS = 20
    local FUEL_STORAGE_SEARCH_RADIUS_METERS = 300
    local FUEL_STORAGE_MAX_SLOPE_DEGREES = 5
    local FUEL_STORAGE_MAX_ROAD_DISTANCE_METERS = 300

    local state = OperationInfinity.state

    ---@return Vec2
    local function pickAnchor()
        return randomPointNearRandomAerodrome(
            state.battlefield.targetAerodromes,
            FUEL_STORAGE_AERODROME_DISTANCE_METERS[1],
            FUEL_STORAGE_AERODROME_DISTANCE_METERS[2]
        )
    end

    -- Fuel storage: ATZ fuel trucks (highly explosive targets)
    local numTrucks = math.random(FUEL_TRUCK_COUNT[1], FUEL_TRUCK_COUNT[2])
    local template = {
        { type = "ATZ-10", count = numTrucks },
    }
    local facing = math.random() * Measure.tau

    -- Fuel storage needs flat ground near roads
    local pos, units = placeWithRetries(pickAnchor, function(anchor)
        return Terrain:findValidLayout(anchor, FUEL_STORAGE_SEARCH_RADIUS_METERS, function(candidate)
            return Formations:buildPlatoonUnits(template, candidate, {
                formation = Formations.FormationType.LINE,
                facing = facing,
                spacing = FUEL_TRUCK_SPACING_METERS,
            })
        end, {
            maxSlope = FUEL_STORAGE_MAX_SLOPE_DEGREES,
            maxRoadDistance = FUEL_STORAGE_MAX_ROAD_DISTANCE_METERS,
        })
    end)
    if not pos or not units then
        log("Skipping FuelStorage-" .. index .. " - no valid terrain")
        return
    end

    Virtualization:registerGroup({
        name = "FuelStorage-" .. index,
        center = pos,
        units = units,
        countryId = country.id.CJTF_RED,
        category = Group.Category.GROUND,
    }, {
        immortal = false,
        invisible = false,
        hint = "FUEL STORAGE",
    })

    log("Generated fuel storage at (" .. math.floor(pos.x) .. ", " .. math.floor(pos.y) .. ")")
end

---Get `config.approachRoute` with any keys from the region's
---`spawnConstraints.approachRoute` layered on top (shallow merge).
---@return table
function BattlefieldGeneration:getApproachRouteConfig()
    local base = OperationInfinity.config.approachRoute
    local constraints = OperationInfinity.state.battlefield.spawnConstraints
    local override = constraints and constraints.approachRoute
    if not base or not override then
        return base
    end

    local merged = {}
    for k, v in pairs(base) do
        merged[k] = v
    end
    for k, v in pairs(override) do
        merged[k] = v
    end
    return merged
end

---A target to place at a waypoint on the approach route.
---@class ApproachRouteItem
---@field type string "patrol", "armor", "convoy", or "checkpoint"
---@field waypointIndex integer
---@field targetIndex integer
---@field waypointCenter Vec2
---@field approachDir Vec2 Unit vector from Krymsk toward the targets
---@field perpDir Vec2 Unit vector across the route

---Generation step 3: targets placed along the flight path from Krymsk to
---deep strike zones, in batches. Skipped in regions with a frontline.
---@param onComplete? fun()
function BattlefieldGeneration:generateApproachRouteTargetsBatched(onComplete)
    local config = OperationInfinity.config
    local state = OperationInfinity.state

    -- Only generate for deep strike (noFrontline) regions
    local constraints = state.battlefield.spawnConstraints
    if not constraints or not constraints.noFrontline then
        log("Skipping approach route targets - not a deep strike zone")
        if onComplete then
            onComplete()
        end
        return
    end

    local approachConfig = self:getApproachRouteConfig()
    if not approachConfig then
        log("No approach route configuration found")
        if onComplete then
            onComplete()
        end
        return
    end

    -- Calculate target centroid (center of all target aerodromes)
    local aerodromes = state.battlefield.targetAerodromes
    local centroid = { x = 0, y = 0 }
    for _, aerodrome in ipairs(aerodromes) do
        centroid.x = centroid.x + aerodrome.x
        centroid.y = centroid.y + aerodrome.y
    end
    centroid.x = centroid.x / #aerodromes
    centroid.y = centroid.y / #aerodromes

    -- Calculate approach vector from Krymsk to target centroid
    local homeAirbase = OperationInfinity.state.homeAirbase
    ---@cast homeAirbase -nil
    local approachDir, totalDistance = Spatial:getDirection(homeAirbase, centroid)

    -- Perpendicular direction for lateral offsets: right of the route as seen from Krymsk
    local perpDir = { x = -approachDir.y, y = approachDir.x }

    log("Approach route: Krymsk to centroid, total distance " .. math.floor(totalDistance / Measure.kilometer) .. " km")

    -- Build work items for all waypoints and targets
    local workItems = {}
    local waypointIndex = 0

    for _, fraction in ipairs(approachConfig.waypointFractions) do
        -- Calculate waypoint position
        local waypointDistance = totalDistance * fraction

        -- Skip if inside safe zone (belt-and-suspenders check)
        if waypointDistance < approachConfig.safeZoneRadius then
            log(
                "Skipping waypoint at fraction "
                .. fraction
                .. " - inside safe zone ("
                .. math.floor(waypointDistance / Measure.kilometer)
                .. " km)"
            )
        else
            waypointIndex = waypointIndex + 1
            local waypointCenter = {
                x = homeAirbase.x + approachDir.x * waypointDistance,
                y = homeAirbase.y + approachDir.y * waypointDistance,
            }

            log(
                "Waypoint "
                .. waypointIndex
                .. " at fraction "
                .. fraction
                .. " ("
                .. math.floor(waypointDistance / Measure.kilometer)
                .. " km from Krymsk)"
            )

            -- Generate target counts for this waypoint
            local targetCounts = approachConfig.targetsPerWaypoint
            local numPatrols = math.random(targetCounts.patrolCount[1], targetCounts.patrolCount[2])
            local numArmor = math.random(targetCounts.armorCount[1], targetCounts.armorCount[2])
            local numConvoys = math.random(targetCounts.convoyCount[1], targetCounts.convoyCount[2])
            local numCheckpoints = math.random(targetCounts.checkpointCount[1], targetCounts.checkpointCount[2])

            -- Add work items for each target type
            for i = 1, numPatrols do
                workItems[#workItems + 1] = {
                    type = "patrol",
                    waypointIndex = waypointIndex,
                    targetIndex = i,
                    waypointCenter = waypointCenter,
                    approachDir = approachDir,
                    perpDir = perpDir,
                }
            end
            for i = 1, numArmor do
                workItems[#workItems + 1] = {
                    type = "armor",
                    waypointIndex = waypointIndex,
                    targetIndex = i,
                    waypointCenter = waypointCenter,
                    approachDir = approachDir,
                    perpDir = perpDir,
                }
            end
            for i = 1, numConvoys do
                workItems[#workItems + 1] = {
                    type = "convoy",
                    waypointIndex = waypointIndex,
                    targetIndex = i,
                    waypointCenter = waypointCenter,
                    approachDir = approachDir,
                    perpDir = perpDir,
                }
            end
            for i = 1, numCheckpoints do
                workItems[#workItems + 1] = {
                    type = "checkpoint",
                    waypointIndex = waypointIndex,
                    targetIndex = i,
                    waypointCenter = waypointCenter,
                    approachDir = approachDir,
                    perpDir = perpDir,
                }
            end
        end
    end

    log("Generating " .. #workItems .. " approach route targets across " .. waypointIndex .. " waypoints")

    BatchScheduler:processArray({
        array = workItems,
        callback = function(item)
            BattlefieldGeneration:generateApproachRouteTarget(item)
        end,
        onComplete = function()
            log("Approach route targets generated")
            if onComplete then
                onComplete()
            end
        end,
    })
end

---Place one approach route target beside the route near its waypoint.
---@param item ApproachRouteItem
function BattlefieldGeneration:generateApproachRouteTarget(item)
    local ARMOR_SEARCH_RADIUS_METERS = 200
    local ARMOR_SPACING_METERS = 30
    local CHECKPOINT_SEARCH_RADIUS_METERS = 150
    local CHECKPOINT_SPACING_METERS = 15
    local CHECKPOINT_MAX_ROAD_DISTANCE_METERS = 50

    local approachConfig = self:getApproachRouteConfig()

    -- Random position within the waypoint area, offset sideways from the route
    ---@return Vec2
    local function pickAnchor()
        local lateralOffset = Spatial:randomBetween(approachConfig.corridorOffsetMin, approachConfig.corridorOffsetMax)
        local longitudinalOffset = Spatial:randomSigned(approachConfig.waypointRadius)
        return {
            x = item.waypointCenter.x + item.approachDir.x * longitudinalOffset + item.perpDir.x * lateralOffset,
            y = item.waypointCenter.y + item.approachDir.y * longitudinalOffset + item.perpDir.y * lateralOffset,
        }
    end

    -- Group naming: AR = Approach Route
    local groupPrefix = "AR-W" .. item.waypointIndex

    if item.type == "patrol" then
        -- Use existing scattered patrol system
        local template, patrolType = UnitTemplates:getRandomScatteredPatrol()
        local facing = math.random() * Measure.tau
        local pos, units = placeWithRetries(pickAnchor, function(anchor)
            return Terrain:findValidLayout(anchor, PATROL_SEARCH_RADIUS_METERS, function(candidate)
                return Formations:buildPlatoonUnits(template, candidate, {
                    formation = Formations.FormationType.LINE,
                    facing = facing,
                    spacing = PATROL_SPACING_METERS,
                })
            end)
        end, true)
        if not pos or not units then
            log("Skipping approach route patrol - no valid terrain")
            return
        end

        local groupName = groupPrefix .. "-" .. patrolType .. "-" .. item.targetIndex

        Virtualization:registerGroup({
            name = groupName,
            center = pos,
            units = units,
            countryId = country.id.CJTF_RED,
            category = Group.Category.GROUND,
        }, {})

        log(
            "Generated approach route "
            .. patrolType
            .. " at ("
            .. math.floor(pos.x)
            .. ", "
            .. math.floor(pos.y)
            .. ")"
        )
    elseif item.type == "armor" then
        -- Use armor patrol template for heavier targets
        local template = UnitTemplates:getRandomArmorPatrol()
        local formation = Formations:getRandomFormationType()
        local facing = math.random() * Measure.tau
        local pos, units = placeWithRetries(pickAnchor, function(anchor)
            return Terrain:findValidLayout(anchor, ARMOR_SEARCH_RADIUS_METERS, function(candidate)
                return Formations:buildPlatoonUnits(template, candidate, {
                    formation = formation,
                    facing = facing,
                    spacing = ARMOR_SPACING_METERS,
                })
            end)
        end, true)
        if not pos or not units then
            log("Skipping approach route armor - no valid terrain")
            return
        end

        local groupName = groupPrefix .. "-Armor-" .. item.targetIndex

        Virtualization:registerGroup({
            name = groupName,
            center = pos,
            units = units,
            countryId = country.id.CJTF_RED,
            category = Group.Category.GROUND,
        }, {})

        log("Generated approach route armor at (" .. math.floor(pos.x) .. ", " .. math.floor(pos.y) .. ")")
    elseif item.type == "convoy" then
        -- Convoys are placed on a road, in a column following it
        local pos, units = placeWithRetries(pickAnchor, function(anchor)
            return Terrain:findRoadLayout(anchor, CONVOY_ROAD_SEARCH_RADIUS_METERS, buildRoadConvoyUnits)
        end, true)
        if not pos or not units then
            log("Skipping approach route convoy - no valid road")
            return
        end

        local groupName = groupPrefix .. "-Convoy-" .. item.targetIndex

        Virtualization:registerGroup({
            name = groupName,
            center = pos,
            units = units,
            countryId = country.id.CJTF_RED,
            category = Group.Category.GROUND,
        }, {})

        log("Generated approach route convoy at (" .. math.floor(pos.x) .. ", " .. math.floor(pos.y) .. ")")
    elseif item.type == "checkpoint" then
        -- Checkpoints near roads
        local template = Formations:randomizeTemplate(UnitTemplates.Checkpoint)
        local facing = math.random() * Measure.tau
        local pos, units = placeWithRetries(pickAnchor, function(anchor)
            return Terrain:findValidLayout(anchor, CHECKPOINT_SEARCH_RADIUS_METERS, function(candidate)
                return Formations:buildPlatoonUnits(template, candidate, {
                    formation = Formations.FormationType.LINE,
                    facing = facing,
                    spacing = CHECKPOINT_SPACING_METERS,
                })
            end, {
                maxRoadDistance = CHECKPOINT_MAX_ROAD_DISTANCE_METERS,
            })
        end, true)
        if not pos or not units then
            log("Skipping approach route checkpoint - no valid terrain near roads")
            return
        end

        local groupName = groupPrefix .. "-Checkpoint-" .. item.targetIndex

        Virtualization:registerGroup({
            name = groupName,
            center = pos,
            units = units,
            countryId = country.id.CJTF_RED,
            category = Group.Category.GROUND,
        }, {})

        log("Generated approach route checkpoint at (" .. math.floor(pos.x) .. ", " .. math.floor(pos.y) .. ")")
    end
end

---Find flat, dry ground for an air defense site minDist-maxDist from center
---and lay out its units there with buildUnits. terrainOptions and
---positionAttempts override the defaults for SAM sites.
---@param center Vec2
---@param minDist number Meters
---@param maxDist number Meters
---@param searchRadius number Meters around each try
---@param buildUnits fun(pos: Vec2): PlacedUnit[]
---@param terrainOptions? TerrainOptions
---@param positionAttempts? integer Default AIR_DEFENSE_POSITION_ATTEMPTS
---@return Vec2? pos
---@return PlacedUnit[]? units
local function findAirDefenseLayout(
    center,
    minDist,
    maxDist,
    searchRadius,
    buildUnits,
    terrainOptions,
    positionAttempts
)
    -- Defaults for SAM sites
    local AIR_DEFENSE_MAX_SLOPE_DEGREES = 10
    local AIR_DEFENSE_MAX_ROUGHNESS_METERS = 5
    local AIR_DEFENSE_POSITION_ATTEMPTS = 5

    terrainOptions = terrainOptions or {
        maxSlope = AIR_DEFENSE_MAX_SLOPE_DEGREES,
        maxRoughness = AIR_DEFENSE_MAX_ROUGHNESS_METERS,
    }
    positionAttempts = positionAttempts or AIR_DEFENSE_POSITION_ATTEMPTS

    for _ = 1, positionAttempts do
        local initialPos = Spatial:randomPointInRing(center, minDist, maxDist)
        local validPos, units = Terrain:findValidLayout(initialPos, searchRadius, buildUnits, terrainOptions)

        if validPos then
            return validPos, units
        end
    end

    return nil
end

---Generation step 4: SAM sites for the difficulty, each long-range site with
---its paired point defense, in batches.
---@param onComplete? fun()
function BattlefieldGeneration:generateAirDefensesBatched(onComplete)
    local config = OperationInfinity.config
    local state = OperationInfinity.state

    local samCounts = config.samCounts[state.difficulty]
    if not samCounts then
        if onComplete then
            onComplete()
        end
        return
    end

    local samTemplates = UnitTemplates.SAMSites[state.difficulty]
    if not samTemplates then
        if onComplete then
            onComplete()
        end
        return
    end

    log("Generating air defenses for difficulty: " .. state.difficulty .. " (batched)")

    -- Roll site counts
    local counts = {}
    for samType, countRange in pairs(samCounts) do
        if samType ~= "EWR" and samTemplates[samType] then
            counts[samType] = math.random(countRange[1], countRange[2])
        end
    end

    -- Long-range sites first, longest range first, so the most valuable
    -- sites get point defense when there isn't enough SHORAD for all
    local longRangeItems = {}
    local otherItems = {}
    for samType, count in pairs(counts) do
        local typeData = IADS.siteTypes[samType]
        if not typeData or typeData.role ~= "SHORAD" then
            for i = 1, count do
                local item = { samType = samType, template = samTemplates[samType], index = i }
                if typeData and typeData.role == "SAM" then
                    longRangeItems[#longRangeItems + 1] = item
                else
                    otherItems[#otherItems + 1] = item
                end
            end
        end
    end
    table.sort(longRangeItems, function(a, b)
        return IADS.siteTypes[a.samType].maxRange > IADS.siteTypes[b.samType].maxRange
    end)

    -- One SHORAD per long-range site, never two
    local nextIndex = {}
    ---Take the next unused site of a SHORAD type as a point defense work item.
    ---@param shoradType string Key in `IADS.siteTypes`
    ---@return { samType: string, template: table[], index: integer }? item nil if all sites of the type are taken
    local function claimSHORAD(shoradType)
        local available = counts[shoradType] or 0
        local used = nextIndex[shoradType] or 0
        if used >= available then
            return nil
        end
        nextIndex[shoradType] = used + 1
        return { samType = shoradType, template = samTemplates[shoradType], index = used + 1 }
    end

    local workItems = {}
    for _, item in ipairs(longRangeItems) do
        local pointDefense = IADS.siteTypes[item.samType].pointDefense
        if pointDefense then
            item.pointDefense = claimSHORAD(pointDefense)
        end
        workItems[#workItems + 1] = item
    end
    for _, item in ipairs(otherItems) do
        workItems[#workItems + 1] = item
    end

    -- Leftover SHORAD keeps random placement
    for samType, count in pairs(counts) do
        local typeData = IADS.siteTypes[samType]
        if typeData and typeData.role == "SHORAD" then
            for i = (nextIndex[samType] or 0) + 1, count do
                workItems[#workItems + 1] = { samType = samType, template = samTemplates[samType], index = i }
            end
        end
    end

    BatchScheduler:processArray({
        array = workItems,
        callback = function(item)
            local pos = BattlefieldGeneration:generateSAMSite(item.samType, item.template, item.index)
            local pd = item.pointDefense
            if pd then
                -- Falls back to random placement if the site itself failed
                BattlefieldGeneration:generateSAMSite(pd.samType, pd.template, pd.index, pos)
            end
        end,
        onComplete = function()
            if onComplete then
                onComplete()
            end
        end,
    })
end

---Generate a SAM site as a permanent group and register it with IADS.
---@param samType string Key in `IADS.siteTypes`
---@param template table[] Unit entries with type, count, and optional launcher
---@param index integer
---@param anchor? Vec2 Place the site 1-3 km from anchor as point defense; without it, near a random target aerodrome
---@return Vec2? pos nil if no valid terrain was found
function BattlefieldGeneration:generateSAMSite(samType, template, index, anchor)
    -- Point defense is this far (min/max meters) from the site it covers
    local POINT_DEFENSE_DISTANCE_METERS = { 1000, 3000 }
    local POINT_DEFENSE_SEARCH_RADIUS_METERS = 500
    -- Other SAM sites are this far (min/max meters) from a target aerodrome.
    -- Long-range types are kept closer, within SAM_CLOSE_IN_MAX_DISTANCE_METERS,
    -- to protect it.
    local SAM_AERODROME_DISTANCE_METERS = { 5000, 30000 }
    local SAM_CLOSE_IN_TYPES = { SA10 = true, SA11 = true }
    local SAM_CLOSE_IN_MAX_DISTANCE_METERS = 15000
    local SAM_SEARCH_RADIUS_METERS = 3000

    local state = OperationInfinity.state

    ---@param candidate Vec2
    ---@return PlacedUnit[]
    local function buildUnits(candidate)
        return self:buildSAMUnits(samType, template, candidate)
    end

    local pos, units = nil, nil
    if anchor then
        pos, units = findAirDefenseLayout(
            anchor,
            POINT_DEFENSE_DISTANCE_METERS[1],
            POINT_DEFENSE_DISTANCE_METERS[2],
            POINT_DEFENSE_SEARCH_RADIUS_METERS,
            buildUnits
        )
        if not pos then
            log("WARNING: Could not find valid terrain for " .. samType .. " near its site - placing at random")
        end
    end

    if not pos then
        -- Pick a random target aerodrome and position SAM site near it
        local aerodromes = state.battlefield.targetAerodromes
        local aerodrome = aerodromes[math.random(#aerodromes)]

        local minDist, maxDist = SAM_AERODROME_DISTANCE_METERS[1], SAM_AERODROME_DISTANCE_METERS[2]
        if SAM_CLOSE_IN_TYPES[samType] then
            maxDist = SAM_CLOSE_IN_MAX_DISTANCE_METERS
        end

        pos, units = findAirDefenseLayout(aerodrome, minDist, maxDist, SAM_SEARCH_RADIUS_METERS, buildUnits)
    end

    if not pos or not units then
        log("WARNING: Could not find valid terrain for " .. samType .. " near aerodrome - skipping")
        return nil
    end

    local groupName = samType .. "-" .. index

    -- Register as permanent group (always spawned - SAM radars need to be active)
    local pGroup = Virtualization:registerPermanentGroup({
        name = groupName,
        center = pos,
        units = units,
        countryId = country.id.CJTF_RED,
        category = Group.Category.GROUND,
    })

    -- Register with IADS (ignores SHORAD and Easy types)
    IADS:registerSAMSite(pGroup, samType, pos)

    log(
        "Generated "
        .. samType
        .. " at ("
        .. math.floor(pos.x)
        .. ", "
        .. math.floor(pos.y)
        .. ")"
        .. (anchor and " as point defense" or "")
    )

    return pos
end

---Get the heading from pos toward the threat axis: across the frontline
---toward ISAF, or toward the home airbase in regions without a frontline.
---@param pos Vec2
---@return number heading Radians
function BattlefieldGeneration:threatFacing(pos)
    local state = OperationInfinity.state
    local approachDir = state.battlefield.frontline.approachDir
    if approachDir then
        return math.atan2(-approachDir.y, -approachDir.x)
    end
    local home = state.homeAirbase
    return math.atan2(home.y - pos.y, home.x - pos.x)
end

---Spread count positions evenly on a circle around center, from a random
---start angle, each nudged by up to the given jitter. A position on forest or
---water is re-rolled up to attempts times, each retry pulled in by shrink
---toward the open ground the site center was validated on. findValidLayout
---rejects the layout if one is still invalid.
---@param center Vec2
---@param count integer
---@param radius number Meters
---@param radiusJitter number Meters
---@param angleJitter number Radians
---@param attempts? integer Default 1
---@param shrink? number Fraction of the radius per retry (default 0)
---@return Vec2[]
local function ringPositions(center, count, radius, radiusJitter, angleJitter, attempts, shrink)
    local positions = {}
    local startAngle = math.random() * Measure.tau
    for i = 1, count do
        local slotAngle = startAngle + (i - 1) * Measure.tau / count
        for attempt = 1, attempts or 1 do
            local scale = 1 - (attempt - 1) * (shrink or 0)
            local angle = slotAngle + Spatial:randomSigned(angleJitter)
            local r = (radius + Spatial:randomSigned(radiusJitter)) * scale
            positions[i] = Spatial:pointAt(center, angle, r)
            if Terrain:isValidUnitPosition(positions[i]) then
                break
            end
        end
    end
    return positions
end

---Lay out a SAM site's units. Launchers (template entries with
---`launcher = true`) are placed on a circle around the center, at the radius in
---`UnitTemplates.SAMLauncherRings`. Radars and command posts are placed at the
---center. All units face the threat axis.
---@param samType string
---@param template table[] Unit entries with type, count, and optional launcher
---@param center Vec2
---@return PlacedUnit[]
function BattlefieldGeneration:buildSAMUnits(samType, template, center)
    -- Max deviation of each unit's heading from the site's threat facing
    local SAM_HEADING_VARIANCE_RADIANS = math.rad(45)
    local SAM_LAUNCHER_ANGLE_JITTER_RADIANS = math.rad(10)
    -- Tries per launcher to land on open ground within its ring slot
    local SAM_LAUNCHER_PLACEMENT_ATTEMPTS = 6
    -- Fraction of the ring radius each retry pulls a launcher in by, so the
    -- last try is at 60% of the rolled radius
    local SAM_LAUNCHER_RETRY_SHRINK = 0.08
    local SAM_CORE_RING_RADIUS_METERS = 40

    local launcherTypes, coreTypes = {}, {}
    for _, def in ipairs(template) do
        local list = def.launcher and launcherTypes or coreTypes
        for _ = 1, def.count do
            list[#list + 1] = def.type
        end
    end

    -- First core unit at the center, the rest on a small inner ring
    local corePositions = { { x = center.x, y = center.y } }
    local innerRing = ringPositions(center, #coreTypes - 1, SAM_CORE_RING_RADIUS_METERS, 0, 0)
    for _, p in ipairs(innerRing) do
        corePositions[#corePositions + 1] = p
    end
    local launcherPositions = {}
    if #launcherTypes > 0 then
        local ring = UnitTemplates.SAMLauncherRings[samType]
        launcherPositions = ringPositions(
            center,
            #launcherTypes,
            ring.radius,
            ring.jitter,
            SAM_LAUNCHER_ANGLE_JITTER_RADIANS,
            SAM_LAUNCHER_PLACEMENT_ATTEMPTS,
            SAM_LAUNCHER_RETRY_SHRINK
        )
    end

    local units = {}
    local facing = self:threatFacing(center)
    ---Add a unit of types[i] at positions[i], facing the threat axis.
    ---@param types string[]
    ---@param positions Vec2[]
    local function addUnits(types, positions)
        for i, unitType in ipairs(types) do
            units[#units + 1] = {
                type = unitType,
                x = positions[i].x,
                y = positions[i].y,
                heading = facing + Spatial:randomSigned(SAM_HEADING_VARIANCE_RADIANS),
                skill = "Excellent",
            }
        end
    end
    addUnits(coreTypes, corePositions)
    addUnits(launcherTypes, launcherPositions)

    return units
end

---Lay out an EWR template's units in a row east of candidate.
---@param template TemplateEntry[]
---@param candidate Vec2
---@return PlacedUnit[]
local function buildEWRLayout(template, candidate)
    local EWR_UNIT_SPACING_METERS = 50

    local layout = {}
    for _, def in ipairs(template) do
        for c = 1, def.count do
            layout[#layout + 1] = {
                type = def.type,
                x = candidate.x + (c - 1) * EWR_UNIT_SPACING_METERS,
                y = candidate.y,
                heading = 0,
                skill = "Excellent",
            }
        end
    end
    return layout
end

---Find dry ground no steeper than maxSlope for an EWR near aerodrome. The
---group center check samples 50 m out and maxUnitSlope samples around each
---radar.
---@param aerodrome Vec2
---@param template TemplateEntry[]
---@param maxSlope number Degrees
---@return Vec2? pos
---@return PlacedUnit[]? units
local function findEWRLayout(aerodrome, template, maxSlope)
    -- Flat ground is rarer than the 10 degrees SAM sites accept, so EWRs try
    -- more positions, each searched within this radius
    local EWR_POSITION_ATTEMPTS = 15
    local EWR_SEARCH_RADIUS_METERS = 3000
    local EWR_MAX_ROUGHNESS_METERS = 5

    local terrainOptions = {
        maxSlope = maxSlope,
        maxUnitSlope = maxSlope,
        maxRoughness = EWR_MAX_ROUGHNESS_METERS,
    }
    return findAirDefenseLayout(
        aerodrome,
        EWR_MIN_DISTANCE_METERS,
        EWR_MAX_DISTANCE_METERS,
        EWR_SEARCH_RADIUS_METERS,
        function(candidate)
            return buildEWRLayout(template, candidate)
        end,
        terrainOptions,
        EWR_POSITION_ATTEMPTS
    )
end

---Place an EWR on every battlefield. Tries every target aerodrome, starting
---at a random one, at each slope limit in EWR_FALLBACK_MAX_SLOPES_DEGREES.
---If all fail, places it near a random target aerodrome without terrain
---checks.
---@param aerodromes Vec2[]
---@param template TemplateEntry[]
---@return Vec2 pos
---@return PlacedUnit[] units
local function findGuaranteedEWRLayout(aerodromes, template)
    -- Slope limits to try, in order. The last is the limit SAM sites use.
    local EWR_FALLBACK_MAX_SLOPES_DEGREES = { EWR_MAX_SLOPE_DEGREES, 3, 10 }

    local firstIndex = math.random(#aerodromes)
    for _, maxSlope in ipairs(EWR_FALLBACK_MAX_SLOPES_DEGREES) do
        for offset = 0, #aerodromes - 1 do
            local aerodrome = aerodromes[(firstIndex + offset - 1) % #aerodromes + 1]
            local pos, units = findEWRLayout(aerodrome, template, maxSlope)
            if pos and units then
                if maxSlope > EWR_MAX_SLOPE_DEGREES then
                    log(
                        "WARNING: No flat ground for the first EWR - placed it on a slope of up to "
                        .. maxSlope
                        .. " degrees"
                    )
                end
                return pos, units
            end
        end
    end

    local pos = Spatial:randomPointInRing(aerodromes[firstIndex], EWR_MIN_DISTANCE_METERS, EWR_MAX_DISTANCE_METERS)
    log("WARNING: No valid terrain for the first EWR - placing it without terrain checks")
    return pos, buildEWRLayout(template, pos)
end

---Generation step 5: EWRs near the target aerodromes, registered with IADS,
---in batches. Every battlefield has at least one.
---@param onComplete? fun()
function BattlefieldGeneration:generateEWRsBatched(onComplete)
    -- EWR count and type on difficulties whose samCounts and SAMSites have none
    local DEFAULT_EWR_COUNT = { 1, 2 }
    local DEFAULT_EWR_TYPE = "1L13 EWR"

    local config = OperationInfinity.config
    local state = OperationInfinity.state

    local samCounts = config.samCounts[state.difficulty]
    local ewrCountRange = nil

    if samCounts and samCounts.EWR then
        ewrCountRange = samCounts.EWR
    else
        ewrCountRange = DEFAULT_EWR_COUNT
    end

    local samTemplates = UnitTemplates.SAMSites[state.difficulty]
    local ewrTemplate = nil

    if samTemplates and samTemplates.EWR then
        ewrTemplate = samTemplates.EWR
    else
        ewrTemplate = { { type = DEFAULT_EWR_TYPE, count = 1 } }
    end

    -- Every battlefield has at least one EWR
    local count = math.max(math.random(ewrCountRange[1], ewrCountRange[2]), 1)

    -- Build array of EWR indices
    local ewrIndices = {}
    for i = 1, count do
        ewrIndices[#ewrIndices + 1] = i
    end

    log("Generating " .. count .. " EWRs (batched)")

    BatchScheduler:processArray({
        array = ewrIndices,
        context = { template = ewrTemplate },
        callback = function(i, _, ctx)
            local aerodromes = OperationInfinity.state.battlefield.targetAerodromes

            local pos, units
            local isGuaranteedEWR = i == 1
            if isGuaranteedEWR then
                pos, units = findGuaranteedEWRLayout(aerodromes, ctx.template)
            else
                local aerodrome = aerodromes[math.random(#aerodromes)]
                pos, units = findEWRLayout(aerodrome, ctx.template, EWR_MAX_SLOPE_DEGREES)
            end

            if not pos or not units then
                log("WARNING: Could not find valid terrain for EWR near aerodrome - skipping")
                return
            end

            local groupName = "EWR-" .. i

            local pGroup = Virtualization:registerPermanentGroup({
                name = groupName,
                center = pos,
                units = units,
                countryId = country.id.CJTF_RED,
                category = Group.Category.GROUND,
            })

            IADS:registerEWR(pGroup)

            log("Generated EWR at (" .. math.floor(pos.x) .. ", " .. math.floor(pos.y) .. ")")
        end,
        onComplete = function()
            if onComplete then
                onComplete()
            end
        end,
    })
end

---Generation step 6: SHORAD near each target aerodrome, in batches.
---@param onComplete? fun()
function BattlefieldGeneration:generateAirbaseSHORADBatched(onComplete)
    local state = OperationInfinity.state
    local diff = state.difficulty
    local shoradTemplate = UnitTemplates.AirbaseSHORAD[diff]

    if not shoradTemplate or #shoradTemplate == 0 then
        log("No airbase SHORAD template for difficulty: " .. diff)
        if onComplete then
            onComplete()
        end
        return
    end

    local aerodromes = state.battlefield.targetAerodromes
    log("Generating airbase SHORAD for " .. #aerodromes .. " aerodromes (batched)")

    BatchScheduler:processArray({
        array = aerodromes,
        context = { template = shoradTemplate },
        callback = function(aerodrome, _, ctx)
            BattlefieldGeneration:generateAirbaseSHORADSite(aerodrome, ctx.template)
        end,
        onComplete = function()
            if onComplete then
                onComplete()
            end
        end,
    })
end

---Place a SHORAD group close to the aerodrome, facing the threat axis, to
---defend against low-level attacks.
---@param aerodrome { name: string, x: number, y: number }
---@param template TemplateEntry[]
function BattlefieldGeneration:generateAirbaseSHORADSite(aerodrome, template)
    -- Close to the airbase (min/max meters) against low-level attacks
    local AIRBASE_SHORAD_DISTANCE_METERS = { 1000, 3000 }
    local AIRBASE_SHORAD_SEARCH_RADIUS_METERS = 500
    local AIRBASE_SHORAD_MAX_SLOPE_DEGREES = 12
    local AIRBASE_SHORAD_SPACING_METERS = 40

    -- Apply template randomization and position in a defensive formation
    local randomizedTemplate = Formations:randomizeTemplate(template)
    local facing = BattlefieldGeneration:threatFacing(aerodrome)
    ---@param candidate Vec2
    ---@return PlacedUnit[]
    local function buildUnits(candidate)
        return Formations:buildPlatoonUnits(randomizedTemplate, candidate, {
            formation = Formations.FormationType.WEDGE,
            facing = facing,
            spacing = AIRBASE_SHORAD_SPACING_METERS,
        })
    end

    local pos, units = findAirDefenseLayout(
        aerodrome,
        AIRBASE_SHORAD_DISTANCE_METERS[1],
        AIRBASE_SHORAD_DISTANCE_METERS[2],
        AIRBASE_SHORAD_SEARCH_RADIUS_METERS,
        buildUnits,
        { maxSlope = AIRBASE_SHORAD_MAX_SLOPE_DEGREES }
    )

    if not pos or not units then
        log("WARNING: Could not find valid terrain for SHORAD near " .. aerodrome.name .. " - skipping")
        return
    end

    -- Create a unique name based on the aerodrome
    local safeName = string.gsub(aerodrome.name, "[^%w]", "")
    local groupName = "AirbaseSHORAD-" .. safeName

    -- Register as permanent group (always spawned - needs to be active for airbase defense)
    Virtualization:registerPermanentGroup({
        name = groupName,
        center = pos,
        units = units,
        countryId = country.id.CJTF_RED,
        category = Group.Category.GROUND,
    })

    log(
        "Generated airbase SHORAD for "
        .. aerodrome.name
        .. " at ("
        .. math.floor(pos.x)
        .. ", "
        .. math.floor(pos.y)
        .. ")"
    )
end

---@param vGroup VirtualGroup An ISAF platoon with fireTargets
---@return boolean destroyed True when every Erusea platoon the ISAF platoon fires at is destroyed
local function allFireTargetsDestroyed(vGroup)
    for _, target in ipairs(vGroup.fireTargets) do
        if not target.destroyed then
            return false
        end
    end
    return true
end

---Frontline fire control: stop an ISAF platoon firing once its Erusea
---platoons are gone, so it does not shell empty ground. Clearing fireAtPoint
---also keeps it off on respawn.
---@param vGroup VirtualGroup
local function ceaseFireIfTargetsDestroyed(vGroup)
    if not vGroup.fireTargets or not vGroup.options.fireAtPoint then
        return
    end
    if not allFireTargetsDestroyed(vGroup) then
        return
    end
    vGroup.options.fireAtPoint = nil
    log("Cease fire for " .. vGroup.name .. " - all its Erusea platoons are destroyed")
    if vGroup.isSpawned then
        local group = Group.getByName(vGroup.spawnedGroupName)
        if group and group:isExist() then
            local controller = group:getController()
            if controller then
                controller:resetTask()
            end
        end
    end
end

---Frontline fire control, run during the mission: move each spawned
---frontline group's FireAtPoint target to a random point near its original
---target, and cease fire for ISAF platoons whose targets are destroyed.
function BattlefieldGeneration:updateFireTargets()
    local config = OperationInfinity.config
    local wanderRadius = config.frontline.fireTargetWanderRadius
    local updated = 0

    for _, vGroup in ipairs(Virtualization.state.virtualGroups) do
        ceaseFireIfTargetsDestroyed(vGroup)
        -- Only update spawned frontline groups with fireAtPoint
        local groupName = vGroup.spawnedGroupName
        local isFiringGroup = vGroup.isSpawned and vGroup.options.fireAtPoint ~= nil
        if groupName and isFiringGroup then
            local isFrontlineGroup = string.find(groupName, "ISAF%-F") or string.find(groupName, "Erusea%-F")
            if isFrontlineGroup then
                local group = Group.getByName(groupName)
                if group and group:isExist() then
                    -- Random offset from the group's original fire target, not
                    -- its own position (which would make it shell itself)
                    local fireTarget = vGroup.options.fireAtPoint
                    ---@cast fireTarget -nil
                    local angle = math.random() * Measure.tau
                    local newPos = Spatial:pointAt(fireTarget, angle, math.random() * wanderRadius)

                    -- Frontline groups always set radius and expendQty
                    local task = {
                        id = "FireAtPoint",
                        params = {
                            x = newPos.x,
                            y = newPos.y,
                            radius = fireTarget.radius,
                            expendQty = fireTarget.expendQty,
                            expendQtyEnabled = true,
                        },
                    }

                    local controller = group:getController()
                    if controller then
                        controller:setTask(task)
                        updated = updated + 1
                    end
                end
            end
        end
    end

    log("Updated fire targets for " .. updated .. " groups")
end

env.info("[BattlefieldGeneration] Loaded successfully")
