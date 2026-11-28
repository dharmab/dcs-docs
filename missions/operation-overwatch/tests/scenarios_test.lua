local h = require("harness")

local HELICOPTER = 1
local TERRAIN_HEIGHT = 100
local METERS_PER_FOOT = 0.3048

local function hasMessage(env, text)
    for _, message in ipairs(env.messages) do
        if message:find(text, 1, true) then
            return true
        end
    end
    return false
end

-- Take off and assign a new tasking of one scenario to the flight
local function checkIn(env, name, scenario, playerOptions)
    h.takeOff(env, name, playerOptions)
    local flight = Tasking.state.flights[name]
    local tasking = Tasking:create(flight.category, OperationOverwatch:flightPosition(name), scenario)
    h.ok(tasking, scenario .. " created")
    Tasking:assign(flight, tasking)
    return tasking
end

local function rotary()
    return { type = "AH-64D_BLK_II", category = HELICOPTER, x = 25000, z = -30000 }
end

local function moveOver(env, name, point, altitude)
    env.moveUnit(name, point.x, point.y)
    if altitude then
        env.unitsByName[name].alt = altitude
    end
end

-- Far from the scene, so the flight is not on station
local function moveAway(env, name, point)
    moveOver(env, name, { x = point.x + 50000, y = point.y })
end

local function killAll(env, names)
    for _, name in ipairs(names) do
        if env.unitsByName[name] then
            env.killUnit(name)
        end
    end
end

local function lastTask(env, groupName)
    local tasks = env.groupsByName[groupName].tasks
    return tasks[#tasks]
end

-- -----------------------------------------------------------------------------
-- Every scenario
-- -----------------------------------------------------------------------------

h.test("every scenario spawns, briefs, and lists itself for its categories", function()
    for _, key in ipairs(Scenarios.order) do
        for _, category in ipairs({ "fixed", "rotary" }) do
            if Scenarios[key].categories[category] then
                local env = h.load()
                local options = category == "rotary" and rotary() or nil
                local tasking = checkIn(env, "Flight", key, options)
                h.eq(tasking.scenario, key, category)
                h.ok(#tasking.spawned.enemyUnitNames > 0, key .. ": enemy spawned")
                h.ok(tasking.spawned.jtacUnitName, key .. ": JTAC spawned")
                local brief = Tasking:briefText(tasking)
                h.ok(brief:find("^" .. tasking.slot.callsign .. ", "), key .. ": brief " .. brief)
                local entry = Tasking:describe(tasking)
                h.ok(entry:find(Scenarios[key].name, 1, true), key .. ": " .. entry)
            end
        end
    end
end)

h.test("Check In picks every scenario a category suits, and IED Emplacers only for helicopters", function()
    local seen = { fixed = {}, rotary = {} }
    for seed = 1, 80 do
        local env = h.load({ seed = seed, allScenarios = true })
        local fixed = Tasking:create("fixed")
        seen.fixed[fixed.scenario] = true
        h.takeOff(env, "Apache", rotary())
        local helo = Tasking:create("rotary", OperationOverwatch:flightPosition("Apache"))
        seen.rotary[helo.scenario] = true
    end
    for _, key in ipairs(Scenarios.order) do
        h.ok(seen.rotary[key], "rotary never got " .. key)
        if key ~= "iedEmplacers" then
            h.ok(seen.fixed[key], "fixed never got " .. key)
        end
    end
    h.eq(seen.fixed.iedEmplacers, nil, "fixed-wing IED Emplacers")
end)

h.test("road scenarios fall back to a firefight when no road is near", function()
    local env = h.load({ noRoads = true })
    local convoy = checkIn(env, "Viper", "convoy")
    h.eq(convoy.scenario, "firefight")
    local ied = checkIn(env, "Apache", "iedEmplacers", rotary())
    h.eq(ied.scenario, "firefight")
end)

h.test("scenarios make no unmocked API calls", function()
    for seed = 1, 5 do
        for _, key in ipairs(Scenarios.order) do
            local env = h.load({ seed = seed })
            local options = Scenarios[key].categories.fixed and nil or rotary()
            local tasking = checkIn(env, "Flight", key, options)
            moveOver(env, "Flight", tasking.spawned.gridPoint)
            env.advance(1200)
            h.eq(next(env.unknown), nil, key .. " seed " .. seed .. " unmocked API")
            for _, line in ipairs(env.log) do
                h.ok(not line:find("^ERROR"), line)
            end
        end
    end
end)

-- -----------------------------------------------------------------------------
-- Convoy Ambush
-- -----------------------------------------------------------------------------

h.test("convoy: the convoy moves when the enemy breaks and the tasking ends when it arrives", function()
    local env = h.load()
    local tasking = checkIn(env, "Viper", "convoy")
    local spawned = tasking.spawned
    h.ok(env.effects["OW-T1-IED"], "IED smoke")
    killAll(env, spawned.enemyUnitNames)
    env.advance(5)
    h.eq(tasking.status, Tasking.Status.ACTIVE, "still escorting")
    h.eq(tasking.progress.phase, "moving")
    h.eq(lastTask(env, spawned.convoyGroupName).id, "Mission", "convoy route")
    h.eq(env.effects["OW-T1-IED"], nil, "IED smoke stopped")
    h.ok(hasMessage(env, "Convoy is moving"), "moving call")
    env.advance(OperationOverwatch.config.removalDelaySeconds)
    h.eq(env.groupsByName["OW-T1-Enemy-Fire"], nil, "enemy removed")
    h.ok(env.groupsByName[spawned.convoyGroupName], "convoy stays")
    env.moveUnit(spawned.friendlyUnitNames[1], spawned.destination.x, spawned.destination.y)
    env.advance(5)
    h.eq(tasking.endReason, Tasking.EndReason.SUCCESS)
    h.ok(hasMessage(env, "Convoy is at its destination"), "arrival call")
end)

-- -----------------------------------------------------------------------------
-- Show of Force
-- -----------------------------------------------------------------------------

-- Fly one second's step across the pass point. headingOffset turns the run
-- in; heightFeet is above the point.
local function pass(env, name, tasking, headingOffset, heightFeet)
    local point = tasking.spawned.enemyCenter
    local heading = math.rad(tasking.progress.runInHeading + headingOffset)
    local altitude = TERRAIN_HEIGHT + heightFeet * METERS_PER_FOOT
    local before = Sites:offset(point, heading + math.pi, 300)
    local after = Sites:offset(point, heading, 300)
    moveOver(env, name, before, altitude)
    env.advance(1)
    moveOver(env, name, after, altitude)
    env.advance(1)
end

h.test("show of force: a low pass on the run-in heading disperses the crowd", function()
    local env = h.load()
    local tasking = checkIn(env, "Viper", "showOfForce")
    h.eq(#env.activeLasers(), 0, "no laser")
    pass(env, "Viper", tasking, 10, 500)
    h.eq(tasking.endReason, Tasking.EndReason.SUCCESS)
    h.ok(hasMessage(env, "crowd is dispersing"), "dispersing call")
    h.eq(lastTask(env, "OW-T1-Enemy-Fire").id, "Mission", "crowd drives off")
end)

h.test("show of force: a high or wrong-way pass draws another pass", function()
    local env = h.load()
    local tasking = checkIn(env, "Viper", "showOfForce")
    pass(env, "Viper", tasking, 0, 3000)
    h.ok(hasMessage(env, "Negative effect, you were"), "too high")
    env.advance(20)
    pass(env, "Viper", tasking, 180, 500)
    h.ok(hasMessage(env, "wrong direction"), "wrong heading")
    h.eq(tasking.status, Tasking.Status.ACTIVE)
end)

h.test("show of force: releasing a weapon fails the tasking", function()
    local env = h.load()
    local tasking = checkIn(env, "Viper", "showOfForce")
    env.fireEvent({ id = world.event.S_EVENT_SHOT, initiator = env.unitObject("Viper") })
    h.eq(tasking.endReason, Tasking.EndReason.FAILED)
    h.ok(hasMessage(env, "Weapons release on a show of force"), "abort call")
end)

h.test("show of force: a MANPADS launch turns it into a firefight", function()
    local env = h.load()
    EnemyForce.pool[6].chance = { fixed = 1, rotary = 1 }
    local tasking = checkIn(env, "Viper", "showOfForce")
    local manpads = tasking.spawned.manpadsUnitName
    h.ok(manpads, "MANPADS spawned")
    env.fireEvent({ id = world.event.S_EVENT_SHOT, initiator = env.unitObject(manpads) })
    h.ok(tasking.progress.escalated, "escalated")
    h.eq(lastTask(env, "OW-T1-Enemy-Fire").id, "FireAtPoint", "crowd opens fire")
    env.fireEvent({ id = world.event.S_EVENT_SHOT, initiator = env.unitObject("Viper") })
    h.eq(tasking.status, Tasking.Status.ACTIVE, "weapons now allowed")
    killAll(env, tasking.spawned.enemyUnitNames)
    env.advance(5)
    h.eq(tasking.endReason, Tasking.EndReason.SUCCESS)
end)

-- -----------------------------------------------------------------------------
-- Cache Destruction
-- -----------------------------------------------------------------------------

h.test("cache: friendlies withdraw on station, then the cache is cleared and blows", function()
    local env = h.load()
    local tasking = checkIn(env, "Viper", "cache")
    local spawned = tasking.spawned
    moveAway(env, "Viper", spawned.cacheCenter)
    env.advance(5)
    h.eq(tasking.progress.phase, "holding", "waits for the flight")
    moveOver(env, "Viper", spawned.cacheCenter)
    env.advance(5)
    h.eq(tasking.progress.phase, "withdrawing")
    h.eq(lastTask(env, spawned.friendlyGroupName).id, "Mission", "patrol withdraws")
    h.eq(#env.activeLasers(), 0, "no laser before clearance")
    for _, name in ipairs(spawned.friendlyUnitNames) do
        env.moveUnit(name, spawned.withdrawPoint.x, spawned.withdrawPoint.y)
    end
    env.advance(5)
    h.eq(tasking.progress.phase, "cleared")
    h.ok(hasMessage(env, "Cleared hot on the cache"), "clearance call")
    h.eq(#env.activeLasers(), 1, "laser on the cache")
    env.killStatic(spawned.cacheName)
    env.advance(5)
    h.eq(tasking.endReason, Tasking.EndReason.SUCCESS)
    env.advance(40)
    h.ok(#env.explosions >= 5, "secondaries: " .. #env.explosions)
    env.advance(OperationOverwatch.config.removalDelaySeconds)
    h.eq(env.statics[spawned.cacheName], nil, "cache removed")
end)

h.test("cache: destroying it before clearance fails the tasking", function()
    local env = h.load()
    local tasking = checkIn(env, "Viper", "cache")
    env.killStatic(tasking.spawned.cacheName)
    env.advance(5)
    h.eq(tasking.endReason, Tasking.EndReason.FAILED)
end)

h.test("cache: clearance comes after the withdrawal timeout", function()
    local env = h.load()
    local tasking = checkIn(env, "Viper", "cache")
    moveOver(env, "Viper", tasking.spawned.cacheCenter)
    env.advance(5)
    env.advance(300)
    h.eq(tasking.progress.phase, "cleared")
end)

h.test("cache: hitting the friendlies fails the tasking", function()
    local env = h.load()
    local tasking = checkIn(env, "Viper", "cache")
    env.fireEvent({
        id = world.event.S_EVENT_HIT,
        initiator = env.unitObject("Viper"),
        target = env.unitObject(tasking.spawned.friendlyUnitNames[1]),
    })
    h.eq(tasking.endReason, Tasking.EndReason.FAILED)
end)

-- -----------------------------------------------------------------------------
-- Mortar or Rocket Team
-- -----------------------------------------------------------------------------

h.test("mortar: salvos start on station and give a point of origin", function()
    local env = h.load()
    local tasking = checkIn(env, "Viper", "mortar")
    local spawned = tasking.spawned
    h.eq(#spawned.keyUnitNames, 1, "one key unit")
    h.eq(spawned.keyUnitNames[1], spawned.mortarUnitName)
    local distance = Spatial:getDistance2D(spawned.friendlyCenter, spawned.enemyCenter)
    h.ok(distance >= 2000 and distance <= 3500, "mortar range " .. distance)
    moveAway(env, "Viper", spawned.friendlyCenter)
    env.advance(60)
    h.eq(tasking.progress.salvos, 0, "no salvo before the flight arrives")
    moveOver(env, "Viper", spawned.friendlyCenter)
    env.advance(60)
    h.eq(tasking.progress.salvos, 1)
    h.ok(hasMessage(env, "Counter-battery point of origin"), "POO call")
    h.eq(lastTask(env, spawned.mortarGroupName).id, "FireAtPoint", "mortar fires")
    env.killUnit(spawned.mortarUnitName)
    env.advance(5)
    h.eq(tasking.endReason, Tasking.EndReason.SUCCESS)
end)

h.test("mortar: the team displaces, and the tasking fails after the last salvo", function()
    local env = h.load()
    local tasking = checkIn(env, "Viper", "mortar")
    moveOver(env, "Viper", tasking.spawned.friendlyCenter)
    -- The third salvo, at 395 s, sends the team to a new position
    env.advance(400)
    h.ok(hasMessage(env, "packing up to displace"), "displace call")
    h.eq(lastTask(env, tasking.spawned.mortarGroupName).id, "Mission", "team moves")
    env.advance(2000)
    h.eq(tasking.progress.salvos, Scenarios.mortarMaxSalvos)
    h.eq(tasking.endReason, Tasking.EndReason.FAILED)
end)

-- -----------------------------------------------------------------------------
-- Squirters
-- -----------------------------------------------------------------------------

h.test("squirters: the vehicles run when a flight arrives and fail the tasking in the village", function()
    local env = h.load()
    local tasking = checkIn(env, "Viper", "squirters")
    local spawned = tasking.spawned
    local technicals = EnemyForce:countRole(tasking.force, EnemyForce.Role.TECHNICAL)
    h.ok(technicals >= 2 and technicals <= 4, "technicals " .. technicals)
    moveAway(env, "Viper", spawned.enemyCenter)
    env.advance(5)
    h.eq(tasking.progress.phase, "hiding")
    h.eq(#env.activeLasers(), 0, "no laser while hiding")
    moveOver(env, "Viper", spawned.enemyCenter)
    env.advance(5)
    h.eq(tasking.progress.phase, "running")
    h.eq(lastTask(env, spawned.vehicleGroupNames[1]).id, "Mission", "vehicles run")
    env.advance(5)
    h.eq(#env.activeLasers(), 1, "laser on")
    env.advance(60)
    h.ok(hasMessage(env, "Lead squirter at"), "movement call")
    env.moveUnit(spawned.keyUnitNames[1], spawned.villageCenter.x, spawned.villageCenter.y)
    env.advance(5)
    h.eq(tasking.endReason, Tasking.EndReason.FAILED)
    h.ok(hasMessage(env, "off limits"), "off limits call")
end)

h.test("squirters: destroying every vehicle succeeds", function()
    local env = h.load()
    local tasking = checkIn(env, "Viper", "squirters")
    moveOver(env, "Viper", tasking.spawned.enemyCenter)
    env.advance(5)
    killAll(env, tasking.spawned.keyUnitNames)
    env.advance(5)
    h.eq(tasking.endReason, Tasking.EndReason.SUCCESS)
end)

-- -----------------------------------------------------------------------------
-- IED Emplacers
-- -----------------------------------------------------------------------------

h.test("IED emplacers: engaging before hostile intent fails the tasking", function()
    local env = h.load()
    local tasking = checkIn(env, "Apache", "iedEmplacers", rotary())
    h.eq(#tasking.spawned.keyUnitNames, 0, "no key units yet")
    h.eq(#env.smokes, 0, "no smoke")
    env.killUnit(tasking.spawned.enemyUnitNames[1])
    env.advance(5)
    h.eq(tasking.endReason, Tasking.EndReason.FAILED)
    h.ok(hasMessage(env, "before hostile intent"), "ROE call")
end)

h.test("IED emplacers: hostile intent clears the attack, and they flee", function()
    local env = h.load()
    local tasking = checkIn(env, "Apache", "iedEmplacers", rotary())
    local spawned = tasking.spawned
    moveAway(env, "Apache", spawned.enemyCenter)
    env.advance(300)
    h.eq(tasking.progress.phase, "observing", "no intent without an observer")
    moveOver(env, "Apache", spawned.enemyCenter)
    env.advance(200)
    h.eq(tasking.progress.phase, "hostile")
    h.ok(hasMessage(env, "Hostile intent"), "intent call")
    h.eq(#spawned.keyUnitNames, #spawned.enemyUnitNames, "every emplacer is key")
    h.eq(lastTask(env, spawned.emplacerGroupNames[1]).id, "Mission", "emplacers flee")
    killAll(env, spawned.keyUnitNames)
    env.advance(5)
    h.eq(tasking.endReason, Tasking.EndReason.SUCCESS)
end)

h.test("IED emplacers: they escape if not destroyed in time", function()
    local env = h.load()
    local tasking = checkIn(env, "Apache", "iedEmplacers", rotary())
    moveOver(env, "Apache", tasking.spawned.enemyCenter)
    env.advance(200)
    env.advance(605)
    h.eq(tasking.endReason, Tasking.EndReason.FAILED)
    h.ok(hasMessage(env, "lost the emplacers"), "escape call")
end)
