-- Enemy fighter response to players entering airfield zones
local h = require("harness")

local INTERCEPTOR_PREFIX = "FRE-IN-Flight-"
-- LANDED_DESPAWN_DELAY_SECONDS in AirIntercept.lua
local LANDED_DESPAWN_DELAY_SECONDS = 60

-- Airbases that launch in tests, each with a zone circle around it, from the
-- front to the rear by distance from Krymsk
local TEST_AIRFIELDS = { "Sukhumi-Babushara", "Kobuleti", "Kutaisi", "Mozdok", "Tbilisi-Lochini" }
local TEST_ZONE_RADIUS_METERS = 50000

---@param options? { era?: Era, holdFire?: boolean }
local function setup(options, exclusions)
    options = options or {}
    local env = h.load()
    AirIntercept:init()
    local circles = {}
    for _, name in ipairs(TEST_AIRFIELDS) do
        local p = Airbase.getByName(name):getPoint()
        circles[#circles + 1] = { center = { x = p.x, y = p.z }, radius = TEST_ZONE_RADIUS_METERS }
    end
    AirIntercept:enable(
        { era = options.era or "Eighties", holdFire = options.holdFire },
        TEST_AIRFIELDS,
        { circles = circles, exclusions = exclusions or {} }
    )
    -- Players in most tests are over an airfield, which would make some waves
    -- launch from the rear at random. Tests of rear launches set this.
    AirIntercept.config.rearLaunchChance = 0
    -- It would also stop launches from that airfield. Tests of the separation
    -- restore it.
    AirIntercept.config.minTakeoffSeparation = 0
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

local function airbaseByID(id)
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

h.test("active cap scales with weighted player count", function()
    local env = setup()
    local base = AirIntercept.config.baseMaxActive
    h.eq(AirIntercept:calculateDynamicMaxActive(), base, "no players")
    env.addPlayer("Eagle", 0, 0, { type = "F-15C" }) -- weight 2
    h.eq(AirIntercept:calculateDynamicMaxActive(), base + 1, "one fighter")
    for i = 1, 20 do
        env.addPlayer("Eagle" .. i, 0, 0, { type = "F-15C" })
    end
    h.eq(AirIntercept:calculateDynamicMaxActive(), AirIntercept.config.maxActiveCap, "capped")
end)

h.test("two players face a lower active cap than four", function()
    local env = setup()
    local base = AirIntercept.config.baseMaxActive
    env.addPlayer("Viper1", 0, 0, { type = "F-16C_50" })
    h.eq(AirIntercept:calculateDynamicMaxActive(), base, "one player")
    env.addPlayer("Viper2", 0, 0, { type = "F-16C_50" })
    h.eq(AirIntercept:calculateDynamicMaxActive(), base + 1, "two players")
    env.addPlayer("Viper3", 0, 0, { type = "F-16C_50" })
    env.addPlayer("Viper4", 0, 0, { type = "F-16C_50" })
    h.eq(AirIntercept:calculateDynamicMaxActive(), base + 2, "four players")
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
    for era in pairs(UnitTemplates.Fighters) do
        for _, fighterType in ipairs(UnitTemplates:getFighterTypes(era, "all")) do
            h.ok(UnitTemplates:getFighterPayload(era, fighterType), era .. " " .. fighterType .. " has no payload")
        end
    end
    h.eq(UnitTemplates:getFighterPayload("Eighties", "Su-27"), UnitTemplates.EraFighterPayloads.Eighties["Su-27"])
    h.eq(UnitTemplates:getFighterPayload("PostColdWar", "Su-27"), UnitTemplates.FighterPayloads["Su-27"])
    h.eq(UnitTemplates:getFighterPayload("Eighties", "MiG-23MLD"), UnitTemplates.FighterPayloads["MiG-23MLD"])
    local seventiesOverride = { pylons = {}, fuel = 1, flare = 0, chaff = 0, gun = 0 }
    UnitTemplates.EraFighterPayloads.Seventies = { ["F-4E"] = seventiesOverride }
    h.eq(UnitTemplates:getFighterPayload("Seventies", "F-4E"), seventiesOverride)
end)

h.test("only Post Cold War Su-27s carry jammer pods", function()
    local env = setup()
    local mozdok = airfield("Mozdok")
    local player = env.addPlayer("Viper", mozdok.position.x, mozdok.position.y)
    local jammerPods = {
        ["{44EE8698-89F9-48EE-AF36-5FD31896A82F}"] = true,
        ["{44EE8698-89F9-48EE-AF36-5FD31896A82A}"] = true,
    }
    for era, expectedPods in pairs({ Eighties = 0, PostColdWar = 2 }) do
        AirIntercept.state.era = era
        UnitTemplates.Fighters[era].longRangeTypes = { "Su-27" }
        local groupData = AirIntercept:createInterceptorGroup(mozdok, 1, player.object, "longRange")
        assert(groupData, era .. " group was not created")
        local pods = 0
        for _, store in pairs(groupData.units[1].payload.pylons) do
            if jammerPods[store.CLSID] then
                pods = pods + 1
            end
        end
        h.eq(pods, expectedPods, era .. " jammer pods")
    end
end)

h.test("a flight shares one livery of its aircraft type", function()
    local env = setup()
    local mozdok = airfield("Mozdok")
    local player = env.addPlayer("Viper", mozdok.position.x, mozdok.position.y)
    AirIntercept.state.era = "Eighties"
    for aircraftType, liveries in pairs({
        ["MiG-23MLD"] = UnitTemplates.FighterLiveries["MiG-23MLD"],
        ["M-2000C"] = UnitTemplates.FighterLiveries["M-2000C"],
        ["F-16A"] = { "default" },
    }) do
        UnitTemplates.Fighters.Eighties.longRangeTypes = { aircraftType }
        local groupData = AirIntercept:createInterceptorGroup(mozdok, 2, player.object, "longRange")
        assert(groupData, aircraftType .. " group was not created")
        local liveryID = groupData.units[1].livery_id
        h.ok(contains(liveries, liveryID), aircraftType .. " has livery " .. tostring(liveryID))
        h.eq(groupData.units[2].livery_id, liveryID)
    end
end)

h.test("airborne player in a zone draws interceptors", function()
    local env = setup()
    local mozdok = airfield("Mozdok")
    env.addPlayer("Viper", mozdok.position.x, mozdok.position.y)
    env.advance(AirIntercept.config.checkInterval)

    local groups = interceptorGroups(env)
    h.eq(#groups, 1, "interceptor groups")
    local g = groups[1]
    h.eq(g.side, coalition.side.RED)
    h.eq(#g.units, 1, "one intruder draws one fighter")
    local frontlineTypes = UnitTemplates:getFighterTypes("Eighties", "frontline")
    h.ok(contains(frontlineTypes, g.units[1].type), "unexpected type " .. g.units[1].type)
    h.eq(AirIntercept:activeInterceptorCount(), 1)
end)

h.test("player on the ground does not draw interceptors", function()
    local env = setup()
    local mozdok = airfield("Mozdok")
    env.addPlayer("Viper", mozdok.position.x, mozdok.position.y, { alt = 50 })
    env.advance(AirIntercept.config.checkInterval * 3)
    h.eq(#interceptorGroups(env), 0)
end)

h.test("Training (A2G) never spawns interceptors", function()
    local env = h.load()
    h.generate(env, "TrainingAirToGround", "45", "northwest")
    local target = OperationInfinity.state.battlefield.targetAerodromes[1]
    env.addPlayer("Viper", target.x, target.y)
    env.advance(AirIntercept.config.checkInterval * 20)
    h.eq(#interceptorGroups(env), 0)
end)

h.test("airfield cooldown spaces out waves", function()
    local env = setup()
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
    env.advance(select(2, AirIntercept:spawnCooldownRange()))
    h.ok(#interceptorGroups(env) >= 2, "no second wave after the maximum cooldown")
end)

h.test("a small group waits longer between waves than a large group", function()
    local env = setup()
    local smallMin, smallMax = AirIntercept:spawnCooldownRange()
    for i = 1, 4 do
        env.addPlayer("Viper" .. i, 0, 0, { type = "F-16C_50" })
    end
    local largeMin, largeMax = AirIntercept:spawnCooldownRange()
    h.eq(largeMin, AirIntercept.config.spawnCooldownMin, "four players: minimum")
    h.eq(largeMax, AirIntercept.config.spawnCooldownMax, "four players: maximum")
    h.ok(smallMin > largeMin, "no players: minimum not longer")
    h.ok(smallMax > largeMax, "no players: maximum not longer")
end)

h.test("a lone intruder gets no second wave inside the lone intruder cooldown", function()
    local env = setup()
    local g = mozdokWave(env, 1)
    local config = AirIntercept.config
    local cooldownMin = AirIntercept:spawnCooldownRange()
    h.eq(cooldownMin, config.spawnCooldownMin * config.loneIntruderCooldownScale, "minimum cooldown")
    killGroup(env, g)
    env.advance(cooldownMin - config.checkInterval)
    h.eq(#interceptorGroups(env), 1, "second wave inside the lone intruder cooldown")
end)

h.test("a lone intruder waits longer between waves whatever the player count", function()
    local env = setup()
    local config = AirIntercept.config
    local mozdok = airfield("Mozdok")
    -- Outside the zone
    for i = 1, 4 do
        env.addPlayer("Eagle" .. i, 0, 0, { type = "F-15C" })
    end
    env.addPlayer("Viper1", mozdok.position.x, mozdok.position.y)
    local loneMin, loneMax = AirIntercept:spawnCooldownRange()
    h.eq(loneMin, config.spawnCooldownMin * config.loneIntruderCooldownScale, "one intruder: minimum")
    h.eq(loneMax, config.spawnCooldownMax * config.loneIntruderCooldownScale, "one intruder: maximum")
    env.addPlayer("Viper2", mozdok.position.x, mozdok.position.y)
    h.eq(AirIntercept:spawnCooldownRange(), config.spawnCooldownMin, "two intruders: minimum")
end)

---Start a cooldown and a slot delay against a lone intruder, each the longest
---possible, without spawning a wave
---@return InterceptAirfieldState
local function startLoneTimers()
    local scale = AirIntercept.config.loneIntruderCooldownScale
    local duration = AirIntercept.config.spawnCooldownMax * scale
    local afState = AirIntercept.state.airfieldState.Mozdok
    afState.lastSpawnTime = timer.getTime()
    afState.nextCooldownDuration = duration
    afState.cooldownScale = scale
    AirIntercept.state.groups["FRE-IN-Flight-99"] = { airfieldName = "Mozdok", activeCount = 1 }
    local delay = { groupName = "FRE-IN-Flight-99", startTime = timer.getTime(), duration = duration, scale = scale }
    AirIntercept.state.slotDelays["FRE-IN-Flight-99-Fighter-1"] = delay
    AirIntercept:scheduleSlotRelease("FRE-IN-Flight-99-Fighter-1", delay)
    return afState
end

h.test("waves and kills against a lone intruder record the lone intruder scale", function()
    local env = setup()
    local g = mozdokWave(env, 1)
    killGroup(env, g)
    local scale = AirIntercept.config.loneIntruderCooldownScale
    h.eq(AirIntercept.state.airfieldState.Mozdok.cooldownScale, scale, "cooldown")
    h.eq(AirIntercept.state.slotDelays[g.units[1].name].scale, scale, "slot delay")
end)

h.test("running timers are shortened when a second player enters the zone", function()
    local env = setup()
    local config = AirIntercept.config
    local mozdok = airfield("Mozdok")
    env.addPlayer("Viper1", mozdok.position.x, mozdok.position.y)
    local afState = startLoneTimers()
    env.advance(config.checkInterval)
    h.eq(afState.nextCooldownDuration, config.spawnCooldownMax * config.loneIntruderCooldownScale, "one intruder")

    env.addPlayer("Viper2", mozdok.position.x, mozdok.position.y)
    env.advance(config.checkInterval)
    local shortened = config.spawnCooldownMax * config.smallGroupCooldownScale
    h.eq(afState.nextCooldownDuration, shortened, "two intruders: cooldown")
    h.ok(env.logHasEvent("airfield cooldown shortened"), "shortened cooldown not logged")
    h.ok(env.logHasEvent("interceptor slot delay shortened"), "shortened slot delay not logged")
    h.eq(groupActiveCount("FRE-IN-Flight-99"), 1, "slot freed before the shortened delay")

    env.advance(config.checkInterval)
    h.eq(afState.nextCooldownDuration, shortened, "cooldown shortened twice")
    env.advance(shortened - 2 * config.checkInterval)
    h.eq(groupActiveCount("FRE-IN-Flight-99"), nil, "slot held after the shortened delay")
end)

h.test("a slot is freed at once if its shortened delay has already ended", function()
    local env = setup()
    local config = AirIntercept.config
    local mozdok = airfield("Mozdok")
    startLoneTimers()
    env.advance(config.spawnCooldownMax * config.smallGroupCooldownScale + config.checkInterval)
    h.eq(groupActiveCount("FRE-IN-Flight-99"), 1, "slot freed without a second player")
    env.addPlayer("Viper1", mozdok.position.x, mozdok.position.y)
    env.addPlayer("Viper2", mozdok.position.x, mozdok.position.y)
    env.advance(config.checkInterval)
    h.eq(groupActiveCount("FRE-IN-Flight-99"), nil, "slot held after two players entered")

    -- The release scheduled before the delay was shortened must not free
    -- another slot of the same group
    AirIntercept.state.groups["FRE-IN-Flight-99"] = { airfieldName = "Mozdok", activeCount = 1 }
    env.advance(config.spawnCooldownMax * config.loneIntruderCooldownScale)
    h.eq(groupActiveCount("FRE-IN-Flight-99"), 1, "slot freed twice")
end)

h.test("running timers are not shortened when a lone intruder leaves the zone", function()
    local env = setup()
    local config = AirIntercept.config
    local mozdok = airfield("Mozdok")
    local player = env.addPlayer("Viper", mozdok.position.x, mozdok.position.y)
    local afState = startLoneTimers()
    env.removePlayer(player)
    env.advance(config.checkInterval)
    h.ok(AirIntercept:cooldownScale() < config.loneIntruderCooldownScale, "test needs a lower scale")
    h.eq(afState.nextCooldownDuration, config.spawnCooldownMax * config.loneIntruderCooldownScale)
end)

h.test("a lone intruder faces at most the lone intruder cap", function()
    local env = setup({ era = "PostColdWar" })
    local mozdok = airfield("Mozdok")
    -- Outside the zone
    for i = 1, 4 do
        env.addPlayer("Eagle" .. i, 0, 0, { type = "F-15C" })
    end
    env.addPlayer("Viper1", mozdok.position.x, mozdok.position.y)
    local cap = AirIntercept.config.loneIntruderMaxActive
    h.ok(AirIntercept:calculateDynamicMaxActive() > cap, "test needs a higher cap for groups")
    AirIntercept.state.groups["FRE-IN-Flight-99"] = { airfieldName = "Mozdok", activeCount = cap }
    env.advance(AirIntercept.config.checkInterval)
    h.eq(#interceptorGroups(env), 0, "one intruder: interceptor groups")
    h.ok(env.logHasEvent("launch blocked", "maxActive"), "cap block not logged")

    env.addPlayer("Viper2", mozdok.position.x, mozdok.position.y)
    env.advance(AirIntercept.config.checkInterval)
    h.ok(#interceptorGroups(env) > 0, "two intruders: no wave above the lone intruder cap")
end)

h.test("the lone intruder cap does not raise a lower cap", function()
    setup()
    AirIntercept.config.baseMaxActive = 2
    local cap = AirIntercept:calculateDynamicMaxActive()
    h.ok(cap < AirIntercept.config.loneIntruderMaxActive, "test needs a cap below the lone intruder cap")
    h.eq(AirIntercept:maxActiveAgainst(1), cap)
end)

h.test("one loss raising several events frees one slot", function()
    local env = setup()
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
    env.advance(select(2, AirIntercept:spawnCooldownRange()))
    h.eq(groupActiveCount(g.name), 1)
end)

h.test("a destroyed interceptor holds its slot until the delay ends", function()
    local env = setup()
    local g = mozdokWave(env, 1)
    h.eq(AirIntercept:activeInterceptorCount(), 1)
    killGroup(env, g)
    env.advance(AirIntercept.config.spawnCooldownMin - AirIntercept.config.checkInterval)
    h.eq(groupActiveCount(g.name), 1, "slot freed before the minimum delay")
    env.advance(select(2, AirIntercept:spawnCooldownRange()))
    h.eq(groupActiveCount(g.name), nil, "slot held after the maximum delay")
end)

-- A route point off the airdrome makes DCS air-start the group
h.test("interceptors start hot at the parking of their airfield", function()
    for _, name in ipairs(TEST_AIRFIELDS) do
        local env = setup()
        local airbase = Airbase.getByName(name)
        local base = airbase:getPoint()
        env.addPlayer("Viper", base.x, base.z)
        env.advance(AirIntercept.config.checkInterval)

        local groups = interceptorGroups(env)
        h.eq(#groups, 1, name .. " interceptor groups")
        local takeoff = groups[1].data.route.points[1]
        h.eq(takeoff.type, "TakeOffParkingHot", name .. " waypoint 1 type")
        h.eq(takeoff.action, "From Parking Area Hot", name .. " waypoint 1 action")
        h.eq(takeoff.airdromeId, airbase:getID(), name .. " waypoint 1 airdromeId")
        h.eq(takeoff.x, base.x, name .. " waypoint 1 x")
        h.eq(takeoff.y, base.z, name .. " waypoint 1 y")
        for _, u in ipairs(groups[1].units) do
            h.eq(u.x, base.x, u.name .. " x")
            h.eq(u.z, base.z, u.name .. " y")
        end
        h.ok(not env.logHasEvent("airfield not found"), name .. " was not found")
    end
end)

---@param optionID integer
---@return integer? value Option set at the first waypoint of an interceptor group
local function airOption(group, optionID)
    for _, task in ipairs(group.data.route.points[1].task.params.tasks) do
        local action = task.id == "WrappedAction" and task.params.action
        if action and action.params.name == optionID then
            return action.params.value
        end
    end
    return nil
end

h.test("interceptors fly to the target weapons free", function()
    local env = setup()
    local g = mozdokWave(env, 1)
    local target = coalition.getPlayers(coalition.side.BLUE)[1]:getPoint()
    local points = g.data.route.points
    h.eq(#points, 3, "route points")

    local base = airbaseByID(airfield("Mozdok").airdromeID):getPoint()
    h.eq(points[2].x, (base.x + target.x) / 2, "waypoint 2 x is halfway")
    h.eq(points[2].y, (base.z + target.z) / 2, "waypoint 2 y is halfway")
    h.eq(points[3].x, target.x, "waypoint 3 x is the target")
    h.eq(points[3].y, target.z, "waypoint 3 y is the target")

    local engagesAir = false
    for _, task in ipairs(points[1].task.params.tasks) do
        local isAirEngage = task.id == "EngageTargets" and contains(task.params.targetTypes, "Air")
        engagesAir = engagesAir or isAirEngage
    end
    h.ok(engagesAir, "no EngageTargets Air task")
    h.eq(airOption(g, AI.Option.Air.id.ROE), AI.Option.Air.val.ROE.WEAPON_FREE)
end)

h.test("interceptors that hold fire launch with weapons hold", function()
    local env = setup({ holdFire = true })
    local g = mozdokWave(env, 1)
    h.eq(airOption(g, AI.Option.Air.id.ROE), AI.Option.Air.val.ROE.WEAPON_HOLD)
end)

h.test("interceptors jam when a radar locks them", function()
    local env = setup()
    local g = mozdokWave(env, 1)
    h.eq(airOption(g, AI.Option.Air.id.ECM_USING), AI.Option.Air.val.ECM_USING.USE_IF_ONLY_LOCK_BY_RADAR)
end)

h.test("interceptors return to base when out of air-to-air missiles", function()
    local env = setup()
    local g = mozdokWave(env, 1)
    h.eq(airOption(g, AI.Option.Air.id.RTB_ON_OUT_OF_AMMO), Weapon.flag.AnyAAM)
end)

h.test("only Training (A2A) interceptors hold fire", function()
    for difficulty, holdFire in pairs({ TrainingAirToAir = true, Normal = false, Hard = false }) do
        local env = h.load()
        h.generate(env, difficulty, "45", "northwest")
        h.ok(AirIntercept.state.enabled, difficulty .. " has no interceptors")
        h.eq(AirIntercept.state.holdFire, holdFire, difficulty)
    end
end)

h.test("no interceptors before the system is enabled", function()
    local env = h.load()
    AirIntercept:init()
    local mozdok = Airbase.getByName("Mozdok"):getPoint()
    env.addPlayer("Viper", mozdok.x, mozdok.z)
    env.advance(AirIntercept.config.checkInterval * 3)
    h.eq(#interceptorGroups(env), 0)
end)

h.test("wave size is limited to the free slots under the active cap", function()
    local env = setup()
    AirIntercept.config.baseMaxActive = 2
    local mozdok = airfield("Mozdok")
    for i = 1, 5 do
        env.addPlayer("Hog" .. i, mozdok.position.x, mozdok.position.y, { type = "A-10C_2" })
    end
    local cap = AirIntercept:calculateDynamicMaxActive()
    h.ok(cap < AirIntercept:calculateResponseSize(5), "test needs a cap below the response size")

    env.advance(AirIntercept.config.checkInterval)
    local groups = interceptorGroups(env)
    h.eq(#groups, 1, "interceptor groups")
    h.eq(#groups[1].units, cap, "flight size")
    h.eq(AirIntercept:activeInterceptorCount(), cap, "total airborne")
end)

h.test("no spawn when the target is gone", function()
    local env = setup()
    local mozdok = airfield("Mozdok")
    local player = env.addPlayer("Viper", mozdok.position.x, mozdok.position.y)
    env.killUnit(player.name)
    h.eq(AirIntercept:createInterceptorGroup(mozdok, 1, player.object, "frontline"), nil)
end)

h.test("two airfields launch one wave per global cooldown", function()
    local env = setup()
    local kutaisi, kobuleti = airfield("Kutaisi"), airfield("Kobuleti")
    env.addPlayer("Viper1", kutaisi.position.x, kutaisi.position.y)
    env.addPlayer("Viper2", kobuleti.position.x, kobuleti.position.y)
    h.ok(AirIntercept:calculateDynamicMaxActive() >= 2, "test needs room for two waves")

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
    h.ok(groups[1].groupID ~= groups[2].groupID, "waves share a group ID")
end)

h.test("landed interceptor frees its slot and is removed after a delay", function()
    local env = setup()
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
    local env = setup()
    mozdokWave(env, 1)
    local player = env.players[1]
    env.fireEvent({ id = world.event.S_EVENT_LAND, initiator = player.object })
    h.eq(AirIntercept:activeInterceptorCount(), 1)
    env.advance(LANDED_DESPAWN_DELAY_SECONDS * 2)
    h.ok(player.object:isExist(), "player removed after landing")
end)

h.test("destroyed group is dropped from airfield tracking", function()
    local env = setup()
    local g = mozdokWave(env, 3)
    h.eq(AirIntercept.state.groups[g.name].airfieldName, "Mozdok")
    killGroup(env, g)
    env.advance(select(2, AirIntercept:spawnCooldownRange()))
    h.eq(AirIntercept.state.groups[g.name], nil, "group still tracked")
end)

h.test("loss in a group does not count against a group with a longer name", function()
    setup()
    local state = AirIntercept.state
    state.groups["FRE-IN-Flight-1"] = { airfieldName = "Mozdok", activeCount = 1 }
    state.groups["FRE-IN-Flight-12"] = { airfieldName = "Mozdok", activeCount = 2 }
    AirIntercept:releaseUnitNow("FRE-IN-Flight-12-Fighter-1")
    h.eq(groupActiveCount("FRE-IN-Flight-1"), 1, "group 1")
    h.eq(groupActiveCount("FRE-IN-Flight-12"), 1, "group 12")
    h.eq(AirIntercept:activeInterceptorCount(), 2)
end)

h.test("death of a unit that is not an interceptor is ignored", function()
    local env = setup()
    local g = mozdokWave(env, 1)
    local player = env.players[1]
    env.fireEvent({ id = world.event.S_EVENT_DEAD, initiator = player.object })
    h.eq(AirIntercept:activeInterceptorCount(), 1)
    h.eq(groupActiveCount(g.name), 1)
end)

h.test("player inside an exclusion does not draw interceptors", function()
    local env = setup()
    local mozdok = airfield("Mozdok")
    AirIntercept.state.zone.exclusions = { { center = mozdok.position, radius = TEST_ZONE_RADIUS_METERS } }
    env.addPlayer("Viper", mozdok.position.x, mozdok.position.y)
    env.advance(AirIntercept.config.checkInterval * 3)
    h.eq(#interceptorGroups(env), 0)
end)

h.test("player outside every zone circle does not draw interceptors", function()
    local env = setup()
    local krymsk = Airbase.getByName("Krymsk"):getPoint()
    env.addPlayer("Viper", krymsk.x, krymsk.z)
    env.advance(AirIntercept.config.checkInterval * 3)
    h.eq(#interceptorGroups(env), 0)
end)

h.test("the launch airfield nearest the intruder responds", function()
    local env = setup()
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

h.test("launch airfields are ordered from the front to the rear", function()
    h.load()
    local home = assert(OperationInfinity.state.homeAirbase)
    local targetAerodromes = {}
    for _, name in ipairs(OperationInfinity.config.aerodromeRegions.southwest_coast.aerodromes) do
        targetAerodromes[#targetAerodromes + 1] = OperationInfinity.state.aerodromes[name]
    end
    OperationInfinity.state.battlefield.targetAerodromes = targetAerodromes

    local names = OperationInfinity:getInterceptAirfields()
    h.ok(#names > 1, "test needs more than one launch airfield")
    for i = 2, #names do
        local previous = Spatial:getDistance2D(home, assert(OperationInfinity.state.aerodromes[names[i - 1]]))
        local current = Spatial:getDistance2D(home, assert(OperationInfinity.state.aerodromes[names[i]]))
        h.ok(previous <= current, names[i - 1] .. " is farther from Krymsk than " .. names[i])
    end
end)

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

h.test("approach route targets do not draw interceptors", function()
    local env = h.load()
    h.generate(env, "Hard", "45", "central_coast")
    local included, total = approachRouteCircles()
    h.ok(total > 0, "no approach route targets")
    h.eq(included, 0, "approach route circles")
end)

h.test("Maykop draws interceptors from Maykop and the Patriot range around Krymsk is excluded", function()
    local env = h.load()
    h.generate(env, "Normal", "45", "northwest")

    local zone = AirIntercept.state.zone
    h.ok(#zone.circles > 0, "no zone circles")
    h.ok(#zone.exclusions > 0, "no Patriot exclusions")
    for _, exclusion in ipairs(zone.exclusions) do
        h.eq(exclusion.radius, OperationInfinity.config.airIntercept.launcherRanges["Patriot ln"], "exclusion radius")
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
    local env = setup()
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
    local env = setup()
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
    local env = setup()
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
    local env = setup()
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
    local env = setup()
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
    local env = setup()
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
    local env = setup()
    local g = mozdokWave(env, 1)
    g.units[1].inAir = true
    env.advance(AirIntercept.config.departureStallTimeout + AirIntercept.config.departureCheckInterval)
    h.ok(g.object:isExist(), "airborne flight removed")
    h.eq(AirIntercept.state.airfieldState.Mozdok.closedUntil, 0)
    h.eq(AirIntercept.state.departures[g.name], nil, "departure still watched")
end)

h.test("a wingman stuck after the lead takes off is removed alone", function()
    local env = setup()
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
    local env = setup()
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
    local env = setup()
    local g = mozdokWave(env, 3)
    stopLaunching()
    taxi(env, { g.units[1] }, AirIntercept.config.departureStallTimeout * 2, taxiStep())
    h.ok(g.units[2].object:isExist(), "wingman removed while its lead taxied")
    h.eq(AirIntercept.state.airfieldState.Mozdok.closedUntil, 0)
end)

h.test("a flight that creeps without taking off is removed at the deadline", function()
    local env = setup()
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
    local env = setup()
    local g = mozdokWave(env, 1)
    killGroup(env, g)
    env.advance(AirIntercept.config.departureStallTimeout)
    h.eq(AirIntercept.state.departures[g.name], nil, "departure still watched")
    h.eq(AirIntercept.state.airfieldState.Mozdok.closedUntil, 0, "airfield closed")
end)

-- Group:destroy() from another script can raise no event
h.test("a unit destroyed on the ground without an event frees its slot", function()
    local env = setup()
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
    local env = setup()
    local mozdok = airfield("Mozdok")
    AirIntercept.state.airfieldState.Mozdok.closedUntil = timer.getTime() + AirIntercept.config.airfieldClosedDuration
    h.ok(AirIntercept:nearestAirfield(mozdok.position).name ~= "Mozdok", "closed airfield chosen")
    env.advance(AirIntercept.config.airfieldClosedDuration)
    h.eq(AirIntercept:nearestAirfield(mozdok.position).name, "Mozdok", "after the closed duration")
end)

---@param name string
---@return InterceptIntruder[]
local function intrudersOver(env, name)
    local a = airfield(name)
    local player = env.addPlayer("Viper", a.position.x, a.position.y)
    return { { unit = player.object, x = a.position.x, y = a.position.y, velocity = { x = 0, y = 0 } } }
end

---@param parts InterceptLaunch[]
---@return InterceptLaunch
local function onlyPart(parts)
    h.eq(#parts, 1, "wave parts")
    return parts[1]
end

h.test("intruders far from the front airfield draw frontline fighters from it", function()
    local env = setup({ era = "PostColdWar" })
    AirIntercept.config.rearLaunchChance = 1
    AirIntercept.config.waveSplitChance = 1
    local kutaisi = airfield("Kutaisi")
    local farAway = kutaisi.position.x + AirIntercept.config.rearLaunchRange + 1
    local intruders = { { x = farAway, y = kutaisi.position.y, velocity = { x = 0, y = 0 } } }
    local launch = onlyPart(AirIntercept:planLaunch(kutaisi, intruders, 2))
    h.eq(launch.airfield.name, "Kutaisi")
    h.eq(launch.role, "frontline")
    h.eq(launch.flightSize, 2)
    h.ok(env.logHasEvent("launch planned", "intrudersOutsideRearLaunchRange"), "decision not logged")
end)

h.test("unsplit waves near the front airfield launch whole from the front or the rear", function()
    local env = setup({ era = "PostColdWar" })
    AirIntercept.config.rearLaunchChance = 0.5
    AirIntercept.config.waveSplitChance = 0
    local intruders = intrudersOver(env, "Kutaisi")
    local kutaisi = airfield("Kutaisi")
    local launches = {}
    for _ = 1, 20 do
        local launch = onlyPart(AirIntercept:planLaunch(kutaisi, intruders, 4))
        h.eq(launch.flightSize, 4, "whole wave")
        launches[launch.airfield.name .. " " .. launch.role] = true
    end
    h.ok(launches["Kutaisi frontline"], "no frontline wave from Kutaisi")
    h.ok(launches["Tbilisi-Lochini longRange"], "no long-range wave from Tbilisi")
    h.eq(launches["Kutaisi longRange"], nil, "long-range wave from the front airfield")
end)

h.test("a split wave launches from the front and the rear", function()
    local env = setup({ era = "PostColdWar" })
    AirIntercept.config.rearLaunchChance = 0.5
    AirIntercept.config.waveSplitChance = 1
    local parts = AirIntercept:planLaunch(airfield("Kutaisi"), intrudersOver(env, "Kutaisi"), 2)
    h.eq(#parts, 2, "wave parts")
    h.eq(parts[1].airfield.name, "Kutaisi")
    h.eq(parts[1].role, "frontline")
    h.eq(parts[1].flightSize, 1)
    h.eq(parts[2].airfield.name, "Tbilisi-Lochini")
    h.eq(parts[2].role, "longRange")
    h.eq(parts[2].flightSize, 1)
end)

h.test("one-aircraft waves are not split and launch from the front or the rear", function()
    local env = setup({ era = "PostColdWar" })
    AirIntercept.config.rearLaunchChance = 0.5
    AirIntercept.config.waveSplitChance = 1
    local intruders = intrudersOver(env, "Kutaisi")
    local launches = {}
    for _ = 1, 20 do
        local launch = onlyPart(AirIntercept:planLaunch(airfield("Kutaisi"), intruders, 1))
        h.eq(launch.flightSize, 1)
        launches[launch.airfield.name] = true
    end
    h.ok(launches.Kutaisi, "no wave from the front")
    h.ok(launches["Tbilisi-Lochini"], "no wave from the rear")
end)

h.test("a split wave of three sends one or two aircraft to the rear", function()
    local env = setup({ era = "PostColdWar" })
    AirIntercept.config.rearLaunchChance = 0.5
    AirIntercept.config.waveSplitChance = 1
    local intruders = intrudersOver(env, "Kutaisi")
    local rearCounts = {}
    for _ = 1, 20 do
        local parts = AirIntercept:planLaunch(airfield("Kutaisi"), intruders, 3)
        h.eq(#parts, 2, "wave parts")
        h.eq(parts[1].flightSize + parts[2].flightSize, 3, "wave size")
        rearCounts[parts[2].flightSize] = true
    end
    h.ok(rearCounts[1], "never one aircraft to the rear")
    h.ok(rearCounts[2], "never two aircraft to the rear")
    h.ok(env.logHasEvent("launch planned", '"splitWave":true'), "split not logged")
end)

h.test("a split wave with a rear share of 0 or 1 has one part", function()
    local env = setup({ era = "PostColdWar" })
    AirIntercept.config.waveSplitChance = 1
    local intruders = intrudersOver(env, "Kutaisi")
    AirIntercept.config.rearLaunchChance = 0
    local launch = onlyPart(AirIntercept:planLaunch(airfield("Kutaisi"), intruders, 2))
    h.eq(launch.airfield.name, "Kutaisi")
    h.eq(launch.role, "frontline")
    AirIntercept.config.rearLaunchChance = 1
    launch = onlyPart(AirIntercept:planLaunch(airfield("Kutaisi"), intruders, 2))
    h.eq(launch.airfield.name, "Tbilisi-Lochini")
    h.eq(launch.role, "longRange")
    h.ok(not env.logHasEvent("launch planned", '"splitWave":true'), "unsplit wave logged as split")
end)

h.test("a split draw that rounds to one airfield logs splitWave false", function()
    local env = setup({ era = "PostColdWar" })
    AirIntercept.config.rearLaunchChance = 0.75
    AirIntercept.config.waveSplitChance = 1
    local intruders = intrudersOver(env, "Kutaisi")
    local singleCount, splitCount = 0, 0
    for _ = 1, 30 do
        local parts = AirIntercept:planLaunch(airfield("Kutaisi"), intruders, 2)
        if #parts == 1 then
            singleCount = singleCount + 1
        else
            splitCount = splitCount + 1
        end
    end
    h.ok(singleCount > 0, "never rounded to a single-airfield wave")
    h.ok(splitCount > 0, "never produced a two-airfield wave")
    h.eq(#env.logEvents("launch planned", '"splitWave":false'), singleCount,
        "single-airfield waves logged splitWave false")
    h.eq(#env.logEvents("launch planned", '"splitWave":true'), splitCount, "two-airfield waves logged splitWave true")
end)

-- Three intruders draw a response of two, split one and one
local function splitWaveAtMozdok(env)
    AirIntercept.config.rearLaunchChance = 0.5
    AirIntercept.config.waveSplitChance = 1
    local mozdok = airfield("Mozdok")
    for i = 1, 3 do
        env.addPlayer("Viper" .. i, mozdok.position.x, mozdok.position.y)
    end
end

h.test("both parts of a split wave spawn in one check", function()
    local env = setup({ era = "PostColdWar" })
    splitWaveAtMozdok(env)
    env.advance(AirIntercept.config.checkInterval)

    local groups = interceptorGroups(env)
    h.eq(#groups, 2, "interceptor groups")
    h.eq(launchAirfield(groups[1].name), "Mozdok")
    h.eq(launchAirfield(groups[2].name), "Tbilisi-Lochini")
    h.ok(contains(UnitTemplates:getFighterTypes("PostColdWar", "frontline"), groups[1].units[1].type), "front type")
    h.ok(contains(UnitTemplates:getFighterTypes("PostColdWar", "longRange"), groups[2].units[1].type), "rear type")
    h.ok(env.logHasEvent("interceptors launching", "rearLaunchChosen"), "no rear launch logged")
end)

---@param name string
local function startCooldown(name)
    local afState = AirIntercept.state.airfieldState[name]
    afState.lastSpawnTime = timer.getTime()
    afState.nextCooldownDuration = AirIntercept.config.spawnCooldownMax
end

h.test("a split part whose airfield is cooling down launches from the other airfield", function()
    for cooling, launching in pairs({ Mozdok = "Tbilisi-Lochini", ["Tbilisi-Lochini"] = "Mozdok" }) do
        local env = setup({ era = "PostColdWar" })
        splitWaveAtMozdok(env)
        startCooldown(cooling)
        env.advance(AirIntercept.config.checkInterval)

        local groups = interceptorGroups(env)
        h.eq(#groups, 1, cooling .. " cooling: interceptor groups")
        h.eq(launchAirfield(groups[1].name), launching, cooling .. " cooling: launch airfield")
        h.eq(#groups[1].units, 2, cooling .. " cooling: flight size")
        local role = launching == "Mozdok" and "frontline" or "longRange"
        local types = UnitTemplates:getFighterTypes("PostColdWar", role)
        h.ok(contains(types, groups[1].units[1].type), cooling .. " cooling: type " .. groups[1].units[1].type)
        h.ok(env.logHasEvent("blocked aircraft reassigned"), cooling .. " cooling: reassignment not logged")
    end
end)

h.test("no aircraft launch when both parts of a split wave are cooling down", function()
    local env = setup({ era = "PostColdWar" })
    splitWaveAtMozdok(env)
    startCooldown("Mozdok")
    startCooldown("Tbilisi-Lochini")
    env.advance(AirIntercept.config.checkInterval)
    h.eq(#interceptorGroups(env), 0, "interceptor groups")
    h.eq(AirIntercept.state.lastGlobalSpawnTime, nil, "global cooldown started")
    h.eq(#env.logEvents("launch blocked", "airfieldCooldown"), 1, "blocked front part logged")
    h.eq(#env.logEvents("launch blocked", "noRearAirfieldReady"), 1, "blocked rear part logged")
end)

h.test("a split part that fails to spawn does not stop the other part", function()
    local env = setup({ era = "PostColdWar" })
    splitWaveAtMozdok(env)
    local tbilisiID = airfield("Tbilisi-Lochini").airdromeID
    local addGroup = coalition.addGroup
    coalition.addGroup = function(countryID, category, data)
        if data.route.points[1].airdromeId == tbilisiID then
            return nil
        end
        return addGroup(countryID, category, data)
    end
    env.advance(AirIntercept.config.checkInterval)
    coalition.addGroup = addGroup

    local groups = interceptorGroups(env)
    h.eq(#groups, 1, "interceptor groups")
    h.eq(launchAirfield(groups[1].name), "Mozdok")
    h.ok(AirIntercept.state.lastGlobalSpawnTime, "global cooldown not started")
    h.ok(env.logHasEvent("interceptor spawn failed"), "failure not logged")
    h.ok(env.logHasEvent("wave launched", '"aircraft":1'), "outcome not logged")
end)

h.test("a wave at the active cap does not launch", function()
    local env = setup()
    local mozdok = airfield("Mozdok")
    env.addPlayer("Viper", mozdok.position.x, mozdok.position.y)
    local cap = AirIntercept:calculateDynamicMaxActive()
    AirIntercept.state.groups["FRE-IN-Flight-99"] = { airfieldName = "Mozdok", activeCount = cap }
    env.advance(AirIntercept.config.checkInterval)
    h.eq(#interceptorGroups(env), 0, "interceptor groups")
    h.ok(env.logHasEvent("launch blocked", "maxActive"), "cap block not logged")
end)

h.test("a rear launch skips rear airfields near the intruders", function()
    local env = setup({ era = "PostColdWar" })
    AirIntercept.config.rearLaunchChance = 1
    local intruders = intrudersOver(env, "Kobuleti")
    local kutaisiThreatened = AirIntercept:isThreatened(airfield("Kutaisi"), intruders)
    h.ok(kutaisiThreatened, "test needs Kutaisi within rearLaunchRange of Kobuleti")
    local launch = onlyPart(AirIntercept:planLaunch(airfield("Kobuleti"), intruders, 1))
    h.eq(launch.airfield.name, "Tbilisi-Lochini", "Kutaisi is the nearest rear airfield but is threatened")
    h.eq(launch.role, "longRange")
    h.ok(env.logHasEvent("rear airfield skipped", "Kutaisi"), "skip not logged")
end)

h.test("a rear launch uses the nearest rear airfield when every rear airfield is threatened", function()
    local env = setup({ era = "PostColdWar" })
    AirIntercept.config.rearLaunchChance = 1
    local intruders = {}
    for _, name in ipairs({ "Kobuleti", "Kutaisi", "Mozdok", "Tbilisi-Lochini" }) do
        intruders[#intruders + 1] = intrudersOver(env, name)[1]
    end
    local launch = onlyPart(AirIntercept:planLaunch(airfield("Kobuleti"), intruders, 1))
    h.eq(launch.airfield.name, "Kutaisi")
    h.eq(launch.role, "longRange")
    h.ok(env.logHasEvent("rear airfield fallback", "allReadyRearAirfieldsThreatened"), "fallback not logged")
end)

h.test("a rear launch skips rear airfields that are cooling down", function()
    local env = setup({ era = "PostColdWar" })
    AirIntercept.config.rearLaunchChance = 1
    AirIntercept.config.waveSplitChance = 0
    startCooldown("Tbilisi-Lochini")
    local launch = onlyPart(AirIntercept:planLaunch(airfield("Kutaisi"), intrudersOver(env, "Kutaisi"), 2))
    h.eq(launch.airfield.name, "Mozdok", "Tbilisi is the nearest rear airfield but is cooling down")
    h.eq(launch.role, "longRange")
    h.ok(env.logHasEvent("rear airfield skipped", "airfieldCooldown"), "skip not logged")
end)

h.test("a wave that does not split does not launch while its airfield is cooling down", function()
    local env = setup({ era = "PostColdWar" })
    AirIntercept.config.waveSplitChance = 0
    local intruders = intrudersOver(env, "Kutaisi")

    AirIntercept.config.rearLaunchChance = 1
    startCooldown("Mozdok")
    startCooldown("Tbilisi-Lochini")
    h.eq(#AirIntercept:planLaunch(airfield("Kutaisi"), intruders, 2), 0, "rear cooling: wave parts")
    h.ok(env.logHasEvent("launch blocked", "noRearAirfieldReady"), "rear cooling: block not logged")

    env = setup({ era = "PostColdWar" })
    AirIntercept.config.waveSplitChance = 0
    intruders = intrudersOver(env, "Kutaisi")
    startCooldown("Kutaisi")
    h.eq(#AirIntercept:planLaunch(airfield("Kutaisi"), intruders, 2), 0, "front cooling: wave parts")
    h.ok(env.logHasEvent("launch blocked", "airfieldCooldown"), "front cooling: block not logged")
    h.ok(not env.logHasEvent("launch planned"), "blocked wave logged as planned")
end)

h.test("a rear launch skips rear airfields near intruders assigned to other airfields", function()
    local env = setup({ era = "PostColdWar" })
    AirIntercept.config.rearLaunchChance = 1
    AirIntercept.config.waveSplitChance = 0
    local kutaisi = airfield("Kutaisi")
    local tbilisi = airfield("Tbilisi-Lochini")
    env.addPlayer("Viper1", kutaisi.position.x, kutaisi.position.y)
    env.addPlayer("Viper2", tbilisi.position.x, tbilisi.position.y)
    env.advance(AirIntercept.config.checkInterval)

    local groups = interceptorGroups(env)
    h.eq(#groups, 1, "interceptor groups")
    h.eq(launchAirfield(groups[1].name), "Mozdok", "Tbilisi is the nearest rear airfield but Viper2 is over it")
end)

h.test("the rearmost open airfield makes a last stand with both roles", function()
    local env = setup({ era = "PostColdWar" })
    AirIntercept.config.rearLaunchChance = 1
    AirIntercept.config.waveSplitChance = 1
    local tbilisi = airfield("Tbilisi-Lochini")
    local launch = onlyPart(AirIntercept:planLaunch(tbilisi, intrudersOver(env, "Tbilisi-Lochini"), 2))
    h.eq(launch.airfield.name, "Tbilisi-Lochini")
    h.eq(launch.role, "all")

    -- Closed rear airfields cannot launch, so Kutaisi is the last open one
    local now = timer.getTime()
    AirIntercept.state.airfieldState.Mozdok.closedUntil = now + AirIntercept.config.airfieldClosedDuration
    AirIntercept.state.airfieldState["Tbilisi-Lochini"].closedUntil = now + AirIntercept.config.airfieldClosedDuration
    launch = onlyPart(AirIntercept:planLaunch(airfield("Kutaisi"), intrudersOver(env, "Kutaisi"), 2))
    h.eq(launch.airfield.name, "Kutaisi")
    h.eq(launch.role, "all")
    h.ok(env.logHasEvent("launch planned", "lastStand"), "last stand not logged")
end)

local TAKEOFF_SEPARATION_METERS = 20 * 1852

---Build an intruder north of an airfield.
---@param name string
---@param distanceNm number
---@param northKnots number Negative flies toward the airfield
---@return InterceptIntruder[]
local function intruderNorthOf(env, name, distanceNm, northKnots)
    AirIntercept.config.minTakeoffSeparation = TAKEOFF_SEPARATION_METERS
    local a = airfield(name)
    local position = { x = a.position.x + distanceNm * Measure.nauticalMile, y = a.position.y }
    local player = env.addPlayer("Viper", position.x, position.y)
    return {
        { unit = player.object, x = position.x, y = position.y, velocity = { x = northKnots * Measure.knot, y = 0 } },
    }
end

h.test("most waves launch from the rear by default", function()
    h.load()
    local defaultChance = AirIntercept.config.rearLaunchChance
    local env = setup({ era = "PostColdWar" })
    AirIntercept.config.rearLaunchChance = defaultChance
    local intruders = intrudersOver(env, "Kutaisi")
    local WAVES = 200
    local rearWaves = 0
    for _ = 1, WAVES do
        local launch = onlyPart(AirIntercept:planLaunch(airfield("Kutaisi"), intruders, 1))
        if launch.airfield.name ~= "Kutaisi" then
            rearWaves = rearWaves + 1
        end
    end
    h.ok(rearWaves > WAVES / 2, rearWaves .. " of " .. WAVES .. " waves launched from the rear")
    h.ok(rearWaves < WAVES, "no wave launched from the front")
end)

-- An intruder 45 nm away at 490 knots reaches the airfield in about 5.5 minutes
h.test("the front airfield does not launch when an intruder would be near it at takeoff", function()
    local env = setup({ era = "PostColdWar" })
    local intruders = intruderNorthOf(env, "Kutaisi", 45, -490)
    h.eq(#AirIntercept:planLaunch(airfield("Kutaisi"), intruders, 1), 0, "wave parts")
    h.ok(env.logHasEvent("launch blocked", "intruderNearAtTakeoff"), "block not logged")
end)

h.test("the front airfield launches when intruders stay clear of it during takeoff", function()
    for _, case in ipairs({ { 45, 0 }, { 45, 490 }, { 65, -490 } }) do
        local env = setup({ era = "PostColdWar" })
        local intruders = intruderNorthOf(env, "Kutaisi", case[1], case[2])
        local launch = onlyPart(AirIntercept:planLaunch(airfield("Kutaisi"), intruders, 1))
        h.eq(launch.airfield.name, "Kutaisi", case[1] .. " nm at " .. case[2] .. " knots")
    end
end)

h.test("a split wave launches whole from the rear when an intruder is over the front airfield", function()
    local env = setup({ era = "PostColdWar" })
    AirIntercept.config.rearLaunchChance = 0.5
    AirIntercept.config.waveSplitChance = 1
    local launch = onlyPart(AirIntercept:planLaunch(airfield("Kutaisi"), intruderNorthOf(env, "Kutaisi", 0, 0), 2))
    h.eq(launch.airfield.name, "Tbilisi-Lochini")
    h.eq(launch.flightSize, 2)
end)

h.test("a rear launch does not fall back to a rear airfield with an intruder over it", function()
    local env = setup({ era = "PostColdWar" })
    AirIntercept.config.rearLaunchChance = 1
    local intruders = {}
    for _, name in ipairs({ "Kutaisi", "Mozdok", "Tbilisi-Lochini" }) do
        intruders[#intruders + 1] = intruderNorthOf(env, name, 0, 0)[1]
    end
    h.eq(#AirIntercept:planLaunch(airfield("Kutaisi"), intruders, 1), 0, "wave parts")
    h.ok(env.logHasEvent("launch blocked", "noRearAirfieldReady"), "block not logged")
end)

h.test("a last stand waits until intruders are clear of the airfield", function()
    local env = setup({ era = "PostColdWar" })
    local tbilisi = airfield("Tbilisi-Lochini")
    h.eq(#AirIntercept:planLaunch(tbilisi, intruderNorthOf(env, "Tbilisi-Lochini", 0, 0), 1), 0, "intruder overhead")
    local launch = onlyPart(AirIntercept:planLaunch(tbilisi, intruderNorthOf(env, "Tbilisi-Lochini", 30, 0), 1))
    h.eq(launch.airfield.name, "Tbilisi-Lochini")
end)

h.test("the intruder check reads player velocity", function()
    local env = setup({ era = "PostColdWar" })
    AirIntercept.config.minTakeoffSeparation = TAKEOFF_SEPARATION_METERS
    local a = airfield("Sukhumi-Babushara")
    -- Inside the zone circle, which has a radius of 27 nm
    local player = env.addPlayer("Viper", a.position.x + 25 * Measure.nauticalMile, a.position.y)
    player.vx = -490 * Measure.knot
    env.advance(AirIntercept.config.checkInterval)
    h.eq(#interceptorGroups(env), 0, "inbound")
    player.vx = 490 * Measure.knot
    env.advance(AirIntercept.config.checkInterval)
    h.eq(#interceptorGroups(env), 1, "outbound")
end)

local RAID_RANGE_METERS = 150 * 1852

---Add a player west of Mozdok, outside every zone circle.
---@param name string
---@param distanceNm number
---@param eastKnots number Positive flies toward Mozdok
local function addPlayerWestOfMozdok(env, name, distanceNm, eastKnots)
    local mozdok = airfield("Mozdok")
    local y = mozdok.position.y - distanceNm * Measure.nauticalMile
    local player = env.addPlayer(name, mozdok.position.x, y)
    player.vz = eastKnots * Measure.knot
    return player
end

---Set up Mozdok as the only launch airfield near the players.
local function setupRaid()
    local env = setup({ era = "PostColdWar" })
    AirIntercept.state.raidRange = RAID_RANGE_METERS
    AirIntercept.state.airfields = { airfield("Mozdok"), airfield("Tbilisi-Lochini") }
    AirIntercept.config.minTakeoffSeparation = TAKEOFF_SEPARATION_METERS
    return env
end

h.test("an inbound raid draws fighters from the front airfield before it enters the zone", function()
    for players = 2, 5 do
        local env = setupRaid()
        AirIntercept.config.raidResponseSizes[2] = { 1, 2 }
        for i = 1, players do
            addPlayerWestOfMozdok(env, "Viper" .. i, 130 + 2 * i, 490)
        end
        h.eq(#AirIntercept:findZoneIntruders(), 0, "players in the zone")
        env.advance(AirIntercept.config.checkInterval)

        local groups = interceptorGroups(env)
        h.eq(#groups, 1, players .. " players: interceptor groups")
        h.eq(launchAirfield(groups[1].name), "Mozdok")
        local sizes = AirIntercept.config.raidResponseSizes
        h.ok(contains(sizes[math.min(players, #sizes)], #groups[1].units), players .. " players: flight size")
    end
end)

h.test("the wave against a raid varies in size", function()
    setupRaid()
    local expected = { { 0 }, { 0, 1, 2 }, { 2, 3, 4 }, { 2, 3, 4 }, { 2, 3, 4 } }
    for players, sizes in ipairs(expected) do
        local drawn = {}
        for _ = 1, 200 do
            AirIntercept.state.raidDraw = nil
            drawn[AirIntercept:raidResponseSize(players)] = true
        end
        for size = 0, 5 do
            h.eq(drawn[size] == true, contains(sizes, size), players .. " players: size " .. size)
        end
    end
end)

h.test("a raid does not include players far from its lead", function()
    local env = setupRaid()
    addPlayerWestOfMozdok(env, "Viper1", 100, 490)
    addPlayerWestOfMozdok(env, "Viper2", 102, 490)
    addPlayerWestOfMozdok(env, "Viper3", 145, 490)
    AirIntercept.config.raidResponseSizes = { { 0 }, { 1 }, { 3 } }
    env.advance(AirIntercept.config.checkInterval)
    h.eq(#interceptorGroups(env)[1].units, 1, "flight size")
end)

h.test("players beyond the raid range or flying away draw no wave outside the zone", function()
    for _, case in ipairs({ { 155, 490 }, { 130, -490 }, { 130, 0 } }) do
        local env = setupRaid()
        AirIntercept.config.raidResponseSizes[2] = { 2 }
        addPlayerWestOfMozdok(env, "Viper1", case[1], case[2])
        addPlayerWestOfMozdok(env, "Viper2", case[1], case[2])
        env.advance(AirIntercept.config.checkInterval)
        h.eq(#interceptorGroups(env), 0, case[1] .. " nm at " .. case[2] .. " knots")
    end
end)

h.test("a raid inside an exclusion draws no wave", function()
    local env = setupRaid()
    AirIntercept.config.raidResponseSizes[2] = { 2 }
    local player = addPlayerWestOfMozdok(env, "Viper1", 130, 490)
    addPlayerWestOfMozdok(env, "Viper2", 130, 490)
    AirIntercept.state.zone.exclusions = {
        { center = { x = player.x, y = player.z }, radius = TEST_ZONE_RADIUS_METERS },
    }
    env.advance(AirIntercept.config.checkInterval)
    h.eq(#interceptorGroups(env), 0)
end)

h.test("a raid draws no second wave while interceptors are active", function()
    local env = setupRaid()
    AirIntercept.config.raidResponseSizes[2] = { 2 }
    addPlayerWestOfMozdok(env, "Viper1", 130, 490)
    addPlayerWestOfMozdok(env, "Viper2", 132, 490)
    env.advance(AirIntercept.config.checkInterval)
    local first = interceptorGroups(env)[1]
    for _, u in ipairs(first.units) do
        u.inAir = true
    end
    env.advance(select(2, AirIntercept:spawnCooldownRange()) + AirIntercept.config.globalSpawnCooldown)
    h.eq(#interceptorGroups(env), 1, "interceptor groups")
    h.ok(env.logHasEvent("raid skipped", "interceptorsActive"), "skip not logged")
end)

h.test("a raid that draws no interceptors does not draw again until it grows or the draw expires", function()
    local env = setupRaid()
    local config = AirIntercept.config
    config.raidResponseSizes = { { 0 }, { 0 }, { 3 } }
    addPlayerWestOfMozdok(env, "Viper1", 130, 490)
    addPlayerWestOfMozdok(env, "Viper2", 132, 490)
    env.advance(config.checkInterval)
    config.raidResponseSizes[2] = { 2 }
    env.advance(config.raidDrawDuration - config.checkInterval)
    h.eq(#interceptorGroups(env), 0, "drew again")
    env.advance(config.checkInterval * 2)
    h.eq(#interceptorGroups(env)[1].units, 2, "flight size after the draw expires")

    env = setupRaid()
    AirIntercept.config.raidResponseSizes = { { 0 }, { 0 }, { 3 } }
    addPlayerWestOfMozdok(env, "Viper1", 130, 490)
    addPlayerWestOfMozdok(env, "Viper2", 132, 490)
    env.advance(config.checkInterval)
    h.eq(#interceptorGroups(env), 0, "two players")
    addPlayerWestOfMozdok(env, "Viper3", 134, 490)
    env.advance(config.checkInterval)
    h.eq(#interceptorGroups(env)[1].units, 3, "flight size after a third player joins")
end)

h.test("a lone player draws no wave before entering the zone", function()
    local env = setupRaid()
    addPlayerWestOfMozdok(env, "Viper", 130, 490)
    env.advance(AirIntercept.config.checkInterval)
    h.eq(#interceptorGroups(env), 0, "interceptor groups")
    h.ok(env.logHasEvent("raid skipped", "drewNoInterceptors"), "skip not logged")
end)

h.test("a lone player draws no wave after an earlier raid launched", function()
    local env = setupRaid()
    AirIntercept.config.raidResponseSizes = { { 0 }, { 2 }, { 3 } }
    local p1 = addPlayerWestOfMozdok(env, "Viper1", 130, 490)
    local p2 = addPlayerWestOfMozdok(env, "Viper2", 132, 490)
    local p3 = addPlayerWestOfMozdok(env, "Viper3", 134, 490)
    env.advance(AirIntercept.config.checkInterval)

    local first = interceptorGroups(env)[1]
    assert(first, "raid wave did not launch")
    for _, u in ipairs(first.units) do
        env.fireEvent({ id = world.event.S_EVENT_LAND, initiator = u.object })
    end
    env.removePlayer(p2)
    env.removePlayer(p3)
    p1.vz = 490 * Measure.knot

    env.advance(select(2, AirIntercept:spawnCooldownRange()) + AirIntercept.config.globalSpawnCooldown)
    h.eq(#interceptorGroups(env), 1, "lone player inherited earlier raid draw")
end)

h.test("a raid that shrinks before launching redraws for its new size", function()
    local env = setupRaid()
    AirIntercept.config.raidResponseSizes = { { 0 }, { 1 }, { 3 } }
    addPlayerWestOfMozdok(env, "Viper1", 130, 490)
    addPlayerWestOfMozdok(env, "Viper2", 132, 490)
    local p3 = addPlayerWestOfMozdok(env, "Viper3", 134, 490)
    startCooldown("Mozdok")

    env.advance(AirIntercept.config.checkInterval)
    h.eq(#interceptorGroups(env), 0, "wave launched during cooldown")
    h.eq(AirIntercept.state.raidDraw.responseSize, 3, "initial draw")

    -- Shrink to two players: redraws for two instead of keeping the three-ship draw
    env.removePlayer(p3)
    AirIntercept.state.airfieldState.Mozdok.nextCooldownDuration = 0
    env.advance(AirIntercept.config.checkInterval)
    local groups = interceptorGroups(env)
    h.eq(#groups, 1, "wave after shrinking to two")
    h.eq(#groups[1].units, 1, "flight size after shrinking to two")

    -- Shrink from three to one before launching: draws no wave
    local env2 = setupRaid()
    AirIntercept.config.raidResponseSizes = { { 0 }, { 1 }, { 3 } }
    addPlayerWestOfMozdok(env2, "Viper1", 130, 490)
    local q2 = addPlayerWestOfMozdok(env2, "Viper2", 132, 490)
    local q3 = addPlayerWestOfMozdok(env2, "Viper3", 134, 490)
    startCooldown("Mozdok")

    env2.advance(AirIntercept.config.checkInterval)
    env2.removePlayer(q2)
    env2.removePlayer(q3)
    AirIntercept.state.airfieldState.Mozdok.nextCooldownDuration = 0
    env2.advance(AirIntercept.config.checkInterval)
    h.eq(#interceptorGroups(env2), 0, "lone player drew a wave after raid shrank")
    h.eq(AirIntercept:raidResponseSize(0), 0, "zero players")
end)

h.test("the raid range ends short of the support aircraft tracks", function()
    h.load()
    for regionKey, region in pairs(OperationInfinity.config.aerodromeRegions) do
        h.load()
        local battlefield = OperationInfinity.state.battlefield
        battlefield.regionKey = regionKey
        battlefield.targetAerodromes = {}
        for i, name in ipairs(region.aerodromes) do
            battlefield.targetAerodromes[i] = OperationInfinity.state.aerodromes[name]
        end

        local names = OperationInfinity:getInterceptAirfields()
        local range = OperationInfinity:getRaidRange(names)
        h.ok(range > 0 and range <= RAID_RANGE_METERS, regionKey .. ": range " .. range)
        for i in ipairs(OperationInfinity.config.supportAircraft) do
            local arcp = OperationInfinity:getSupportOrbit(regionKey, i).arcp
            for _, name in ipairs(names) do
                local distance = Spatial:getDistance2D(arcp, assert(OperationInfinity.state.aerodromes[name]))
                h.ok(distance > range, regionKey .. ": an ARCP is within the raid range of " .. name)
            end
        end
        if regionKey == "northeast" then
            h.eq(range, RAID_RANGE_METERS, "Mozdok has room for the full range")
        end
    end
end)

h.test("every era has fighters in both roles", function()
    h.load()
    for era in pairs(OperationInfinity.config.eraLabels) do
        h.ok(#UnitTemplates:getFighterTypes(era, "frontline") > 0, era .. " has no frontline fighters")
        h.ok(#UnitTemplates:getFighterTypes(era, "longRange") > 0, era .. " has no long-range interceptors")
    end
end)

h.test("airfield check loop continues after an error", function()
    local env = setup()
    local mozdok = airfield("Mozdok")
    local player = env.addPlayer("Viper", mozdok.position.x, mozdok.position.y)

    local getPoint = player.object.getPoint
    local failedOnce = false
    player.object.getPoint = function(self)
        if not failedOnce then
            failedOnce = true
            error("simulated player lookup failure")
        end
        return getPoint(self)
    end

    env.advance(AirIntercept.config.checkInterval)
    h.eq(#interceptorGroups(env), 0, "wave spawned on failed check")
    h.ok(env.logHasEvent("loop failed", "checkAirfields"), "loop failure not logged")

    env.advance(AirIntercept.config.checkInterval)
    h.eq(#interceptorGroups(env), 1, "loop stopped after error")
end)

h.test("departure check loop continues after an error", function()
    local env = setup()
    local g = mozdokWave(env, 1)
    stopLaunching()

    local getUnit = Unit.getByName
    local targetUnitName = g.units[1].name
    local failedOnce = false
    Unit.getByName = function(name)
        if name == targetUnitName and not failedOnce then
            failedOnce = true
            error("simulated unit lookup failure")
        end
        return getUnit(name)
    end

    env.advance(AirIntercept.config.departureCheckInterval)
    h.ok(env.logHasEvent("loop failed", g.name), "departure loop failure not logged with group")
    h.ok(g.object:isExist(), "group removed on failed check")

    env.advance(AirIntercept.config.departureParkingTimeout)
    h.ok(not g.object:isExist(), "departure loop stopped after error")
    h.ok(AirIntercept.state.airfieldState.Mozdok.closedUntil > timer.getTime(), "Mozdok not closed")
end)

h.test("event handler logs an error instead of raising it", function()
    local env = setup()
    local g = mozdokWave(env, 1)

    local schedule = timer.scheduleFunction
    ---@diagnostic disable-next-line: duplicate-set-field
    timer.scheduleFunction = function()
        error("simulated handler failure")
    end

    env.fireEvent({ id = world.event.S_EVENT_DEAD, initiator = g.units[1].object })
    timer.scheduleFunction = schedule
    h.ok(env.logHasEvent("event handler failed", "simulated handler failure"), "handler failure not logged")
end)

h.test("airfield check scans airborne players once per tick", function()
    local env = setup({ era = "PostColdWar" })
    splitWaveAtMozdok(env)
    local velocityCalls = 0
    for _, player in ipairs(env.players) do
        local getVelocity = player.object.getVelocity
        player.object.getVelocity = function(self)
            velocityCalls = velocityCalls + 1
            return getVelocity(self)
        end
    end

    env.advance(AirIntercept.config.checkInterval)
    h.eq(#interceptorGroups(env), 2, "split wave groups")
    h.eq(velocityCalls, #env.players, "split wave scanned players more than once")

    -- Empty zone checking for an inbound raid also scans once
    local env2 = setupRaid()
    AirIntercept.config.raidResponseSizes = { { 0 }, { 2 } }
    local p1 = addPlayerWestOfMozdok(env2, "Viper1", 130, 490)
    local p2 = addPlayerWestOfMozdok(env2, "Viper2", 132, 490)
    local raidVelocityCalls = 0
    for _, player in ipairs({ p1, p2 }) do
        local getVelocity = player.object.getVelocity
        player.object.getVelocity = function(self)
            raidVelocityCalls = raidVelocityCalls + 1
            return getVelocity(self)
        end
    end

    env2.advance(AirIntercept.config.checkInterval)
    h.eq(#interceptorGroups(env2), 1, "raid wave launched")
    h.eq(raidVelocityCalls, 2, "raid check scanned players more than once")
end)

h.test("spawnCooldownRange applies an explicit scale", function()
    setup()
    local minSeconds, maxSeconds = AirIntercept:spawnCooldownRange(2)
    h.eq(minSeconds, AirIntercept.config.spawnCooldownMin * 2)
    h.eq(maxSeconds, AirIntercept.config.spawnCooldownMax * 2)
end)

h.test("group lifecycle log lines include the group name", function()
    local env = setup()
    local g = mozdokWave(env, 3)
    stopLaunching()
    local groupField = '"group":"' .. g.name .. '"'

    takeOff(env, g, 1)
    h.ok(env.logHasEvent("interceptor airborne", groupField), "airborne missing group")

    env.advance(AirIntercept.config.departureParkingTimeout + AirIntercept.config.departureCheckInterval)
    h.ok(env.logHasEvent("interceptor unit stuck", groupField), "unit stuck missing group")

    env.fireEvent({ id = world.event.S_EVENT_LAND, initiator = g.units[1].object })
    h.ok(env.logHasEvent("interceptor landed", groupField), "landed missing group")
    env.advance(LANDED_DESPAWN_DELAY_SECONDS)
    h.ok(env.logHasEvent("interceptor removed", groupField), "removed missing group")

    local env2 = setup()
    local mozdok = airfield("Mozdok")
    local g2 = mozdokWave(env2, 1)
    local groupField2 = '"group":"' .. g2.name .. '"'
    killGroup(env2, g2)
    h.ok(env2.logHasEvent("interceptor destroyed", groupField2), "destroyed missing group")
    h.ok(env2.logHasEvent("interceptor destroyed", '"slotFreesInSeconds":'), "destroyed missing slotFreesInSeconds")

    env2.addPlayer("Viper2", mozdok.position.x, mozdok.position.y)
    env2.advance(AirIntercept.config.checkInterval)
    h.ok(env2.logHasEvent("interceptor slot delay shortened", groupField2), "slot delay shortened missing group")
    h.ok(
        env2.logHasEvent("interceptor slot delay shortened", '"delaySeconds":'),
        "slot delay shortened missing delaySeconds"
    )
end)

h.test("repeated launch blocks and steady intruders log at info only on state change", function()
    local env = setup()
    local mozdok = airfield("Mozdok")
    env.addPlayer("Viper", mozdok.position.x, mozdok.position.y)
    local cap = AirIntercept:calculateDynamicMaxActive()
    AirIntercept.state.groups["FRE-IN-Flight-99"] = { airfieldName = "Mozdok", activeCount = cap }

    env.advance(AirIntercept.config.checkInterval * 3)
    h.eq(#env.logEvents("launch blocked", '"level":"info"'), 1, "maxActive info logs")
    h.ok(#env.logEvents("launch blocked", '"level":"debug"') >= 2, "maxActive debug logs")

    local env2 = setup()
    local kutaisi = airfield("Kutaisi")
    AirIntercept.config.minTakeoffSeparation = TAKEOFF_SEPARATION_METERS
    local player = env2.addPlayer("Viper", kutaisi.position.x + 25 * Measure.nauticalMile, kutaisi.position.y)
    startCooldown("Kutaisi")

    env2.advance(AirIntercept.config.checkInterval * 3)
    h.eq(#env2.logEvents("intruders detected", '"level":"info"'), 1, "intruders detected info logs")
    h.eq(#env2.logEvents("launch blocked", '"level":"info"'), 1, "airfieldCooldown info logs")
    h.ok(#env2.logEvents("launch blocked", '"level":"debug"') >= 2, "airfieldCooldown debug logs")

    -- End cooldown and move the player overhead so the block reason changes
    AirIntercept.state.airfieldState.Kutaisi.nextCooldownDuration = 0
    player.x = kutaisi.position.x
    env2.advance(AirIntercept.config.checkInterval)
    h.eq(#env2.logEvents("launch blocked", '"level":"info"'), 2, "reason change not logged at info")
end)

h.test("launching from one airfield does not log a global cooldown block for another in the same check", function()
    local env = setup()
    local kutaisi, kobuleti = airfield("Kutaisi"), airfield("Kobuleti")
    env.addPlayer("Viper1", kutaisi.position.x, kutaisi.position.y)
    env.addPlayer("Viper2", kobuleti.position.x, kobuleti.position.y)

    env.advance(AirIntercept.config.checkInterval)
    h.eq(#interceptorGroups(env), 1, "one wave launched")
    h.eq(#env.logEvents("launch blocked", "globalCooldown"), 0, "spurious globalCooldown block logged")
end)
