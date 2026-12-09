-- Guard against multiple script loads
if _G.VirtualizationLoaded then
    env.info("[Virtualization] Script already loaded, skipping")
    return
end
_G.VirtualizationLoaded = true

---Spawns and despawns ground units based on player proximity to reduce unit count.
Virtualization = {}

---@class VirtualUnit: Vec2
---@field type string DCS unit type
---@field heading? number Radians clockwise from north (default 0)
---@field skill? string Default "Average"
---@field health? number Fraction of life left, recorded at despawn; nil means full health

---Group definition passed to `Virtualization:registerGroup` and
---`Virtualization:registerPermanentGroup`.
---@class VirtualGroupData
---@field name string
---@field category? number Group.Category (default GROUND)
---@field countryId? number country.id (default CJTF_RED)
---@field center Vec2
---@field units VirtualUnit[]

---@class FireAtPointOptions: Vec2
---@field radius? number Meters (default 50)
---@field expendQty? integer Default 200

---@class VirtualGroupOptions
---@field immortal? boolean
---@field invisible? boolean
---@field holdFire? boolean
---@field task? table
---@field fireAtPoint? FireAtPointOptions
---@field hint? string Map hint label; the group gets a fuzzed hint marker when set

---A group registered with Virtualization. Virtual groups spawn near players;
---permanent groups are always spawned.
---@class VirtualGroup
---@field name string
---@field category number Group.Category
---@field countryId number country.id
---@field coalition number coalition.side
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

local METERS_PER_NM = 1852
local SPAWN_DISTANCE_NM = 100
local DESPAWN_DISTANCE_NM = 120

Virtualization.config = {
    spawnDistance = SPAWN_DISTANCE_NM * METERS_PER_NM, -- 100 nm in meters
    despawnDistance = DESPAWN_DISTANCE_NM * METERS_PER_NM, -- 120 nm in meters (hysteresis)
    updateInterval = 15, -- Seconds between update checks
    -- registerGroup rejects groups past this many total virtual units; nil means no cap
    maxVirtualUnits = nil,
    debug = true,
}

Virtualization.state = {
    initialized = false,
    ---@type VirtualGroup[]
    virtualGroups = {},
    ---Groups that are always spawned (EWRs, radars)
    ---@type VirtualGroup[]
    permanentGroups = {},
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
            log("Unit budget reached (" .. maxUnits .. "); skipping group " .. groupData.name)
            return nil
        end
    end

    local vGroup = {
        name = groupData.name,
        category = groupData.category or Group.Category.GROUND,
        countryId = groupData.countryId or country.id.CJTF_RED,
        coalition = coalition.side.RED,
        center = groupData.center,
        units = groupData.units,
        isSpawned = false,
        spawnedGroupName = nil,
        -- Map hint label; the group gets a fuzzed hint marker when set
        hint = options.hint,
        -- Called once when the last unit dies
        onDestroyed = nil,
        destroyed = false,
        options = {
            immortal = options.immortal or false,
            invisible = options.invisible or false,
            holdFire = options.holdFire or false,
            task = options.task or nil,
            fireAtPoint = options.fireAtPoint or nil,
        },
    }

    self.state.virtualGroups[#self.state.virtualGroups + 1] = vGroup
    log("Registered virtual group: " .. vGroup.name .. " with " .. #vGroup.units .. " units")

    return vGroup
end

---Register a group that is always spawned, such as an EWR or radar.
---@param groupData VirtualGroupData
---@param options? VirtualGroupOptions
---@return VirtualGroup pGroup
function Virtualization:registerPermanentGroup(groupData, options)
    options = options or {}

    local pGroup = {
        name = groupData.name,
        category = groupData.category or Group.Category.GROUND,
        countryId = groupData.countryId or country.id.CJTF_RED,
        coalition = coalition.side.RED,
        center = groupData.center,
        units = groupData.units,
        isSpawned = false,
        spawnedGroupName = nil,
        options = {
            immortal = options.immortal or false,
            invisible = options.invisible or false,
            holdFire = options.holdFire or false,
            task = options.task or nil,
            fireAtPoint = options.fireAtPoint or nil,
        },
    }

    self.state.permanentGroups[#self.state.permanentGroups + 1] = pGroup
    log("Registered permanent group: " .. pGroup.name)

    return pGroup
end

---Build `coalition.addGroup` data for the group's surviving units.
---@param vGroup VirtualGroup
---@return table? groupData nil if all units are destroyed
function Virtualization:buildGroupData(vGroup)
    local groupId = Units:getNextGroupId()
    local groupName = vGroup.name .. "-" .. groupId
    local units = {}

    for i, vUnit in ipairs(vGroup.units) do
        if vUnit.health == nil or vUnit.health > 0 then
            local unitId = Units:getNextUnitId()
            units[#units + 1] = {
                unitId = unitId,
                name = groupName .. "-Unit-" .. i,
                type = vUnit.type,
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
        tasks[#tasks + 1] = {
            enabled = true,
            auto = false,
            id = "WrappedAction",
            number = #tasks + 1,
            params = {
                action = {
                    id = "SetImmortal",
                    params = { value = true },
                },
            },
        }
    end

    if vGroup.options.invisible then
        tasks[#tasks + 1] = {
            enabled = true,
            auto = false,
            id = "WrappedAction",
            number = #tasks + 1,
            params = {
                action = {
                    id = "SetInvisible",
                    params = { value = true },
                },
            },
        }
    end

    if vGroup.options.holdFire then
        -- ROE option 0 = AI.Option.Ground.id.ROE, value 4 = WEAPON_HOLD
        tasks[#tasks + 1] = {
            enabled = true,
            auto = false,
            id = "WrappedAction",
            number = #tasks + 1,
            params = {
                action = {
                    id = "Option",
                    params = {
                        name = 0, -- AI.Option.Ground.id.ROE
                        value = 4, -- AI.Option.Ground.val.ROE.WEAPON_HOLD
                    },
                },
            },
        }
    end

    if vGroup.options.fireAtPoint then
        tasks[#tasks + 1] = {
            enabled = true,
            auto = false,
            id = "FireAtPoint",
            number = #tasks + 1,
            params = {
                x = vGroup.options.fireAtPoint.x,
                y = vGroup.options.fireAtPoint.y,
                radius = vGroup.options.fireAtPoint.radius or 50,
                expendQty = vGroup.options.fireAtPoint.expendQty or 200,
                expendQtyEnabled = true,
                templateId = "",
                zoneRadius = vGroup.options.fireAtPoint.radius or 50,
            },
        }
    end

    local groupData = {
        groupId = groupId,
        name = groupName,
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
    local groupData = self:buildGroupData(vGroup)

    if not groupData then
        log("Cannot spawn " .. vGroup.name .. " - all units destroyed")
        return nil
    end

    local ok, result = pcall(coalition.addGroup, vGroup.countryId, vGroup.category, groupData)
    local group = ok and result or nil

    if group and group:getSize() > 0 then
        vGroup.isSpawned = true
        vGroup.spawnedGroupName = groupData.name
        log("Spawned group: " .. groupData.name .. " with " .. #groupData.units .. " units")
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
    log("ERROR: Failed to spawn group " .. vGroup.name .. " (" .. reason .. "); abandoning it")
    vGroup.spawnFailed = true
    vGroup.destroyed = true
    if vGroup.onDestroyed then
        vGroup.onDestroyed(vGroup)
    end
end

---Record each unit's health, then destroy the live group.
---@param vGroup VirtualGroup
function Virtualization:despawnGroup(vGroup)
    if not vGroup.isSpawned or not vGroup.spawnedGroupName then
        return
    end

    local group = Group.getByName(vGroup.spawnedGroupName)

    if group and group:isExist() then
        local units = group:getUnits()

        -- Build lookup from unit index suffix to live unit, since
        -- getUnits() only returns surviving units (indices shift when
        -- units are destroyed)
        local liveUnitsByIndex = {}
        for _, liveUnit in ipairs(units) do
            if liveUnit and liveUnit:isExist() then
                local unitName = liveUnit:getName()
                local indexStr = string.match(unitName, "Unit%-(%d+)$")
                if indexStr then
                    liveUnitsByIndex[tonumber(indexStr)] = liveUnit
                end
            end
        end

        for i, vUnit in ipairs(vGroup.units) do
            local liveUnit = liveUnitsByIndex[i]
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

        group:destroy()
        log("Despawned group: " .. vGroup.spawnedGroupName)
    end

    vGroup.isSpawned = false
    vGroup.spawnedGroupName = nil
end

---Spawn every permanent group that is not spawned yet.
function Virtualization:spawnPermanentGroups()
    for _, pGroup in ipairs(self.state.permanentGroups) do
        if not pGroup.isSpawned then
            local groupData = self:buildGroupData(pGroup)
            if groupData then
                local group = coalition.addGroup(pGroup.countryId, pGroup.category, groupData)
                if group then
                    pGroup.isSpawned = true
                    pGroup.spawnedGroupName = groupData.name
                    log("Spawned permanent group: " .. groupData.name)
                end
            end
        end
    end
end

---Batched version of `Virtualization:spawnPermanentGroups`.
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

    log("Spawning " .. #toSpawn .. " permanent groups (batched)")

    BatchScheduler:processArray({
        array = toSpawn,
        callback = function(pGroup)
            local groupData = Virtualization:buildGroupData(pGroup)
            if groupData then
                local group = coalition.addGroup(pGroup.countryId, pGroup.category, groupData)
                if group then
                    pGroup.isSpawned = true
                    pGroup.spawnedGroupName = groupData.name
                    log("Spawned permanent group: " .. groupData.name)
                end
            end
        end,
        onComplete = function()
            if onComplete then
                onComplete()
            end
        end,
    })
end

---@param vGroup VirtualGroup
---@return number distance Meters from the group center to the nearest blue player; math.huge if none
function Virtualization:getClosestPlayerDistance(vGroup)
    local players = coalition.getPlayers(coalition.side.BLUE)
    local minDistance = math.huge

    for _, player in ipairs(players) do
        if player and player:isExist() then
            local pos = player:getPoint()
            local playerPos2D = { x = pos.x, y = pos.z }
            local distance = Spatial:getDistance2D(playerPos2D, vGroup.center)
            if distance < minDistance then
                minDistance = distance
            end
        end
    end

    return minDistance
end

---Scheduled function: start a batched spawn and despawn pass.
---@return number nextTime Time of the next update
function Virtualization:update()
    local players = coalition.getPlayers(coalition.side.BLUE)

    if #players == 0 then
        return timer.getTime() + self.config.updateInterval
    end

    -- Cache player positions once per update cycle
    local playerPositions = {}
    for _, player in ipairs(players) do
        if player and player:isExist() then
            local pos = player:getPoint()
            playerPositions[#playerPositions + 1] = { x = pos.x, y = pos.z }
        end
    end

    if #playerPositions == 0 then
        return timer.getTime() + self.config.updateInterval
    end

    -- Start batched processing of virtual groups
    self:updateBatched(playerPositions)

    return timer.getTime() + self.config.updateInterval
end

---Queue virtual groups for spawn or despawn by distance to players, in
---batches, then process the queues.
---@param playerPositions Vec2[]
function Virtualization:updateBatched(playerPositions)
    BatchScheduler:processArray({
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
            if vGroup.isSpawned and minDist > Virtualization.config.despawnDistance then
                ctx.despawnQueue[#ctx.despawnQueue + 1] = vGroup
            elseif not vGroup.isSpawned and not vGroup.destroyed and minDist < Virtualization.config.spawnDistance then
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
    -- Process despawns first (frees resources)
    if #despawnQueue > 0 then
        BatchScheduler:processArray({
            array = despawnQueue,
            callback = function(vGroup)
                Virtualization:despawnGroup(vGroup)
            end,
            onComplete = function()
                -- Then process spawns
                if #spawnQueue > 0 then
                    BatchScheduler:processArray({
                        array = spawnQueue,
                        callback = function(vGroup)
                            Virtualization:spawnGroup(vGroup)
                        end,
                    })
                end
            end,
        })
    elseif #spawnQueue > 0 then
        BatchScheduler:processArray({
            array = spawnQueue,
            callback = function(vGroup)
                Virtualization:spawnGroup(vGroup)
            end,
        })
    end
end

Virtualization.eventHandler = {}

---Record unit deaths from DEAD, CRASH, and UNIT_LOST events.
---@param event table
function Virtualization.eventHandler:onEvent(event)
    if
        event.id == world.event.S_EVENT_DEAD
        or event.id == world.event.S_EVENT_CRASH
        or event.id == world.event.S_EVENT_UNIT_LOST
    then
        local unit = event.initiator
        if unit then
            local ok, unitName = pcall(function()
                return unit:getName()
            end)
            if ok and unitName then
                Virtualization:handleUnitDeath(unitName)
            else
                log("Error getting unit name in death event: " .. tostring(unitName))
            end
        end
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
    log("Group destroyed: " .. vGroup.name)
    if vGroup.onDestroyed then
        vGroup.onDestroyed(vGroup)
    end
end

---Set a dead unit's health to 0 and check whether its group is destroyed.
---@param unitName string "<spawnedGroupName>-Unit-<index>"
function Virtualization:handleUnitDeath(unitName)
    -- Parse unit names exactly; substring matching let "Unit-1" match
    -- "Unit-10" through "Unit-19".
    local groupName, indexStr = string.match(unitName, "^(.*)%-Unit%-(%d+)$")
    if not groupName then
        return
    end
    local index = tonumber(indexStr)

    for _, vGroup in ipairs(self.state.virtualGroups) do
        if vGroup.isSpawned and vGroup.spawnedGroupName == groupName then
            local vUnit = vGroup.units[index]
            if vUnit then
                vUnit.health = 0
                log("Unit killed: " .. unitName)
                self:checkGroupDestroyed(vGroup)
            end
            return
        end
    end
end

---Add the event handler and schedule the update loop. Runs once.
function Virtualization:init()
    if self.state.initialized then
        log("Already initialized!")
        return
    end

    log("Initializing Virtualization System...")

    world.addEventHandler(self.eventHandler)

    timer.scheduleFunction(function(_, time)
        return Virtualization:update()
    end, nil, timer.getTime() + 5)

    self.state.initialized = true
    log("Initialization complete")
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

---Despawn and remove all virtual groups. Permanent groups are kept.
function Virtualization:clear()
    for _, vGroup in ipairs(self.state.virtualGroups) do
        if vGroup.isSpawned then
            self:despawnGroup(vGroup)
        end
    end

    self.state.virtualGroups = {}
    log("Cleared all virtual groups")
end

env.info("[Virtualization] Loaded successfully")
