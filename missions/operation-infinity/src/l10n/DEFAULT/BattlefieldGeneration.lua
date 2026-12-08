-- =============================================================================
-- BATTLEFIELD GENERATION
-- All spawning logic for ground units. Sections follow the order of the
-- generation sequence in OperationInfinity.lua; each starts with its batched
-- entry point. Frontline fire control, which runs after generation, is last.
-- =============================================================================

-- Guard against multiple script loads
if _G.BattlefieldGenerationLoaded then
    env.info("[BattlefieldGeneration] Script already loaded, skipping")
    return
end
_G.BattlefieldGenerationLoaded = true

BattlefieldGeneration = {}

-- Named constants
local SHORAD_OFFSET_BASE_METERS = 1000
local SHORAD_OFFSET_VARIANCE_METERS = 500
local FIRE_OFFSET_RADIUS_METERS = 50
-- Enemy platoons after the first are spread at this range of factors of
-- frontline.enemySpreadRadius
local ENEMY_SPREAD_MIN_FACTOR = 0.5
local ENEMY_SPREAD_FACTOR_RANGE = 1.5
local FIRE_EXPENDITURE_QUANTITY = 200
local CONVOY_SPACING_METERS = 20
local ARTILLERY_SPACING_METERS = 40
-- Max sideways offset of an artillery battery from the line through the
-- platoon it shells, so batteries on one platoon do not stack up
local ARTILLERY_LATERAL_SPREAD_METERS = 2000
-- A battery's distance to its fire target stays this far inside its range,
-- leaving room for the spread of the gun line and the target circle
local ARTILLERY_RANGE_MARGIN_METERS = 500
-- Meters behind the gun line for the ammo truck row, close enough for the
-- trucks to rearm the guns
local AMMO_TRUCK_ROW_OFFSET_METERS = 60
-- Frontline platoon ammo trucks: meters behind the units they serve, and the
-- farthest a served unit may be. Trucks rearm units within about 100 m
-- (docs/recipes/ground-firefight.md); the gap leaves room for drift.
local PLATOON_AMMO_TRUCK_REAR_OFFSET_METERS = 25
local PLATOON_AMMO_TRUCK_REACH_METERS = 80
-- Anchor points tried per target group. The layout search only covers a few
-- hundred meters around each anchor, and anchors near the coast or in forest
-- often have no valid ground in that radius.
local PLACEMENT_ATTEMPTS = 8
-- Closest two targets placed by placeWithRetries (depots, artillery, convoys,
-- patrols, fuel storage, approach route groups) should be to each other.
-- Cramped regions such as Gudauta may fall back to closer spacing.
local MIN_TARGET_SEPARATION_METERS = 1000
-- Max deviation of each SAM unit's heading from the site's threat facing
local SAM_HEADING_VARIANCE_RADIANS = math.rad(45)
-- SAM site layout: launchers on an outer ring (UnitTemplates.SAMLauncherRings),
-- radars and command posts on an inner ring around the center
local SAM_LAUNCHER_ANGLE_JITTER_RADIANS = math.rad(10)
-- Tries per launcher to land on open ground within its ring slot
local SAM_LAUNCHER_PLACEMENT_ATTEMPTS = 6
-- Fraction of the ring radius each retry pulls a launcher in by, so the last
-- try is at 60% of the rolled radius
local SAM_LAUNCHER_RETRY_SHRINK = 0.08
local SAM_CORE_RING_RADIUS_METERS = 40
-- Supply depots are near a road. Each depot rolls how far from the road
-- point it searches (min/max meters) and how far every vehicle and static
-- must be from the road, so some depots are beside the road and others back
-- from it.
local DEPOT_MAX_ROAD_DISTANCE_METERS = { 100, 250 }
local DEPOT_ROAD_CLEARANCE_METERS = { 15, 30 }
local DEPOT_MAX_SLOPE_DEGREES = 8
-- Steepest ground under any one depot vehicle or static. Tents and other
-- statics stay upright, so on steeper ground they clip into the hillside.
local DEPOT_MAX_UNIT_SLOPE_DEGREES = 4
-- Random offset of each depot object from its layout slot, and of its heading
local DEPOT_POSITION_JITTER_METERS = 1.5
local DEPOT_HEADING_JITTER_RADIANS = math.rad(8)
-- ED recommends placing land-based EWRs on ground with a slope of no more
-- than 1 degree (DCS newsletter, 4 December 2026)
local EWR_MAX_SLOPE_DEGREES = 1
-- Flat ground is rarer than the 10 degrees SAM sites accept, so EWRs try
-- more positions
local EWR_POSITION_ATTEMPTS = 15
-- EWRs are 10-40 km from a target aerodrome, searched within 3 km of each try
local EWR_MIN_DISTANCE_METERS = 10000
local EWR_MAX_DISTANCE_METERS = 40000
local EWR_SEARCH_RADIUS_METERS = 3000
local EWR_MAX_ROUGHNESS_METERS = 5
local EWR_UNIT_SPACING_METERS = 50
-- Slope limits the first EWR tries, in order, so every battlefield has one.
-- The last is the limit SAM sites use.
local EWR_FALLBACK_MAX_SLOPES_DEGREES = { EWR_MAX_SLOPE_DEGREES, 3, 10 }
-- Every battlefield gets the minimum artillery count and one supply depot.
-- Each try searches PLACEMENT_ATTEMPTS anchors; the required ones get this
-- many tries.
local REQUIRED_TARGET_TRIES = 5
-- Chance an artillery battery or supply depot has a SHORAD escort of
-- TARGET_SHORAD_UNITS vehicles from UnitTemplates.SHORAD, within
-- TARGET_SHORAD_DISTANCE_METERS of it. The target gives up one gun or truck
-- to keep the unit count about the same. Escorts on the frontline side stay
-- as far behind the frontline as artillery, out of ISAF direct fire.
local TARGET_SHORAD_CHANCE = 0.5
local TARGET_SHORAD_UNITS = { 1, 2 }
local TARGET_SHORAD_DISTANCE_METERS = { 500, 2000 }
local TARGET_SHORAD_PLACEMENT_ATTEMPTS = 6
-- A battery that gives up a gun for its escort keeps at least this many
local MIN_GUNS_AFTER_SHORAD = 2

local log = Logging:create("BattlefieldGeneration")

-- =============================================================================
-- SHARED PLACEMENT HELPERS
-- =============================================================================

-- Meters from pos to the nearest target already placed by placeWithRetries,
-- or math.huge if there is none
local function distanceToNearestPlacedTarget(pos)
    local nearest = math.huge
    for _, other in ipairs(OperationInfinity.state.battlefield.placedTargets) do
        nearest = math.min(nearest, Spatial:getDistance2D(pos, other))
    end
    return nearest
end

-- Calls place(anchor) with a new anchor from pickAnchor() until place returns
-- a position at least MIN_TARGET_SEPARATION_METERS from every earlier target.
-- In a cramped region where no try gets that far, falls back to the position
-- farthest from its nearest target. Records and returns place's position and
-- units, or returns nil if no try found a position.
local function placeWithRetries(pickAnchor, place)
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
    placed[#placed + 1] = { x = fallbackPos.x, y = fallbackPos.y }
    return fallbackPos, fallbackUnits
end

-- Random point minDist-maxDist meters from a random aerodrome in the list
local function randomPointNearRandomAerodrome(aerodromes, minDist, maxDist)
    local aerodrome = aerodromes[math.random(#aerodromes)]
    local angle = math.random() * 2 * math.pi
    local distance = minDist + math.random() * (maxDist - minDist)
    return {
        x = aerodrome.x + distance * math.cos(angle),
        y = aerodrome.y + distance * math.sin(angle),
    }
end

-- Build a logistics convoy as a column following the road from a road point.
-- Returns an empty list if the road direction cannot be found.
local function buildRoadConvoyUnits(roadPos)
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

-- =============================================================================
-- FRONTLINE
-- =============================================================================

-- Batched version of generateFrontline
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

-- Sine waves for the frontline's bend. Each wave is
-- { amplitude, wavelength, phase } in meters, meters, and radians.
local function randomFrontlineCurve(frontlineConfig)
    local curve = {}
    for i = 1, frontlineConfig.curveWaveCount do
        local amplitudeRange = frontlineConfig.curveAmplitudeMax - frontlineConfig.curveAmplitudeMin
        local wavelengthRange = frontlineConfig.curveWavelengthMax - frontlineConfig.curveWavelengthMin
        curve[i] = {
            amplitude = frontlineConfig.curveAmplitudeMin + math.random() * amplitudeRange,
            wavelength = frontlineConfig.curveWavelengthMin + math.random() * wavelengthRange,
            phase = math.random() * 2 * math.pi,
        }
    end
    return curve
end

-- Meters the frontline curve lies toward the enemy (along approachDir) from
-- the frontline center, at along meters on the frontline axis
function BattlefieldGeneration:frontlineDepthAt(along)
    local depth = 0
    for _, wave in ipairs(OperationInfinity.state.battlefield.frontline.curve) do
        depth = depth + wave.amplitude * math.sin(2 * math.pi * along / wave.wavelength + wave.phase)
    end
    return depth
end

-- Unit vector across the frontline curve toward the enemy at along meters on
-- the frontline axis
function BattlefieldGeneration:frontlineNormalAt(along)
    local frontline = OperationInfinity.state.battlefield.frontline
    local slope = 0
    for _, wave in ipairs(frontline.curve) do
        local angularFrequency = 2 * math.pi / wave.wavelength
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

-- Meters pos is behind the frontline curve on the Erusean side; negative is
-- in front
function BattlefieldGeneration:distanceBehindFrontline(pos)
    local frontline = OperationInfinity.state.battlefield.frontline
    local dx = pos.x - frontline.center.x
    local dy = pos.y - frontline.center.y
    local along = dx * frontline.axis.x + dy * frontline.axis.y
    local depth = dx * frontline.approachDir.x + dy * frontline.approachDir.y
    return depth - self:frontlineDepthAt(along)
end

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
    local homeAirbase = OperationInfinity.state.homeAirbase
    local dx = centroid.x - homeAirbase.x
    local dy = centroid.y - homeAirbase.y
    local approachDist = math.sqrt(dx * dx + dy * dy)
    local approachDir = { x = dx / approachDist, y = dy / approachDist }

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
        local depth = self:frontlineDepthAt(along) + (math.random() - 0.5) * 2 * config.frontline.wobbleMax

        local initialPos = {
            x = frontlineCenter.x + frontlineAxis.x * along + approachDir.x * depth,
            y = frontlineCenter.y + frontlineAxis.y * along + approachDir.y * depth,
        }

        -- Engage across the curve's local normal, skewed by a random angle
        local normal = self:frontlineNormalAt(along)
        local skew = (math.random() - 0.5) * 2 * config.frontline.engagementSkewMax
        local engageAngle = math.atan2(normal.y, normal.x) + skew
        local engageDir = { x = math.cos(engageAngle), y = math.sin(engageAngle) }

        -- Search for valid flat terrain
        local validPos, isValid = Terrain:findValidPosition(initialPos, config.frontline.terrainSearchRadius)

        if isValid then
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

-- engageDir is a unit vector from the ISAF platoon toward the Erusea platoons
function BattlefieldGeneration:generateFrontlinePlatoon(position, index, engageDir)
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
    local eruseaValidPos, eruseaValid = Terrain:findValidPosition(eruseaPos, 100)
    if not eruseaValid then
        log("Skipping Erusea platoon " .. index .. " - no valid terrain")
        return
    end

    -- Select formation
    local formation = Formations:getRandomFormationType()

    -- Find valid terrain for the ISAF platoon, facing the Erusea platoon
    local isafTemplate = Formations:randomizeTemplate(UnitTemplates.ISAFPlatoon)
    local isafValidPos, isafUnits = Terrain:findValidLayout(isafPos, 100, function(candidate)
        local facing = math.atan2(eruseaValidPos.y - candidate.y, eruseaValidPos.x - candidate.x)
        local units = Formations:buildPlatoonUnits(isafTemplate, candidate, {
            formation = formation,
            facing = facing,
            widthMultiplier = 2.5,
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
    if not isafValidPos then
        log("Skipping ISAF platoon " .. index .. " - no valid terrain")
        return
    end

    -- Calculate direction vector for fire offset
    local dx = eruseaValidPos.x - isafValidPos.x
    local dy = eruseaValidPos.y - isafValidPos.y
    local dist = math.sqrt(dx * dx + dy * dy)
    local dirX = dx / dist
    local dirY = dy / dist
    local fireOffset = config.frontline.fireOffset

    -- Build multiple Erusea platoons
    local numEruseaPlatoons = math.random(config.frontline.enemyPlatoonsMin, config.frontline.enemyPlatoonsMax)
    local diff = state.difficulty
    local spreadRadius = config.frontline.enemySpreadRadius
    local eruseaGroups = {}

    for e = 1, numEruseaPlatoons do
        -- The first platoon searches around the Erusea position, the rest
        -- spread out from it
        local eruseaSearchPos, eruseaSearchRadius = eruseaValidPos, 100
        if e > 1 then
            local spreadAngle = math.random() * 2 * math.pi
            local spreadDistance = spreadRadius * (ENEMY_SPREAD_MIN_FACTOR + math.random() * ENEMY_SPREAD_FACTOR_RANGE)
            eruseaSearchPos = {
                x = eruseaValidPos.x + spreadDistance * math.cos(spreadAngle),
                y = eruseaValidPos.y + spreadDistance * math.sin(spreadAngle),
            }
            eruseaSearchRadius = 50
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
                    widthMultiplier = 2.5,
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

        if eruseaSpreadPos then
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

function BattlefieldGeneration:generateFrontlineSHORAD()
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
        local offsetDist = SHORAD_OFFSET_BASE_METERS + (math.random() - 0.5) * 2 * SHORAD_OFFSET_VARIANCE_METERS
        local shoradPos = {
            x = pos.x + engageDir.x * offsetDist,
            y = pos.y + engageDir.y * offsetDist,
        }

        local template = Formations:randomizeTemplate(shoradTemplate)
        local formation = Formations:getRandomFormationType()
        local validPos, units = Terrain:findValidLayout(shoradPos, 200, function(candidate)
            return Formations:buildPlatoonUnits(template, candidate, {
                formation = formation,
                facing = math.atan2(-engageDir.y, -engageDir.x),
            })
        end)
        if validPos then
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

-- =============================================================================
-- BEHIND-LINES TARGETS
-- =============================================================================

-- Random anchor for a behind-lines target near one of the target aerodromes
local function randomBehindLinesAnchor()
    local battlefield = OperationInfinity.state.battlefield
    local aerodromes = battlefield.targetAerodromes
    local aerodrome = aerodromes[math.random(#aerodromes)]
    return OperationInfinity:randomPointNearAerodrome(aerodrome, battlefield.spawnConstraints)
end

-- Random point on the line from a target aerodrome to a few miles behind a
-- random frontline platoon, so depots spread across the Erusean rear area
local function randomRearAreaAnchor()
    local battlefield = OperationInfinity.state.battlefield
    local frontline = battlefield.frontline
    local rearOffsetRange = OperationInfinity.config.behindLines.depotRearOffset

    local aerodromes = battlefield.targetAerodromes
    local aerodrome = aerodromes[math.random(#aerodromes)]
    local platoon = frontline.isafPositions[math.random(#frontline.isafPositions)]
    local rearOffset = rearOffsetRange[1] + math.random() * (rearOffsetRange[2] - rearOffsetRange[1])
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

-- Random point rearOffsetRange ({ min, max } meters) behind a frontline
-- platoon, toward the Erusean side, spread sideways by up to
-- ARTILLERY_LATERAL_SPREAD_METERS
local function randomArtilleryAnchor(platoon, rearOffsetRange)
    local range = rearOffsetRange
    local rearOffset = range[1] + math.random() * (range[2] - range[1])
    local lateral = (math.random() - 0.5) * 2 * ARTILLERY_LATERAL_SPREAD_METERS
    local dir = platoon.engageDir
    return {
        x = platoon.x + dir.x * rearOffset - dir.y * lateral,
        y = platoon.y + dir.y * rearOffset + dir.x * lateral,
    }
end

-- True if a new artillery battery or supply depot should get a SHORAD escort.
-- Always false on difficulties with no SHORAD units.
local function rollTargetSHORAD()
    local template = UnitTemplates.SHORAD[OperationInfinity.state.difficulty]
    return template ~= nil and #template > 0 and math.random() < TARGET_SHORAD_CHANCE
end

-- Places and registers a SHORAD escort named "SHORAD-<targetName>" within
-- TARGET_SHORAD_DISTANCE_METERS of a target at center. Its vehicles are drawn
-- at random from the difficulty's UnitTemplates.SHORAD types.
local function generateTargetSHORAD(targetName, center)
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
        local angle = math.random() * 2 * math.pi
        local distance = distRange[1] + math.random() * (distRange[2] - distRange[1])
        local anchor = {
            x = center.x + distance * math.cos(angle),
            y = center.y + distance * math.sin(angle),
        }
        local facing = math.random() * 2 * math.pi
        local pos, units = Terrain:findValidLayout(anchor, 200, function(candidate)
            return Formations:buildPlatoonUnits(template, candidate, { facing = facing })
        end)
        local tooCloseToFront = pos ~= nil
            and hasFrontline
            and BattlefieldGeneration:distanceBehindFrontline(pos) < minBehindFrontline
        if pos and not tooCloseToFront then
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

-- Batched version of generateBehindLinesTargets
function BattlefieldGeneration:generateBehindLinesTargetsBatched(onComplete)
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
        .. " depots"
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

function BattlefieldGeneration:generateConvoy(index)
    -- Convoys are placed on a road, in a column following it
    local pos, units = placeWithRetries(randomBehindLinesAnchor, function(anchor)
        return Terrain:findRoadLayout(anchor, 200, buildRoadConvoyUnits)
    end)
    if not pos then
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

-- Returns true if the battery was placed and registered
function BattlefieldGeneration:generateArtilleryBattery(index)
    local state = OperationInfinity.state

    -- Find a frontline position to fire at
    local frontlinePositions = state.battlefield.frontline.isafPositions
    local fireTarget = nil
    local targetPos = nil
    local randomFacing = math.random() * 2 * math.pi

    if #frontlinePositions > 0 then
        targetPos = frontlinePositions[math.random(#frontlinePositions)]
        fireTarget = {
            x = targetPos.x + (math.random() - 0.5) * 500,
            y = targetPos.y + (math.random() - 0.5) * 500,
            radius = 100,
            expendQty = 500,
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
    local function pickAnchor()
        if targetPos then
            return randomArtilleryAnchor(targetPos, battery.rearOffset)
        end
        return randomBehindLinesAnchor()
    end
    local minBehindFrontline = OperationInfinity.config.behindLines.artilleryMinBehindFrontline
    local minRange = battery.range[1] + ARTILLERY_RANGE_MARGIN_METERS
    local maxRange = battery.range[2] - ARTILLERY_RANGE_MARGIN_METERS

    -- Artillery needs flatter terrain (8 degree max slope)
    local pos, units = placeWithRetries(pickAnchor, function(anchor)
        local candidatePos, candidateUnits = Terrain:findValidLayout(anchor, 300, function(candidate)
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
        end, {
            maxSlope = 8,
        })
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

function BattlefieldGeneration:generatePatrolGroup(index)
    -- Get a random scattered patrol type for variety
    local template, patrolType = UnitTemplates:getRandomScatteredPatrol()
    local patrolHeading = math.random() * 2 * math.pi

    -- Choose formation based on patrol type
    local formation = Formations.FormationType.LINE
    if patrolType == "TankPatrol" or patrolType == "APCPatrol" then
        formation = Formations:getRandomFormationType()
    end

    local pos, units = placeWithRetries(randomBehindLinesAnchor, function(anchor)
        return Terrain:findValidLayout(anchor, 150, function(candidate)
            return Formations:buildPlatoonUnits(template, candidate, {
                formation = formation,
                facing = patrolHeading,
                spacing = 25,
            })
        end)
    end)
    if not pos then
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

-- Shuffled copy of list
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

-- count trucks for a supply depot: random types from
-- UnitTemplates.SupplyDepot.truckTypes in random truckSlots, as layout
-- entries with type, forward, and right
local function rollDepotTrucks(count)
    local template = UnitTemplates.SupplyDepot
    local types = shuffled(template.truckTypes)
    local slots = shuffled(template.truckSlots)
    local trucks = {}
    for i = 1, count do
        trucks[i] = { type = types[i].type, forward = slots[i].forward, right = slots[i].right }
    end
    return trucks
end

-- Vehicles and statics of a supply depot (UnitTemplates.SupplyDepot) at
-- center, with its entrance toward the nearest road. mirror is 1 or -1 and
-- flips the layout left to right. trucks is from rollDepotTrucks. Statics
-- have static set to their layout entry; vehicles have no static field.
local function buildSupplyDepotLayout(center, mirror, trucks)
    local facing = math.random() * 2 * math.pi
    local roadPos = Terrain:snapToRoad(center)
    if roadPos then
        facing = math.atan2(roadPos.y - center.y, roadPos.x - center.x)
    end

    local layout = {}
    local function place(def, static)
        local jitter = Spatial:randomPointInRadius({ x = 0, y = 0 }, DEPOT_POSITION_JITTER_METERS)
        local slot = { x = def.forward + jitter.x, y = mirror * def.right + jitter.y }
        local offset = Formations:rotatePosition(slot, facing)
        layout[#layout + 1] = {
            type = def.type,
            x = center.x + offset.x,
            y = center.y + offset.y,
            heading = facing + (math.random() - 0.5) * 2 * DEPOT_HEADING_JITTER_RADIANS,
            skill = "High",
            static = static,
        }
    end
    for _, def in ipairs(trucks) do
        place(def, nil)
    end
    for _, def in ipairs(UnitTemplates.SupplyDepot.statics) do
        if not def.chance or math.random() < def.chance then
            place(def, def)
        end
    end
    return layout
end

-- Spawn a depot's decoration statics. They are not virtualized: statics have
-- no AI, and they stay as scenery after the depot's vehicles are destroyed.
local function spawnDepotStatics(depotName, statics)
    for i, entry in ipairs(statics) do
        local def = entry.static
        local ok, result = pcall(coalition.addStaticObject, country.id.CJTF_RED, {
            name = depotName .. "-Static-" .. i,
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
            log("WARNING: Could not spawn " .. def.type .. " at " .. depotName .. ": " .. tostring(result))
        end
    end
end

-- Returns true if the depot was placed and registered
function BattlefieldGeneration:generateSupplyDepot(index)
    local state = OperationInfinity.state

    -- With a frontline, depots spread across the rear area up to a few miles
    -- behind it. Without one, they are 5-20 km from a target aerodrome.
    local hasFrontline = #state.battlefield.frontline.isafPositions > 0
    local function pickAnchor()
        if hasFrontline then
            return randomRearAreaAnchor()
        end
        return randomPointNearRandomAerodrome(state.battlefield.targetAerodromes, 5000, 20000)
    end
    local minRearOffset = OperationInfinity.config.behindLines.depotRearOffset[1]

    local mirror = math.random() < 0.5 and -1 or 1
    local truckCountRange = UnitTemplates.SupplyDepot.truckCount
    local truckCount = math.random(truckCountRange[1], truckCountRange[2])
    -- A depot with a SHORAD escort gives up one truck for it
    local hasSHORAD = rollTargetSHORAD()
    if hasSHORAD then
        truckCount = truckCount - 1
    end
    local trucks = rollDepotTrucks(truckCount)
    local function buildLayout(candidate)
        return buildSupplyDepotLayout(candidate, mirror, trucks)
    end
    -- Depots are on flat ground beside a road, not on it
    local maxRoadDistance = math.random(DEPOT_MAX_ROAD_DISTANCE_METERS[1], DEPOT_MAX_ROAD_DISTANCE_METERS[2])
    local layoutOptions = {
        maxSlope = DEPOT_MAX_SLOPE_DEGREES,
        maxUnitSlope = DEPOT_MAX_UNIT_SLOPE_DEGREES,
        maxRoadDistance = maxRoadDistance,
        minRoadDistance = math.random(DEPOT_ROAD_CLEARANCE_METERS[1], DEPOT_ROAD_CLEARANCE_METERS[2]),
    }

    local pos, layout = placeWithRetries(pickAnchor, function(anchor)
        local candidatePos, candidateLayout =
            Terrain:findValidLayout(anchor, maxRoadDistance, buildLayout, layoutOptions)
        -- Snapping to a road can move a depot toward the front
        local tooCloseToFront = candidatePos ~= nil
            and hasFrontline
            and BattlefieldGeneration:distanceBehindFrontline(candidatePos) < minRearOffset
        if tooCloseToFront then
            return nil
        end
        return candidatePos, candidateLayout
    end)
    if not pos or not layout then
        log("Skipping Depot-" .. index .. " - no valid terrain")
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

    local name = "Depot-" .. index
    local vGroup = Virtualization:registerGroup({
        name = name,
        center = pos,
        units = units,
        countryId = country.id.CJTF_RED,
        category = Group.Category.GROUND,
    }, {
        immortal = false,
        invisible = false,
        hint = "SUPPLY DEPOT",
    })
    if not vGroup then
        return false
    end
    spawnDepotStatics(name, statics)

    local position = math.floor(pos.x) .. ", " .. math.floor(pos.y)
    log("Generated supply depot at (" .. position .. ") with " .. #statics .. " statics")
    if hasSHORAD then
        generateTargetSHORAD(name, pos)
    end
    return true
end

function BattlefieldGeneration:generateFuelStorage(index)
    local state = OperationInfinity.state

    -- Position fuel storage 3-15km from a random target aerodrome
    local function pickAnchor()
        return randomPointNearRandomAerodrome(state.battlefield.targetAerodromes, 3000, 15000)
    end

    -- Fuel storage: ATZ fuel trucks (highly explosive targets)
    local numTrucks = 3 + math.random(3) -- 3-6 fuel trucks
    local template = {
        { type = "ATZ-10", count = numTrucks },
    }
    local facing = math.random() * 2 * math.pi

    -- Fuel storage needs flat ground near roads
    local pos, units = placeWithRetries(pickAnchor, function(anchor)
        return Terrain:findValidLayout(anchor, 300, function(candidate)
            return Formations:buildPlatoonUnits(template, candidate, {
                formation = Formations.FormationType.LINE,
                facing = facing,
                spacing = 20,
            })
        end, {
            maxSlope = 5,
            maxRoadDistance = 300,
        })
    end)
    if not pos then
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

-- =============================================================================
-- APPROACH ROUTE TARGETS
-- Targets placed along the flight path from Krymsk to deep strike zones
-- =============================================================================

-- config.approachRoute with any keys from the region's
-- spawnConstraints.approachRoute layered on top (shallow merge)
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
    local dx = centroid.x - homeAirbase.x
    local dy = centroid.y - homeAirbase.y
    local totalDistance = math.sqrt(dx * dx + dy * dy)
    local approachDir = { x = dx / totalDistance, y = dy / totalDistance }

    -- Perpendicular direction for lateral offsets: right of the route as seen from Krymsk
    local perpDir = { x = -approachDir.y, y = approachDir.x }

    log("Approach route: Krymsk to centroid, total distance " .. math.floor(totalDistance / 1000) .. " km")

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
                    .. math.floor(waypointDistance / 1000)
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
                    .. math.floor(waypointDistance / 1000)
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

function BattlefieldGeneration:generateApproachRouteTarget(item)
    local config = OperationInfinity.config
    local approachConfig = self:getApproachRouteConfig()

    -- Random position within the waypoint area, offset sideways from the route
    local function pickAnchor()
        local lateralOffset = approachConfig.corridorOffsetMin
            + math.random() * (approachConfig.corridorOffsetMax - approachConfig.corridorOffsetMin)
        local longitudinalOffset = (math.random() - 0.5) * 2 * approachConfig.waypointRadius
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
        local facing = math.random() * 2 * math.pi
        local pos, units = placeWithRetries(pickAnchor, function(anchor)
            return Terrain:findValidLayout(anchor, 150, function(candidate)
                return Formations:buildPlatoonUnits(template, candidate, {
                    formation = Formations.FormationType.LINE,
                    facing = facing,
                    spacing = 25,
                })
            end)
        end)
        if not pos then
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
        local facing = math.random() * 2 * math.pi
        local pos, units = placeWithRetries(pickAnchor, function(anchor)
            return Terrain:findValidLayout(anchor, 200, function(candidate)
                return Formations:buildPlatoonUnits(template, candidate, {
                    formation = formation,
                    facing = facing,
                    spacing = 30,
                })
            end)
        end)
        if not pos then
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
            return Terrain:findRoadLayout(anchor, 200, buildRoadConvoyUnits)
        end)
        if not pos then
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
        local facing = math.random() * 2 * math.pi
        local pos, units = placeWithRetries(pickAnchor, function(anchor)
            return Terrain:findValidLayout(anchor, 150, function(candidate)
                return Formations:buildPlatoonUnits(template, candidate, {
                    formation = Formations.FormationType.LINE,
                    facing = facing,
                    spacing = 15,
                })
            end, {
                maxRoadDistance = 50,
            })
        end)
        if not pos then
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

-- =============================================================================
-- SAM SITES
-- =============================================================================

-- Find flat, dry ground for an air defense site minDist-maxDist from center
-- and lay out its units there with buildUnits(pos). Returns the position and
-- units, or nil. terrainOptions and positionAttempts override the defaults
-- for SAM sites.
local function findAirDefenseLayout(
    center,
    minDist,
    maxDist,
    searchRadius,
    buildUnits,
    terrainOptions,
    positionAttempts
)
    terrainOptions = terrainOptions or {
        maxSlope = 10,
        maxRoughness = 5,
    }
    positionAttempts = positionAttempts or 5

    for attempt = 1, positionAttempts do
        local angle = math.random() * 2 * math.pi
        local distance = minDist + math.random() * (maxDist - minDist)

        local initialPos = {
            x = center.x + distance * math.cos(angle),
            y = center.y + distance * math.sin(angle),
        }

        local validPos, units = Terrain:findValidLayout(initialPos, searchRadius, buildUnits, terrainOptions)

        if validPos then
            return validPos, units
        end
    end

    return nil
end

-- Batched version of generateAirDefenses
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

-- Generate a SAM site. With anchor set, place it 1-3 km from anchor as point
-- defense; otherwise near a random target aerodrome. Returns the site position,
-- or nil if no valid terrain was found.
function BattlefieldGeneration:generateSAMSite(samType, template, index, anchor)
    local state = OperationInfinity.state

    local function buildUnits(candidate)
        return self:buildSAMUnits(samType, template, candidate)
    end

    local pos, units = nil, nil
    if anchor then
        pos, units = findAirDefenseLayout(anchor, 1000, 3000, 500, buildUnits)
        if not pos then
            log("WARNING: Could not find valid terrain for " .. samType .. " near its site - placing at random")
        end
    end

    if not pos then
        -- Pick a random target aerodrome and position SAM site near it
        local aerodromes = state.battlefield.targetAerodromes
        local aerodrome = aerodromes[math.random(#aerodromes)]

        -- Position SAM sites closer to aerodrome than frontline units
        -- Heavier SAMs positioned closer to protect the aerodrome
        local minDist = 5000 -- 5 km minimum from aerodrome
        local maxDist = 30000 -- 30 km max
        if samType == "SA10" or samType == "SA11" then
            maxDist = 15000 -- Longer range SAMs closer to protect the aerodrome
        end

        pos, units = findAirDefenseLayout(aerodrome, minDist, maxDist, 3000, buildUnits)
    end

    if not pos then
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

-- Heading (radians) from pos toward the threat axis: across the frontline
-- toward ISAF, or toward the home airbase in regions without a frontline
function BattlefieldGeneration:threatFacing(pos)
    local state = OperationInfinity.state
    local approachDir = state.battlefield.frontline.approachDir
    if approachDir then
        return math.atan2(-approachDir.y, -approachDir.x)
    end
    local home = state.homeAirbase
    return math.atan2(home.y - pos.y, home.x - pos.x)
end

-- Spread count positions evenly on a circle of radius around center, from a
-- random start angle, each nudged by up to the given jitter. A position on
-- forest or water is re-rolled up to attempts times, each retry pulled in by
-- shrink (a fraction of the radius) toward the open ground the site center
-- was validated on; findValidLayout rejects the layout if one is still invalid.
local function ringPositions(center, count, radius, radiusJitter, angleJitter, attempts, shrink)
    local positions = {}
    local startAngle = math.random() * 2 * math.pi
    for i = 1, count do
        local slotAngle = startAngle + (i - 1) * 2 * math.pi / count
        for attempt = 1, attempts or 1 do
            local scale = 1 - (attempt - 1) * (shrink or 0)
            local angle = slotAngle + (math.random() - 0.5) * 2 * angleJitter
            local r = (radius + (math.random() - 0.5) * 2 * radiusJitter) * scale
            positions[i] = { x = center.x + r * math.cos(angle), y = center.y + r * math.sin(angle) }
            if Terrain:isValidUnitPosition(positions[i]) then
                break
            end
        end
    end
    return positions
end

-- Launchers (launcher = true in the template) ring the site at the radius in
-- UnitTemplates.SAMLauncherRings; radars and command posts cluster at its center
function BattlefieldGeneration:buildSAMUnits(samType, template, center)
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
    local function addUnits(types, positions)
        for i, unitType in ipairs(types) do
            units[#units + 1] = {
                type = unitType,
                x = positions[i].x,
                y = positions[i].y,
                heading = facing + (math.random() - 0.5) * 2 * SAM_HEADING_VARIANCE_RADIANS,
                skill = "Excellent",
            }
        end
    end
    addUnits(coreTypes, corePositions)
    addUnits(launcherTypes, launcherPositions)

    return units
end

-- =============================================================================
-- EARLY WARNING RADARS
-- =============================================================================

-- Lay out an EWR template's units in a row east of candidate
local function buildEWRLayout(template, candidate)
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

-- Find dry ground no steeper than maxSlope degrees for an EWR near aerodrome.
-- The group center check samples 50 m out and maxUnitSlope samples around
-- each radar. Returns the position and units, or nil.
local function findEWRLayout(aerodrome, template, maxSlope)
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

-- Place an EWR on every battlefield. Tries every target aerodrome, starting
-- at a random one, at each slope limit in EWR_FALLBACK_MAX_SLOPES_DEGREES.
-- If all fail, places it near a random target aerodrome without terrain
-- checks. Always returns a position and units.
local function findGuaranteedEWRLayout(aerodromes, template)
    local firstIndex = math.random(#aerodromes)
    for _, maxSlope in ipairs(EWR_FALLBACK_MAX_SLOPES_DEGREES) do
        for offset = 0, #aerodromes - 1 do
            local aerodrome = aerodromes[(firstIndex + offset - 1) % #aerodromes + 1]
            local pos, units = findEWRLayout(aerodrome, template, maxSlope)
            if pos then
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

    local aerodrome = aerodromes[firstIndex]
    local angle = math.random() * 2 * math.pi
    local distance = EWR_MIN_DISTANCE_METERS + math.random() * (EWR_MAX_DISTANCE_METERS - EWR_MIN_DISTANCE_METERS)
    local pos = {
        x = aerodrome.x + distance * math.cos(angle),
        y = aerodrome.y + distance * math.sin(angle),
    }
    log("WARNING: No valid terrain for the first EWR - placing it without terrain checks")
    return pos, buildEWRLayout(template, pos)
end

function BattlefieldGeneration:generateEWRsBatched(onComplete)
    local config = OperationInfinity.config
    local state = OperationInfinity.state

    local samCounts = config.samCounts[state.difficulty]
    local ewrCountRange = nil

    if samCounts and samCounts.EWR then
        ewrCountRange = samCounts.EWR
    else
        ewrCountRange = { 1, 2 }
    end

    local samTemplates = UnitTemplates.SAMSites[state.difficulty]
    local ewrTemplate = nil

    if samTemplates and samTemplates.EWR then
        ewrTemplate = samTemplates.EWR
    else
        ewrTemplate = { { type = "1L13 EWR", count = 1 } }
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

            if not pos then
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

-- =============================================================================
-- AIRBASE SHORAD
-- =============================================================================

-- Batched version of generateAirbaseSHORAD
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

function BattlefieldGeneration:generateAirbaseSHORADSite(aerodrome, template)
    -- Position SHORAD close to the airbase (1-3 km) to defend against low-level attacks
    local minDist = 1000 -- 1 km minimum
    local maxDist = 3000 -- 3 km maximum

    -- Apply template randomization and position in a defensive formation
    local randomizedTemplate = Formations:randomizeTemplate(template)
    local facing = BattlefieldGeneration:threatFacing(aerodrome)
    local function buildUnits(candidate)
        return Formations:buildPlatoonUnits(randomizedTemplate, candidate, {
            formation = Formations.FormationType.WEDGE,
            facing = facing,
            spacing = 40,
        })
    end

    -- Try multiple positions to find valid terrain
    local pos, units = nil, nil
    local maxPositionAttempts = 5

    for attempt = 1, maxPositionAttempts do
        local angle = math.random() * 2 * math.pi
        local distance = minDist + math.random() * (maxDist - minDist)

        local initialPos = {
            x = aerodrome.x + distance * math.cos(angle),
            y = aerodrome.y + distance * math.sin(angle),
        }

        -- Validate terrain - SHORAD needs reasonably flat ground
        local validPos, validUnits = Terrain:findValidLayout(initialPos, 500, buildUnits, {
            maxSlope = 12,
        })

        if validPos then
            pos, units = validPos, validUnits
            break
        end
    end

    if not pos then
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

-- =============================================================================
-- FRONTLINE FIRE CONTROL
-- Runs during the mission after generation
-- =============================================================================

-- True when every Erusea platoon an ISAF platoon fires at is destroyed
local function allFireTargetsDestroyed(vGroup)
    for _, target in ipairs(vGroup.fireTargets) do
        if not target.destroyed then
            return false
        end
    end
    return true
end

-- Stop an ISAF platoon firing once its Erusea platoons are gone, so it does
-- not shell empty ground. Clearing fireAtPoint also keeps it off on respawn.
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

function BattlefieldGeneration:updateFireTargets()
    local config = OperationInfinity.config
    local wanderRadius = config.frontline.fireTargetWanderRadius
    local updated = 0

    for _, vGroup in ipairs(Virtualization.state.virtualGroups) do
        ceaseFireIfTargetsDestroyed(vGroup)
        -- Only update spawned frontline groups with fireAtPoint
        if vGroup.isSpawned and vGroup.options.fireAtPoint then
            local groupName = vGroup.spawnedGroupName
            if string.find(groupName, "ISAF%-F") or string.find(groupName, "Erusea%-F") then
                local group = Group.getByName(groupName)
                if group and group:isExist() then
                    -- Random offset from the group's original fire target, not
                    -- its own position (which would make it shell itself)
                    local fireTarget = vGroup.options.fireAtPoint
                    local angle = math.random() * 2 * math.pi
                    local distance = math.random() * wanderRadius
                    local newX = fireTarget.x + distance * math.cos(angle)
                    local newY = fireTarget.y + distance * math.sin(angle)

                    local task = {
                        id = "FireAtPoint",
                        params = {
                            x = newX,
                            y = newY,
                            radius = vGroup.options.fireAtPoint.radius or 50,
                            expendQty = vGroup.options.fireAtPoint.expendQty or 200,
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
