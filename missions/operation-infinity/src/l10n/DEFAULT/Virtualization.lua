-- Ground unit virtualization
--
-- Limits the number of active ground units to reduce server CPU load. Ground
-- groups are spawned when a player is within 100 nm and despawned when all
-- players are beyond 120 nm.
--
-- Destroyed units are not respawned. Damaged units respawn at full health.
-- SAM sites, EWRs, and airbase SHORAD are permanent and are never despawned.
--
-- A respawned group keeps its group and unit names.

-- Guard against multiple script loads
if _G.Virtualization then
    Logging:create("Virtualization").info("script already loaded")
    return
end

---Spawns and despawns ground units based on player proximity to reduce unit count.
Virtualization = {}

---@class VirtualUnit: Vec2
---@field type string DCS unit type
---@field heading? number Radians clockwise from north (default 0)
---@field skill? string Default "Average"
---@field health? number Fraction of life left, recorded at despawn; nil means full health
---@field name? string DCS unit name, set at registration

---Group definition passed to `Virtualization:registerGroup` and
---`Virtualization:registerPermanentGroup`.
---@class VirtualGroupData
---@field name string
---@field category? number Group.Category (default GROUND)
---@field countryID? number country.id (default CJTF_RED)
---@field center Vec2
---@field units VirtualUnit[]

---@class FireAtPointOptions: Vec2
---@field radius? number Meters (default 50, set in `Virtualization:buildGroupData`)
---@field expendQty? integer Default 200, set in `Virtualization:buildGroupData`

---@class VirtualGroupOptions
---@field immortal? boolean
---@field invisible? boolean
---@field holdFire? boolean
---@field earlyWarning? boolean Assign the EWR en-route task and set ALARM_STATE to RED
---@field fireAtPoint? FireAtPointOptions
---@field hint? string Map hint label; the group gets a fuzzed hint marker when set

---A group registered with Virtualization. Virtual groups spawn near players;
---permanent groups are always spawned.
---@class VirtualGroup
---@field name string
---@field category number Group.Category
---@field countryID number country.id
---@field center Vec2
---@field units VirtualUnit[]
---@field isSpawned boolean
---@field spawnedGroupName? string Name of the live DCS group
---@field hint? string Map hint label (virtual groups only)
---@field hintCenter? Vec2 Center of the map hint circle, set by `OperationInfinity:addTargetHint`
---@field onDestroyed? fun(vGroup: VirtualGroup) Called once when the last unit dies (virtual groups only)
---@field destroyed? boolean
---@field spawnFailed? boolean
---@field options VirtualGroupOptions
---@field fireTargets? VirtualGroup[] Frontline groups whose destruction ends this group's FireAtPoint task

local SPAWN_DISTANCE_NM = 100
local DESPAWN_DISTANCE_NM = 120

Virtualization.config = {
    spawnDistance = SPAWN_DISTANCE_NM * Measure.nauticalMile,
    despawnDistance = DESPAWN_DISTANCE_NM * Measure.nauticalMile, -- Farther than spawnDistance for hysteresis
    updateInterval = 15, -- Seconds between update checks
    -- Seconds with no slotted blue players before spawned groups are despawned,
    -- so a solo player re-slotting does not reset damaged units
    emptyServerDespawnDelay = 10 * Measure.minute,
    -- registerGroup rejects groups past this many total virtual units; nil means no cap
    maxVirtualUnits = nil,
    -- True makes every red group registered afterward hold fire
    redHoldsFire = false,
}

Virtualization.state = {
    initialized = false,
    ---True from the start of an update pass until its queues are processed
    passRunning = false,
    ---Mission time when the server first became empty while groups were spawned
    ---@type number?
    emptySince = nil,
    ---@type VirtualGroup[]
    virtualGroups = {},
    ---Groups that are always spawned (EWRs, radars)
    ---@type VirtualGroup[]
    permanentGroups = {},
    ---Units of virtual groups by unit name
    ---@type table<string, { vGroup: VirtualGroup, vUnit: VirtualUnit }>
    virtualUnitsByName = {},
}

local log = Logging:create("Virtualization")

---@return integer count Units in all virtual groups, alive or dead
function Virtualization:getRegisteredUnitCount()
    local count = 0
    for _, vGroup in ipairs(self.state.virtualGroups) do
        count = count + #vGroup.units
    end
    return count
end

---Name each unit "<group>-<role>-<N>", numbering units within each role.
---@param groupName string
---@param units VirtualUnit[]
local function nameUnits(groupName, units)
    local countsByTag = {}
    for _, vUnit in ipairs(units) do
        local tag = UnitTemplates:getRoleTag(vUnit.type)
        countsByTag[tag] = (countsByTag[tag] or 0) + 1
        vUnit.name = Names:unit(groupName, tag, countsByTag[tag])
    end
end

---Build an unspawned group from its definition and options.
---@param groupData VirtualGroupData
---@param options VirtualGroupOptions
---@return VirtualGroup
local function newGroup(groupData, options)
    nameUnits(groupData.name, groupData.units)
    local countryID = groupData.countryID or country.id.CJTF_RED
    local mustHoldFire = Virtualization.config.redHoldsFire and countryID == country.id.CJTF_RED
    -- WEAPON_HOLD does not stop ground units from engaging targets while a
    -- FireAtPoint task runs, so a group that must hold fire has no such task
    local fireAtPoint = options.fireAtPoint
    if mustHoldFire then
        fireAtPoint = nil
    end
    return {
        name = groupData.name,
        category = groupData.category or Group.Category.GROUND,
        countryID = countryID,
        center = groupData.center,
        units = groupData.units,
        isSpawned = false,
        spawnedGroupName = nil,
        destroyed = false,
        options = {
            immortal = options.immortal or false,
            invisible = options.invisible or false,
            holdFire = options.holdFire or mustHoldFire,
            earlyWarning = options.earlyWarning or false,
            fireAtPoint = fireAtPoint,
        },
    }
end

---Register a group that spawns when a player is within `config.spawnDistance`.
---@param groupData VirtualGroupData
---@param options? VirtualGroupOptions
---@return VirtualGroup? vGroup nil when the group would exceed `config.maxVirtualUnits`
function Virtualization:registerGroup(groupData, options)
    options = options or {}

    local maxUnits = self.config.maxVirtualUnits
    if maxUnits then
        local projectedUnits = self:getRegisteredUnitCount() + #groupData.units
        local overBudget = projectedUnits > maxUnits
        if overBudget then
            log.info("group over budget", {
                group = groupData.name,
                units = #groupData.units,
                maxVirtualUnits = maxUnits,
            })
            return nil
        end
    end

    local vGroup = newGroup(groupData, options)
    -- Map hint label; the group gets a fuzzed hint marker when set
    vGroup.hint = options.hint

    self.state.virtualGroups[#self.state.virtualGroups + 1] = vGroup
    for _, vUnit in ipairs(vGroup.units) do
        self.state.virtualUnitsByName[vUnit.name] = { vGroup = vGroup, vUnit = vUnit }
    end
    log.debug("virtual group registered", {
        group = vGroup.name,
        units = #vGroup.units,
        center = Logging.position(vGroup.center),
    })

    return vGroup
end

---Register a group that is always spawned, such as an EWR or radar.
---@param groupData VirtualGroupData
---@param options? VirtualGroupOptions
---@return VirtualGroup pGroup
function Virtualization:registerPermanentGroup(groupData, options)
    local pGroup = newGroup(groupData, options or {})

    self.state.permanentGroups[#self.state.permanentGroups + 1] = pGroup
    log.debug("permanent group registered", {
        group = pGroup.name,
        units = #pGroup.units,
        center = Logging.position(pGroup.center),
    })

    return pGroup
end

---Build `coalition.addGroup` data for the group's surviving units.
---@param vGroup VirtualGroup
---@return table? groupData nil if all units are destroyed
function Virtualization:buildGroupData(vGroup)
    -- FireAtPointOptions defaults
    local DEFAULT_FIRE_RADIUS_METERS = 50
    local DEFAULT_FIRE_EXPEND_QUANTITY = 200

    local groupID = IDs:getNextGroupID()
    local units = {}

    for _, vUnit in ipairs(vGroup.units) do
        if vUnit.health == nil or vUnit.health > 0 then
            local unitID = IDs:getNextUnitID()
            units[#units + 1] = {
                unitId = unitID,
                name = vUnit.name,
                type = vUnit.type,
                livery_id = UnitTemplates.GroundLiveries[vUnit.type],
                skill = vUnit.skill or "Average",
                x = vUnit.x,
                y = vUnit.y,
                heading = vUnit.heading or 0,
                playerCanDrive = false,
            }
        end
    end

    if #units == 0 then
        return nil
    end

    local tasks = {}

    if vGroup.options.immortal then
        tasks[#tasks + 1] = Tasks:wrappedAction(#tasks + 1, { id = "SetImmortal", params = { value = true } })
    end

    if vGroup.options.invisible then
        tasks[#tasks + 1] = Tasks:wrappedAction(#tasks + 1, { id = "SetInvisible", params = { value = true } })
    end

    if vGroup.options.holdFire then
        tasks[#tasks + 1] =
            Tasks:optionTask(#tasks + 1, AI.Option.Ground.id.ROE, AI.Option.Ground.val.ROE.WEAPON_HOLD)
    end

    if vGroup.options.earlyWarning then
        tasks[#tasks + 1] = Tasks:optionTask(
            #tasks + 1,
            AI.Option.Ground.id.ALARM_STATE,
            AI.Option.Ground.val.ALARM_STATE.RED
        )
        tasks[#tasks + 1] = {
            enabled = true,
            auto = false,
            id = "EWR",
            number = #tasks + 1,
            params = {},
        }
    end

    local fireAtPoint = vGroup.options.fireAtPoint
    if fireAtPoint then
        local radius = fireAtPoint.radius or DEFAULT_FIRE_RADIUS_METERS
        tasks[#tasks + 1] = {
            enabled = true,
            auto = false,
            id = "FireAtPoint",
            number = #tasks + 1,
            params = {
                x = fireAtPoint.x,
                y = fireAtPoint.y,
                radius = radius,
                expendQty = fireAtPoint.expendQty or DEFAULT_FIRE_EXPEND_QUANTITY,
                expendQtyEnabled = true,
                templateId = "",
                zoneRadius = radius,
            },
        }
    end

    local groupData = {
        groupId = groupID,
        name = vGroup.name,
        task = "Ground Nothing",
        visible = false,
        hidden = false,
        start_time = 0,
        x = vGroup.center.x,
        y = vGroup.center.y,
        units = units,
        route = {
            points = {
                [1] = {
                    x = vGroup.center.x,
                    y = vGroup.center.y,
                    alt = 0,
                    alt_type = "BARO",
                    type = "Turning Point",
                    action = "Off Road",
                    speed = 0,
                    speed_locked = true,
                    ETA = 0,
                    ETA_locked = true,
                    task = {
                        id = "ComboTask",
                        params = {
                            tasks = tasks,
                        },
                    },
                },
            },
        },
    }

    return groupData
end

---Spawn the group's surviving units. A group that fails to spawn is abandoned.
---@param vGroup VirtualGroup
---@return Group? group
function Virtualization:spawnGroup(vGroup)
    local groupLog = log.with({ group = vGroup.name })
    local groupData = self:buildGroupData(vGroup)

    if not groupData then
        groupLog.info("group spawn skipped", { reason = "allUnitsDestroyed" })
        return nil
    end

    -- A bad group table can crash DCS inside coalition.addGroup; this line
    -- records what was being spawned.
    groupLog.debug("group spawning", {
        spawnedGroup = groupData.name,
        units = #groupData.units,
    })
    local ok, result = pcall(coalition.addGroup, vGroup.countryID, vGroup.category, groupData)
    local group = ok and result or nil

    if group and group:getSize() > 0 then
        vGroup.isSpawned = true
        vGroup.spawnedGroupName = groupData.name
        groupLog.info("group spawned", {
            spawnedGroup = groupData.name,
            units = #groupData.units,
        })
        return group
    end

    local reason = ok and "no units created" or tostring(result)
    if group and group:isExist() then
        group:destroy()
    end
    self:abandonGroup(vGroup, reason)
    return nil
end

---Give up on a group that failed to spawn. A retry would send the same group
---data, so the group is treated as destroyed instead: it is never queued
---again, and its onDestroyed removes any map hint pointing at it.
---@param vGroup VirtualGroup
---@param reason string
function Virtualization:abandonGroup(vGroup, reason)
    log.error("group spawn failed", {
        group = vGroup.name,
        reason = reason,
    })
    vGroup.spawnFailed = true
    vGroup.destroyed = true
    if vGroup.onDestroyed then
        local ok, err = pcall(vGroup.onDestroyed, vGroup)
        if not ok then
            log.error("onDestroyed callback failed", { group = vGroup.name, reason = tostring(err) })
        end
    end
end

---Record each unit's health, then destroy the live group.
---@param vGroup VirtualGroup
function Virtualization:despawnGroup(vGroup)
    if not vGroup.isSpawned or not vGroup.spawnedGroupName then
        return
    end

    local groupLog = log.with({ group = vGroup.name })
    local group = Group.getByName(vGroup.spawnedGroupName)

    if group and group:isExist() then
        local units = group:getUnits()

        -- Match live units by name, since getUnits() only returns surviving
        -- units (indices shift when units are destroyed)
        local liveUnitsByName = {}
        for _, liveUnit in ipairs(units) do
            if liveUnit and liveUnit:isExist() then
                liveUnitsByName[liveUnit:getName()] = liveUnit
            end
        end

        for _, vUnit in ipairs(vGroup.units) do
            local liveUnit = liveUnitsByName[vUnit.name]
            if liveUnit then
                local life = liveUnit:getLife()
                local life0 = liveUnit:getLife0()
                -- Division-by-zero safety: if unit has no baseline health, assume full health
                if life0 > 0 then
                    vUnit.health = life / life0
                else
                    vUnit.health = 1.0
                end
            else
                vUnit.health = 0
            end
        end
        -- Catches deaths whose events were missed
        self:checkGroupDestroyed(vGroup)

        local ok, err = pcall(group.destroy, group)
        if not ok then
            groupLog.error("group destroy failed", {
                spawnedGroup = vGroup.spawnedGroupName,
                reason = tostring(err),
            })
        else
            groupLog.info("group despawned", {
                spawnedGroup = vGroup.spawnedGroupName,
            })
        end
    else
        -- A group stops existing when its last unit dies. If the death events
        -- were missed, it would otherwise respawn at full health.
        groupLog.info("group gone at despawn", {
            spawnedGroup = vGroup.spawnedGroupName,
            alreadyDestroyed = vGroup.destroyed,
        })
        for _, vUnit in ipairs(vGroup.units) do
            vUnit.health = 0
        end
        self:checkGroupDestroyed(vGroup)
    end

    vGroup.isSpawned = false
    vGroup.spawnedGroupName = nil
end

---Spawn every permanent group that is not spawned yet, in batches.
---@param onComplete? fun()
function Virtualization:spawnPermanentGroupsBatched(onComplete)
    -- Filter to only unspawned permanent groups
    local toSpawn = {}
    for _, pGroup in ipairs(self.state.permanentGroups) do
        if not pGroup.isSpawned then
            toSpawn[#toSpawn + 1] = pGroup
        end
    end

    if #toSpawn == 0 then
        if onComplete then
            onComplete()
        end
        return
    end

    log.info("permanent groups spawning", { groups = #toSpawn })

    local spawned = 0
    BatchScheduler:processArray({
        name = "permanentGroupSpawn",
        array = toSpawn,
        callback = function(pGroup)
            if Virtualization:spawnGroup(pGroup) then
                spawned = spawned + 1
            end
        end,
        onComplete = function()
            log.info("permanent groups spawned", {
                attempted = #toSpawn,
                spawned = spawned,
                failed = #toSpawn - spawned,
            })
            if onComplete then
                onComplete()
            end
        end,
    })
end

---Start a batched spawn and despawn pass.
function Virtualization:update()
    -- A second pass would queue the groups that the first has not reached yet
    if self.state.passRunning then
        log.info("virtualization pass skipped", { reason = "previousPassRunning" })
        return
    end

    local players = coalition.getPlayers(coalition.side.BLUE) or {}

    -- Cache player positions once per update cycle
    local playerPositions = {}
    for _, player in ipairs(players) do
        if player and player:isExist() then
            playerPositions[#playerPositions + 1] = Spatial:toVec2(player:getPoint())
        end
    end

    if #playerPositions == 0 then
        if self:getStats().spawnedGroups == 0 then
            self.state.emptySince = nil
            return
        end
        local now = timer.getTime()
        if not self.state.emptySince then
            self.state.emptySince = now
            log.info("server empty with spawned groups", {
                despawnDelaySeconds = self.config.emptyServerDespawnDelay,
            })
            return
        end
        if now - self.state.emptySince < self.config.emptyServerDespawnDelay then
            return
        end
        self.state.emptySince = nil
    else
        self.state.emptySince = nil
    end

    -- Start batched processing of virtual groups
    self:updateBatched(playerPositions)
end

---Queue virtual groups for spawn or despawn by distance to players, in
---batches, then process the queues.
---@param playerPositions Vec2[]
function Virtualization:updateBatched(playerPositions)
    -- Each item is only a distance check per player
    local SCAN_ITEMS_PER_CALL = 100

    self.state.passRunning = true
    BatchScheduler:processArray({
        name = "virtualizationScan",
        itemsPerCall = SCAN_ITEMS_PER_CALL,
        array = self.state.virtualGroups,
        context = {
            playerPositions = playerPositions,
            spawnQueue = {},
            despawnQueue = {},
        },
        callback = function(vGroup, _, ctx)
            -- Calculate minimum distance to any player using cached positions
            local minDist = math.huge
            for _, pPos in ipairs(ctx.playerPositions) do
                local dist = Spatial:getDistance2D(pPos, vGroup.center)
                if dist < minDist then
                    minDist = dist
                end
            end

            -- Queue spawn/despawn decisions
            local shouldDespawn = vGroup.isSpawned and minDist > Virtualization.config.despawnDistance
            local shouldSpawn = not vGroup.isSpawned
                and not vGroup.destroyed
                and minDist < Virtualization.config.spawnDistance
            if shouldDespawn then
                ctx.despawnQueue[#ctx.despawnQueue + 1] = vGroup
            elseif shouldSpawn then
                ctx.spawnQueue[#ctx.spawnQueue + 1] = vGroup
            end
        end,
        onComplete = function(ctx)
            Virtualization:processQueues(ctx.despawnQueue, ctx.spawnQueue)
        end,
    })
end

---Process the despawn queue, then the spawn queue, in batches.
---@param despawnQueue VirtualGroup[]
---@param spawnQueue VirtualGroup[]
function Virtualization:processQueues(despawnQueue, spawnQueue)
    local queuesAreEmpty = #despawnQueue == 0 and #spawnQueue == 0
    if queuesAreEmpty then
        self.state.passRunning = false
        return
    end

    local spawned = 0
    -- Despawns go first to free units before spawning. processArray calls
    -- onComplete at once for an empty array.
    BatchScheduler:processArray({
        name = "virtualGroupDespawn",
        array = despawnQueue,
        callback = function(vGroup)
            Virtualization:despawnGroup(vGroup)
        end,
        onComplete = function()
            BatchScheduler:processArray({
                name = "virtualGroupSpawn",
                array = spawnQueue,
                callback = function(vGroup)
                    if Virtualization:spawnGroup(vGroup) then
                        spawned = spawned + 1
                    end
                end,
                onComplete = function()
                    Virtualization.state.passRunning = false
                    local stats = Virtualization:getStats()
                    log.info("virtualization pass completed", {
                        despawned = #despawnQueue,
                        spawnAttempted = #spawnQueue,
                        spawned = spawned,
                        spawnFailed = #spawnQueue - spawned,
                        spawnedGroups = stats.spawnedGroups,
                        spawnedUnits = stats.spawnedUnits,
                    })
                end,
            })
        end,
    })
end

Virtualization.eventHandler = {}

---Record unit deaths from DEAD, CRASH, and UNIT_LOST events.
---@param event table
function Virtualization.eventHandler:onEvent(event)
    local isDeathEvent = event.id == world.event.S_EVENT_DEAD
        or event.id == world.event.S_EVENT_CRASH
        or event.id == world.event.S_EVENT_UNIT_LOST
    if not isDeathEvent then
        return
    end
    local unit = event.initiator
    if not unit then
        return
    end
    local ok, unitName = pcall(function()
        return unit:getName()
    end)
    if ok and unitName then
        Virtualization:handleUnitDeath(unitName)
    else
        log.warning("death event unreadable", {
            eventID = event.id,
            reason = tostring(unitName),
        })
    end
end

---Mark the group destroyed and call its onDestroyed once all units are dead.
---@param vGroup VirtualGroup
function Virtualization:checkGroupDestroyed(vGroup)
    if vGroup.destroyed then
        return
    end
    for _, vUnit in ipairs(vGroup.units) do
        if vUnit.health == nil or vUnit.health > 0 then
            return
        end
    end
    vGroup.destroyed = true
    log.info("group destroyed", { group = vGroup.name })
    if vGroup.onDestroyed then
        local ok, err = pcall(vGroup.onDestroyed, vGroup)
        if not ok then
            log.error("onDestroyed callback failed", { group = vGroup.name, reason = tostring(err) })
        end
    end
end

---Set a dead unit's health to 0 and check whether its group is destroyed.
---@param unitName string Name assigned at registration
function Virtualization:handleUnitDeath(unitName)
    local entry = self.state.virtualUnitsByName[unitName]
    if not entry or not entry.vGroup.isSpawned then
        return
    end
    local vGroup, vUnit = entry.vGroup, entry.vUnit
    vUnit.health = 0
    log.info("unit killed", {
        group = vGroup.name,
        unit = unitName,
        unitType = vUnit.type,
    })
    self:checkGroupDestroyed(vGroup)
end

---Add the event handler and schedule the update loop. Runs once.
function Virtualization:init()
    -- Seconds from init to the first update
    local FIRST_UPDATE_DELAY = 5

    if self.state.initialized then
        log.warning("already initialized")
        return
    end

    world.addEventHandler(self.eventHandler)

    BatchScheduler:repeatEvery({
        name = "virtualizationUpdate",
        log = log,
        interval = self.config.updateInterval,
        firstDelay = FIRST_UPDATE_DELAY,
        fn = function()
            Virtualization:update()
        end,
    })

    self.state.initialized = true
    log.info("initialized", {
        virtualGroups = #self.state.virtualGroups,
        permanentGroups = #self.state.permanentGroups,
        spawnDistanceNauticalMiles = Measure.toNauticalMiles(self.config.spawnDistance),
        despawnDistanceNauticalMiles = Measure.toNauticalMiles(self.config.despawnDistance),
    })
end

---Count virtual groups and units. Spawned units exclude dead units.
---@return { totalGroups: integer, spawnedGroups: integer, totalUnits: integer, spawnedUnits: integer }
function Virtualization:getStats()
    local total = #self.state.virtualGroups
    local spawned = 0
    local totalUnits = 0
    local spawnedUnits = 0

    for _, vGroup in ipairs(self.state.virtualGroups) do
        totalUnits = totalUnits + #vGroup.units
        if vGroup.isSpawned then
            spawned = spawned + 1
            for _, vUnit in ipairs(vGroup.units) do
                if vUnit.health == nil or vUnit.health > 0 then
                    spawnedUnits = spawnedUnits + 1
                end
            end
        end
    end

    return {
        totalGroups = total,
        spawnedGroups = spawned,
        totalUnits = totalUnits,
        spawnedUnits = spawnedUnits,
    }
end

log.info("script loaded")
