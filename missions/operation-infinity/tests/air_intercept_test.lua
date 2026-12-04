-- Enemy fighter response to players entering airfield zones
local h = require("harness")

local INTERCEPTOR_PREFIX = "Erusea-Interceptor-"
-- LANDED_DESPAWN_DELAY_SECONDS in AirIntercept.lua
local LANDED_DESPAWN_DELAY_SECONDS = 60

local function setup(difficulty)
    local env = h.load()
    AirIntercept:init()
    AirIntercept:enable(difficulty or "Normal")
    return env
end

local function airfield(name)
    for _, a in ipairs(AirIntercept.config.airfields) do
        if a.name == name then
            return a
        end
    end
    error("no airfield " .. name)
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
        env.addPlayer("Viper" .. i, mozdok.zoneCenter.x, mozdok.zoneCenter.y)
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
    env.addPlayer("Viper", mozdok.zoneCenter.x, mozdok.zoneCenter.y)
    env.advance(AirIntercept.config.checkInterval)

    local groups = interceptorGroups(env)
    h.eq(#groups, 1, "interceptor groups")
    local g = groups[1]
    h.eq(g.side, coalition.side.RED)
    h.eq(#g.units, 1, "one intruder draws one fighter")
    h.ok(contains(UnitTemplates.Fighters.Normal.types, g.units[1].type), "unexpected type " .. g.units[1].type)
    h.eq(AirIntercept.state.totalAirborne, 1)
end)

h.test("player on the ground does not draw interceptors", function()
    local env = setup("Normal")
    local mozdok = airfield("Mozdok")
    env.addPlayer("Viper", mozdok.zoneCenter.x, mozdok.zoneCenter.y, { alt = 50 })
    env.advance(AirIntercept.config.checkInterval * 3)
    h.eq(#interceptorGroups(env), 0)
end)

h.test("VeryEasy never spawns interceptors", function()
    local env = setup("VeryEasy")
    local mozdok = airfield("Mozdok")
    env.addPlayer("Viper", mozdok.zoneCenter.x, mozdok.zoneCenter.y)
    env.advance(AirIntercept.config.checkInterval * 3)
    h.eq(#interceptorGroups(env), 0)
end)

h.test("airfield cooldown spaces out waves", function()
    local env = setup("Normal")
    local mozdok = airfield("Mozdok")
    env.addPlayer("Viper", mozdok.zoneCenter.x, mozdok.zoneCenter.y)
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
        env.addPlayer("Viper" .. i, mozdok.zoneCenter.x, mozdok.zoneCenter.y)
    end
    env.advance(AirIntercept.config.checkInterval)
    local g = interceptorGroups(env)[1]
    h.eq(AirIntercept.state.totalAirborne, 2)

    local unit = g.units[1].object
    env.fireEvent({ id = world.event.S_EVENT_CRASH, initiator = unit })
    env.fireEvent({ id = world.event.S_EVENT_DEAD, initiator = unit })
    env.fireEvent({ id = world.event.S_EVENT_UNIT_LOST, initiator = unit })
    h.eq(AirIntercept.state.totalAirborne, 1)
end)

h.test("every intercept airfield ID is the airbase of the same name", function()
    h.load()
    for _, a in ipairs(AirIntercept.config.airfields) do
        local airbase = airbaseById(a.airdromeId)
        h.ok(airbase, a.name .. " airdromeId " .. a.airdromeId .. " is not an airbase")
        h.eq(airbase:getName(), a.name, "airdromeId " .. a.airdromeId)
    end
end)

-- A route point off the airdrome makes DCS air-start the group
h.test("interceptors take off from the runway of their airfield", function()
    for _, a in ipairs(AirIntercept.config.airfields) do
        local env = setup("Normal")
        env.addPlayer("Viper", a.zoneCenter.x, a.zoneCenter.y)
        env.advance(AirIntercept.config.checkInterval)

        local groups = interceptorGroups(env)
        h.eq(#groups, 1, a.name .. " interceptor groups")
        local takeoff = groups[1].data.route.points[1]
        local base = airbaseById(a.airdromeId):getPoint()
        h.eq(takeoff.type, "TakeOff", a.name .. " waypoint 1 type")
        h.eq(takeoff.action, "From Runway", a.name .. " waypoint 1 action")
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
    local mozdok = airfield("Mozdok")
    env.addPlayer("Viper", mozdok.zoneCenter.x, mozdok.zoneCenter.y)
    env.advance(AirIntercept.config.checkInterval * 3)
    h.eq(#interceptorGroups(env), 0)
end)

h.test("wave size is limited to the free slots under the airborne cap", function()
    local env = setup("Easy")
    local mozdok = airfield("Mozdok")
    for i = 1, 5 do
        env.addPlayer("Hog" .. i, mozdok.zoneCenter.x, mozdok.zoneCenter.y, { type = "A-10C_2" })
    end
    local cap = AirIntercept:calculateDynamicMaxAirborne()
    h.ok(cap < AirIntercept:calculateResponseSize(5), "test needs a cap below the response size")

    env.advance(AirIntercept.config.checkInterval)
    local groups = interceptorGroups(env)
    h.eq(#groups, 1, "interceptor groups")
    h.eq(#groups[1].units, cap, "flight size")
    h.eq(AirIntercept.state.totalAirborne, cap, "total airborne")
end)

h.test("no spawn when the target is gone", function()
    local env = setup("Normal")
    local mozdok = airfield("Mozdok")
    local player = env.addPlayer("Viper", mozdok.zoneCenter.x, mozdok.zoneCenter.y)
    env.killUnit(player.name)
    h.eq(AirIntercept:createInterceptorGroup(mozdok, 1, player.object), nil)
end)

h.test("overlapping zones launch one wave per global cooldown", function()
    local env = setup("Normal")
    local kutaisi, kobuleti = airfield("Kutaisi"), airfield("Kobuleti")
    local x = (kutaisi.zoneCenter.x + kobuleti.zoneCenter.x) / 2
    local y = (kutaisi.zoneCenter.y + kobuleti.zoneCenter.y) / 2
    local player = env.addPlayer("Viper", x, y)
    local position = { x = player.x, y = player.z }
    for _, a in ipairs({ kutaisi, kobuleti }) do
        h.ok(Spatial:getDistance2D(position, a.zoneCenter) < a.zoneRadius, "player outside the " .. a.name .. " zone")
    end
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
    local first = AirIntercept.state.groupToAirfield[groups[1].name]
    local second = AirIntercept.state.groupToAirfield[groups[2].name]
    h.ok(first ~= second, "both waves from " .. tostring(first))
    h.ok(groups[1].groupId ~= groups[2].groupId, "waves share a groupId")
end)

h.test("landed interceptor frees its slot and is removed after a delay", function()
    local env = setup("Normal")
    local g = mozdokWave(env, 3)
    h.eq(AirIntercept.state.totalAirborne, 2)

    local landed = g.units[1]
    env.fireEvent({ id = world.event.S_EVENT_LAND, initiator = landed.object })
    h.eq(AirIntercept.state.totalAirborne, 1, "after LAND")
    h.ok(landed.object:isExist(), "removed before the delay")

    env.advance(LANDED_DESPAWN_DELAY_SECONDS)
    h.ok(not landed.object:isExist(), "still parked after the delay")
    -- DCS raises events for the removed unit; it must not free a second slot
    env.fireEvent({ id = world.event.S_EVENT_UNIT_LOST, initiator = landed.object })
    h.eq(AirIntercept.state.totalAirborne, 1, "after removal")
end)

h.test("player landing in a zone is ignored", function()
    local env = setup("Normal")
    mozdokWave(env, 1)
    local player = env.players[1]
    env.fireEvent({ id = world.event.S_EVENT_LAND, initiator = player.object })
    h.eq(AirIntercept.state.totalAirborne, 1)
    env.advance(LANDED_DESPAWN_DELAY_SECONDS * 2)
    h.ok(player.object:isExist(), "player removed after landing")
end)

h.test("destroyed group is dropped from airfield tracking", function()
    local env = setup("Normal")
    local g = mozdokWave(env, 3)
    h.eq(AirIntercept:getStats().airfields.Mozdok.activeGroups, 1)
    killGroup(env, g)
    h.eq(AirIntercept:getStats().airfields.Mozdok.activeGroups, 0)
    h.eq(AirIntercept.state.groupAliveCount[g.name], nil, "alive count kept")
    h.eq(AirIntercept.state.groupToAirfield[g.name], nil, "airfield lookup kept")
    h.eq(AirIntercept.state.totalAirborne, 0)
end)

h.test("loss in a group does not count against a group with a longer name", function()
    setup("Normal")
    local state = AirIntercept.state
    state.groupAliveCount["Erusea-Interceptor-1"] = 1
    state.groupAliveCount["Erusea-Interceptor-12"] = 2
    state.totalAirborne = 3
    AirIntercept:handleUnitDeath("Erusea-Interceptor-12-1")
    h.eq(state.groupAliveCount["Erusea-Interceptor-1"], 1, "group 1")
    h.eq(state.groupAliveCount["Erusea-Interceptor-12"], 1, "group 12")
    h.eq(state.totalAirborne, 2)
end)

h.test("death of a unit that is not an interceptor is ignored", function()
    local env = setup("Normal")
    local g = mozdokWave(env, 1)
    local player = env.players[1]
    env.fireEvent({ id = world.event.S_EVENT_DEAD, initiator = player.object })
    h.eq(AirIntercept.state.totalAirborne, 1)
    h.eq(AirIntercept.state.groupAliveCount[g.name], 1)
end)
