-- =============================================================================
-- SCENARIOS
-- The tasking types. Each scenario is a table Tasking dispatches to:
--
--   name        Join Tasking label
--   categories  flight categories it suits: { fixed = true, rotary = true }
--   spawn(self, tasking)            returns the spawned scene (Ground.newResult)
--                                   or nil when the site does not fit
--   brief(self, tasking)            the JTAC's check-in brief
--   marks(self, tasking)            optional: smoke marks { { point, color } };
--                                   default green on the friendlies, red on
--                                   the enemy
--   update(self, tasking, now)      optional, every 5 s: returns an outcome
--                                   (Tasking.EndReason) and the JTAC's call, or
--                                   nil to continue. Without it, the default
--                                   success rule applies.
--   fastUpdate(self, tasking, now)  optional, every second
--   onPlayerShot(self, tasking)     optional: an assigned flight fired
--   onFriendlyHit(self, tasking)    optional: a player hit a friendly
--   onManpadsLaunch(self, tasking)  optional: the MANPADS fired
--
-- tasking.progress holds each scenario's own state. spawned.laserOff stops the
-- JTAC's laser.
-- =============================================================================

if _G.ScenariosLoaded then
    env.info("[Scenarios] Script already loaded, skipping")
    return
end
_G.ScenariosLoaded = true

Scenarios = {}

local log = Logging:create("Scenarios")

local SUCCESS = "success"
local FAILED = "failed"

-- The JTAC rounds the friendlies' range estimate
local ESTIMATE_ROUNDING_METERS = 100
local METERS_PER_FOOT = 0.3048
local METERS_PER_KILOMETER = 1000
local FULL_CIRCLE_DEGREES = 360
local HEADING_ROUNDING_DEGREES = 10
local ROADS = "roads"

-- An assigned flight this close to the scene is on station. Scenarios that
-- wait for the flight (cache withdrawal, squirters breaking, IED emplacers'
-- hostile intent, the mortar clock) start when it arrives.
local ON_STATION_METERS = 10000

local function rounded(value, step)
    return math.floor(value / step + 0.5) * step
end

local function header(tasking, situation)
    local slot = tasking.slot
    return string.format("%s, %.2f %s. %s", slot.callsign, slot.frequency, slot.modulationName, situation)
end

local function laserLine(tasking)
    local keyUnits = Tasking:keyUnitDescription(tasking)
    if #keyUnits == 0 then
        return nil
    end
    return "Priority targets: "
        .. table.concat(keyUnits, ", ")
        .. ". Laser on priority targets, code "
        .. OperationOverwatch.config.laserCode
        .. "."
end

local function estimatedDismounts(tasking)
    return EnemyForce:countRole(tasking.force, EnemyForce.Role.RIFLEMAN)
        + EnemyForce:countRole(tasking.force, EnemyForce.Role.RPG)
end

-- "taking fire from an estimated 8 dismounts in compounds, 045 true, 600 meters"
local function contactLine(tasking, from, to, inCompound)
    return string.format(
        "an estimated %d dismounts %s, %03d true, %d meters",
        estimatedDismounts(tasking),
        inCompound and "in compounds" or "in the fields",
        Sites:bearingDegrees(from, to),
        rounded(Spatial:getDistance2D(from, to), ESTIMATE_ROUNDING_METERS)
    )
end

local function finishLines(tasking, lines)
    if tasking.samWarning then
        lines[#lines + 1] = "Reports of a SAM team in the area."
    end
    return table.concat(lines, "\n")
end

local function unitPoint(name)
    local unit = Unit.getByName(name)
    if not (unit and unit:isExist() and unit:getLife() > 0) then
        return nil
    end
    local p = unit:getPoint()
    return { x = p.x, y = p.z }
end

-- Living units among names, as { name, point }
local function livingUnits(names)
    local living = {}
    for _, name in ipairs(names) do
        local point = unitPoint(name)
        if point then
            living[#living + 1] = { name = name, point = point }
        end
    end
    return living
end

local function anyDead(names)
    return #livingUnits(names) < #names
end

-- The nearest point on a road within maxDistance of point, or nil
local function roadPointNear(point, maxDistance)
    local x, y = land.getClosestPointOnRoads(ROADS, point.x, point.y)
    if not (x and y) then
        return nil
    end
    local road = { x = x, y = y }
    if Spatial:getDistance2D(road, point) > maxDistance then
        return nil
    end
    return road
end

-- A heading in degrees from one map point to another, rounded to 10
local function roundedHeading(from, to, jitterDegrees)
    local heading = Sites:bearingDegrees(from, to) + (math.random() * 2 - 1) * (jitterDegrees or 0)
    return rounded(heading, HEADING_ROUNDING_DEGREES) % FULL_CIRCLE_DEGREES
end

local function headingDifference(a, b)
    local difference = math.abs(a - b) % FULL_CIRCLE_DEGREES
    return math.min(difference, FULL_CIRCLE_DEGREES - difference)
end

local function enemyGroupNames(spawned)
    local names = {}
    for _, name in ipairs(spawned.groupNames) do
        if name:find("-Enemy", 1, true) then
            names[#names + 1] = name
        end
    end
    return names
end

-- -----------------------------------------------------------------------------
-- Troops in Contact: Firefight
-- -----------------------------------------------------------------------------

Scenarios.firefight = {
    name = "Troops in Contact",
    categories = { fixed = true, rotary = true },
}

function Scenarios.firefight:spawn(tasking)
    return Firefight:spawn(tasking)
end

function Scenarios.firefight:brief(tasking)
    local spawned = tasking.spawned
    local lines = {
        header(tasking, "Troops in contact."),
        "Friendlies: "
            .. Tasking:formatGrid(spawned.friendlyCenter)
            .. (spawned.friendlyInCompound and ", holding a compound" or ", in the fields")
            .. ", marked by green smoke.",
        -- Friendlies cannot see the shooters at these ranges, so the count and
        -- the mark are estimates
        "Friendlies taking fire from "
            .. contactLine(tasking, spawned.friendlyCenter, spawned.enemyCenter, spawned.enemyInCompound)
            .. ". Friendlies cannot see the shooters. Red smoke marks the approximate enemy position.",
    }
    lines[#lines + 1] = laserLine(tasking)
    if tasking.samWarning then
        lines[#lines + 1] = "Reports of a SAM team in the area."
    end
    lines[#lines + 1] = "Cleared hot on the enemy position. Do not engage within 100 meters of friendlies."
    return table.concat(lines, "\n")
end

-- -----------------------------------------------------------------------------
-- Troops in Contact: Convoy Ambush
-- A convoy is stopped on a road after an IED disables its lead vehicle. When
-- the enemy breaks, the convoy drives on, and the tasking ends when it
-- arrives.
-- -----------------------------------------------------------------------------

local CONVOY_ROAD_DISTANCE_METERS = 3000
local CONVOY_DESTINATION_MIN_METERS = 3000
local CONVOY_DESTINATION_MAX_METERS = 5000
-- The road path must be at least this long, so the convoy has somewhere to go
local CONVOY_TRIP_MIN_METERS = 1500
local CONVOY_DESTINATION_ATTEMPTS = 10
local CONVOY_AMBUSH_MIN_METERS = 300
local CONVOY_AMBUSH_MAX_METERS = 700
local CONVOY_SPACING_METERS = 25
local CONVOY_SPEED_MPS = 10
local CONVOY_ARRIVAL_METERS = 200
-- DCS ground AI can stall on roads (docs/recipes/convoy-route.md), so the
-- tasking also ends this long after the convoy moves off.
-- TODO(dcs): check how long the trip takes and whether the convoy stalls.
local CONVOY_TIMEOUT_SECONDS = 900
-- trigger.action.effectSmokeBig preset 1: small smoke and fire
local IED_SMOKE_PRESET = 1
local IED_SMOKE_DENSITY = 0.5
Scenarios.convoyVehicles = {
    lead = "MaxxPro_MRAP",
    cargo = { "M 818", "M 818", "M978 HEMTT Tanker" },
    escort = { "CHAP_MATV", "MaxxPro_MRAP" },
}

Scenarios.convoy = {
    name = "Convoy Ambush",
    categories = { fixed = true, rotary = true },
}

local function convoyRoute(start)
    for _ = 1, CONVOY_DESTINATION_ATTEMPTS do
        local candidate = Sites:pickPointNear(start, CONVOY_DESTINATION_MIN_METERS, CONVOY_DESTINATION_MAX_METERS)
        local destination = candidate and roadPointNear(candidate, CONVOY_ROAD_DISTANCE_METERS)
        if destination then
            local path = land.findPathOnRoads(ROADS, start.x, start.y, destination.x, destination.y)
            local finish = path and path[#path]
            if finish and Spatial:getDistance2D(start, finish) >= CONVOY_TRIP_MIN_METERS then
                -- The first step along the road sets the convoy's facing
                local step = path[2] or finish
                return { x = finish.x, y = finish.y }, { x = step.x, y = step.y }
            end
        end
    end
    return nil
end

function Scenarios.convoy:spawn(tasking)
    local prefix = "OW-T" .. tasking.id
    local start = roadPointNear(tasking.center, CONVOY_ROAD_DISTANCE_METERS)
    if not start then
        log(prefix .. ": no road near the site")
        return nil
    end
    local destination, nextPoint = convoyRoute(start)
    if not destination then
        log(prefix .. ": no road route from the ambush point")
        return nil
    end
    local enemyCenter, enemyCover = Firefight:enemyPosition(start, CONVOY_AMBUSH_MIN_METERS, CONVOY_AMBUSH_MAX_METERS)
    if not enemyCenter then
        return nil
    end

    local result = Ground.newResult({
        friendlyCenter = start,
        enemyCenter = enemyCenter,
        gridPoint = start,
        enemyInCompound = enemyCover ~= nil,
        destination = destination,
        effectNames = {},
    })

    -- Vehicles in a column behind the lead, along the road's first step
    local facing = Ground.facing(start, nextPoint)
    local specs = { { type = Scenarios.convoyVehicles.lead } }
    for _, vehicleType in ipairs(Scenarios.convoyVehicles.cargo) do
        specs[#specs + 1] = { type = vehicleType }
    end
    specs[#specs + 1] = { type = Scenarios.convoyVehicles.escort[math.random(#Scenarios.convoyVehicles.escort)] }
    local friendlyAim = Ground.aimPointShortOf(start, enemyCenter)
    local _, data = Ground.spawnFriendlies(result, prefix .. "-Convoy", start, facing, {
        specs = specs,
        fireAt = friendlyAim,
    })
    for i, unit in ipairs(data.units) do
        local back = Sites:offset(start, facing + math.pi, (i - 1) * CONVOY_SPACING_METERS)
        unit.x, unit.y = back.x, back.y
    end
    result.convoyGroupName = data.name

    local smokeName = prefix .. "-IED"
    trigger.action.effectSmokeBig(
        { x = start.x, y = land.getHeight(start), z = start.y },
        IED_SMOKE_PRESET,
        IED_SMOKE_DENSITY,
        smokeName
    )
    result.effectNames[#result.effectNames + 1] = smokeName

    local fireGroupId = Ground.spawnEnemy(result, prefix .. "-Enemy", tasking.force, enemyCenter, {
        fireAt = Ground.aimPointShortOf(enemyCenter, start),
        cover = enemyCover,
        facing = facing + math.pi,
    })
    Ground.spawnJtac(result, prefix .. "-JTAC", tasking.slot, enemyCenter, fireGroupId)
    tasking.progress.phase = "contact"
    log(string.format("%s: convoy of %d at the ambush point", prefix, #data.units))
    return result
end

function Scenarios.convoy:brief(tasking)
    local spawned = tasking.spawned
    local lines = {
        header(tasking, "Convoy ambushed."),
        "Convoy: "
            .. Tasking:formatGrid(spawned.friendlyCenter)
            .. ", stopped on the road after an IED hit the lead vehicle, marked by green smoke.",
        "Convoy taking fire from "
            .. contactLine(tasking, spawned.friendlyCenter, spawned.enemyCenter, spawned.enemyInCompound)
            .. ". Red smoke marks the approximate enemy position.",
    }
    lines[#lines + 1] = laserLine(tasking)
    lines[#lines + 1] = "Once the enemy breaks, the convoy continues to "
        .. Tasking:formatGrid(spawned.destination)
        .. ". Stay with it until it arrives."
    if tasking.progress.phase == "moving" then
        lines[#lines + 1] = "Enemy is broken. Convoy is moving."
    end
    return finishLines(tasking, lines)
end

function Scenarios.convoy:update(tasking, now)
    local spawned = tasking.spawned
    local progress = tasking.progress
    if progress.phase == "contact" then
        if not Tasking:isSuccessful(tasking) then
            return nil
        end
        progress.phase = "moving"
        progress.movingSince = now
        spawned.fireGroups = {}
        spawned.laserOff = true
        for _, name in ipairs(spawned.effectNames) do
            trigger.action.effectSmokeStop(name)
        end
        local route = { spawned.friendlyCenter, spawned.destination }
        Ground.drive(spawned.convoyGroupName, route, "On Road", CONVOY_SPEED_MPS)
        Tasking:messageAssigned(
            tasking,
            tasking.slot.callsign
                .. ": Good effects, enemy is broken. Convoy is moving to "
                .. Tasking:formatGrid(spawned.destination)
                .. ". Escort it in."
        )
        Tasking:removeGroupsLater(enemyGroupNames(spawned))
        return nil
    end

    for _, unit in ipairs(livingUnits(spawned.friendlyUnitNames)) do
        if Spatial:getDistance2D(unit.point, spawned.destination) <= CONVOY_ARRIVAL_METERS then
            return SUCCESS, "Convoy is at its destination. Thanks for the escort. Tasking complete."
        end
    end
    if now - progress.movingSince >= CONVOY_TIMEOUT_SECONDS then
        return SUCCESS, "Convoy is clear of the ambush area. Thanks for the escort. Tasking complete."
    end
    return nil
end

-- -----------------------------------------------------------------------------
-- Show of Force
-- Fighting-age males mass near a patrol. A low pass over the named point on
-- the run-in heading disperses them. Releasing weapons fails the tasking.
-- -----------------------------------------------------------------------------

local CROWD_DISTANCE_MIN_METERS = 200
local CROWD_DISTANCE_MAX_METERS = 400
-- The run-in heading is within this of the bearing from the patrol to the
-- crowd, so the pass comes over the friendlies
local RUN_IN_JITTER_DEGREES = 30
local PASS_RADIUS_METERS = 500
local PASS_HEADING_TOLERANCE_DEGREES = 30
-- One call per pass: a unit's next pass counts after this long
local PASS_COOLDOWN_SECONDS = 15
local CROWD_DISPERSE_METERS = 1500
local CROWD_DISPERSE_SPEED_MPS = 5
-- Maximum height above the point, by flight category
Scenarios.showOfForceMaxHeightFeet = { fixed = 1000, rotary = 300 }

Scenarios.showOfForce = {
    name = "Show of Force",
    categories = { fixed = true, rotary = true },
}

function Scenarios.showOfForce:spawn(tasking)
    local prefix = "OW-T" .. tasking.id
    local friendlyCenter, friendlyCover = Firefight:friendlyPosition(tasking.center)
    local crowdCenter, crowdCover =
        Firefight:enemyPosition(friendlyCenter, CROWD_DISTANCE_MIN_METERS, CROWD_DISTANCE_MAX_METERS)
    if not crowdCenter then
        return nil
    end
    local result = Ground.newResult({
        friendlyCenter = friendlyCenter,
        enemyCenter = crowdCenter,
        gridPoint = friendlyCenter,
        friendlyInCompound = friendlyCover ~= nil,
        laserOff = true,
    })
    local towardCrowd = Ground.facing(friendlyCenter, crowdCenter)
    Ground.spawnFriendlies(result, prefix .. "-Friendly", friendlyCenter, towardCrowd, { cover = friendlyCover })
    Ground.spawnEnemy(result, prefix .. "-Enemy", tasking.force, crowdCenter, {
        holdFire = true,
        cover = crowdCover,
        facing = towardCrowd + math.pi,
    })
    Ground.spawnJtac(result, prefix .. "-JTAC", tasking.slot, crowdCenter, nil)

    local progress = tasking.progress
    progress.runInHeading = roundedHeading(friendlyCenter, crowdCenter, RUN_IN_JITTER_DEGREES)
    progress.maxHeightFeet = Scenarios.showOfForceMaxHeightFeet[tasking.flightCategory]
    progress.lastPositions = {}
    progress.cooldownUntil = {}
    progress.escalated = false
    return result
end

function Scenarios.showOfForce:marks(tasking)
    return {
        { point = tasking.spawned.friendlyCenter, color = trigger.smokeColor.Green },
        { point = tasking.spawned.enemyCenter, color = trigger.smokeColor.White },
    }
end

function Scenarios.showOfForce:brief(tasking)
    local spawned = tasking.spawned
    local progress = tasking.progress
    if progress.escalated then
        return table.concat({
            header(tasking, "Troops in contact."),
            "The crowd at "
                .. Tasking:formatGrid(spawned.enemyCenter)
                .. " opened fire on the patrol at "
                .. Tasking:formatGrid(spawned.friendlyCenter)
                .. ", marked by green smoke.",
            "Cleared hot on the crowd position. Do not engage within 100 meters of friendlies.",
        }, "\n")
    end
    local lines = {
        header(tasking, "Request show of force."),
        "Friendlies: "
            .. Tasking:formatGrid(spawned.friendlyCenter)
            .. (spawned.friendlyInCompound and ", holding a compound" or ", in the fields")
            .. ", marked by green smoke.",
        string.format(
            "An estimated %d fighting-age males are massing %03d true, %d meters from friendlies. "
                .. "White smoke marks the point.",
            estimatedDismounts(tasking),
            Sites:bearingDegrees(spawned.friendlyCenter, spawned.enemyCenter),
            rounded(Spatial:getDistance2D(spawned.friendlyCenter, spawned.enemyCenter), ESTIMATE_ROUNDING_METERS)
        ),
        string.format(
            "Show of force over the white smoke, run-in heading %03d, below %d feet. Pass within %d meters.",
            progress.runInHeading,
            progress.maxHeightFeet,
            PASS_RADIUS_METERS
        ),
        "No weapons release. Not cleared to engage.",
    }
    return finishLines(tasking, lines)
end

-- The closest point to target on the line through a and b, and its fraction
-- along the segment from a to b. nil when a and b are the same point.
local function closestOnLine(a, b, target)
    local dx, dy = b.x - a.x, b.y - a.y
    local lengthSquared = dx * dx + dy * dy
    if lengthSquared == 0 then
        return nil
    end
    local fraction = ((target.x - a.x) * dx + (target.y - a.y) * dy) / lengthSquared
    return { x = a.x + dx * fraction, y = a.y + dy * fraction }, fraction
end

-- Judge one sampled step of an aircraft against the pass rules. A pass is
-- judged on the step that contains the aircraft's closest approach to the
-- point. Returns nil when this step does not, or the approach is outside the
-- pass radius; otherwise true for a good pass, or false and the JTAC's
-- correction.
function Scenarios.showOfForce:judgePass(tasking, from, to)
    local progress = tasking.progress
    local passPoint = tasking.spawned.enemyCenter
    local closest, fraction = closestOnLine(from, to, passPoint)
    local approachIsInStep = closest ~= nil and fraction > 0 and fraction < 1
    if not approachIsInStep then
        return nil
    end
    if Spatial:getDistance2D(closest, passPoint) > PASS_RADIUS_METERS then
        return nil
    end
    local altitude = from.alt + (to.alt - from.alt) * fraction
    local heightFeet = (altitude - land.getHeight(passPoint)) / METERS_PER_FOOT
    local heading = Sites:bearingDegrees(from, to)
    if heightFeet > progress.maxHeightFeet then
        return false,
            string.format(
                "Negative effect, you were %d feet. Below %d feet, make another pass.",
                rounded(heightFeet, 50),
                progress.maxHeightFeet
            )
    end
    if headingDifference(heading, progress.runInHeading) > PASS_HEADING_TOLERANCE_DEGREES then
        return false,
            string.format("Negative effect, wrong direction. Run in on %03d, make another pass.", progress.runInHeading)
    end
    return true
end

function Scenarios.showOfForce:fastUpdate(tasking, now)
    local progress = tasking.progress
    if progress.escalated then
        return nil
    end
    for _, unit in ipairs(Tasking:assignedUnits(tasking)) do
        local name = unit:getName()
        local p = unit:getPoint()
        local position = { x = p.x, y = p.z, alt = p.y }
        local previous = progress.lastPositions[name]
        progress.lastPositions[name] = position
        local isCoolingDown = (progress.cooldownUntil[name] or 0) > now
        if previous and not isCoolingDown then
            local good, correction = self:judgePass(tasking, previous, position)
            if good ~= nil then
                progress.cooldownUntil[name] = now + PASS_COOLDOWN_SECONDS
            end
            if good then
                self:disperse(tasking)
                return SUCCESS, "Good show of force. The crowd is dispersing. Tasking complete."
            elseif good == false then
                Tasking:messageAssigned(tasking, tasking.slot.callsign .. ": " .. correction)
            end
        end
    end
    return nil
end

function Scenarios.showOfForce:disperse(tasking)
    local spawned = tasking.spawned
    local away = Ground.facing(spawned.friendlyCenter, spawned.enemyCenter)
    local destination = Sites:offset(spawned.enemyCenter, away, CROWD_DISPERSE_METERS)
    for _, name in ipairs(enemyGroupNames(spawned)) do
        Ground.drive(name, { destination }, "Off Road", CROWD_DISPERSE_SPEED_MPS)
    end
end

function Scenarios.showOfForce:update(tasking)
    if tasking.progress.escalated then
        return self:escalatedUpdate(tasking)
    end
    if anyDead(tasking.spawned.enemyUnitNames) then
        return FAILED, "Civilians reported killed at the show of force point. Tasking failed."
    end
    return nil
end

function Scenarios.showOfForce:escalatedUpdate(tasking)
    if Tasking:isSuccessful(tasking) then
        return SUCCESS, "Good effects. Enemy is broken and withdrawing. Tasking complete."
    end
    return nil
end

function Scenarios.showOfForce:onPlayerShot(tasking)
    if tasking.progress.escalated then
        return nil
    end
    return FAILED, "Abort, abort! Weapons release on a show of force. Tasking failed."
end

-- A MANPADS launch makes the crowd open fire: the tasking becomes a firefight
function Scenarios.showOfForce:onManpadsLaunch(tasking)
    local spawned = tasking.spawned
    local progress = tasking.progress
    if progress.escalated then
        return
    end
    progress.escalated = true
    spawned.laserOff = false
    local fireName = spawned.groups["-Fire"]
    if fireName then
        local aim = Ground.aimPointShortOf(spawned.enemyCenter, spawned.friendlyCenter)
        Ground.setRoe(fireName, Ground.ROE_OPEN_FIRE)
        Ground.fireAt(fireName, aim)
        spawned.fireGroups[#spawned.fireGroups + 1] = { name = fireName, aim = aim }
    end
    local friendlyName = spawned.groupNames[1]
    local friendlyAim = Ground.aimPointShortOf(spawned.friendlyCenter, spawned.enemyCenter)
    Ground.fireAt(friendlyName, friendlyAim)
    spawned.fireGroups[#spawned.fireGroups + 1] = { name = friendlyName, aim = friendlyAim }
    Tasking:messageAssigned(
        tasking,
        tasking.slot.callsign
            .. ": The crowd has opened fire on the patrol. Troops in contact. Cleared hot on the crowd position."
    )
    log("Tasking " .. tasking.id .. ": show of force escalated to a firefight")
end

-- -----------------------------------------------------------------------------
-- Cache Destruction
-- Friendlies found a weapons cache in a compound. When a flight is on
-- station they withdraw past a safe distance, then the JTAC clears the
-- attack. Destroying the cache sets off secondaries. Destroying it early, or
-- hitting the friendlies, fails the tasking.
-- -----------------------------------------------------------------------------

local CACHE_OFFSET_METERS = 15
local CACHE_PLACEMENT_ATTEMPTS = 20
local CACHE_CLEARANCE_METERS = 6
local CACHE_SAFE_DISTANCE_METERS = 500
local CACHE_WITHDRAW_DISTANCE_METERS = 900
local CACHE_WITHDRAW_SPEED_MPS = 4
-- The JTAC clears the attack this long after the withdrawal starts, even if
-- a friendly unit lags behind.
-- TODO(dcs): check how long the patrol takes to walk 500 m.
local CACHE_WITHDRAW_TIMEOUT_SECONDS = 300
local CACHE_PROBE_MIN_METERS = 400
local CACHE_PROBE_MAX_METERS = 900
local SECONDARY_COUNT = { min = 5, max = 9 }
local SECONDARY_INTERVAL_SECONDS = { min = 1, max = 4 }
local SECONDARY_SPREAD_METERS = 30
local SECONDARY_POWER = { min = 20, max = 150 }
-- A camouflaged ammunition pile; the FARP Pasab ammo dump is the same static
Scenarios.cacheStatic = { type = "FARP Ammo Dump Coating", category = "Fortifications", shape_name = "SetkaKP" }

Scenarios.cache = {
    name = "Cache Destruction",
    categories = { fixed = true, rotary = true },
}

local function cachePoint(center)
    for _ = 1, CACHE_PLACEMENT_ATTEMPTS do
        local point = Spatial:randomPointInRadius(center, CACHE_OFFSET_METERS)
        if Sites:isClear(point, CACHE_CLEARANCE_METERS) then
            return point
        end
    end
    return center
end

function Scenarios.cache:spawn(tasking)
    local config = OperationOverwatch.config
    local prefix = "OW-T" .. tasking.id
    local friendlyCenter, friendlyCover = Firefight:friendlyPosition(tasking.center, 1)
    local enemyCenter, enemyCover =
        Firefight:enemyPosition(friendlyCenter, CACHE_PROBE_MIN_METERS, CACHE_PROBE_MAX_METERS)
    if not enemyCenter then
        return nil
    end
    local awayFromEnemy = Ground.facing(enemyCenter, friendlyCenter)
    -- Straight away from the enemy, or any valid point at that distance
    local awayPoint = Sites:offset(friendlyCenter, awayFromEnemy, CACHE_WITHDRAW_DISTANCE_METERS)
    ---@type table?
    local withdrawPoint = awayPoint
    if not Sites:isValidPoint(awayPoint) then
        local distance = CACHE_WITHDRAW_DISTANCE_METERS
        withdrawPoint = Sites:pickPointNear(friendlyCenter, distance, distance)
    end
    if not withdrawPoint then
        return nil
    end

    local cacheAt = cachePoint(friendlyCenter)
    local result = Ground.newResult({
        friendlyCenter = friendlyCenter,
        enemyCenter = enemyCenter,
        cacheCenter = cacheAt,
        withdrawPoint = withdrawPoint,
        gridPoint = friendlyCenter,
        friendlyInCompound = friendlyCover ~= nil,
        enemyInCompound = enemyCover ~= nil,
        laserOff = true,
    })
    local cacheName =
        Ground.spawnStatic(result, config.redCountryId, prefix .. "-Cache", cacheAt, 0, Scenarios.cacheStatic)
    if not cacheName then
        return nil
    end
    result.cacheName = cacheName

    local towardEnemy = Ground.facing(friendlyCenter, enemyCenter)
    local friendlyAim = Ground.aimPointShortOf(friendlyCenter, enemyCenter)
    local _, friendlyData = Ground.spawnFriendlies(result, prefix .. "-Friendly", friendlyCenter, towardEnemy, {
        fireAt = friendlyAim,
        cover = friendlyCover,
    })
    result.friendlyGroupName = friendlyData.name
    Ground.spawnEnemy(result, prefix .. "-Enemy", tasking.force, enemyCenter, {
        fireAt = Ground.aimPointShortOf(enemyCenter, friendlyCenter),
        cover = enemyCover,
        facing = towardEnemy + math.pi,
    })
    -- The cache is the only key target
    result.keyUnitNames = { cacheName }
    Ground.spawnJtac(result, prefix .. "-JTAC", tasking.slot, cacheAt, nil)
    tasking.progress.phase = "holding"
    return result
end

function Scenarios.cache:marks(tasking)
    if tasking.progress.phase == "cleared" then
        return { { point = tasking.spawned.cacheCenter, color = trigger.smokeColor.Red } }
    end
    return { { point = tasking.spawned.friendlyCenter, color = trigger.smokeColor.Green } }
end

function Scenarios.cache:brief(tasking)
    local spawned = tasking.spawned
    local phase = tasking.progress.phase
    local lines = {
        header(tasking, "Weapons cache found."),
        "Friendlies found a weapons cache at "
            .. Tasking:formatGrid(spawned.cacheCenter)
            .. (spawned.friendlyInCompound and ", in a compound" or ", in the fields")
            .. ", and cannot carry it out.",
    }
    if phase == "cleared" then
        lines[#lines + 1] = "Friendlies are clear. Red smoke marks the cache. Laser on the cache, code "
            .. OperationOverwatch.config.laserCode
            .. "."
        lines[#lines + 1] = "Cleared hot on the cache."
    else
        lines[#lines + 1] = "Friendlies are marked by green smoke and will withdraw "
            .. CACHE_SAFE_DISTANCE_METERS
            .. " meters once you are on station."
        lines[#lines + 1] = "Enemy probing from "
            .. contactLine(tasking, spawned.friendlyCenter, spawned.enemyCenter, spawned.enemyInCompound)
            .. ". Cleared hot on the probing enemy."
        lines[#lines + 1] = "Hold on the cache until I call friendlies clear."
    end
    return finishLines(tasking, lines)
end

function Scenarios.cache:secondaries(point)
    local count = math.random(SECONDARY_COUNT.min, SECONDARY_COUNT.max)
    local time = timer.getTime()
    for _ = 1, count do
        time = time + math.random(SECONDARY_INTERVAL_SECONDS.min, SECONDARY_INTERVAL_SECONDS.max)
        local at = Spatial:randomPointInRadius(point, SECONDARY_SPREAD_METERS)
        local power = math.random(SECONDARY_POWER.min, SECONDARY_POWER.max)
        timer.scheduleFunction(function()
            trigger.action.explosion({ x = at.x, y = land.getHeight(at), z = at.y }, power)
        end, nil, time)
    end
    log("Cache secondaries: " .. count .. " explosions")
end

function Scenarios.cache:friendliesAreClear(tasking)
    local spawned = tasking.spawned
    for _, unit in ipairs(livingUnits(spawned.friendlyUnitNames)) do
        if Spatial:getDistance2D(unit.point, spawned.cacheCenter) < CACHE_SAFE_DISTANCE_METERS then
            return false
        end
    end
    return true
end

function Scenarios.cache:update(tasking, now)
    local spawned = tasking.spawned
    local progress = tasking.progress
    local slot = tasking.slot

    if not Tasking:objectIsAlive(spawned.cacheName) then
        if progress.phase ~= "cleared" then
            return FAILED, "Cache destroyed with friendlies inside the safe distance. Tasking failed."
        end
        self:secondaries(spawned.cacheCenter)
        return SUCCESS, "Good hits, multiple secondaries! Cache destroyed. Tasking complete."
    end

    if progress.phase == "holding" and Tasking:flightWithin(tasking, spawned.cacheCenter, ON_STATION_METERS) then
        progress.phase = "withdrawing"
        progress.withdrawingSince = now
        -- Stop the patrol's FireAtPoint updates, which would cancel the drive
        local kept = {}
        for _, fireGroup in ipairs(spawned.fireGroups) do
            if fireGroup.name ~= spawned.friendlyGroupName then
                kept[#kept + 1] = fireGroup
            end
        end
        spawned.fireGroups = kept
        Ground.drive(spawned.friendlyGroupName, { spawned.withdrawPoint }, "Off Road", CACHE_WITHDRAW_SPEED_MPS)
        Tasking:messageAssigned(
            tasking,
            slot.callsign .. ": Friendlies are moving out. Hold on the cache until I call friendlies clear."
        )
    elseif progress.phase == "withdrawing" then
        local timedOut = now - progress.withdrawingSince >= CACHE_WITHDRAW_TIMEOUT_SECONDS
        if self:friendliesAreClear(tasking) or timedOut then
            progress.phase = "cleared"
            spawned.laserOff = false
            trigger.action.smoke(
                { x = spawned.cacheCenter.x, y = land.getHeight(spawned.cacheCenter), z = spawned.cacheCenter.y },
                trigger.smokeColor.Red
            )
            Tasking:messageAssigned(
                tasking,
                string.format(
                    "%s: Friendlies are clear. Red smoke on the cache, laser code %d. Cleared hot on the cache.",
                    slot.callsign,
                    OperationOverwatch.config.laserCode
                )
            )
        end
    end
    return nil
end

function Scenarios.cache:onFriendlyHit()
    return FAILED, "Friendlies hit. Tasking failed."
end

-- -----------------------------------------------------------------------------
-- Mortar or Rocket Team
-- A FOB is under indirect fire. Counter-battery radar gives a point of origin
-- after each salvo. The team displaces every few salvos, and the tasking
-- fails when the FOB has taken too many.
-- -----------------------------------------------------------------------------

local MORTAR_DISTANCE_MIN_METERS = 2000
local MORTAR_DISTANCE_MAX_METERS = 3500
local MORTAR_GUARD_SPREAD_METERS = 60
-- Counter-battery error on the point of origin, and the search area the
-- JTAC gives
local POO_ERROR_METERS = 200
local POO_SEARCH_METERS = 500
local SALVO_ROUNDS = 4
local SALVO_RADIUS_METERS = 100
local FIRST_SALVO_DELAY_SECONDS = 30
local SALVO_INTERVAL_SECONDS = 180
local RELOCATE_EVERY_SALVOS = 3
local RELOCATE_MIN_METERS = 800
local RELOCATE_MAX_METERS = 1500
local RELOCATE_SPEED_MPS = 6
-- TODO(dcs): check how long the team takes to move and set up again
local RELOCATE_SECONDS = 240
Scenarios.mortarMaxSalvos = 8

Scenarios.mortar = {
    name = "Mortar Team",
    categories = { fixed = true, rotary = true },
}

function Scenarios.mortar:spawn(tasking)
    local config = OperationOverwatch.config
    local prefix = "OW-T" .. tasking.id
    local fobCenter, fobCover = Firefight:friendlyPosition(tasking.center, 1)
    local mortarCenter, mortarCover =
        Firefight:enemyPosition(fobCenter, MORTAR_DISTANCE_MIN_METERS, MORTAR_DISTANCE_MAX_METERS)
    if not mortarCenter then
        return nil
    end
    local result = Ground.newResult({
        friendlyCenter = fobCenter,
        enemyCenter = mortarCenter,
        gridPoint = fobCenter,
        laserOff = true,
    })
    local towardFob = Ground.facing(mortarCenter, fobCenter)
    Ground.spawnFriendlies(result, prefix .. "-FOB", fobCenter, towardFob + math.pi, { cover = fobCover })

    local specs = Ground.specsForRoles(tasking.force, { EnemyForce.Role.INDIRECT_FIRE })
    local data = Ground.buildGroup(prefix .. "-Enemy-Mortar", mortarCenter, 10, towardFob, specs, { invisible = true })
    if not Ground.spawnTracked(result, config.redCountryId, data, true, specs) then
        return nil
    end
    result.mortarGroupName = data.name
    result.mortarUnitName = data.units[1].name
    result.mortarType = specs[1].type
    -- The guards stay with the tube and hold fire
    Ground.spawnEnemy(result, prefix .. "-Enemy", tasking.force, mortarCenter, {
        holdFire = true,
        cover = mortarCover,
        facing = towardFob,
    })
    Ground.spawnJtac(result, prefix .. "-JTAC", tasking.slot, mortarCenter, data.groupId)
    local progress = tasking.progress
    progress.salvos = 0
    progress.nextSalvoAt = nil
    progress.poo = nil
    return result
end

function Scenarios.mortar:marks(tasking)
    return { { point = tasking.spawned.friendlyCenter, color = trigger.smokeColor.Green } }
end

local function weaponName(tasking)
    return tasking.spawned.mortarType == "2B11 mortar" and "mortar" or "rocket"
end

function Scenarios.mortar:brief(tasking)
    local spawned = tasking.spawned
    local progress = tasking.progress
    local lines = {
        header(tasking, "Troops in contact, indirect fire."),
        "FOB at "
            .. Tasking:formatGrid(spawned.friendlyCenter)
            .. " is taking "
            .. weaponName(tasking)
            .. " fire, marked by green smoke.",
    }
    if progress.poo then
        lines[#lines + 1] = string.format(
            "Last counter-battery point of origin: %s. Search within %d meters.",
            Tasking:formatGrid(progress.poo),
            POO_SEARCH_METERS
        )
    else
        lines[#lines + 1] = "Counter-battery will give a point of origin on the next salvo."
    end
    lines[#lines + 1] = "Find and destroy the "
        .. weaponName(tasking)
        .. " team. They displace after a few salvos. Cleared hot on the "
        .. weaponName(tasking)
        .. " team."
    return finishLines(tasking, lines)
end

function Scenarios.mortar:salvo(tasking, now)
    local spawned = tasking.spawned
    local progress = tasking.progress
    local fobAim = Spatial:randomPointInRadius(spawned.friendlyCenter, Ground.FRIENDLY_SPREAD_METERS)
    Ground.fireAt(spawned.mortarGroupName, fobAim, SALVO_ROUNDS, SALVO_RADIUS_METERS)
    progress.salvos = progress.salvos + 1
    local position = unitPoint(spawned.mortarUnitName) or spawned.enemyCenter
    progress.poo = Spatial:randomPointInRadius(position, POO_ERROR_METERS)
    local text = string.format(
        "%s: Splash, FOB taking %s fire, salvo %d. Counter-battery point of origin %s, search within %d meters.",
        tasking.slot.callsign,
        weaponName(tasking),
        progress.salvos,
        Tasking:formatGrid(progress.poo),
        POO_SEARCH_METERS
    )
    Tasking:messageAssigned(tasking, text)
    log("Tasking " .. tasking.id .. ": salvo " .. progress.salvos)

    if progress.salvos % RELOCATE_EVERY_SALVOS == 0 then
        local newPoint = Sites:pickPointNear(position, RELOCATE_MIN_METERS, RELOCATE_MAX_METERS)
        if newPoint then
            for _, name in ipairs(enemyGroupNames(spawned)) do
                if not name:find("MANPADS", 1, true) then
                    local offset = Spatial:randomPointInRadius(newPoint, MORTAR_GUARD_SPREAD_METERS)
                    Ground.drive(name, { offset }, "Off Road", RELOCATE_SPEED_MPS)
                end
            end
            Tasking:messageAssigned(
                tasking,
                tasking.slot.callsign
                    .. ": Reaper reports the team packing up to displace. Expect a new point of origin."
            )
            progress.nextSalvoAt = now + RELOCATE_SECONDS
            return
        end
    end
    progress.nextSalvoAt = now + SALVO_INTERVAL_SECONDS
end

function Scenarios.mortar:update(tasking, now)
    local spawned = tasking.spawned
    local progress = tasking.progress
    if not Tasking:objectIsAlive(spawned.mortarUnitName) then
        return SUCCESS, "Good effects, indirect fire has stopped. Tasking complete."
    end
    if not progress.nextSalvoAt then
        -- The clock starts when a flight is on station
        if Tasking:flightWithin(tasking, spawned.friendlyCenter, ON_STATION_METERS * 2) then
            progress.nextSalvoAt = now + FIRST_SALVO_DELAY_SECONDS
        end
        return nil
    end
    if now < progress.nextSalvoAt then
        return nil
    end
    if progress.salvos >= Scenarios.mortarMaxSalvos then
        return FAILED, "FOB has taken casualties and the team is still firing. Tasking failed."
    end
    self:salvo(tasking, now)
    return nil
end

-- -----------------------------------------------------------------------------
-- Squirters
-- Insurgent vehicles break contact when a flight is on station and race for
-- a village. Any vehicle that reaches it is off limits and fails the tasking.
-- -----------------------------------------------------------------------------

local VILLAGE_DISTANCE_MIN_METERS = 3000
local VILLAGE_DISTANCE_MAX_METERS = 5000
local VILLAGE_RADIUS_METERS = 150
-- A vehicle this close to the village center is in it
local VILLAGE_ARRIVAL_METERS = 300
local SQUIRTER_SPREAD_METERS = 60
local SQUIRTER_ROUTE_OFFSET_METERS = 150
-- TODO(dcs): check the speed off road through farmland
local SQUIRTER_SPEED_MPS = 9
local SQUIRTER_CALL_SECONDS = 60
local SQUIRTER_PATROL_MIN_METERS = 400
local SQUIRTER_PATROL_MAX_METERS = 700

Scenarios.squirters = {
    name = "Squirters",
    categories = { fixed = true, rotary = true },
}

function Scenarios.squirters:spawn(tasking)
    local config = OperationOverwatch.config
    local prefix = "OW-T" .. tasking.id
    local start = tasking.center
    local village =
        Sites:pickCompoundNear(start, VILLAGE_DISTANCE_MIN_METERS, VILLAGE_DISTANCE_MAX_METERS, VILLAGE_RADIUS_METERS)
    local villageCenter = village and village.center
        or Sites:pickPointNear(start, VILLAGE_DISTANCE_MIN_METERS, VILLAGE_DISTANCE_MAX_METERS)
    local patrolCenter = Sites:pickPointNear(start, SQUIRTER_PATROL_MIN_METERS, SQUIRTER_PATROL_MAX_METERS)
    if not (villageCenter and patrolCenter) then
        return nil
    end
    local result = Ground.newResult({
        friendlyCenter = patrolCenter,
        enemyCenter = start,
        villageCenter = villageCenter,
        gridPoint = start,
        laserOff = true,
        vehicleGroupNames = {},
    })
    local towardVillage = Ground.facing(start, villageCenter)
    Ground.spawnFriendlies(result, prefix .. "-Friendly", patrolCenter, Ground.facing(patrolCenter, start))

    local Role = EnemyForce.Role
    local vehicleGroups = {
        { suffix = "-Technicals", roles = { Role.TECHNICAL }, options = { invisible = true } },
        { suffix = "-Vehicles", roles = { Role.LIGHT_VEHICLE }, options = { invisible = true, holdFire = true } },
    }
    local firstGroupId
    for _, spec in ipairs(vehicleGroups) do
        local specs = Ground.specsForRoles(tasking.force, spec.roles)
        if #specs > 0 then
            local name = prefix .. "-Enemy" .. spec.suffix
            local data = Ground.buildGroup(name, start, SQUIRTER_SPREAD_METERS, towardVillage, specs, spec.options)
            if Ground.spawnTracked(result, config.redCountryId, data, true, specs) then
                result.vehicleGroupNames[#result.vehicleGroupNames + 1] = data.name
                firstGroupId = firstGroupId or data.groupId
            end
        end
    end
    if #result.vehicleGroupNames == 0 then
        return nil
    end
    Ground.spawnManpads(result, prefix .. "-Enemy", tasking.force, start)
    Ground.spawnJtac(result, prefix .. "-JTAC", tasking.slot, start, firstGroupId)
    tasking.progress.phase = "hiding"
    return result
end

function Scenarios.squirters:brief(tasking)
    local spawned = tasking.spawned
    local lines = {
        header(tasking, "Squirters."),
        "Friendlies: " .. Tasking:formatGrid(spawned.friendlyCenter) .. ", marked by green smoke.",
        string.format(
            "%d insurgent vehicles at %s, red smoke, are breaking contact "
                .. "toward the village at %s, %03d true, %.1f km.",
            #spawned.keyUnitNames,
            Tasking:formatGrid(spawned.enemyCenter),
            Tasking:formatGrid(spawned.villageCenter),
            Sites:bearingDegrees(spawned.enemyCenter, spawned.villageCenter),
            Spatial:getDistance2D(spawned.enemyCenter, spawned.villageCenter) / METERS_PER_KILOMETER
        ),
    }
    lines[#lines + 1] = laserLine(tasking)
    lines[#lines + 1] = "Cleared hot on the vehicles. Once they reach the village they are off limits."
    return finishLines(tasking, lines)
end

function Scenarios.squirters:movementCall(tasking)
    local spawned = tasking.spawned
    local nearest, nearestDistance = nil, math.huge
    for _, unit in ipairs(livingUnits(spawned.keyUnitNames)) do
        local distance = Spatial:getDistance2D(unit.point, spawned.villageCenter)
        if distance < nearestDistance then
            nearest, nearestDistance = unit, distance
        end
    end
    if not nearest then
        return
    end
    Tasking:messageAssigned(
        tasking,
        string.format(
            "%s: Lead squirter at %s, %.1f km from the village, %d vehicles remaining.",
            tasking.slot.callsign,
            Tasking:formatGrid(nearest.point),
            nearestDistance / METERS_PER_KILOMETER,
            #livingUnits(spawned.keyUnitNames)
        )
    )
end

function Scenarios.squirters:update(tasking, now)
    local spawned = tasking.spawned
    local progress = tasking.progress
    if progress.phase == "hiding" then
        if Tasking:flightWithin(tasking, spawned.enemyCenter, ON_STATION_METERS) then
            progress.phase = "running"
            progress.nextCallAt = now + SQUIRTER_CALL_SECONDS
            spawned.laserOff = false
            for _, name in ipairs(spawned.vehicleGroupNames) do
                local destination = Spatial:randomPointInRadius(spawned.villageCenter, SQUIRTER_ROUTE_OFFSET_METERS)
                Ground.drive(name, { destination }, "Off Road", SQUIRTER_SPEED_MPS)
            end
            Tasking:messageAssigned(
                tasking,
                tasking.slot.callsign .. ": Squirters are moving! Cleared hot, laser on the lead vehicle."
            )
        end
        return nil
    end

    local living = livingUnits(spawned.keyUnitNames)
    if #living == 0 then
        return SUCCESS, "All squirters destroyed. Tasking complete."
    end
    for _, unit in ipairs(living) do
        if Spatial:getDistance2D(unit.point, spawned.villageCenter) <= VILLAGE_ARRIVAL_METERS then
            return FAILED, "Squirters have reached the village. They are off limits. Tasking failed."
        end
    end
    if now >= progress.nextCallAt then
        progress.nextCallAt = now + SQUIRTER_CALL_SECONDS
        self:movementCall(tasking)
    end
    return nil
end

-- -----------------------------------------------------------------------------
-- IED Emplacers
-- Men dig in beside a road. The JTAC cannot clear the attack until they show
-- hostile intent, some time after a flight is on station. Engaging before
-- then fails the tasking. After hostile intent they flee.
-- -----------------------------------------------------------------------------

local IED_ROAD_DISTANCE_METERS = 2000
local IED_SPREAD_METERS = 15
local IED_VEHICLE_OFFSET_METERS = 40
local IED_OBSERVE_METERS = 8000
local IED_INTENT_DELAY_SECONDS = { min = 60, max = 180 }
local IED_FLEE_METERS = 2000
local IED_WALK_SPEED_MPS = 3
local IED_DRIVE_SPEED_MPS = 10
local IED_ESCAPE_SECONDS = 600
Scenarios.hostileIntent = {
    "uncoiling command wire toward the road",
    "pulling a rifle from the vehicle",
    "connecting a battery pack to the device",
}

Scenarios.iedEmplacers = {
    name = "IED Emplacers",
    categories = { rotary = true },
}

function Scenarios.iedEmplacers:spawn(tasking)
    local config = OperationOverwatch.config
    local prefix = "OW-T" .. tasking.id
    local roadPoint = roadPointNear(tasking.center, IED_ROAD_DISTANCE_METERS)
    if not roadPoint then
        log(prefix .. ": no road near the site")
        return nil
    end
    local result = Ground.newResult({
        enemyCenter = roadPoint,
        gridPoint = roadPoint,
        laserOff = true,
        emplacerGroupNames = {},
    })
    local Role = EnemyForce.Role
    local diggers = Ground.specsForRoles(tasking.force, { Role.RIFLEMAN })
    local diggerData = Ground.buildGroup(prefix .. "-Enemy-Diggers", roadPoint, IED_SPREAD_METERS, 0, diggers, {
        invisible = true,
        holdFire = true,
    })
    if not Ground.spawnTracked(result, config.redCountryId, diggerData, true, diggers) then
        return nil
    end
    result.emplacerGroupNames[1] = diggerData.name
    local vehicles = Ground.specsForRoles(tasking.force, { Role.LIGHT_VEHICLE })
    if #vehicles > 0 then
        local vehicleCenter = Spatial:randomPointInRadius(roadPoint, IED_VEHICLE_OFFSET_METERS)
        local vehicleName = prefix .. "-Enemy-Vehicle"
        local vehicleData = Ground.buildGroup(vehicleName, vehicleCenter, IED_SPREAD_METERS, 0, vehicles, {
            invisible = true,
            holdFire = true,
        })
        if Ground.spawnTracked(result, config.redCountryId, vehicleData, true, vehicles) then
            result.emplacerGroupNames[2] = vehicleData.name
        end
    end
    Ground.spawnJtac(result, prefix .. "-JTAC", tasking.slot, roadPoint, nil)
    tasking.progress.phase = "observing"
    return result
end

-- No smoke: it would warn the emplacers
function Scenarios.iedEmplacers:marks()
    return {}
end

function Scenarios.iedEmplacers:brief(tasking)
    local spawned = tasking.spawned
    local riflemen = EnemyForce:countRole(tasking.force, EnemyForce.Role.RIFLEMAN)
    local lines = {
        header(tasking, "Possible IED emplacement."),
        string.format(
            "%d individuals digging beside the road at %s, with a vehicle parked nearby. "
                .. "A convoy uses this route within the hour.",
            riflemen,
            Tasking:formatGrid(spawned.enemyCenter)
        ),
    }
    if tasking.progress.phase == "observing" then
        lines[#lines + 1] = "Observe and report. Not cleared to engage until they show hostile intent."
    else
        lines[#lines + 1] = "Hostile intent observed. Cleared hot on the emplacers, laser code "
            .. OperationOverwatch.config.laserCode
            .. "."
    end
    return finishLines(tasking, lines)
end

function Scenarios.iedEmplacers:showHostileIntent(tasking, now)
    local spawned = tasking.spawned
    local progress = tasking.progress
    progress.phase = "hostile"
    progress.hostileSince = now
    spawned.laserOff = false
    local keys = {}
    for _, name in ipairs(spawned.enemyUnitNames) do
        keys[#keys + 1] = name
    end
    spawned.keyUnitNames = keys
    local away = math.random() * 2 * math.pi
    local fleePoint = Sites:offset(spawned.enemyCenter, away, IED_FLEE_METERS)
    Ground.drive(spawned.emplacerGroupNames[1], { fleePoint }, "Off Road", IED_WALK_SPEED_MPS)
    if spawned.emplacerGroupNames[2] then
        Ground.drive(spawned.emplacerGroupNames[2], { fleePoint }, "Off Road", IED_DRIVE_SPEED_MPS)
    end
    local intent = Scenarios.hostileIntent[math.random(#Scenarios.hostileIntent)]
    Tasking:messageAssigned(
        tasking,
        string.format(
            "%s: Hostile intent, individuals %s. Cleared hot on the emplacers, laser code %d.",
            tasking.slot.callsign,
            intent,
            OperationOverwatch.config.laserCode
        )
    )
    log("Tasking " .. tasking.id .. ": IED emplacers showed hostile intent")
end

function Scenarios.iedEmplacers:update(tasking, now)
    local spawned = tasking.spawned
    local progress = tasking.progress
    if progress.phase == "observing" then
        if anyDead(spawned.enemyUnitNames) then
            return FAILED, "You engaged before hostile intent. ROE violation, tasking failed."
        end
        if not progress.intentAt and Tasking:flightWithin(tasking, spawned.enemyCenter, IED_OBSERVE_METERS) then
            progress.intentAt = now + math.random(IED_INTENT_DELAY_SECONDS.min, IED_INTENT_DELAY_SECONDS.max)
        end
        if progress.intentAt and now >= progress.intentAt then
            self:showHostileIntent(tasking, now)
        end
        return nil
    end
    if #livingUnits(spawned.keyUnitNames) == 0 then
        return SUCCESS, "Emplacers neutralized. EOD will clear the device. Tasking complete."
    end
    if now - progress.hostileSince >= IED_ESCAPE_SECONDS then
        return FAILED, "We have lost the emplacers. Tasking failed."
    end
    return nil
end

-- Scenario keys in a fixed order, so weighted picks repeat with a seed
Scenarios.order = { "firefight", "convoy", "showOfForce", "cache", "mortar", "squirters", "iedEmplacers" }

env.info("[Scenarios] Loaded successfully")
