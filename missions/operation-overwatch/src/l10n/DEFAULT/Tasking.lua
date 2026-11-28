-- =============================================================================
-- TASKING
-- CAS tasking lifecycle: check-in, join, success, failure, abandonment, and
-- the JTAC's radio calls. Each tasking runs a scenario from Scenarios.lua.
--
-- A flight is a player group. Flights are keyed by group name.
-- =============================================================================

if _G.TaskingLoaded then
    env.info("[Tasking] Script already loaded, skipping")
    return
end
_G.TaskingLoaded = true

Tasking = {}

local log = Logging:create("Tasking")

local UPDATE_INTERVAL_SECONDS = 5
-- Show of Force samples aircraft positions this often to catch fast passes
local FAST_UPDATE_INTERVAL_SECONDS = 1
local FIRE_UPDATE_INTERVAL_SECONDS = 60
local BRIEF_DISPLAY_SECONDS = 60
local CALL_DISPLAY_SECONDS = 20
local LASER_HEIGHT_METERS = 1
-- The laser leaves from below the MQ-9
local LASER_LOCAL_POSITION = { x = 0, y = -1, z = 0 }

Tasking.Status = { ACTIVE = "active", ENDED = "ended" }
Tasking.EndReason = { SUCCESS = "success", FAILED = "failed", ABANDONED = "abandoned" }

local DEFAULT_SCENARIO = "firefight"

Tasking.state = {
    nextId = 1,
    taskings = {}, -- id -> tasking
    slots = {}, -- slot index -> tasking id
    lastSlotIndex = nil, -- slot of the most recently created tasking
    flights = {}, -- group name -> flight
    lastFireUpdate = 0,
}

-- Called when the set of active taskings changes. OperationOverwatch sets it
-- to rebuild every flight's Join Tasking menu.
local onTaskingsChanged = function() end

function Tasking:setOnTaskingsChanged(callback)
    onTaskingsChanged = callback
end

-- -----------------------------------------------------------------------------
-- Helpers
-- -----------------------------------------------------------------------------

-- A unit or static object by name, or nil
local function objectByName(name)
    return Unit.getByName(name) or StaticObject.getByName(name)
end

-- TODO(dcs): check that a destroyed static reports no life
local function unitIsAlive(name)
    local object = objectByName(name)
    if not object then
        return false
    end
    local objectExists = object:isExist()
    local objectHasLife = object:getLife() > 0
    return objectExists and objectHasLife
end

function Tasking:objectIsAlive(name)
    return unitIsAlive(name)
end

local function countAlive(names)
    local alive = 0
    for _, name in ipairs(names) do
        if unitIsAlive(name) then
            alive = alive + 1
        end
    end
    return alive
end

local function toVec3(point)
    return { x = point.x, y = land.getHeight({ x = point.x, y = point.y }), z = point.y }
end

local function messageFlight(flight, text, seconds)
    trigger.action.outTextForGroup(flight.groupId, text, seconds or CALL_DISPLAY_SECONDS)
end

function Tasking:messageAssigned(tasking, text, seconds)
    for groupName in pairs(tasking.flights) do
        local flight = self.state.flights[groupName]
        if flight then
            messageFlight(flight, text, seconds)
        end
    end
end

function Tasking:formatGrid(point)
    local lat, lon = coord.LOtoLL({ x = point.x, y = 0, z = point.y })
    local mgrs = coord.LLtoMGRS(lat, lon)
    return string.format(
        "%s%s %05d %05d",
        mgrs.UTMZone,
        mgrs.MGRSDigraph,
        math.floor(mgrs.Easting),
        math.floor(mgrs.Northing)
    )
end

-- -----------------------------------------------------------------------------
-- Queries
-- -----------------------------------------------------------------------------

-- Active taskings, most recent first
function Tasking:activeList()
    local list = {}
    for _, tasking in pairs(self.state.taskings) do
        if tasking.status == self.Status.ACTIVE then
            list[#list + 1] = tasking
        end
    end
    table.sort(list, function(a, b)
        return a.id > b.id
    end)
    return list
end

function Tasking:activeCount()
    return #self:activeList()
end

-- A random free slot, so the JTAC varies between taskings. Avoids the slot of
-- the most recent tasking unless it is the only free one.
function Tasking:freeSlot()
    local slotCount = #OperationOverwatch.config.jtacSlots
    local free = {}
    local fresh = {}
    for index = 1, slotCount do
        local slotIsFree = not self.state.slots[index]
        if slotIsFree then
            free[#free + 1] = index
            local slotWasUsedLast = index == self.state.lastSlotIndex
            if not slotWasUsedLast then
                fresh[#fresh + 1] = index
            end
        end
    end
    local candidates = #fresh > 0 and fresh or free
    if #candidates == 0 then
        return nil
    end
    return candidates[math.random(#candidates)]
end

function Tasking:scenarioOf(tasking)
    return Scenarios[tasking.scenario or DEFAULT_SCENARIO]
end

-- "Axeman: Troops in Contact, 41R QQ 12345 67890"
function Tasking:describe(tasking)
    local spawned = tasking.spawned
    local point = spawned.gridPoint or spawned.friendlyCenter
    return tasking.slot.callsign .. ": " .. self:scenarioOf(tasking).name .. ", " .. self:formatGrid(point)
end

-- Living units of the flights assigned to a tasking
function Tasking:assignedUnits(tasking)
    local units = {}
    for groupName in pairs(tasking.flights) do
        local group = Group.getByName(groupName)
        if group and group:isExist() then
            for _, unit in ipairs(group:getUnits() or {}) do
                if unit:isExist() then
                    units[#units + 1] = unit
                end
            end
        end
    end
    return units
end

-- True when an assigned flight has a unit within distance of a map point
function Tasking:flightWithin(tasking, point, distance)
    for _, unit in ipairs(self:assignedUnits(tasking)) do
        local p = unit:getPoint()
        if Spatial:getDistance2D({ x = p.x, y = p.z }, point) <= distance then
            return true
        end
    end
    return false
end

function Tasking:assignedFlightCount(tasking)
    local count = 0
    for _ in pairs(tasking.flights) do
        count = count + 1
    end
    return count
end

-- -----------------------------------------------------------------------------
-- JTAC radio calls
-- -----------------------------------------------------------------------------

function Tasking:keyUnitDescription(tasking)
    local counts = {}
    local order = {}
    for _, unit in ipairs(tasking.force.units) do
        if unit.key then
            if not counts[unit.role] then
                counts[unit.role] = 0
                order[#order + 1] = unit.role
            end
            counts[unit.role] = counts[unit.role] + 1
        end
    end
    local labels = {
        [EnemyForce.Role.TECHNICAL] = "technical",
        [EnemyForce.Role.ZU23] = "ZU-23",
        [EnemyForce.Role.LIGHT_VEHICLE] = "vehicle",
        [EnemyForce.Role.INDIRECT_FIRE] = "mortar",
    }
    local parts = {}
    for _, role in ipairs(order) do
        local count = counts[role]
        local label = labels[role] or role
        parts[#parts + 1] = count .. " x " .. label .. (count > 1 and "s" or "")
    end
    return parts
end

function Tasking:briefText(tasking)
    return self:scenarioOf(tasking):brief(tasking)
end

-- -----------------------------------------------------------------------------
-- Marks
-- -----------------------------------------------------------------------------

function Tasking:popSmoke(tasking)
    local scenario = self:scenarioOf(tasking)
    local marks
    if scenario.marks then
        marks = scenario:marks(tasking)
    else
        local spawned = tasking.spawned
        marks = {
            { point = spawned.friendlyCenter, color = trigger.smokeColor.Green },
            { point = spawned.enemyCenter, color = trigger.smokeColor.Red },
        }
    end
    for _, mark in ipairs(marks) do
        trigger.action.smoke(toVec3(mark.point), mark.color)
    end
end

-- Keep the laser on the first living key unit, unless the scenario has it off
function Tasking:updateLaser(tasking)
    local spawned = tasking.spawned
    local jtac = spawned.jtacUnitName and Unit.getByName(spawned.jtacUnitName)
    local target
    if not spawned.laserOff then
        for _, name in ipairs(spawned.keyUnitNames) do
            if unitIsAlive(name) then
                target = objectByName(name)
                break
            end
        end
    end

    if not (jtac and target) then
        if tasking.laser then
            tasking.laser:destroy()
            tasking.laser = nil
        end
        return
    end

    local point = target:getPoint()
    local aim = { x = point.x, y = point.y + LASER_HEIGHT_METERS, z = point.z }
    if tasking.laser then
        tasking.laser:setPoint(aim)
    else
        tasking.laser = Spot.createLaser(jtac, LASER_LOCAL_POSITION, aim, OperationOverwatch.config.laserCode)
    end
end

-- -----------------------------------------------------------------------------
-- Flights
-- -----------------------------------------------------------------------------

-- Register or refresh a flight. category: "fixed" or "rotary"
function Tasking:registerFlight(groupName, groupId, category)
    local flight = self.state.flights[groupName]
    if not flight then
        flight = { groupName = groupName, groupId = groupId, category = category, taskingId = nil }
        self.state.flights[groupName] = flight
    end
    flight.groupId = groupId
    flight.category = category
    return flight
end

function Tasking:assign(flight, tasking)
    if flight.taskingId == tasking.id then
        messageFlight(flight, self:briefText(tasking), BRIEF_DISPLAY_SECONDS)
        return
    end
    self:release(flight)
    flight.taskingId = tasking.id
    tasking.flights[flight.groupName] = true
    tasking.lastFlightLeftAt = nil
    log(flight.groupName .. " assigned to tasking " .. tasking.id)
    messageFlight(flight, self:briefText(tasking), BRIEF_DISPLAY_SECONDS)
    self:popSmoke(tasking)
end

-- Remove a flight from its tasking (landed, died, left, or re-tasked)
function Tasking:release(flight)
    local tasking = flight.taskingId and self.state.taskings[flight.taskingId]
    flight.taskingId = nil
    if not tasking then
        return
    end
    tasking.flights[flight.groupName] = nil
    log(flight.groupName .. " released from tasking " .. tasking.id)
    local taskingIsActive = tasking.status == self.Status.ACTIVE
    local noFlightsRemain = self:assignedFlightCount(tasking) == 0
    if taskingIsActive and noFlightsRemain then
        tasking.lastFlightLeftAt = timer.getTime()
    end
end

function Tasking:removeFlight(groupName)
    local flight = self.state.flights[groupName]
    if flight then
        self:release(flight)
        self.state.flights[groupName] = nil
    end
end

-- -----------------------------------------------------------------------------
-- Creating and ending taskings
-- -----------------------------------------------------------------------------

-- A scenario key for a flight category, by config.scenarioWeights
function Tasking:pickScenario(flightCategory)
    local weights = OperationOverwatch.config.scenarioWeights
    local candidates = {}
    local total = 0
    for _, key in ipairs(Scenarios.order) do
        local scenario = Scenarios[key]
        local weight = weights[key] or 0
        if weight > 0 and scenario.categories[flightCategory] then
            candidates[#candidates + 1] = { key = key, weight = weight }
            total = total + weight
        end
    end
    if total == 0 then
        return DEFAULT_SCENARIO
    end
    local pick = math.random() * total
    for _, candidate in ipairs(candidates) do
        pick = pick - candidate.weight
        if pick <= 0 then
            return candidate.key
        end
    end
    return candidates[#candidates].key
end

local function newTasking(id, slotIndex, scenarioKey, flightCategory, center)
    local config = OperationOverwatch.config
    local force = EnemyForce:roll(flightCategory, scenarioKey)
    local warningChance = force.hasManpads and config.samWarningChance.withManpads
        or config.samWarningChance.withoutManpads
    return {
        id = id,
        slotIndex = slotIndex,
        slot = config.jtacSlots[slotIndex],
        scenario = scenarioKey,
        flightCategory = flightCategory,
        status = Tasking.Status.ACTIVE,
        createdAt = timer.getTime(),
        center = center,
        force = force,
        samWarning = math.random() < warningChance,
        manpadsLaunched = false,
        flights = {},
        lastFlightLeftAt = nil,
        -- Scenario state
        progress = {},
    }
end

-- Remove whatever a failed scenario spawn left behind. Its groups are named
-- after the tasking ID.
local function destroyPartial(id)
    local prefix = "OW-T" .. id .. "-"
    for _, side in ipairs({ coalition.side.RED, coalition.side.BLUE }) do
        for _, group in ipairs(coalition.getGroups(side) or {}) do
            local name = group:getName()
            if name:sub(1, #prefix) == prefix then
                group:destroy()
            end
        end
    end
end

-- origin: map point { x, y } of the flight checking in, used for rotary
-- taskings; may be nil
-- scenarioKey: a Scenarios key; default a weighted pick for the category.
-- When the site does not suit the scenario (no road for a convoy), the
-- tasking falls back to a firefight.
function Tasking:create(flightCategory, origin, scenarioKey)
    local slotIndex = self:freeSlot()
    if not slotIndex then
        return nil, "full"
    end

    local center = Sites:pickTaskingCenter(flightCategory, origin)
    if not center then
        return nil, "nosite"
    end

    scenarioKey = scenarioKey or self:pickScenario(flightCategory)
    local id = self.state.nextId
    local tasking = newTasking(id, slotIndex, scenarioKey, flightCategory, center)
    local spawned = self:scenarioOf(tasking):spawn(tasking)
    if not spawned and scenarioKey ~= DEFAULT_SCENARIO then
        log("Tasking " .. id .. ": " .. scenarioKey .. " does not fit the site, falling back to a firefight")
        destroyPartial(id)
        tasking = newTasking(id, slotIndex, DEFAULT_SCENARIO, flightCategory, center)
        spawned = self:scenarioOf(tasking):spawn(tasking)
    end
    if not spawned then
        return nil, "nosite"
    end
    tasking.spawned = spawned
    tasking.initialEnemyCount = #spawned.enemyUnitNames

    self.state.nextId = self.state.nextId + 1
    self.state.taskings[tasking.id] = tasking
    self.state.slots[slotIndex] = tasking.id
    self.state.lastSlotIndex = slotIndex
    log(
        string.format(
            "Created %s tasking %d in slot %d for %s",
            tasking.scenario,
            tasking.id,
            slotIndex,
            flightCategory
        )
    )
    self:updateLaser(tasking)
    onTaskingsChanged()
    return tasking
end

local function destroyGroup(name)
    local group = Group.getByName(name)
    if group and group:isExist() then
        group:destroy()
    end
end

function Tasking:destroyGroups(tasking)
    local spawned = tasking.spawned
    for _, name in ipairs(spawned.groupNames) do
        destroyGroup(name)
    end
    for _, name in ipairs(spawned.staticNames or {}) do
        local static = StaticObject.getByName(name)
        if static and static:isExist() then
            static:destroy()
        end
    end
    for _, name in ipairs(spawned.effectNames or {}) do
        trigger.action.effectSmokeStop(name)
    end
end

-- Remove groups after the removal delay, so players see the result
function Tasking:removeGroupsLater(names)
    timer.scheduleFunction(function()
        for _, name in ipairs(names) do
            destroyGroup(name)
        end
    end, nil, timer.getTime() + OperationOverwatch.config.removalDelaySeconds)
end

-- text: the JTAC's closing call, after the callsign; a default for success
function Tasking:finish(tasking, reason, text)
    if tasking.status ~= self.Status.ACTIVE then
        return
    end
    local config = OperationOverwatch.config
    tasking.status = self.Status.ENDED
    tasking.endReason = reason
    if tasking.laser then
        tasking.laser:destroy()
        tasking.laser = nil
    end
    -- The slot is freed below, so a new tasking can spawn a JTAC with the same
    -- callsign and frequency right away. Remove this one now so they never
    -- overlap.
    local jtac = tasking.spawned.jtacGroupName and Group.getByName(tasking.spawned.jtacGroupName)
    if jtac and jtac:isExist() then
        jtac:destroy()
    end

    if reason == self.EndReason.SUCCESS and not text then
        text = "Good effects. Enemy is broken and withdrawing. Tasking complete."
    end
    if text then
        self:messageAssigned(tasking, tasking.slot.callsign .. ": " .. text, CALL_DISPLAY_SECONDS)
    end
    if reason ~= self.EndReason.ABANDONED then
        -- Leave the scene up briefly so players see the result
        timer.scheduleFunction(function()
            Tasking:destroyGroups(tasking)
        end, nil, timer.getTime() + config.removalDelaySeconds)
    else
        self:destroyGroups(tasking)
    end

    for groupName in pairs(tasking.flights) do
        local flight = self.state.flights[groupName]
        if flight then
            flight.taskingId = nil
        end
    end
    tasking.flights = {}
    self.state.slots[tasking.slotIndex] = nil
    log("Tasking " .. tasking.id .. " ended: " .. reason)
    onTaskingsChanged()
end

-- -----------------------------------------------------------------------------
-- Evaluation
-- -----------------------------------------------------------------------------

-- Success when every key unit is destroyed or config.successFraction of the
-- enemy force is destroyed
function Tasking:isSuccessful(tasking)
    local spawned = tasking.spawned
    local keyUnitsAlive = countAlive(spawned.keyUnitNames)
    local hasKeyUnits = #spawned.keyUnitNames > 0
    local allKeyUnitsDestroyed = hasKeyUnits and keyUnitsAlive == 0

    local enemyAlive = countAlive(spawned.enemyUnitNames)
    local destroyedFraction = 1 - enemyAlive / tasking.initialEnemyCount
    local enoughEnemyDestroyed = destroyedFraction >= OperationOverwatch.config.successFraction

    return allKeyUnitsDestroyed or enoughEnemyDestroyed
end

function Tasking:isAbandoned(tasking)
    if not tasking.lastFlightLeftAt then
        return false
    end
    local idleSeconds = timer.getTime() - tasking.lastFlightLeftAt
    return idleSeconds >= OperationOverwatch.config.abandonedTimeoutSeconds
end

-- Finish the tasking when a scenario hook returned an outcome. Returns true
-- when it ended.
function Tasking:applyOutcome(tasking, outcome, text)
    if not outcome then
        return false
    end
    log("Tasking " .. tasking.id .. " outcome: " .. outcome)
    self:finish(tasking, outcome, text)
    return true
end

-- The scenario's outcome and closing call, or the default success rule
function Tasking:evaluate(tasking, now)
    local scenario = self:scenarioOf(tasking)
    if scenario.update then
        return scenario:update(tasking, now)
    end
    if self:isSuccessful(tasking) then
        return self.EndReason.SUCCESS, nil
    end
    return nil, nil
end

function Tasking:update()
    local now = timer.getTime()
    local fireUpdateIsDue = now - self.state.lastFireUpdate >= FIRE_UPDATE_INTERVAL_SECONDS
    for _, tasking in ipairs(self:activeList()) do
        local outcome, text = self:evaluate(tasking, now)
        if self:applyOutcome(tasking, outcome, text) then
            -- Ended
        elseif self:isAbandoned(tasking) then
            self:finish(tasking, self.EndReason.ABANDONED)
        else
            self:updateLaser(tasking)
            if fireUpdateIsDue then
                Ground.updateFireTargets(tasking.spawned)
            end
        end
    end
    if fireUpdateIsDue then
        self.state.lastFireUpdate = now
    end
end

function Tasking:fastUpdate()
    local now = timer.getTime()
    for _, tasking in ipairs(self:activeList()) do
        local scenario = self:scenarioOf(tasking)
        if scenario.fastUpdate then
            self:applyOutcome(tasking, scenario:fastUpdate(tasking, now))
        end
    end
end

local function schedule(method, interval)
    timer.scheduleFunction(function(_, time)
        local ok, err = pcall(method, Tasking)
        if not ok then
            env.error("[Tasking] update failed: " .. tostring(err))
        end
        return time + interval
    end, nil, timer.getTime() + interval)
end

function Tasking:start()
    schedule(Tasking.update, UPDATE_INTERVAL_SECONDS)
    schedule(Tasking.fastUpdate, FAST_UPDATE_INTERVAL_SECONDS)
end

-- -----------------------------------------------------------------------------
-- Events
-- -----------------------------------------------------------------------------

function Tasking:findByUnit(unitName, listKey)
    for _, tasking in ipairs(self:activeList()) do
        for _, name in ipairs(tasking.spawned[listKey]) do
            if name == unitName then
                return tasking
            end
        end
    end
    return nil
end

-- The JTAC calls a MANPADS launch with a bearing from the friendlies, and
-- the MANPADS becomes a key unit
function Tasking:onShot(shooterName)
    for _, tasking in ipairs(self:activeList()) do
        local shooterIsManpads = tasking.spawned.manpadsUnitName == shooterName
        if shooterIsManpads and not tasking.manpadsLaunched then
            tasking.manpadsLaunched = true
            local spawned = tasking.spawned
            spawned.keyUnitNames[#spawned.keyUnitNames + 1] = shooterName
            local manpads = Unit.getByName(shooterName)
            local p = manpads:getPoint()
            local bearing = Sites:bearingDegrees(spawned.friendlyCenter, { x = p.x, y = p.z })
            local distance = Spatial:getDistance2D(spawned.friendlyCenter, { x = p.x, y = p.z })
            local text = string.format(
                "%s: SAM launch, SAM launch! Launch point %03d true, %d meters from friendlies.",
                tasking.slot.callsign,
                bearing,
                math.floor(distance)
            )
            self:messageAssigned(tasking, text, CALL_DISPLAY_SECONDS)
            log("Tasking " .. tasking.id .. ": MANPADS launch, now a key unit")
            local scenario = self:scenarioOf(tasking)
            if scenario.onManpadsLaunch then
                scenario:onManpadsLaunch(tasking)
            end
            return
        end
    end
end

function Tasking:onFriendlyHit(targetName, initiatorIsPlayer)
    if not initiatorIsPlayer then
        return
    end
    local tasking = self:findByUnit(targetName, "friendlyUnitNames")
    if tasking then
        self:messageAssigned(
            tasking,
            tasking.slot.callsign .. ": CEASE FIRE, CEASE FIRE! Friendlies hit!",
            CALL_DISPLAY_SECONDS
        )
        log("Tasking " .. tasking.id .. ": player hit friendly unit " .. targetName)
        local scenario = self:scenarioOf(tasking)
        if scenario.onFriendlyHit then
            self:applyOutcome(tasking, scenario:onFriendlyHit(tasking))
        end
    end
end

-- A player in groupName fired a weapon or started shooting
function Tasking:onPlayerShot(groupName)
    local flight = self.state.flights[groupName]
    local tasking = flight and flight.taskingId and self.state.taskings[flight.taskingId]
    if not (tasking and tasking.status == self.Status.ACTIVE) then
        return
    end
    local scenario = self:scenarioOf(tasking)
    if scenario.onPlayerShot then
        self:applyOutcome(tasking, scenario:onPlayerShot(tasking))
    end
end

env.info("[Tasking] Loaded successfully")
