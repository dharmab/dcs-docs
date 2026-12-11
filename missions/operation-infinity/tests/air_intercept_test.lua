-- Enemy fighter response to players entering airfield zones
local h = require("harness")

local INTERCEPTOR_PREFIX = "Erusea-Interceptor-"
-- LANDED_DESPAWN_DELAY_SECONDS in AirIntercept.lua
local LANDED_DESPAWN_DELAY_SECONDS = 60

-- Airbases that launch in tests, each with a zone circle around it
local TEST_AIRFIELDS = { "Kobuleti", "Kutaisi", "Mozdok", "Sukhumi-Babushara", "Tbilisi-Lochini" }
local TEST_ZONE_RADIUS_METERS = 50000

local function setup(difficulty, exclusions)
    local env = h.load()
    AirIntercept:init()
    local circles = {}
    for _, name in ipairs(TEST_AIRFIELDS) do
        local p = Airbase.getByName(name):getPoint()
        circles[#circles + 1] = { center = { x = p.x, y = p.z }, radius = TEST_ZONE_RADIUS_METERS }
    end
    AirIntercept:enable(difficulty or "Normal", TEST_AIRFIELDS, { circles = circles, exclusions = exclusions or {} })
    return env
end

local function airfield(name)
    for _, a in ipairs(AirIntercept.state.airfields) do
        if a.name == name then
            return a
        end
    end
    error("no airfield " .. name)
end

---@param groupName string
---@return string? airfieldName nil if the group has no active units
local function launchAirfield(groupName)
    local group = AirIntercept.state.groups[groupName]
    return group and group.airfieldName
end

---@param groupName string
---@return integer? activeCount nil if the group has no active units
local function groupActiveCount(groupName)
    local group = AirIntercept.state.groups[groupName]
    return group and group.activeCount
end

local function interceptorGroups(env)
    local result = {}
    for _, g in ipairs(env.spawnedGroups()) do
        if g.name:find(INTERCEPTOR_PREFIX, 1, true) then
            result[#result + 1] = g
        end
    end
    return result
end

local function airbaseById(id)
    for _, airbase in ipairs(world.getAirbases()) do
        if airbase:getID() == id then
            return airbase
        end
    end
    return nil
end

-- Kill every unit of a group, raising DEAD for each like DCS does
local function killGroup(env, g)
    for _, u in ipairs(g.units) do
        env.killUnit(u.name)
        env.fireEvent({ id = world.event.S_EVENT_DEAD, initiator = u.object })
    end
end

-- Spawn the first wave from Mozdok against `count` players at the zone center
local function mozdokWave(env, count)
    local mozdok = airfield("Mozdok")
    for i = 1, count do
        env.addPlayer("Viper" .. i, mozdok.position.x, mozdok.position.y)
    end
    env.advance(AirIntercept.config.checkInterval)
    local groups = interceptorGroups(env)
    h.eq(#groups, 1, "interceptor groups after the first check")
    return groups[1]
end

local function contains(list, value)
    for _, v in ipairs(list) do
        if v == value then
            return true
        end
    end
    return false
end

h.test("response grows with the number of intruders", function()
    h.load()
    local expected = { [0] = 0, 1, 1, 2, 3, 4, 4 }
    for intruders = 0, 6 do
        h.eq(AirIntercept:calculateResponseSize(intruders), expected[intruders], intruders .. " intruders")
    end
end)

h.test("airborne cap scales with weighted player count", function()
    local env = setup("Normal")
    local base = UnitTemplates.Fighters.Normal.maxAirborne
    h.eq(AirIntercept:calculateDynamicMaxAirborne(), base, "no players")
    env.addPlayer("Eagle", 0, 0, { type = "F-15C" }) -- weight 2
    h.eq(AirIntercept:calculateDynamicMaxAirborne(), base + 1, "one fighter")
    for i = 1, 20 do
        env.addPlayer("Eagle" .. i, 0, 0, { type = "F-15C" })
    end
    h.eq(AirIntercept:calculateDynamicMaxAirborne(), 8, "capped")
    AirIntercept.state.difficulty = "VeryEasy"
    h.eq(AirIntercept:calculateDynamicMaxAirborne(), 0, "VeryEasy")
end)

h.test("every player aircraft type has a threat weight", function()
    local env = h.load()
    for _, g in ipairs(env.groups) do
        if g.fromMission and g.data.units[1].skill == "Client" then
            local aircraftType = g.data.units[1].type
            h.ok(AirIntercept.config.aircraftWeights[aircraftType], aircraftType .. " (" .. g.name .. ") has no weight")
        end
    end
end)

h.test("every enemy fighter type has a payload", function()
    h.load()
    for difficulty, config in pairs(UnitTemplates.Fighters) do
        for _, fighterType in ipairs(config.types) do
            h.ok(
                UnitTemplates:getPayload(difficulty, fighterType),
                difficulty .. " " .. fighterType .. " has no payload"
            )
        end
    end
end)

h.test("airborne player in a zone draws interceptors", function()
    local env = setup("Normal")
    local mozdok = airfield("Mozdok")
    env.addPlayer("Viper", mozdok.position.x, mozdok.position.y)
    env.advance(AirIntercept.config.checkInterval)

    local groups = interceptorGroups(env)
    h.eq(#groups, 1, "interceptor groups")
    local g = groups[1]
    h.eq(g.side, coalition.side.RED)
    h.eq(#g.units, 1, "one intruder draws one fighter")
    h.ok(contains(UnitTemplates.Fighters.Normal.types, g.units[1].type), "unexpected type " .. g.units[1].type)
    h.eq(AirIntercept:activeInterceptorCount(), 1)
end)

h.test("player on the ground does not draw interceptors", function()
    local env = setup("Normal")
    local mozdok = airfield("Mozdok")
    env.addPlayer("Viper", mozdok.position.x, mozdok.position.y, { alt = 50 })
    env.advance(AirIntercept.config.checkInterval * 3)
    h.eq(#interceptorGroups(env), 0)
end)

h.test("VeryEasy never spawns interceptors", function()
    local env = setup("VeryEasy")
    local mozdok = airfield("Mozdok")
    env.addPlayer("Viper", mozdok.position.x, mozdok.position.y)
    env.advance(AirIntercept.config.checkInterval * 3)
    h.eq(#interceptorGroups(env), 0)
end)

h.test("airfield cooldown spaces out waves", function()
    local env = setup("Normal")
    local mozdok = airfield("Mozdok")
    env.addPlayer("Viper", mozdok.position.x, mozdok.position.y)
    env.advance(AirIntercept.config.checkInterval)
    local first = interceptorGroups(env)[1]
    for _, u in ipairs(first.units) do
        env.killUnit(u.name)
        env.fireEvent({ id = world.event.S_EVENT_DEAD, initiator = u.object })
    end
    env.advance(AirIntercept.config.spawnCooldownMin - AirIntercept.config.checkInterval)
    h.eq(#interceptorGroups(env), 1, "second wave inside the minimum cooldown")
    env.advance(AirIntercept.config.spawnCooldownMax)
    h.ok(#interceptorGroups(env) >= 2, "no second wave after the maximum cooldown")
end)

h.test("one loss raising several events frees one slot", function()
    local env = setup("Normal")
    local mozdok = airfield("Mozdok")
    for i = 1, 3 do
        env.addPlayer("Viper" .. i, mozdok.position.x, mozdok.position.y)
    end
    env.advance(AirIntercept.config.checkInterval)
    local g = interceptorGroups(env)[1]
    h.eq(AirIntercept:activeInterceptorCount(), 2)
    -- The mock has no AI, so stop the departure check removing the other unit
    -- as stuck on the ground while the slot delay runs
    AirIntercept.state.departures[g.name] = nil

    local unit = g.units[1].object
    env.fireEvent({ id = world.event.S_EVENT_CRASH, initiator = unit })
    env.fireEvent({ id = world.event.S_EVENT_DEAD, initiator = unit })
    env.fireEvent({ id = world.event.S_EVENT_UNIT_LOST, initiator = unit })
    env.advance(AirIntercept.config.killedSlotDelayMax)
    h.eq(groupActiveCount(g.name), 1)
end)

h.test("a destroyed interceptor holds its slot until the delay ends", function()
    local env = setup("Normal")
    local g = mozdokWave(env, 1)
    h.eq(AirIntercept:activeInterceptorCount(), 1)
    killGroup(env, g)
    env.advance(AirIntercept.config.killedSlotDelayMin - AirIntercept.config.checkInterval)
    h.eq(groupActiveCount(g.name), 1, "slot freed before the minimum delay")
    env.advance(AirIntercept.config.killedSlotDelayMax)
    h.eq(groupActiveCount(g.name), nil, "slot held after the maximum delay")
end)

h.test("every intercept airfield ID is the airbase of the same name", function()
    h.load()
    for _, a in ipairs(AirIntercept.state.airfields) do
        local airbase = airbaseById(a.airdromeId)
        h.ok(airbase, a.name .. " airdromeId " .. a.airdromeId .. " is not an airbase")
        h.eq(airbase:getName(), a.name, "airdromeId " .. a.airdromeId)
    end
end)

-- A route point off the airdrome makes DCS air-start the group
h.test("interceptors start hot at the parking of their airfield", function()
    for _, a in ipairs(AirIntercept.state.airfields) do
        local env = setup("Normal")
        env.addPlayer("Viper", a.position.x, a.position.y)
        env.advance(AirIntercept.config.checkInterval)

        local groups = interceptorGroups(env)
        h.eq(#groups, 1, a.name .. " interceptor groups")
        local takeoff = groups[1].data.route.points[1]
        local base = airbaseById(a.airdromeId):getPoint()
        h.eq(takeoff.type, "TakeOffParkingHot", a.name .. " waypoint 1 type")
        h.eq(takeoff.action, "From Parking Area Hot", a.name .. " waypoint 1 action")
        h.eq(takeoff.airdromeId, a.airdromeId, a.name .. " waypoint 1 airdromeId")
        h.eq(takeoff.x, base.x, a.name .. " waypoint 1 x")
        h.eq(takeoff.y, base.z, a.name .. " waypoint 1 y")
        for _, u in ipairs(groups[1].units) do
            h.eq(u.x, base.x, u.name .. " x")
            h.eq(u.z, base.z, u.name .. " y")
        end
        h.ok(not env.logContains("falling back to configured spawn point"), a.name .. " used the fallback spawn")
    end
end)

h.test("interceptors fly to the target weapons free", function()
    local env = setup("Normal")
    local g = mozdokWave(env, 1)
    local target = coalition.getPlayers(coalition.side.BLUE)[1]:getPoint()
    local points = g.data.route.points
    h.eq(#points, 3, "route points")

    local base = airbaseById(airfield("Mozdok").airdromeId):getPoint()
    h.eq(points[2].x, (base.x + target.x) / 2, "waypoint 2 x is halfway")
    h.eq(points[2].y, (base.z + target.z) / 2, "waypoint 2 y is halfway")
    h.eq(points[3].x, target.x, "waypoint 3 x is the target")
    h.eq(points[3].y, target.z, "waypoint 3 y is the target")

    local engagesAir, weaponsFree = false, false
    for _, task in ipairs(points[1].task.params.tasks) do
        local isAirEngage = task.id == "EngageTargets" and contains(task.params.targetTypes, "Air")
        local action = task.id == "WrappedAction" and task.params.action
        local isWeaponsFree = action
            and action.params.name == AI.Option.Air.id.ROE
            and action.params.value == AI.Option.Air.val.ROE.WEAPON_FREE
        engagesAir = engagesAir or isAirEngage
        weaponsFree = weaponsFree or isWeaponsFree
    end
    h.ok(engagesAir, "no EngageTargets Air task")
    h.ok(weaponsFree, "no WEAPON_FREE option")
end)

h.test("no interceptors before the system is enabled", function()
    local env = h.load()
    AirIntercept:init()
    local mozdok = Airbase.getByName("Mozdok"):getPoint()
    env.addPlayer("Viper", mozdok.x, mozdok.z)
    env.advance(AirIntercept.config.checkInterval * 3)
    h.eq(#interceptorGroups(env), 0)
end)

h.test("wave size is limited to the free slots under the airborne cap", function()
    local env = setup("Easy")
    local mozdok = airfield("Mozdok")
    for i = 1, 5 do
        env.addPlayer("Hog" .. i, mozdok.position.x, mozdok.position.y, { type = "A-10C_2" })
    end
    local cap = AirIntercept:calculateDynamicMaxAirborne()
    h.ok(cap < AirIntercept:calculateResponseSize(5), "test needs a cap below the response size")

    env.advance(AirIntercept.config.checkInterval)
    local groups = interceptorGroups(env)
    h.eq(#groups, 1, "interceptor groups")
    h.eq(#groups[1].units, cap, "flight size")
    h.eq(AirIntercept:activeInterceptorCount(), cap, "total airborne")
end)

h.test("no spawn when the target is gone", function()
    local env = setup("Normal")
    local mozdok = airfield("Mozdok")
    local player = env.addPlayer("Viper", mozdok.position.x, mozdok.position.y)
    env.killUnit(player.name)
    h.eq(AirIntercept:createInterceptorGroup(mozdok, 1, player.object), nil)
end)

h.test("two airfields launch one wave per global cooldown", function()
    local env = setup("Normal")
    local kutaisi, kobuleti = airfield("Kutaisi"), airfield("Kobuleti")
    env.addPlayer("Viper1", kutaisi.position.x, kutaisi.position.y)
    env.addPlayer("Viper2", kobuleti.position.x, kobuleti.position.y)
    h.ok(AirIntercept:calculateDynamicMaxAirborne() >= 2, "test needs room for two waves")

    local interval = AirIntercept.config.checkInterval
    local globalCooldown = AirIntercept.config.globalSpawnCooldown
    env.advance(interval)
    h.eq(#interceptorGroups(env), 1, "first check")
    env.advance(globalCooldown - interval)
    h.eq(#interceptorGroups(env), 1, "inside the global cooldown")
    env.advance(interval * 2)

    local groups = interceptorGroups(env)
    h.eq(#groups, 2, "after the global cooldown")
    local first = launchAirfield(groups[1].name)
    local second = launchAirfield(groups[2].name)
    h.ok(first ~= second, "both waves from " .. tostring(first))
    h.ok(groups[1].groupId ~= groups[2].groupId, "waves share a groupId")
end)

h.test("landed interceptor frees its slot and is removed after a delay", function()
    local env = setup("Normal")
    local g = mozdokWave(env, 3)
    h.eq(AirIntercept:activeInterceptorCount(), 2)

    local landed = g.units[1]
    env.fireEvent({ id = world.event.S_EVENT_LAND, initiator = landed.object })
    h.eq(AirIntercept:activeInterceptorCount(), 1, "after LAND")
    h.ok(landed.object:isExist(), "removed before the delay")

    env.advance(LANDED_DESPAWN_DELAY_SECONDS)
    h.ok(not landed.object:isExist(), "still parked after the delay")
    -- DCS raises events for the removed unit; it must not free a second slot
    env.fireEvent({ id = world.event.S_EVENT_UNIT_LOST, initiator = landed.object })
    h.eq(AirIntercept:activeInterceptorCount(), 1, "after removal")
end)

h.test("player landing in a zone is ignored", function()
    local env = setup("Normal")
    mozdokWave(env, 1)
    local player = env.players[1]
    env.fireEvent({ id = world.event.S_EVENT_LAND, initiator = player.object })
    h.eq(AirIntercept:activeInterceptorCount(), 1)
    env.advance(LANDED_DESPAWN_DELAY_SECONDS * 2)
    h.ok(player.object:isExist(), "player removed after landing")
end)

h.test("destroyed group is dropped from airfield tracking", function()
    local env = setup("Normal")
    local g = mozdokWave(env, 3)
    h.eq(AirIntercept:getStats().airfields.Mozdok.activeGroups, 1)
    killGroup(env, g)
    env.advance(AirIntercept.config.killedSlotDelayMax)
    h.eq(AirIntercept.state.groups[g.name], nil, "group still tracked")
end)

h.test("loss in a group does not count against a group with a longer name", function()
    setup("Normal")
    local state = AirIntercept.state
    state.groups["Erusea-Interceptor-1"] = { airfieldName = "Mozdok", activeCount = 1 }
    state.groups["Erusea-Interceptor-12"] = { airfieldName = "Mozdok", activeCount = 2 }
    AirIntercept:handleUnitDeath("Erusea-Interceptor-12-1")
    h.eq(groupActiveCount("Erusea-Interceptor-1"), 1, "group 1")
    h.eq(groupActiveCount("Erusea-Interceptor-12"), 1, "group 12")
    h.eq(AirIntercept:activeInterceptorCount(), 2)
end)

h.test("death of a unit that is not an interceptor is ignored", function()
    local env = setup("Normal")
    local g = mozdokWave(env, 1)
    local player = env.players[1]
    env.fireEvent({ id = world.event.S_EVENT_DEAD, initiator = player.object })
    h.eq(AirIntercept:activeInterceptorCount(), 1)
    h.eq(groupActiveCount(g.name), 1)
end)

h.test("player inside an exclusion does not draw interceptors", function()
    local env = setup("Normal")
    local mozdok = airfield("Mozdok")
    AirIntercept.state.zone.exclusions = { { center = mozdok.position, radius = TEST_ZONE_RADIUS_METERS } }
    env.addPlayer("Viper", mozdok.position.x, mozdok.position.y)
    env.advance(AirIntercept.config.checkInterval * 3)
    h.eq(#interceptorGroups(env), 0)
end)

h.test("player outside every zone circle does not draw interceptors", function()
    local env = setup("Normal")
    local krymsk = Airbase.getByName("Krymsk"):getPoint()
    env.addPlayer("Viper", krymsk.x, krymsk.z)
    env.advance(AirIntercept.config.checkInterval * 3)
    h.eq(#interceptorGroups(env), 0)
end)

h.test("the launch airfield nearest the intruder responds", function()
    local env = setup("Normal")
    local kutaisi = airfield("Kutaisi")
    env.addPlayer("Viper", kutaisi.position.x, kutaisi.position.y)
    env.advance(AirIntercept.config.checkInterval)
    local groups = interceptorGroups(env)
    h.eq(#groups, 1, "interceptor groups")
    h.eq(launchAirfield(groups[1].name), "Kutaisi")
end)

-- Region key -> airbases that must not launch, because they are closer to
-- Krymsk than the target area
local CLOSER_AIRBASES = {
    northwest = {},
    southwest_coast = { "Maykop-Khanskaya", "Gudauta", "Sukhumi-Babushara" },
}

h.test("only airbases at least as far from Krymsk as the target area launch", function()
    for regionKey, closer in pairs(CLOSER_AIRBASES) do
        h.load()
        local targetAerodromes = {}
        for _, name in ipairs(OperationInfinity.config.aerodromeRegions[regionKey].aerodromes) do
            targetAerodromes[#targetAerodromes + 1] = OperationInfinity.state.aerodromes[name]
        end
        OperationInfinity.state.battlefield.targetAerodromes = targetAerodromes

        local launching = {}
        for _, name in ipairs(OperationInfinity:getInterceptAirfields()) do
            launching[name] = true
        end
        for _, name in ipairs(OperationInfinity.config.aerodromeRegions[regionKey].aerodromes) do
            h.ok(launching[name], regionKey .. ": target aerodrome " .. name .. " does not launch")
        end
        for _, name in ipairs(closer) do
            h.ok(not launching[name], regionKey .. ": " .. name .. " launches")
        end
        local expectedCount = 0
        for _ in pairs(OperationInfinity.state.aerodromes) do
            expectedCount = expectedCount + 1
        end
        expectedCount = expectedCount - #closer
        h.eq(#OperationInfinity:getInterceptAirfields(), expectedCount, regionKey .. " launch airfield count")
    end
end)

---Count zone circles that are on approach route targets.
---@return integer included Approach route targets with a zone circle
---@return integer total Approach route targets
local function approachRouteCircles()
    local approachTargets = {}
    for _, target in ipairs(OperationInfinity.state.battlefield.placedTargets) do
        if target.isApproachRoute then
            approachTargets[#approachTargets + 1] = target
        end
    end
    local count = 0
    for _, circle in ipairs(AirIntercept.state.zone.circles) do
        for _, target in ipairs(approachTargets) do
            if circle.center.x == target.x and circle.center.y == target.y then
                count = count + 1
                break
            end
        end
    end
    return count, #approachTargets
end

h.test("approach route targets draw interceptors only on Hard", function()
    for difficulty, expectIncluded in pairs({ Normal = false, Hard = true }) do
        local env = h.load()
        h.generate(env, difficulty, "45", "central_coast")
        local included, total = approachRouteCircles()
        h.ok(total > 0, difficulty .. ": no approach route targets")
        h.eq(included, expectIncluded and total or 0, difficulty .. " approach route circles")
    end
end)

h.test("Maykop draws interceptors from Maykop and the Patriot range around Krymsk is excluded", function()
    local env = h.load()
    h.generate(env, "Normal", "45", "northwest")

    local zone = AirIntercept.state.zone
    h.ok(#zone.circles > 0, "no zone circles")
    h.ok(#zone.exclusions > 0, "no Patriot exclusions")
    for _, exclusion in ipairs(zone.exclusions) do
        h.eq(exclusion.radius, OperationInfinity.config.airIntercept.patriotRange, "exclusion radius")
    end
    h.ok(not AirIntercept:isInZone(OperationInfinity.state.homeAirbase), "Krymsk is in the intercept zone")

    local targetsInZone = 0
    for _, target in ipairs(OperationInfinity.state.battlefield.placedTargets) do
        if AirIntercept:isInZone(target) then
            targetsInZone = targetsInZone + 1
            h.eq(AirIntercept:nearestAirfield(target).name, "Maykop-Khanskaya", "nearest airfield to a target")
        end
    end
    h.ok(targetsInZone > 0, "no target is in the intercept zone")
end)

-- Fire S_EVENT_TAKEOFF for one unit of a group, like DCS does after liftoff
local function takeOff(env, g, index)
    local unit = g.units[index or 1]
    unit.inAir = true
    env.fireEvent({ id = world.event.S_EVENT_TAKEOFF, initiator = unit.object })
end

-- Move each unit `meters` north before every departure check for `seconds`.
-- The mock has no AI, so taxiing is simulated here.
local function taxi(env, units, seconds, meters)
    local interval = AirIntercept.config.departureCheckInterval
    for _ = 1, math.floor(seconds / interval) do
        for _, u in ipairs(units) do
            u.x = u.x + meters
        end
        env.advance(interval)
    end
end

-- Taxi distance per check that counts as progress
local function taxiStep()
    return AirIntercept.config.departureProgressDistance * 2
end

-- Stop new waves, so a test longer than the spawn cooldown sees one flight
local function stopLaunching()
    AirIntercept.state.enabled = false
end

h.test("a flight that does not take off closes its airfield and the next airfield launches", function()
    local env = setup("Normal")
    local kutaisi = airfield("Kutaisi")
    env.addPlayer("Viper", kutaisi.position.x, kutaisi.position.y)
    env.advance(AirIntercept.config.checkInterval)
    local stuck = interceptorGroups(env)[1]
    h.eq(launchAirfield(stuck.name), "Kutaisi", "first wave airfield")

    env.advance(AirIntercept.config.departureParkingTimeout)
    h.ok(not stuck.object:isExist(), "stuck flight not removed")
    h.eq(AirIntercept:activeInterceptorCount(), 0, "slots of the stuck flight")
    h.ok(AirIntercept.state.airfieldState.Kutaisi.closedUntil > timer.getTime(), "Kutaisi not closed")
    h.eq(AirIntercept.state.departures[stuck.name], nil, "departure still watched")

    env.advance(AirIntercept.config.checkInterval)
    local groups = interceptorGroups(env)
    h.eq(#groups, 2, "interceptor groups after the fallback")
    local fallback = launchAirfield(groups[2].name)
    h.ok(fallback and fallback ~= "Kutaisi", "fallback wave from " .. tostring(fallback))
end)

h.test("a flight that takes off keeps its airfield open", function()
    local env = setup("Normal")
    local g = mozdokWave(env, 1)
    takeOff(env, g)
    env.advance(AirIntercept.config.departureStallTimeout + AirIntercept.config.departureCheckInterval)
    h.ok(g.object:isExist(), "flight removed after takeoff")
    h.eq(AirIntercept.state.airfieldState.Mozdok.closedUntil, 0)
    h.eq(AirIntercept:activeInterceptorCount(), 1)
    h.eq(AirIntercept.state.departures[g.name], nil, "departure still watched")
end)

-- A flight that starts at a parking spot far from the runway taxis for minutes
h.test("a flight that taxis longer than the stall timeout is not removed", function()
    local env = setup("Normal")
    local g = mozdokWave(env, 1)
    stopLaunching()
    taxi(env, g.units, AirIntercept.config.departureStallTimeout * 2, taxiStep())
    h.ok(g.object:isExist(), "taxiing flight removed")
    takeOff(env, g)
    env.advance(AirIntercept.config.departureStallTimeout)
    h.ok(g.object:isExist(), "flight removed after takeoff")
    h.eq(AirIntercept.state.airfieldState.Mozdok.closedUntil, 0)
end)

-- AI waits at parking for taxi clearance or landing traffic
h.test("a flight that waits at parking longer than the stall timeout is not removed", function()
    local env = setup("Normal")
    local g = mozdokWave(env, 1)
    stopLaunching()
    local interval = AirIntercept.config.departureCheckInterval
    env.advance(AirIntercept.config.departureParkingTimeout - interval)
    h.ok(g.object:isExist(), "flight waiting at parking removed")
    taxi(env, g.units, AirIntercept.config.departureStallTimeout - interval, taxiStep())
    h.ok(g.object:isExist(), "flight removed after it left parking")
    h.eq(AirIntercept.state.airfieldState.Mozdok.closedUntil, 0)
end)

h.test("a flight that stops on the taxiway is removed and its airfield closed", function()
    local env = setup("Normal")
    local g = mozdokWave(env, 1)
    stopLaunching()
    local interval = AirIntercept.config.departureCheckInterval
    taxi(env, g.units, interval * 3, taxiStep())
    env.advance(AirIntercept.config.departureStallTimeout - interval)
    h.ok(g.object:isExist(), "removed before the stall timeout")
    -- Spawns run a frame after the zone check, so check times are fractional
    -- and the check exactly at the stall timeout can round either way
    env.advance(interval * 2)
    h.ok(not g.object:isExist(), "blocked flight not removed")
    h.eq(AirIntercept:activeInterceptorCount(), 0, "slots of the blocked flight")
    h.ok(AirIntercept.state.airfieldState.Mozdok.closedUntil > timer.getTime(), "Mozdok not closed")
end)

h.test("a hold short of the runway does not remove the flight", function()
    local env = setup("Normal")
    local g = mozdokWave(env, 1)
    stopLaunching()
    local interval = AirIntercept.config.departureCheckInterval
    taxi(env, g.units, interval * 2, taxiStep())
    env.advance(AirIntercept.config.departureStallTimeout - interval)
    taxi(env, g.units, interval * 2, taxiStep())
    env.advance(AirIntercept.config.departureStallTimeout - interval)
    h.ok(g.object:isExist(), "holding flight removed")
end)

h.test("a unit in the air counts as airborne before S_EVENT_TAKEOFF", function()
    local env = setup("Normal")
    local g = mozdokWave(env, 1)
    g.units[1].inAir = true
    env.advance(AirIntercept.config.departureStallTimeout + AirIntercept.config.departureCheckInterval)
    h.ok(g.object:isExist(), "airborne flight removed")
    h.eq(AirIntercept.state.airfieldState.Mozdok.closedUntil, 0)
    h.eq(AirIntercept.state.departures[g.name], nil, "departure still watched")
end)

h.test("a wingman stuck after the lead takes off is removed alone", function()
    local env = setup("Normal")
    local g = mozdokWave(env, 3)
    h.eq(#g.units, 2, "flight size")
    takeOff(env, g, 1)
    env.advance(AirIntercept.config.departureParkingTimeout + AirIntercept.config.departureCheckInterval)
    h.ok(g.units[1].object:isExist(), "lead removed")
    h.ok(not g.units[2].object:isExist(), "stuck wingman not removed")
    h.eq(AirIntercept:activeInterceptorCount(), 1, "slots after the wingman")
    h.eq(groupActiveCount(g.name), 1, "group alive count")
    h.eq(AirIntercept.state.airfieldState.Mozdok.closedUntil, 0, "airfield closed")
    h.eq(AirIntercept.state.departures[g.name], nil, "departure still watched")
end)

h.test("a wingman that held for the lead is not removed when the lead takes off", function()
    local env = setup("Normal")
    local g = mozdokWave(env, 3)
    stopLaunching()
    local interval = AirIntercept.config.departureCheckInterval
    env.advance(AirIntercept.config.departureStallTimeout - interval)
    takeOff(env, g, 1)
    env.advance(interval * 2)
    h.ok(g.units[2].object:isExist(), "wingman removed right after the lead took off")
    takeOff(env, g, 2)
    env.advance(AirIntercept.config.departureStallTimeout)
    h.eq(AirIntercept:activeInterceptorCount(), 2)
end)

h.test("one stalled unit does not remove a flight whose other unit taxis", function()
    local env = setup("Normal")
    local g = mozdokWave(env, 3)
    stopLaunching()
    taxi(env, { g.units[1] }, AirIntercept.config.departureStallTimeout * 2, taxiStep())
    h.ok(g.units[2].object:isExist(), "wingman removed while its lead taxied")
    h.eq(AirIntercept.state.airfieldState.Mozdok.closedUntil, 0)
end)

h.test("a flight that creeps without taking off is removed at the deadline", function()
    local env = setup("Normal")
    local g = mozdokWave(env, 1)
    stopLaunching()
    local config = AirIntercept.config
    local checksBeforeDeadline = math.floor(config.departureDeadline / config.departureCheckInterval) - 1
    taxi(env, g.units, checksBeforeDeadline * config.departureCheckInterval, taxiStep())
    h.ok(g.object:isExist(), "removed before the deadline")
    taxi(env, g.units, config.departureCheckInterval * 2, taxiStep())
    h.ok(not g.object:isExist(), "creeping flight not removed")
    h.ok(AirIntercept.state.airfieldState.Mozdok.closedUntil > timer.getTime(), "Mozdok not closed")
end)

h.test("a unit destroyed on the ground stops its departure check", function()
    local env = setup("Normal")
    local g = mozdokWave(env, 1)
    killGroup(env, g)
    env.advance(AirIntercept.config.departureStallTimeout)
    h.eq(AirIntercept.state.departures[g.name], nil, "departure still watched")
    h.eq(AirIntercept.state.airfieldState.Mozdok.closedUntil, 0, "airfield closed")
end)

-- Group:destroy() from another script can raise no event
h.test("a unit destroyed on the ground without an event frees its slot", function()
    local env = setup("Normal")
    local g = mozdokWave(env, 3)
    stopLaunching()
    h.eq(AirIntercept:activeInterceptorCount(), 2, "slots before removal")
    for _, u in ipairs(g.units) do
        env.killUnit(u.name)
    end
    env.advance(AirIntercept.config.departureCheckInterval)
    h.eq(AirIntercept:activeInterceptorCount(), 0, "slots after removal")
    h.eq(groupActiveCount(g.name), nil, "group still tracked")
    h.eq(AirIntercept.state.departures[g.name], nil, "departure still watched")
end)

h.test("a closed airfield reopens after the closed duration", function()
    local env = setup("Normal")
    local mozdok = airfield("Mozdok")
    AirIntercept.state.airfieldState.Mozdok.closedUntil = timer.getTime() + AirIntercept.config.airfieldClosedDuration
    h.ok(AirIntercept:nearestAirfield(mozdok.position).name ~= "Mozdok", "closed airfield chosen")
    env.advance(AirIntercept.config.airfieldClosedDuration)
    h.eq(AirIntercept:nearestAirfield(mozdok.position).name, "Mozdok", "after the closed duration")
end)
