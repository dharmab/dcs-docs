-- Battlefield generation
--
-- Generates the ground order of battle for the selected target area:
--
-- - A frontline engagement between ISAF and Erusean armor along a curved FEBA
-- - Artillery batteries, supply depots, encampments, repair points, fuel
--   storage, convoys, and patrols in the Erusean rear area
-- - In deep strike areas with no frontline, targets along the ingress route
--   from the home airbase
-- - SAM sites oriented toward the threat axis, early warning radars (EWRs),
--   and short-range air defense (SHORAD) at the target aerodromes
--
-- Positions are randomized each session. Placement rejects forest, water,
-- buildings, and slopes too steep for vehicles.

-- Guard against multiple script loads
if _G.BattlefieldGeneration then
    Logging:create("BattlefieldGeneration").info("script already loaded")
    return
end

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

-- Slope limit for the ground under every SAM and SHORAD unit. Radars tilt with
-- the ground, so a site that fits nowhere within the limit is not placed.
local AIR_DEFENSE_MAX_SLOPE_DEGREES = 10
-- EWRs are 10-40 km from a target aerodrome
local EWR_MIN_DISTANCE_METERS = 10000
local EWR_MAX_DISTANCE_METERS = 40000

local log = Logging:create("BattlefieldGeneration")

---Placement outcomes by target kind, then by outcome, for the summary at the
---end of generation. Outcome is `placed` or the reason the target was skipped.
---@type table<string, table<string, integer>>
local placementCounts = {}

---Count a placement outcome and log it at debug. Per-target lines are too
---many for info; `BattlefieldGeneration:logPlacementSummary` logs the totals.
---@param kind string Target kind, such as `frontlinePlatoon`
---@param outcome string `placed`, or why the target was skipped, such as `noTerrain`
---@param fields? LogFields
local function recordPlacement(kind, outcome, fields)
    local counts = placementCounts[kind] or {}
    counts[outcome] = (counts[outcome] or 0) + 1
    placementCounts[kind] = counts

    local record = { kind = kind }
    for key, value in pairs(fields or {}) do
        record[key] = value
    end
    local placed = outcome == "placed"
    if placed then
        log.debug("target placed", record)
    else
        record.reason = outcome
        log.debug("target skipped", record)
    end
end

---Log the placement outcomes counted since the last summary, then reset them.
function BattlefieldGeneration:logPlacementSummary()
    log.info("placement summary", { placements = placementCounts })
    placementCounts = {}
end

---Build the definition of an Erusean ground group for `Virtualization`.
---@param name string
---@param center Vec2
---@param units PlacedUnit[]
---@return VirtualGroupData
local function redGroundGroup(name, center, units)
    return {
        name = name,
        center = center,
        units = units,
        countryID = country.id.CJTF_RED,
        category = Group.Category.GROUND,
    }
end

---Register a virtual Erusean ground group, and record it as placed, or as
---skipped if it would exceed the unit budget.
---@param kind string Target kind, for recordPlacement
---@param name string
---@param pos Vec2
---@param units PlacedUnit[]
---@param fields? LogFields Added to the name, position, and unit count in the log
---@param options? VirtualGroupOptions
local function registerTarget(kind, name, pos, units, fields, options)
    local vGroup = Virtualization:registerGroup(redGroundGroup(name, pos, units), options)
    local record = { name = name, position = Logging.position(pos), units = #units }
    for key, value in pairs(fields or {}) do
        record[key] = value
    end
    recordPlacement(kind, vGroup and "placed" or "overBudget", record)
end

---@return Vec2 centroid Mean position of the target aerodromes
local function targetCentroid()
    return Spatial:centroid(OperationInfinity.state.battlefield.targetAerodromes)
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

---Get a function for placeWithRetries that lays out template in a formation
---around an anchor, on ground that passes Terrain:findValidLayout.
---@param template TemplateEntry[]
---@param formation FormationType
---@param facing number Radians
---@param searchRadius number Meters around the anchor
---@param spacing number Meters between units
---@param layoutOptions? TerrainOptions
---@return fun(anchor: Vec2): Vec2?, PlacedUnit[]?
local function formationPlacer(template, formation, facing, searchRadius, spacing, layoutOptions)
    return function(anchor)
        return Terrain:findValidLayout(anchor, searchRadius, function(candidate)
            return Formations:buildPlatoonUnits(template, candidate, {
                formation = formation,
                facing = facing,
                spacing = spacing,
            })
        end, layoutOptions)
    end
end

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
        log.info("crowded placement", {
            position = Logging.position(fallbackPos),
            nearestTargetDistance = math.floor(fallbackDistance),
            minTargetSeparation = MIN_TARGET_SEPARATION_METERS,
        })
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
---@param onComplete fun()
function BattlefieldGeneration:generateFrontlineBatched(onComplete)
    -- Check if this region has noFrontline constraint (e.g., Tbilisi deep strike)
    local constraints = OperationInfinity.state.battlefield.spawnConstraints
    if constraints and constraints.noFrontline then
        log.info("frontline skipped", { reason = "noFrontlineConstraint" })
        onComplete()
        return
    end
    -- Generate the coherent frontline (all platoons along a single line)
    self:generateFrontline(onComplete)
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

---Lay out a curved frontline across the approach from the home airbase to the target
---aerodromes, and generate platoons and SHORAD along it, in batches.
---@param onComplete fun()
function BattlefieldGeneration:generateFrontline(onComplete)
    local config = OperationInfinity.config
    local state = OperationInfinity.state

    -- Approach direction from the home airbase to the target centroid
    local centroid = targetCentroid()
    local approachDir = Spatial:getDirection(OperationInfinity.state.homeAirbase, centroid)

    -- Frontline axis is perpendicular to approach direction (rotate 90 degrees)
    local frontlineAxis = { x = -approachDir.y, y = approachDir.x }

    -- Frontline center: positioned between player base and targets
    -- Use constraints if available, otherwise use battlefieldDistance
    local constraints = state.battlefield.spawnConstraints
    local frontlineDistance
    if constraints and constraints.frontlineDistance then
        frontlineDistance = constraints.frontlineDistance
    elseif constraints and constraints.minDistance and constraints.maxDistance then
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

    log.info("frontline generating", {
        platoons = numPlatoons,
        center = Logging.position(frontlineCenter),
    })

    -- Roll every gap first so the line can be centered on frontlineCenter
    local offsets = { 0 }
    for i = 2, numPlatoons do
        local spacing = math.random(config.frontline.platoonSpacingMin, config.frontline.platoonSpacingMax)
        offsets[i] = offsets[i - 1] + spacing
    end
    local halfLength = offsets[numPlatoons] / 2

    BatchScheduler:processArray({
        name = "frontlinePlatoons",
        array = offsets,
        callback = function(offset, i)
            local along = offset - halfLength
            local wobble = Spatial:randomSigned(config.frontline.wobbleMax)
            local depth = BattlefieldGeneration:frontlineDepthAt(along) + wobble

            local initialPos = {
                x = frontlineCenter.x + frontlineAxis.x * along + approachDir.x * depth,
                y = frontlineCenter.y + frontlineAxis.y * along + approachDir.y * depth,
            }

            -- Engage across the curve's local normal, skewed by a random angle
            local normal = BattlefieldGeneration:frontlineNormalAt(along)
            local skew = Spatial:randomSigned(config.frontline.engagementSkewMax)
            local engageAngle = math.atan2(normal.y, normal.x) + skew
            local engageDir = { x = math.cos(engageAngle), y = math.sin(engageAngle) }

            -- Search for valid flat terrain
            local validPos = Terrain:findValidPosition(initialPos, config.frontline.terrainSearchRadius)

            if validPos then
                BattlefieldGeneration:generateFrontlinePlatoon(validPos, i, engageDir)
                -- Store ISAF position for FEBA visualization
                frontline.isafPositions[#frontline.isafPositions + 1] = {
                    x = validPos.x,
                    y = validPos.y,
                    engageDir = engageDir,
                }
                recordPlacement("frontlinePosition", "placed", { index = i, position = Logging.position(validPos) })
            else
                recordPlacement("frontlinePosition", "noTerrain", { index = i, position = Logging.position(initialPos) })
            end
        end,
        onComplete = function()
            -- SHORAD is placed relative to the platoon positions
            BattlefieldGeneration:generateFrontlineSHORAD(onComplete)
        end,
    })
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

    -- ISAF position (friendly side, toward the home airbase)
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
        recordPlacement("frontlinePlatoon", "noTerrainForErusea", { index = index })
        return
    end

    -- Select formation
    local formation = Formations:getRandomFormationType()

    -- Find valid terrain for the ISAF platoon, facing the Erusea platoon
    local isafTemplate = Formations:randomizeTemplate(UnitTemplates.ISAFPlatoon[state.era])
    local isafValidPos, isafUnits = Terrain:findValidLayout(isafPos, PLATOON_SEARCH_RADIUS_METERS, function(candidate)
        local facing = math.atan2(eruseaValidPos.y - candidate.y, eruseaValidPos.x - candidate.x)
        local units = Formations:buildPlatoonUnits(isafTemplate, candidate, {
            formation = formation,
            facing = facing,
            widthMultiplier = PLATOON_WIDTH_MULTIPLIER,
        })
        Formations:addAmmoTrucks(
            units,
            UnitTemplates.ISAFAmmoTruck[state.era],
            facing,
            PLATOON_AMMO_TRUCK_REACH_METERS,
            PLATOON_AMMO_TRUCK_REAR_OFFSET_METERS
        )
        return units
    end)
    if not isafValidPos or not isafUnits then
        recordPlacement("frontlinePlatoon", "noTerrainForISAF", { index = index })
        return
    end

    -- Direction from the ISAF platoon to the Erusea platoon, for fire offsets
    local fireDir = Spatial:getDirection(isafValidPos, eruseaValidPos)
    local dirX, dirY = fireDir.x, fireDir.y
    local fireOffset = config.frontline.fireOffset

    -- Build multiple Erusea platoons
    local numEruseaPlatoons = math.random(config.frontline.enemyPlatoonsMin, config.frontline.enemyPlatoonsMax)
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

        local eraPlatoons = UnitTemplates.EruseaPlatoons[state.era]
        local eruseaTemplate = Formations:randomizeTemplate(eraPlatoons[math.random(#eraPlatoons)])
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

        local eruseaName = Names:group(Names.Side.FRE, Names.System.Frontline, "Armor")
        if eruseaSpreadPos and eruseaUnits then
            recordPlacement("eruseaPlatoon", "placed", {
                name = eruseaName,
                frontlineIndex = index,
                position = Logging.position(eruseaSpreadPos),
                units = #eruseaUnits,
            })
            -- Invisible so the ISAF platoon cannot target it: WEAPON_HOLD does
            -- not stop ground units from engaging targets while a FireAtPoint
            -- task runs. Players still see and attack it, and its air defense
            -- still engages aircraft.
            local groupData = redGroundGroup(eruseaName, eruseaSpreadPos, eruseaUnits)
            eruseaGroups[#eruseaGroups + 1] = Virtualization:registerGroup(groupData, {
                invisible = true,
                fireAtPoint = {
                    x = isafValidPos.x - dirX * fireOffset,
                    y = isafValidPos.y - dirY * fireOffset,
                    radius = FIRE_OFFSET_RADIUS_METERS,
                    expendQty = FIRE_EXPENDITURE_QUANTITY,
                },
            })
        else
            recordPlacement("eruseaPlatoon", "noTerrain", { name = eruseaName, frontlineIndex = index })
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
        log.info("ISAF platoon holds fire", { index = index, reason = "noEruseaPlatoons" })
    end

    -- The Erusea platoons facing one ISAF platoon form one buildup on the
    -- F10 map; see OperationInfinity:addEnemyConcentration
    if #eruseaGroups > 0 then
        local concentrations = state.battlefield.frontline.enemyConcentrations
        concentrations[#concentrations + 1] = { groups = eruseaGroups }
    end

    local isafName = Names:group(Names.Side.ISAF, Names.System.Frontline, "Armor")
    recordPlacement("frontlinePlatoon", "placed", {
        name = isafName,
        index = index,
        position = Logging.position(isafValidPos),
        eruseaPlatoons = #eruseaGroups,
    })
    local isafGroup = Virtualization:registerGroup({
        name = isafName,
        center = isafValidPos,
        units = isafUnits,
        countryID = country.id.CJTF_BLUE,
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
---frontline platoon, in batches.
---@param onComplete fun()
function BattlefieldGeneration:generateFrontlineSHORAD(onComplete)
    -- Meters behind the Erusea lines (base plus or minus variance)
    local SHORAD_OFFSET_BASE_METERS = 1000
    local SHORAD_OFFSET_VARIANCE_METERS = 500
    local FRONTLINE_SHORAD_SEARCH_RADIUS_METERS = 200

    local state = OperationInfinity.state

    -- Generate SHORAD along the frontline, positioned behind enemy lines
    local shoradTemplate = UnitTemplates.SHORAD[state.era]
    local positions = state.battlefield.frontline.isafPositions

    -- Place SHORAD near every second platoon position
    local anchors = {}
    for i = 1, #positions, 2 do
        anchors[#anchors + 1] = positions[i]
    end

    BatchScheduler:processArray({
        name = "frontlineSHORAD",
        array = anchors,
        callback = function(pos)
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
                end, { maxUnitSlope = AIR_DEFENSE_MAX_SLOPE_DEGREES })
            if validPos and units then
                -- Invisible so ISAF platoons in gun range cannot target it, like
                -- the Erusea platoons
                local name = Names:group(Names.Side.FRE, Names.System.Frontline, "SHORAD")
                Virtualization:registerGroup(redGroundGroup(name, validPos, units), { invisible = true })
            end
        end,
        onComplete = function()
            onComplete()
        end,
    })
end

---Generate a random position near an aerodrome. Constraints override the
---default distance range (`OperationInfinity.config.battlefieldDistance`) and
---the full circle of angles.
---@param aerodrome Vec2
---@param constraints? { minDistance?: number, maxDistance?: number, angleMin?: number, angleMax?: number }
---@return Vec2
function BattlefieldGeneration:randomPointNearAerodrome(aerodrome, constraints)
    constraints = constraints or {}

    -- Use constraints if provided, otherwise use defaults
    local defaultDistance = OperationInfinity.config.battlefieldDistance
    local minDist = constraints.minDistance or defaultDistance.min
    local maxDist = constraints.maxDistance or defaultDistance.max

    local angle
    if constraints.angleMin and constraints.angleMax then
        angle = Spatial:randomBetween(constraints.angleMin, constraints.angleMax)
    else
        angle = math.random() * Measure.tau
    end

    return Spatial:pointAt(aerodrome, angle, Spatial:randomBetween(minDist, maxDist))
end

---Get a random anchor for a behind-lines target near one of the target aerodromes.
---@return Vec2
local function randomBehindLinesAnchor()
    local battlefield = OperationInfinity.state.battlefield
    local aerodromes = battlefield.targetAerodromes
    local aerodrome = aerodromes[math.random(#aerodromes)]
    return BattlefieldGeneration:randomPointNearAerodrome(aerodrome, battlefield.spawnConstraints)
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
---@return boolean hasSHORAD
local function rollTargetSHORAD()
    local TARGET_SHORAD_CHANCE = 0.5

    return math.random() < TARGET_SHORAD_CHANCE
end

---Place and register a SHORAD escort within
---TARGET_SHORAD_DISTANCE_METERS of a target. Its vehicles are drawn at random
---from the era's UnitTemplates.SHORAD types.
---@param targetName string
---@param center Vec2 Target position
local function generateTargetSHORAD(targetName, center)
    -- Escort size (min/max vehicles) and distance (min/max meters) from the target
    local TARGET_SHORAD_UNITS = { 1, 2 }
    local TARGET_SHORAD_DISTANCE_METERS = { 500, 2000 }
    local TARGET_SHORAD_PLACEMENT_ATTEMPTS = 6
    local TARGET_SHORAD_SEARCH_RADIUS_METERS = 200

    local state = OperationInfinity.state
    local types = UnitTemplates.SHORAD[state.era]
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
        end, { maxUnitSlope = AIR_DEFENSE_MAX_SLOPE_DEGREES })
        local tooCloseToFront = pos ~= nil
            and hasFrontline
            and BattlefieldGeneration:distanceBehindFrontline(pos) < minBehindFrontline
        if pos and units and not tooCloseToFront then
            local name = Names:group(Names.Side.FRE, Names.System.BehindLines, "SHORAD")
            registerTarget("targetSHORAD", name, pos, units, { target = targetName })
            return
        end
    end
    recordPlacement("targetSHORAD", "noTerrain", { target = targetName })
end

---Generation step 2: behind-lines targets (convoys, artillery, patrols,
---supply depots, encampments, repair points, and in deep strike regions, fuel
---storage), in batches.
---Required targets are placed first, before the unit budget can run out.
---@param onComplete fun()
function BattlefieldGeneration:generateBehindLinesTargetsBatched(onComplete)
    -- Every battlefield gets the minimum artillery count and one supply
    -- depot. Each try searches several anchors; the required ones get this
    -- many tries. Over 13,680 battlefields generated offline, 5 tries left a
    -- required battery unplaced in 12, and 10 tries in none.
    local REQUIRED_TARGET_TRIES = 10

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

    -- Optional targets. The required artillery and first depot are added before
    -- them, after the shuffle.
    local optionalItems = {}
    ---@param targetType string Key in generators
    ---@param first integer
    ---@param last integer
    local function addItems(targetType, first, last)
        for i = first, last do
            optionalItems[#optionalItems + 1] = { type = targetType, index = i }
        end
    end
    addItems("convoy", 1, numConvoys)
    addItems("artillery", requiredArtillery + 1, numArtillery)
    addItems("patrol", 1, numPatrols)
    addItems("depot", 2, numDepots)
    addItems("encampment", 1, numEncampments)
    addItems("repair", 1, numRepairPoints)
    addItems("fuel", 1, numFuelTanks)

    -- Required targets go first, before the unit budget can run out. The
    -- rest are shuffled so that if the budget runs out, the skipped groups
    -- are a random mix instead of every group of the last type.
    local workItems = {}
    for i = 1, requiredArtillery do
        workItems[#workItems + 1] = { type = "artillery", index = i, required = true }
    end
    workItems[#workItems + 1] = { type = "depot", index = 1, required = true }
    for _, item in ipairs(shuffled(optionalItems)) do
        workItems[#workItems + 1] = item
    end

    -- Generators return true when the target is placed. Those that return
    -- nothing are only used for optional targets, which get one try.
    ---@type table<string, fun(self: table): boolean?>
    local generators = {
        convoy = self.generateConvoy,
        artillery = self.generateArtilleryBattery,
        patrol = self.generatePatrolGroup,
        depot = self.generateSupplyDepot,
        encampment = self.generateEncampment,
        repair = self.generateRepairPoint,
        fuel = self.generateFuelStorage,
    }

    log.info("behind-lines targets generating", {
        deepStrike = isDeepStrike == true,
        convoys = numConvoys,
        artillery = numArtillery,
        patrols = numPatrols,
        depots = numDepots,
        encampments = numEncampments,
        repairPoints = numRepairPoints,
        fuelTanks = numFuelTanks,
    })

    BatchScheduler:processArray({
        name = "behindLinesTargets",
        array = workItems,
        callback = function(item)
            local generate = generators[item.type]
            local tries = item.required and REQUIRED_TARGET_TRIES or 1
            ---@type boolean?
            local placed = false
            for _ = 1, tries do
                placed = generate(BattlefieldGeneration)
                if placed then
                    break
                end
            end
            if item.required and not placed then
                log.warning("required target not placed", {
                    targetType = item.type,
                    index = item.index,
                    tries = tries,
                })
            end
        end,
        onComplete = function()
            onComplete()
        end,
    })
end

---Place a convoy on a road, in a column following it.
function BattlefieldGeneration:generateConvoy()
    local pos, units = placeWithRetries(randomBehindLinesAnchor, function(anchor)
        return Terrain:findRoadLayout(anchor, CONVOY_ROAD_SEARCH_RADIUS_METERS, buildRoadConvoyUnits)
    end)
    local name = Names:group(Names.Side.FRE, Names.System.BehindLines, "Convoy")
    if not pos or not units then
        recordPlacement("convoy", "noRoad", { name = name })
        return
    end

    registerTarget("convoy", name, pos, units)
end

---Place an artillery battery behind a frontline platoon, firing at it, or near
---a target aerodrome in regions without a frontline.
---@return boolean placed True if the battery was placed and registered
function BattlefieldGeneration:generateArtilleryBattery()
    -- Fire target: up to this far (meters, each axis) from the platoon it
    -- shells, with the FireAtPoint radius and rounds to expend
    local ARTILLERY_FIRE_TARGET_SPREAD_METERS = 250
    local ARTILLERY_FIRE_RADIUS_METERS = 100
    local ARTILLERY_EXPEND_QUANTITY = 500
    local ARTILLERY_SEARCH_RADIUS_METERS = 300
    local ARTILLERY_MAX_SLOPE_DEGREES = 8
    local ARTILLERY_SPACING_METERS = 40
    -- One land cover mask cell (200 m), so no gun is in a cell next to forest
    local ARTILLERY_LAND_COVER_CLEARANCE_METERS = 200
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
    local battery = UnitTemplates:getRandomArtilleryBattery(state.era)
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

    -- Artillery needs flatter terrain and open ground around the guns, so
    -- trees at a forest edge do not block their fire
    local layoutOptions = {
        maxSlope = ARTILLERY_MAX_SLOPE_DEGREES,
        -- Guns can be far enough from the center to be on a steeper slope
        maxUnitSlope = ARTILLERY_MAX_SLOPE_DEGREES,
        landCoverClearance = ARTILLERY_LAND_COVER_CLEARANCE_METERS,
    }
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
    local name = Names:group(Names.Side.FRE, Names.System.BehindLines, "Artillery")
    if not pos or not units then
        -- No flat, open position behind the front and in range of the target
        recordPlacement("artillery", "noPosition", { name = name, battery = battery.name })
        return false
    end

    local vGroup = Virtualization:registerGroup(redGroundGroup(name, pos, units), {
        fireAtPoint = fireTarget,
        hint = "ARTILLERY",
    })
    if not vGroup then
        recordPlacement("artillery", "overBudget", { name = name, battery = battery.name })
        return false
    end
    recordPlacement("artillery", "placed", {
        name = name,
        battery = battery.name,
        position = Logging.position(pos),
        units = #units,
    })
    if hasSHORAD then
        generateTargetSHORAD(name, pos)
    end
    return true
end

---Place a random scattered patrol near a target aerodrome.
function BattlefieldGeneration:generatePatrolGroup()
    -- Get a random scattered patrol type for variety
    local template, patrolType = UnitTemplates:getRandomScatteredPatrol(OperationInfinity.state.era)
    local patrolHeading = math.random() * Measure.tau

    -- Choose formation based on patrol type
    local formation = Formations.FormationType.LINE
    if patrolType == "TankPatrol" or patrolType == "APCPatrol" then
        formation = Formations:getRandomFormationType()
    end

    local place = formationPlacer(template, formation, patrolHeading, PATROL_SEARCH_RADIUS_METERS, PATROL_SPACING_METERS)
    local pos, units = placeWithRetries(randomBehindLinesAnchor, place)
    -- Use patrol type in group name for variety
    local name = Names:group(Names.Side.FRE, Names.System.BehindLines, patrolType)
    if not pos or not units then
        recordPlacement("patrol", "noTerrain", { name = name })
        return
    end

    registerTarget("patrol", name, pos, units)
end

---Roll vehicles for a compound (see `UnitTemplates.SupplyDepot`): every
---fixed vehicle of the era, then poolCount random vehicles from the era's
---vehicleTypes in random vehicleSlots.
---@param template CompoundTemplate
---@param poolCount integer
---@return { type: string, forward: number, right: number }[] vehicles Layout entries
local function rollCompoundVehicles(template, poolCount)
    local era = OperationInfinity.state.era
    ---@cast era -nil
    local eraFixedVehicles = template.eraFixedVehicles and template.eraFixedVehicles[era] or {}
    local vehicles = {}
    for _, fixedVehicles in ipairs({ template.fixedVehicles, eraFixedVehicles }) do
        for _, def in ipairs(fixedVehicles) do
            local unitType = UnitTemplates:getSubstitute(def.type)
            vehicles[#vehicles + 1] = { type = unitType, forward = def.forward, right = def.right }
        end
    end
    local pool = {}
    for _, def in ipairs(template.vehicleTypes[era]) do
        for _ = 1, def.count do
            pool[#pool + 1] = def.type
        end
    end
    local types = shuffled(pool)
    local slots = shuffled(template.vehicleSlots)
    for i = 1, poolCount do
        vehicles[#vehicles + 1] = { type = types[i], forward = slots[i].forward, right = slots[i].right }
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
            name = Names:unit(compoundName, "Static", i),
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
            log.warning("static spawn failed", {
                compound = compoundName,
                staticType = def.type,
                reason = ok and "addStaticObject returned nil" or tostring(result),
            })
        end
    end
end

---Options for generateCompound.
---@class CompoundOptions
---@field template CompoundTemplate Such as `UnitTemplates.SupplyDepot`
---@field name string Group name
---@field kind string Target kind in log lines, such as `supplyDepot`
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
        recordPlacement(options.kind, "noPosition", { name = options.name })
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

    local vGroup = Virtualization:registerGroup(redGroundGroup(options.name, pos, units), { hint = options.hint })
    if not vGroup then
        recordPlacement(options.kind, "overBudget", { name = options.name })
        return false
    end
    spawnCompoundStatics(options.name, statics)

    recordPlacement(options.kind, "placed", {
        name = options.name,
        position = Logging.position(pos),
        units = #units,
        statics = #statics,
    })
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
---@return boolean placed True if the depot was placed and registered
function BattlefieldGeneration:generateSupplyDepot()
    return generateCompound({
        template = UnitTemplates.SupplyDepot,
        name = Names:group(Names.Side.FRE, Names.System.BehindLines, "Depot"),
        kind = "supplyDepot",
        hint = "SUPPLY DEPOT",
        pickAnchor = randomCompoundAnchor,
        minBehindFrontline = OperationInfinity.config.behindLines.depotRearOffset[1],
    })
end

---Place an encampment beside a road in the rear area.
---@return boolean placed True if the encampment was placed and registered
function BattlefieldGeneration:generateEncampment()
    return generateCompound({
        template = UnitTemplates.Encampment,
        name = Names:group(Names.Side.FRE, Names.System.BehindLines, "Encampment"),
        kind = "encampment",
        hint = "ENCAMPMENT",
        pickAnchor = randomCompoundAnchor,
        minBehindFrontline = OperationInfinity.config.behindLines.depotRearOffset[1],
    })
end

---Place a repair point beside a road. With a frontline, repair points are
---close behind it, where damaged tanks come back to. Without one, they are
---placed like depots.
---@return boolean placed True if the repair point was placed and registered
function BattlefieldGeneration:generateRepairPoint()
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
        name = Names:group(Names.Side.FRE, Names.System.BehindLines, "RepairPoint"),
        kind = "repairPoint",
        hint = "REPAIR POINT",
        pickAnchor = pickAnchor,
        minBehindFrontline = config.artilleryMinBehindFrontline,
    })
end

---Place fuel trucks on flat ground near a road, near a target aerodrome.
function BattlefieldGeneration:generateFuelStorage()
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
    local place = formationPlacer(
        template,
        Formations.FormationType.LINE,
        facing,
        FUEL_STORAGE_SEARCH_RADIUS_METERS,
        FUEL_TRUCK_SPACING_METERS,
        {
            maxSlope = FUEL_STORAGE_MAX_SLOPE_DEGREES,
            maxRoadDistance = FUEL_STORAGE_MAX_ROAD_DISTANCE_METERS,
        }
    )
    local pos, units = placeWithRetries(pickAnchor, place)
    local name = Names:group(Names.Side.FRE, Names.System.BehindLines, "FuelStorage")
    if not pos or not units then
        recordPlacement("fuelStorage", "noTerrain", { name = name })
        return
    end

    registerTarget("fuelStorage", name, pos, units, nil, { hint = "FUEL STORAGE" })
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
---@field approachDir Vec2 Unit vector from the home airbase toward the targets
---@field perpDir Vec2 Unit vector across the route

local APPROACH_ROUTE_ARMOR_SEARCH_RADIUS_METERS = 200
local APPROACH_ROUTE_ARMOR_SPACING_METERS = 30
local APPROACH_ROUTE_CHECKPOINT_SEARCH_RADIUS_METERS = 150
local APPROACH_ROUTE_CHECKPOINT_SPACING_METERS = 15
local APPROACH_ROUTE_CHECKPOINT_MAX_ROAD_DISTANCE_METERS = 50

---An approach route target type. `roll` rolls one target's composition and
---returns its label, used in its group name and log lines, and a function
---for placeWithRetries that lays it out around an anchor.
---@class ApproachRouteTargetType
---@field type string
---@field countKey string Key in `targetsPerWaypoint`
---@field roll fun(): string, fun(anchor: Vec2): Vec2?, PlacedUnit[]?

---Approach route target types, in work item order.
---@type ApproachRouteTargetType[]
local APPROACH_ROUTE_TARGET_TYPES = {
    {
        type = "patrol",
        countKey = "patrolCount",
        roll = function()
            local template, patrolType = UnitTemplates:getRandomScatteredPatrol(OperationInfinity.state.era)
            local facing = math.random() * Measure.tau
            local formation = Formations.FormationType.LINE
            return patrolType,
                formationPlacer(template, formation, facing, PATROL_SEARCH_RADIUS_METERS, PATROL_SPACING_METERS)
        end,
    },
    {
        type = "armor",
        countKey = "armorCount",
        roll = function()
            local template = UnitTemplates:getRandomArmorPatrol(OperationInfinity.state.era)
            local formation = Formations:getRandomFormationType()
            local facing = math.random() * Measure.tau
            return "Armor",
                formationPlacer(
                    template,
                    formation,
                    facing,
                    APPROACH_ROUTE_ARMOR_SEARCH_RADIUS_METERS,
                    APPROACH_ROUTE_ARMOR_SPACING_METERS
                )
        end,
    },
    {
        type = "convoy",
        countKey = "convoyCount",
        roll = function()
            -- Convoys are placed on a road, in a column following it
            return "Convoy",
                function(anchor)
                    return Terrain:findRoadLayout(anchor, CONVOY_ROAD_SEARCH_RADIUS_METERS, buildRoadConvoyUnits)
                end
        end,
    },
    {
        type = "checkpoint",
        countKey = "checkpointCount",
        roll = function()
            local template = Formations:randomizeTemplate(UnitTemplates.Checkpoint)
            local facing = math.random() * Measure.tau
            return "Checkpoint",
                formationPlacer(
                    template,
                    Formations.FormationType.LINE,
                    facing,
                    APPROACH_ROUTE_CHECKPOINT_SEARCH_RADIUS_METERS,
                    APPROACH_ROUTE_CHECKPOINT_SPACING_METERS,
                    { maxRoadDistance = APPROACH_ROUTE_CHECKPOINT_MAX_ROAD_DISTANCE_METERS }
                )
        end,
    },
}

---@type table<string, ApproachRouteTargetType>
local APPROACH_ROUTE_TARGETS_BY_TYPE = {}
for _, target in ipairs(APPROACH_ROUTE_TARGET_TYPES) do
    APPROACH_ROUTE_TARGETS_BY_TYPE[target.type] = target
end

---Generation step 3: targets placed along the flight path from the home airbase to
---deep strike zones, in batches. Skipped in regions with a frontline.
---@param onComplete fun()
function BattlefieldGeneration:generateApproachRouteTargetsBatched(onComplete)
    local state = OperationInfinity.state

    -- Only generate for deep strike (noFrontline) regions
    local constraints = state.battlefield.spawnConstraints
    if not constraints or not constraints.noFrontline then
        log.info("approach route skipped", { reason = "notDeepStrike" })
        onComplete()
        return
    end

    local approachConfig = self:getApproachRouteConfig()
    if not approachConfig then
        log.warning("approach route skipped", { reason = "noConfig" })
        onComplete()
        return
    end

    -- Approach vector from the home airbase to the target centroid
    local homeAirbase = state.homeAirbase
    ---@cast homeAirbase -nil
    local approachDir, totalDistance = Spatial:getDirection(homeAirbase, targetCentroid())

    -- Perpendicular direction for lateral offsets: right of the route as seen from the home airbase
    local perpDir = { x = -approachDir.y, y = approachDir.x }

    log.info("approach route planned", { totalDistance = math.floor(totalDistance) })

    -- Build work items for all waypoints and targets
    local workItems = {}
    local waypointIndex = 0

    for _, fraction in ipairs(approachConfig.waypointFractions) do
        -- Calculate waypoint position
        local waypointDistance = totalDistance * fraction

        -- Skip if inside safe zone (belt-and-suspenders check)
        if waypointDistance < approachConfig.safeZoneRadius then
            log.info("approach waypoint skipped", {
                fraction = fraction,
                waypointDistance = math.floor(waypointDistance),
                safeZoneRadius = approachConfig.safeZoneRadius,
            })
        else
            waypointIndex = waypointIndex + 1
            local waypointCenter = {
                x = homeAirbase.x + approachDir.x * waypointDistance,
                y = homeAirbase.y + approachDir.y * waypointDistance,
            }

            log.info("approach waypoint planned", {
                waypointIndex = waypointIndex,
                fraction = fraction,
                waypointDistance = math.floor(waypointDistance),
                center = Logging.position(waypointCenter),
            })

            -- Roll every count for this waypoint, then add its work items
            local targetCounts = approachConfig.targetsPerWaypoint
            local counts = {}
            for i, target in ipairs(APPROACH_ROUTE_TARGET_TYPES) do
                local range = targetCounts[target.countKey]
                counts[i] = math.random(range[1], range[2])
            end
            for i, target in ipairs(APPROACH_ROUTE_TARGET_TYPES) do
                for targetIndex = 1, counts[i] do
                    workItems[#workItems + 1] = {
                        type = target.type,
                        waypointIndex = waypointIndex,
                        targetIndex = targetIndex,
                        waypointCenter = waypointCenter,
                        approachDir = approachDir,
                        perpDir = perpDir,
                    }
                end
            end
        end
    end

    log.info("approach route targets generating", { targets = #workItems, waypoints = waypointIndex })

    BatchScheduler:processArray({
        name = "approachRouteTargets",
        array = workItems,
        callback = function(item)
            BattlefieldGeneration:generateApproachRouteTarget(item)
        end,
        onComplete = function()
            onComplete()
        end,
    })
end

---Place one approach route target beside the route near its waypoint.
---@param item ApproachRouteItem
function BattlefieldGeneration:generateApproachRouteTarget(item)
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

    local label, place = APPROACH_ROUTE_TARGETS_BY_TYPE[item.type].roll()
    local groupName = Names:group(Names.Side.FRE, Names.System.ApproachRoute, label)
    local pos, units = placeWithRetries(pickAnchor, place, true)
    if not pos or not units then
        recordPlacement("approachRoute", "noTerrain", { name = groupName, waypoint = item.waypointIndex })
        return
    end

    registerTarget("approachRoute", groupName, pos, units, { waypoint = item.waypointIndex })
end

---@param value number
---@return number
local function roundToTenth(value)
    return math.floor(value * 10 + 0.5) / 10
end

---Get the slope under the steepest radar of a layout.
---@param units PlacedUnit[]
---@return number slope Degrees; 0 if the layout has no radar
local function steepestRadarSlope(units)
    local steepest = 0
    for _, unit in ipairs(units) do
        if UnitTemplates:hasRadar(unit.type) then
            steepest = math.max(steepest, Terrain:calculateMaxSlope(unit, Terrain.config.unitSampleRadius))
        end
    end
    return steepest
end

---Called when a search for an air defense position ends. pos and units are nil
---if no valid ground was found. radarSlope is the slope in degrees under the
---steepest radar. Can return a step to continue in the next scheduled call.
---@alias AirDefenseSearchCallback fun(pos?: Vec2, units?: PlacedUnit[], radarSlope?: number): BatchStep?

---@class AirDefenseSearch
---@field center Vec2
---@field minDist number Meters from center
---@field maxDist number Meters from center
---@field searchRadius number Meters around each try
---@field buildUnits fun(pos: Vec2): PlacedUnit[]?
---@field positionAttempts integer
---@field terrainOptions? TerrainOptions Default is the limits for SAM sites

---Find flat, dry ground for an air defense site and lay out its units there.
---Returns a step for BatchScheduler:processArray. Each scheduled call tries one
---position, because trying them all in one call can take longer than a frame.
---
---Radars tilt with the ground, so the search stops at the first layout whose
---radars are all on ground of RADAR_TARGET_SLOPE_DEGREES or less. If no layout
---is that flat, it uses the one with the lowest slope under its steepest radar.
---@param search AirDefenseSearch
---@param onComplete AirDefenseSearchCallback
---@return BatchStep
local function findAirDefenseLayout(search, onComplete)
    -- Default for SAM sites
    local AIR_DEFENSE_MAX_ROUGHNESS_METERS = 5
    -- The slope limit that ED recommends for EWRs
    local RADAR_TARGET_SLOPE_DEGREES = EWR_MAX_SLOPE_DEGREES

    local terrainOptions = search.terrainOptions
        or {
            maxSlope = AIR_DEFENSE_MAX_SLOPE_DEGREES,
            -- Launchers and remote radars can be kilometers from the center
            maxUnitSlope = AIR_DEFENSE_MAX_SLOPE_DEGREES,
            maxRoughness = AIR_DEFENSE_MAX_ROUGHNESS_METERS,
        }

    local bestPos, bestUnits, bestSlope
    local attempts = 0

    ---@return BatchStep?
    local function tryPosition()
        attempts = attempts + 1
        local initialPos = Spatial:randomPointInRing(search.center, search.minDist, search.maxDist)
        local pos, units = Terrain:findValidLayout(initialPos, search.searchRadius, search.buildUnits, terrainOptions)

        if pos and units then
            local slope = steepestRadarSlope(units)
            if not bestSlope or slope < bestSlope then
                bestPos, bestUnits, bestSlope = pos, units, slope
            end
        end

        local isFlatEnough = bestSlope and bestSlope <= RADAR_TARGET_SLOPE_DEGREES
        if isFlatEnough or attempts >= search.positionAttempts then
            return onComplete(bestPos, bestUnits, bestSlope)
        end
        return tryPosition
    end

    return tryPosition
end

---Roll the number of sites of each SAM type for the era. Very hard SAMs spawn
---only on Hard. On the other difficulties, easier types replace them. The SA-5
---is also replaced on Hard in regions where it could reach the tanker tracks
---(see `allowsSA5`).
---@return table<string, integer> counts Keyed by SAM type
local function rollSAMCounts()
    local state = OperationInfinity.state
    local config = OperationInfinity.config
    local allowsVeryHardSAMs = config.difficulties[state.difficulty].veryHardSAMs
    local allowsSA5 = state.battlefield.region.allowsSA5

    local counts = {}
    for samType, countRange in pairs(config.samCounts[state.era]) do
        local spawnedType = samType
        local substitute = UnitTemplates.VeryHardSAMSubstitutes[samType]
        local isAllowed = allowsVeryHardSAMs and (samType ~= "SA5" or allowsSA5)
        if substitute and not isAllowed then
            spawnedType = substitute
        end
        local count = math.random(countRange[1], countRange[2])
        if spawnedType ~= samType then
            log.info("very hard SAM replaced", { samType = samType, substitute = spawnedType, sites = count })
        end
        -- The era can also have sites of the substitute type
        counts[spawnedType] = (counts[spawnedType] or 0) + count
    end
    return counts
end

---Generation step 4: SAM sites for the era, each long-range site with its
---paired point defense, in batches.
---@param onComplete fun()
function BattlefieldGeneration:generateAirDefensesBatched(onComplete)
    local state = OperationInfinity.state
    local samTemplates = UnitTemplates.SAMSites

    log.info("air defenses generating", { era = state.era, difficulty = state.difficulty })

    local counts = rollSAMCounts()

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
        if IADS.siteTypes[item.samType].hasPointDefense then
            item.pointDefense = claimSHORAD(UnitTemplates.PointDefense[state.era])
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
        name = "samSites",
        array = workItems,
        callback = function(item)
            return BattlefieldGeneration:generateSAMSite(item.samType, item.template, nil, function(pos)
                local pd = item.pointDefense
                if pd then
                    -- Falls back to random placement if the site itself failed
                    return BattlefieldGeneration:generateSAMSite(pd.samType, pd.template, pos)
                end
            end)
        end,
        onComplete = function()
            onComplete()
        end,
    })
end

---Generate a SAM site as a permanent group and register it with IADS. Returns a
---step for BatchScheduler:processArray, which searches for a position over
---several scheduled calls and then places the site.
---@param samType string Key in `IADS.siteTypes`
---@param template table[] Unit entries with type, count, and optional launcher or remote
---@param anchor? Vec2 Place the site 1-3 km from anchor as point defense; without it, near a random target aerodrome
---@param onComplete? fun(pos?: Vec2): BatchStep? Called after the site is placed, or with nil if no valid terrain was found
---@return BatchStep
function BattlefieldGeneration:generateSAMSite(samType, template, anchor, onComplete)
    -- Point defense is this far (min/max meters) from the site it covers
    local POINT_DEFENSE_DISTANCE_METERS = { 1000, 3000 }
    local POINT_DEFENSE_SEARCH_RADIUS_METERS = 500
    -- Other SAM sites are this far (min/max meters) from a target aerodrome.
    -- Long-range types are kept closer, within SAM_CLOSE_IN_MAX_DISTANCE_METERS,
    -- to protect it.
    local SAM_AERODROME_DISTANCE_METERS = { 5000, 30000 }
    local SAM_CLOSE_IN_TYPES = { SA5 = true, SA10 = true, SA11 = true }
    local SAM_CLOSE_IN_MAX_DISTANCE_METERS = 15000
    local SAM_SEARCH_RADIUS_METERS = 3000
    -- More tries than SHORAD, because launchers and remote radars need flat
    -- ground far from the center. Also the most layouts to compare.
    local SAM_POSITION_ATTEMPTS = 20

    local name = Names:group(Names.Side.FRE, Names.System.AirDefense, samType)

    ---@param candidate Vec2
    ---@return PlacedUnit[]?
    local function buildUnits(candidate)
        return self:buildSAMUnits(samType, template, candidate)
    end

    ---@param pos? Vec2
    ---@param units? PlacedUnit[]
    ---@param radarSlope? number Degrees
    ---@param isPointDefense boolean
    ---@return BatchStep?
    local function placeSite(pos, units, radarSlope, isPointDefense)
        if pos and units then
            -- Register as permanent group (always spawned - SAM radars need to be active)
            local pGroup = Virtualization:registerPermanentGroup(redGroundGroup(name, pos, units))

            -- Register with IADS (ignores SHORAD types)
            IADS:registerSAMSite(pGroup, samType, pos)

            recordPlacement("samSite", "placed", {
                name = name,
                samType = samType,
                position = Logging.position(pos),
                units = #units,
                pointDefense = isPointDefense,
                radarSlopeDegrees = radarSlope and roundToTenth(radarSlope),
            })
        else
            log.warning("SAM site not placed", { name = name, samType = samType, reason = "noTerrain" })
            recordPlacement("samSite", "noTerrain", { name = name, samType = samType })
        end

        if onComplete then
            return onComplete(pos)
        end
    end

    ---@return BatchStep
    local function searchNearAerodrome()
        -- Pick a random target aerodrome and position SAM site near it
        local aerodromes = OperationInfinity.state.battlefield.targetAerodromes
        local maxDist = SAM_AERODROME_DISTANCE_METERS[2]
        if SAM_CLOSE_IN_TYPES[samType] then
            maxDist = SAM_CLOSE_IN_MAX_DISTANCE_METERS
        end

        return findAirDefenseLayout({
            center = aerodromes[math.random(#aerodromes)],
            minDist = SAM_AERODROME_DISTANCE_METERS[1],
            maxDist = maxDist,
            searchRadius = SAM_SEARCH_RADIUS_METERS,
            buildUnits = buildUnits,
            positionAttempts = SAM_POSITION_ATTEMPTS,
        }, function(pos, units, radarSlope)
            return placeSite(pos, units, radarSlope, false)
        end)
    end

    if not anchor then
        return searchNearAerodrome()
    end

    return findAirDefenseLayout({
        center = anchor,
        minDist = POINT_DEFENSE_DISTANCE_METERS[1],
        maxDist = POINT_DEFENSE_DISTANCE_METERS[2],
        searchRadius = POINT_DEFENSE_SEARCH_RADIUS_METERS,
        buildUnits = buildUnits,
        positionAttempts = SAM_POSITION_ATTEMPTS,
    }, function(pos, units, radarSlope)
        if pos then
            return placeSite(pos, units, radarSlope, true)
        end
        log.warning("point defense placed at random", {
            name = name,
            anchor = Logging.position(anchor),
            reason = "noTerrainNearSite",
        })
        return searchNearAerodrome()
    end)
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

---Check that a SAM site unit can stand at a position: on open ground that is not
---too steep.
---@param pos Vec2
---@return boolean
local function isValidAirDefensePosition(pos)
    return Terrain:isValidUnitPosition(pos) and Terrain:areOnFlatGround({ pos }, AIR_DEFENSE_MAX_SLOPE_DEGREES)
end

---Spread count positions evenly on a circle around center, from a random
---start angle, each nudged by up to the given jitter. A position on forest, water,
---or a steep slope is re-rolled up to attempts times, each retry pulled in by shrink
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
            if isValidAirDefensePosition(positions[i]) then
                break
            end
        end
    end
    return positions
end

---Place count positions at random minDistance-maxDistance from center, each on
---open, flat ground and at least minSpacing from the others. Unlike ringPositions,
---the positions need not surround the center, so they can bunch on one side.
---@param center Vec2
---@param count integer
---@param scatter { minDistance: number, maxDistance: number, minSpacing: number }
---@param attempts integer Tries per position
---@return Vec2[]? positions nil if a position was not found in attempts tries
local function scatterPositions(center, count, scatter, attempts)
    local positions = {}
    for _ = 1, count do
        local found = nil
        for _ = 1, attempts do
            local candidate = Spatial:randomPointInRing(center, scatter.minDistance, scatter.maxDistance)
            local spaced = true
            for _, placed in ipairs(positions) do
                if Spatial:getDistance2D(candidate, placed) < scatter.minSpacing then
                    spaced = false
                    break
                end
            end
            if spaced and isValidAirDefensePosition(candidate) then
                found = candidate
                break
            end
        end
        if not found then
            return nil
        end
        positions[#positions + 1] = found
    end
    return positions
end

---Lay out a SAM site's units. Launchers (template entries with
---`launcher = true`) are scattered around the center as set in
---`UnitTemplates.SAMLauncherScatter`, or else placed on a circle around the
---center at the radius in `UnitTemplates.SAMLauncherRings`. Remote units
---(`remote = true`) are placed on a circle at the radius in
---`UnitTemplates.SAMRemoteRings`. The other radars and command posts are placed
---at the center. All units face the threat axis.
---@param samType string
---@param template table[] Unit entries with type, count, and optional launcher or remote
---@param center Vec2
---@return PlacedUnit[]? units nil if the launchers could not be scattered with their spacing
function BattlefieldGeneration:buildSAMUnits(samType, template, center)
    -- Max deviation of each unit's heading from the site's threat facing
    local SAM_HEADING_VARIANCE_RADIANS = math.rad(45)
    local SAM_LAUNCHER_ANGLE_JITTER_RADIANS = math.rad(10)
    -- Tries per launcher to land on open ground within its ring slot
    local SAM_LAUNCHER_PLACEMENT_ATTEMPTS = 6
    -- Fraction of the ring radius each retry pulls a launcher in by, so the
    -- last try is at 60% of the rolled radius
    local SAM_LAUNCHER_RETRY_SHRINK = 0.08
    -- Tries per scattered launcher to find open ground clear of the others
    local SAM_SCATTER_PLACEMENT_ATTEMPTS = 20
    -- Remote units are not pulled in on retry, because their distance from
    -- the center is the point of placing them there. Each retry rolls a new
    -- angle within this much of the unit's slot.
    local SAM_REMOTE_ANGLE_JITTER_RADIANS = math.rad(45)
    local SAM_REMOTE_PLACEMENT_ATTEMPTS = 6
    local SAM_CORE_RING_RADIUS_METERS = 40

    local launcherTypes, remoteTypes, coreTypes = {}, {}, {}
    for _, def in ipairs(template) do
        local list = coreTypes
        if def.launcher then
            list = launcherTypes
        elseif def.remote then
            list = remoteTypes
        end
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
    local scatter = UnitTemplates.SAMLauncherScatter[samType]
    if #launcherTypes > 0 and scatter then
        local scattered = scatterPositions(center, #launcherTypes, scatter, SAM_SCATTER_PLACEMENT_ATTEMPTS)
        if not scattered then
            return nil
        end
        launcherPositions = scattered
    elseif #launcherTypes > 0 then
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
    local remotePositions = {}
    if #remoteTypes > 0 then
        local ring = UnitTemplates.SAMRemoteRings[samType]
        remotePositions = ringPositions(
            center,
            #remoteTypes,
            ring.radius,
            ring.jitter,
            SAM_REMOTE_ANGLE_JITTER_RADIANS,
            SAM_REMOTE_PLACEMENT_ATTEMPTS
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
    addUnits(remoteTypes, remotePositions)

    return units
end

---Lay out an EWR template's units in a row north of candidate.
---@param template TemplateEntry[]
---@param candidate Vec2
---@return PlacedUnit[]
local function buildEWRLayout(template, candidate)
    local EWR_UNIT_SPACING_METERS = 50

    local layout = {}
    for _, def in ipairs(template) do
        for _ = 1, def.count do
            layout[#layout + 1] = {
                type = def.type,
                x = candidate.x + #layout * EWR_UNIT_SPACING_METERS,
                y = candidate.y,
                heading = 0,
                skill = "Excellent",
            }
        end
    end
    return layout
end

---Place one EWR near an aerodrome, on dry ground no steeper than
---EWR_MAX_SLOPE_DEGREES, and register it with IADS. Returns a step for
---BatchScheduler:processArray, which searches for a position over several
---scheduled calls and then places the EWR.
---@param aerodrome Vec2
---@param template TemplateEntry[]
---@param onComplete fun(placed: boolean): BatchStep? placed is false if no ground near the aerodrome was flat enough
---@return BatchStep
local function placeEWR(aerodrome, template, onComplete)
    -- Flat ground is rarer than the 10 degrees SAM sites accept, so each
    -- position is searched within a wide radius
    local EWR_POSITION_ATTEMPTS = 15
    local EWR_SEARCH_RADIUS_METERS = 3000
    local EWR_MAX_ROUGHNESS_METERS = 5

    return findAirDefenseLayout({
        center = aerodrome,
        minDist = EWR_MIN_DISTANCE_METERS,
        maxDist = EWR_MAX_DISTANCE_METERS,
        searchRadius = EWR_SEARCH_RADIUS_METERS,
        buildUnits = function(candidate)
            return buildEWRLayout(template, candidate)
        end,
        positionAttempts = EWR_POSITION_ATTEMPTS,
        terrainOptions = {
            -- Samples 50 m out from the group center
            maxSlope = EWR_MAX_SLOPE_DEGREES,
            -- Samples around each radar
            maxUnitSlope = EWR_MAX_SLOPE_DEGREES,
            maxRoughness = EWR_MAX_ROUGHNESS_METERS,
        },
    }, function(pos, units, radarSlope)
        if not pos or not units then
            return onComplete(false)
        end
        local name = Names:group(Names.Side.FRE, Names.System.AirDefense, "EWR")
        local pGroup = Virtualization:registerPermanentGroup(redGroundGroup(name, pos, units))
        IADS:registerEWR(pGroup)
        recordPlacement("ewr", "placed", {
            name = name,
            position = Logging.position(pos),
            radarSlopeDegrees = radarSlope and roundToTenth(radarSlope),
        })
        return onComplete(true)
    end)
end

---Place the EWR that every battlefield needs. Tries the target aerodromes in
---turn until one has flat ground. The slope limit is never relaxed, because a
---tilted EWR is useless. Returns a step for BatchScheduler:processArray.
---@param aerodromes Vec2[]
---@param template TemplateEntry[]
---@return BatchStep
local function placeRequiredEWR(aerodromes, template)
    -- Stops generation from running forever in a region with no flat ground.
    -- 100 failed tries take about 75 seconds.
    local MAX_TRIES = 100

    local firstIndex = math.random(#aerodromes)
    ---@param try integer
    ---@return BatchStep
    local function tryAerodrome(try)
        local aerodrome = aerodromes[(firstIndex + try - 2) % #aerodromes + 1]
        return placeEWR(aerodrome, template, function(placed)
            if placed then
                log.info("required EWR placed", { tries = try })
            elseif try < MAX_TRIES then
                return tryAerodrome(try + 1)
            else
                log.warning("required EWR not placed", {
                    tries = try,
                    maxSlope = EWR_MAX_SLOPE_DEGREES,
                    reason = "noTerrain",
                })
                recordPlacement("ewr", "noTerrain", { required = true })
            end
        end)
    end
    return tryAerodrome(1)
end

---Generation step 5: EWRs near the target aerodromes, registered with IADS,
---in batches. The first one is retried until it is placed
---(see placeRequiredEWR). The others are skipped if their aerodrome has no flat
---ground.
---@param onComplete fun()
function BattlefieldGeneration:generateEWRsBatched(onComplete)
    local state = OperationInfinity.state
    local ewrCountRange = OperationInfinity.config.ewrCounts[state.era]
    local template = UnitTemplates.EWRs[state.era]
    local aerodromes = state.battlefield.targetAerodromes

    local ewrIndices = {}
    for i = 1, math.max(math.random(ewrCountRange[1], ewrCountRange[2]), 1) do
        ewrIndices[#ewrIndices + 1] = i
    end
    log.info("EWRs generating", { ewrs = #ewrIndices })

    BatchScheduler:processArray({
        name = "ewrs",
        array = ewrIndices,
        callback = function(i)
            local isRequired = i == 1
            if isRequired then
                return placeRequiredEWR(aerodromes, template)
            end
            return placeEWR(aerodromes[math.random(#aerodromes)], template, function(placed)
                if not placed then
                    recordPlacement("ewr", "noTerrain")
                end
            end)
        end,
        onComplete = function()
            onComplete()
        end,
    })
end

---Generation step 6: SHORAD near each target aerodrome, in batches.
---@param onComplete fun()
function BattlefieldGeneration:generateAirbaseSHORADBatched(onComplete)
    local state = OperationInfinity.state
    local shoradTemplate = UnitTemplates.AirbaseSHORAD[state.era]

    local aerodromes = state.battlefield.targetAerodromes
    log.info("airbase SHORAD generating", { aerodromes = #aerodromes })

    BatchScheduler:processArray({
        name = "airbaseSHORAD",
        array = aerodromes,
        context = { template = shoradTemplate },
        callback = function(aerodrome, _, ctx)
            return BattlefieldGeneration:generateAirbaseSHORADSite(aerodrome, ctx.template)
        end,
        onComplete = function()
            onComplete()
        end,
    })
end

---Place a SHORAD group close to the aerodrome, facing the threat axis, to
---defend against low-level attacks. Returns a step for
---BatchScheduler:processArray, which searches for a position over several
---scheduled calls and then places the group.
---@param aerodrome { name: string, x: number, y: number }
---@param template TemplateEntry[]
---@return BatchStep
function BattlefieldGeneration:generateAirbaseSHORADSite(aerodrome, template)
    -- Close to the airbase (min/max meters) against low-level attacks
    local AIRBASE_SHORAD_DISTANCE_METERS = { 1000, 3000 }
    local AIRBASE_SHORAD_SEARCH_RADIUS_METERS = 500
    local AIRBASE_SHORAD_POSITION_ATTEMPTS = 5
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

    return findAirDefenseLayout({
        center = aerodrome,
        minDist = AIRBASE_SHORAD_DISTANCE_METERS[1],
        maxDist = AIRBASE_SHORAD_DISTANCE_METERS[2],
        searchRadius = AIRBASE_SHORAD_SEARCH_RADIUS_METERS,
        buildUnits = buildUnits,
        positionAttempts = AIRBASE_SHORAD_POSITION_ATTEMPTS,
        terrainOptions = {
            maxSlope = AIRBASE_SHORAD_MAX_SLOPE_DEGREES,
            maxUnitSlope = AIR_DEFENSE_MAX_SLOPE_DEGREES,
        },
    }, function(pos, units)
        local groupName = Names:group(Names.Side.FRE, Names.System.AirbaseDefense, "SHORAD")

        if not pos or not units then
            recordPlacement("airbaseSHORAD", "noTerrain", { name = groupName, aerodrome = aerodrome.name })
            return
        end

        -- Register as permanent group (always spawned - needs to be active for airbase defense)
        Virtualization:registerPermanentGroup(redGroundGroup(groupName, pos, units))
        recordPlacement("airbaseSHORAD", "placed", {
            name = groupName,
            aerodrome = aerodrome.name,
            position = Logging.position(pos),
            units = #units,
        })
    end)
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
    log.info("cease fire", { group = vGroup.name, reason = "fireTargetsDestroyed" })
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
            local isFrontlineGroup = Names:isFrontline(groupName)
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

    log.debug("fire targets updated", { groups = updated })
end

---Log the ground under every generated group, in batches. The offline tests use
---coarse elevation data, so these lines show the real slopes and whether any
---unit stands on ground that is steeper than its group's center allows.
function BattlefieldGeneration:logGroundSlopes()
    local groups = {}
    for _, list in ipairs({ Virtualization.state.virtualGroups, Virtualization.state.permanentGroups }) do
        for _, vGroup in ipairs(list) do
            groups[#groups + 1] = vGroup
        end
    end

    local steepSlope = Terrain.config.defaultMaxSlope
    local unitCount, steepUnits, steepGroups = 0, 0, 0
    BatchScheduler:processArray({
        name = "groundSlopes",
        array = groups,
        callback = function(vGroup)
            local steepest, steepestSlope = nil, -1
            local steepInGroup = 0
            for _, vUnit in ipairs(vGroup.units) do
                local slope = Terrain:calculateMaxSlope(vUnit, Terrain.config.unitSampleRadius)
                if slope > steepestSlope then
                    steepest, steepestSlope = vUnit, slope
                end
                if slope > steepSlope then
                    steepInGroup = steepInGroup + 1
                end
            end
            unitCount = unitCount + #vGroup.units
            steepUnits = steepUnits + steepInGroup
            if steepInGroup > 0 then
                steepGroups = steepGroups + 1
            end
            if not steepest then
                return
            end
            log.debug("ground slope measured", {
                group = vGroup.name,
                position = Logging.position(vGroup.center),
                heightMeters = roundToTenth(land.getHeight(vGroup.center)),
                centerSlopeDegrees = roundToTenth(Terrain:calculateMaxSlope(vGroup.center)),
                steepestUnit = steepest.name,
                steepestUnitType = steepest.type,
                steepestUnitPosition = Logging.position(steepest),
                steepestUnitSlopeDegrees = roundToTenth(steepestSlope),
                steepUnits = steepInGroup,
            })
        end,
        onComplete = function()
            log.info("ground slopes measured", {
                groups = #groups,
                units = unitCount,
                steepSlopeDegrees = steepSlope,
                steepUnits = steepUnits,
                steepGroups = steepGroups,
            })
        end,
    })
end

log.info("script loaded")
