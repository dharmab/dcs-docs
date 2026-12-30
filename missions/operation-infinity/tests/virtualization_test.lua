-- Ground groups spawn near players and despawn when players leave
local h = require("harness")

local NM = 1852
local CENTER = { x = -100000, y = 820000 }

local function setup()
    local env = h.load()
    local vGroup = Virtualization:registerGroup({
        name = "Test-Platoon",
        center = CENTER,
        units = {
            { type = "T-72B", x = CENTER.x, y = CENTER.y },
            { type = "T-72B", x = CENTER.x + 30, y = CENTER.y },
            { type = "BMP-2", x = CENTER.x + 60, y = CENTER.y },
        },
    })
    Virtualization:init()
    return env, vGroup
end

-- Interval plus time for the batched queues to drain
local function nextUpdate(env)
    env.advance(Virtualization.config.updateInterval + 1)
end

local function placePlayer(player, distanceNm)
    player.x = CENTER.x + distanceNm * NM
    player.z = CENTER.y
end

local function liveGroup(env, vGroup)
    return vGroup.spawnedGroupName and env.groupsByName[vGroup.spawnedGroupName]
end

h.test("group stays virtual with no players", function()
    local env, vGroup = setup()
    env.advance(120)
    h.ok(not vGroup.isSpawned)
end)

h.test("group spawns inside 100 nm and despawns beyond 120 nm", function()
    local env, vGroup = setup()
    local player = env.addPlayer("Viper", 0, 0)

    placePlayer(player, 105)
    nextUpdate(env)
    h.ok(not vGroup.isSpawned, "spawned at 105 nm")

    placePlayer(player, 95)
    nextUpdate(env)
    h.ok(vGroup.isSpawned, "not spawned at 95 nm")
    h.eq(#liveGroup(env, vGroup).units, 3)

    placePlayer(player, 115)
    nextUpdate(env)
    h.ok(vGroup.isSpawned, "despawned at 115 nm, inside the hysteresis band")

    placePlayer(player, 125)
    nextUpdate(env)
    h.ok(not vGroup.isSpawned, "still spawned at 125 nm")
end)

h.test("unit names carry a role tag numbered within the role", function()
    local env, vGroup = setup()
    local player = env.addPlayer("Viper", 0, 0)
    placePlayer(player, 50)
    nextUpdate(env)
    local live = liveGroup(env, vGroup)
    h.eq(live.units[1].name, "Test-Platoon-Tank-1")
    h.eq(live.units[2].name, "Test-Platoon-Tank-2")
    h.eq(live.units[3].name, "Test-Platoon-IFV-1")

    local victim = Unit.getByName("Test-Platoon-IFV-1")
    env.fireEvent({ id = world.event.S_EVENT_DEAD, initiator = victim })
    h.eq(vGroup.units[3].health, 0, "death event matched by name")
    h.eq(vGroup.units[1].health, nil, "other units untouched")
end)

h.test("destroyed units stay dead after respawn", function()
    local env, vGroup = setup()
    local player = env.addPlayer("Viper", 0, 0)
    placePlayer(player, 50)
    nextUpdate(env)
    local first = liveGroup(env, vGroup)
    env.killUnit(first.units[2].name)

    placePlayer(player, 150)
    nextUpdate(env)
    h.ok(not vGroup.isSpawned)
    h.eq(vGroup.units[2].health, 0)

    placePlayer(player, 50)
    nextUpdate(env)
    local second = liveGroup(env, vGroup)
    h.eq(second.name, first.name, "respawn reuses the group name")
    h.eq(second.units[2].name, first.units[3].name, "surviving units keep their names")
    h.eq(#second.units, 2)
    h.eq(second.units[1].type, "T-72B")
    h.eq(second.units[2].type, "BMP-2")
end)

h.test("group with every unit destroyed never respawns", function()
    local env, vGroup = setup()
    local player = env.addPlayer("Viper", 0, 0)
    placePlayer(player, 50)
    nextUpdate(env)
    for _, u in ipairs(liveGroup(env, vGroup).units) do
        env.killUnit(u.name)
    end
    placePlayer(player, 150)
    nextUpdate(env)
    local groupCount = #env.groups
    placePlayer(player, 50)
    nextUpdate(env)
    h.ok(not vGroup.isSpawned)
    h.ok(vGroup.destroyed, "not marked destroyed after its death events were missed")
    h.eq(#env.groups, groupCount)
end)

h.test("registerGroup rejects groups past the unit budget", function()
    local _, vGroup = setup()
    Virtualization.config.maxVirtualUnits = 4
    local rejected = Virtualization:registerGroup({
        name = "Test-Overflow",
        center = CENTER,
        units = {
            { type = "BRDM-2", x = CENTER.x, y = CENTER.y },
            { type = "BRDM-2", x = CENTER.x + 30, y = CENTER.y },
        },
    })
    h.eq(rejected, nil)
    local accepted = Virtualization:registerGroup({
        name = "Test-Fits",
        center = CENTER,
        units = { { type = "BRDM-2", x = CENTER.x, y = CENTER.y } },
    })
    h.ok(accepted, "group within the budget was rejected")
    h.eq(Virtualization:getRegisteredUnitCount(), #vGroup.units + 1)
end)

-- Replace coalition.addGroup with fn and count the calls
local function stubAddGroup(fn)
    local calls = { count = 0 }
    coalition.addGroup = function(...)
        calls.count = calls.count + 1
        return fn(...)
    end
    return calls
end

local function checkAbandoned(env, vGroup, calls)
    local player = env.addPlayer("Viper", 0, 0)
    placePlayer(player, 50)
    nextUpdate(env)
    h.ok(not vGroup.isSpawned, "failed group marked spawned")
    h.ok(vGroup.spawnFailed, "failed group not marked spawnFailed")
    h.ok(vGroup.destroyed, "failed group not marked destroyed")
    h.eq(calls.count, 1)

    nextUpdate(env)
    h.eq(calls.count, 1, "failed group was retried")
end

h.test("group abandoned when addGroup raises an error", function()
    local env, vGroup = setup()
    local calls = stubAddGroup(function()
        error("bad group data")
    end)
    checkAbandoned(env, vGroup, calls)
end)

h.test("group abandoned when addGroup returns nil", function()
    local env, vGroup = setup()
    local calls = stubAddGroup(function()
        return nil
    end)
    checkAbandoned(env, vGroup, calls)
end)

h.test("group abandoned when addGroup creates no units", function()
    local env, vGroup = setup()
    local calls = stubAddGroup(function(countryID, category, data)
        local empty = {}
        for k, v in pairs(data) do
            empty[k] = v
        end
        empty.units = {}
        return env.addGroup(countryID, category, empty)
    end)
    checkAbandoned(env, vGroup, calls)
end)

h.test("abandoned group calls onDestroyed once", function()
    local env, vGroup = setup()
    local destroyedCalls = 0
    vGroup.onDestroyed = function()
        destroyedCalls = destroyedCalls + 1
    end
    local calls = stubAddGroup(function()
        return nil
    end)
    checkAbandoned(env, vGroup, calls)
    h.eq(destroyedCalls, 1)
end)

local function registerPermanent(name)
    return Virtualization:registerPermanentGroup({
        name = name,
        center = CENTER,
        units = { { type = "1L13 EWR", x = CENTER.x, y = CENTER.y } },
    })
end

h.test("permanent group abandoned when addGroup creates no units", function()
    local env = h.load()
    local failing = registerPermanent("Test-EWR-Empty")
    local working = registerPermanent("Test-EWR")
    stubAddGroup(function(countryID, category, data)
        if data.name:find("^Test%-EWR%-Empty") then
            local empty = {}
            for k, v in pairs(data) do
                empty[k] = v
            end
            empty.units = {}
            return env.addGroup(countryID, category, empty)
        end
        return env.addGroup(countryID, category, data)
    end)
    Virtualization:spawnPermanentGroupsBatched(function() end)
    env.advance(1)
    h.ok(not failing.isSpawned, "empty permanent group marked spawned")
    h.ok(failing.spawnFailed, "empty permanent group not marked spawnFailed")
    h.ok(working.isSpawned, "permanent group after the failed one not spawned")
    h.ok(liveGroup(env, working), "permanent group has no live group")
end)

h.test("an update during a slow spawn pass does not spawn a group twice", function()
    local env = h.load()
    local spawnCounts = {}
    stubAddGroup(function(countryID, category, data)
        spawnCounts[data.name] = (spawnCounts[data.name] or 0) + 1
        return env.addGroup(countryID, category, data)
    end)
    local GROUPS = 8
    for i = 1, GROUPS do
        Virtualization:registerGroup({
            name = "Test-Platoon-" .. i,
            center = CENTER,
            units = { { type = "T-72B", x = CENTER.x + i * 30, y = CENTER.y } },
        })
    end
    placePlayer(env.addPlayer("Viper", 0, 0), 50)
    -- The spawn queue takes two update intervals
    BatchScheduler.config.callInterval = 2 * Virtualization.config.updateInterval / GROUPS
    Virtualization:init()
    env.advance(6 * Virtualization.config.updateInterval)

    local names = 0
    for name, count in pairs(spawnCounts) do
        names = names + 1
        h.eq(count, 1, name)
    end
    h.eq(names, GROUPS)
    h.ok(not Virtualization.state.passRunning, "pass still marked as running")
end)

h.test("spawned groups despawn after emptyServerDespawnDelay with no players", function()
    local env = h.load()
    local vGroup = Virtualization:registerGroup({
        name = "Test-Platoon-Disconnect",
        center = CENTER,
        units = { { type = "T-72B", x = CENTER.x, y = CENTER.y } },
    })
    local player = env.addPlayer("Viper", 0, 0)
    placePlayer(player, 50)
    Virtualization:init()
    env.advance(Virtualization.config.updateInterval + 1)
    h.ok(vGroup.isSpawned, "group did not spawn for nearby player")

    player.alive = false
    env.advance(Virtualization.config.emptyServerDespawnDelay / 2)
    h.ok(vGroup.isSpawned, "group despawned before emptyServerDespawnDelay elapsed")

    -- A player reconnecting during the delay cancels the countdown
    player.alive = true
    env.advance(Virtualization.config.updateInterval + 1)
    h.eq(Virtualization.state.emptySince, nil, "emptySince not cleared when player reconnected")

    -- Disconnecting again starts a fresh countdown
    player.alive = false
    env.advance(Virtualization.config.emptyServerDespawnDelay * 0.75)
    h.ok(vGroup.isSpawned, "group despawned before the restarted delay elapsed")

    env.advance(Virtualization.config.emptyServerDespawnDelay)
    h.ok(not vGroup.isSpawned, "group stayed spawned after emptyServerDespawnDelay elapsed")
end)
