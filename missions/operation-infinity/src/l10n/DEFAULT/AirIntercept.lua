-- Guard against multiple script loads
if _G.AirInterceptLoaded then
    env.info("[AirIntercept] Script already loaded, skipping")
    return
end
_G.AirInterceptLoaded = true

---Dynamic spawning of enemy interceptors from Erusean airfields. Aircraft
---types are selected by the difficulty chosen in OperationInfinity.
AirIntercept = {}

---An Erusean airfield with a defense zone.
---@class InterceptAirfield
---@field name string
---@field airdromeId integer
---@field zoneCenter Vec2
---@field zoneRadius number Meters
---@field spawnPoint Vec2 Fallback if the airbase is not found
---@field spawnHeading number Radians

---@class InterceptAirfieldState
---@field lastSpawnTime number
---@field nextCooldownDuration number Seconds
---@field totalSpawned integer
---@field spawnedGroups string[] Names of groups with live units

AirIntercept.config = {
    checkInterval = 30, -- Seconds between zone checks
    spawnCooldownMin = 300, -- Minimum seconds between spawns (5 minutes)
    spawnCooldownMax = 780, -- Maximum seconds between spawns (13 minutes)
    globalSpawnCooldown = 180, -- Minimum seconds between spawns from ANY airfield

    -- Payload for an aircraft type with none in UnitTemplates
    defaultPayload = {
        pylons = {},
        fuel = 5000,
        flare = 30,
        chaff = 30,
        gun = 100,
    },

    -- Aircraft category weights for dynamic max calculation
    aircraftWeights = {
        -- A-A Fighters (weight 2.0)
        ["F-15C"] = 2.0,
        ["F-14A-135-GR"] = 2.0,
        ["F-14B"] = 2.0,
        ["F-14BU"] = 2.0,
        ["Su-27"] = 2.0,
        ["Su-33"] = 2.0,
        -- Multirole (weight 1.5)
        ["F-16C_50"] = 1.5,
        ["FA-18C_hornet"] = 1.5,
        ["MiG-29A"] = 1.5,
        ["MiG-29S"] = 1.5,
        ["MiG-29G"] = 1.5,
        ["MiG-29 Fulcrum"] = 1.5,
        ["M-2000C"] = 1.5,
        ["F-15ESE"] = 1.5,
        ["F-4E-45MC"] = 1.5,
        ["Mirage-F1CE"] = 1.5,
        ["JF-17"] = 1.5,
        -- Attack/CAS (weight 0.5)
        ["A-10C_2"] = 0.5,
        ["A-10A"] = 0.5,
        ["AJS37"] = 0.5,
        ["Su-25"] = 0.5,
        ["Su-25T"] = 0.5,
    },

    ---Erusean airfields with defense zones
    ---@type InterceptAirfield[]
    airfields = {
        {
            name = "Tbilisi-Lochini",
            airdromeId = 29,
            zoneCenter = { x = -315000, y = 895000 },
            zoneRadius = 45000,
            spawnPoint = { x = -315500, y = 894000 },
            spawnHeading = 4.71, -- West
        },
        {
            name = "Mozdok",
            airdromeId = 28,
            zoneCenter = { x = -83000, y = 835000 },
            zoneRadius = 50000,
            spawnPoint = { x = -83500, y = 834000 },
            spawnHeading = 4.71,
        },
        {
            name = "Kutaisi",
            airdromeId = 25,
            zoneCenter = { x = -285000, y = 683000 },
            zoneRadius = 45000,
            spawnPoint = { x = -284600, y = 685000 },
            spawnHeading = 4.71,
        },
        {
            name = "Kobuleti",
            airdromeId = 24,
            zoneCenter = { x = -317000, y = 635000 },
            zoneRadius = 40000,
            spawnPoint = { x = -318000, y = 634000 },
            spawnHeading = 4.71,
        },
        {
            name = "Sukhumi-Babushara",
            airdromeId = 20,
            zoneCenter = { x = -220000, y = 565000 },
            zoneRadius = 50000,
            spawnPoint = { x = -220500, y = 563000 },
            spawnHeading = 4.71,
        },
    },
}

AirIntercept.state = {
    initialized = false,
    enabled = false,
    ---@type string?
    difficulty = nil,
    totalAirborne = 0,
    ---Runtime state per airfield name
    ---@type table<string, InterceptAirfieldState>
    airfieldState = {},
    ---groupName -> number of alive units in that group
    ---@type table<string, integer>
    groupAliveCount = {},
    ---groupName -> airfield name (reverse lookup)
    ---@type table<string, string>
    groupToAirfield = {},
    ---unitName -> true; DEAD/CRASH/UNIT_LOST can all fire for one unit
    ---@type table<string, boolean>
    deadUnits = {},
    ---@type number?
    lastGlobalSpawnTime = nil,
}

local log = Logging:create("AirIntercept")

---Count blue players, weighted by `config.aircraftWeights` (default 1.0).
---@return number
function AirIntercept:calculateWeightedPlayerCount()
    local players = coalition.getPlayers(coalition.side.BLUE)
    local weightedCount = 0

    for _, player in ipairs(players) do
        if player and player:isExist() then
            local typeName = player:getTypeName()
            local weight = self.config.aircraftWeights[typeName] or 1.0
            weightedCount = weightedCount + weight
        end
    end

    return weightedCount
end

---Get the difficulty's maxAirborne, plus log2 of the weighted player count + 1,
---capped at MAX_AIRBORNE_CAP.
---@return integer
function AirIntercept:calculateDynamicMaxAirborne()
    local MAX_AIRBORNE_CAP = 8

    local fighterConfig = UnitTemplates.Fighters[self.state.difficulty]
    if not fighterConfig then
        return 0
    end

    local baseMax = fighterConfig.maxAirborne or 0
    if baseMax == 0 then
        return 0
    end

    local weightedCount = self:calculateWeightedPlayerCount()
    local dynamicMax = baseMax + math.floor(math.log(weightedCount + 1) / math.log(2))

    return math.min(dynamicMax, MAX_AIRBORNE_CAP)
end

---@param intruderCount integer
---@return integer flightSize Interceptors per wave, at most MAX_FLIGHT_SIZE
function AirIntercept:calculateResponseSize(intruderCount)
    -- Interceptors per wave by number of intruders; more intruders get MAX_FLIGHT_SIZE
    local RESPONSE_SIZE_BY_INTRUDERS = { 1, 1, 2, 3 }
    local MAX_FLIGHT_SIZE = 4

    if intruderCount <= 0 then
        return 0
    end
    return RESPONSE_SIZE_BY_INTRUDERS[intruderCount] or MAX_FLIGHT_SIZE
end

---Resolve the airbase's actual reference point so the runway spawn is on the
---field. A route point that is not on the airdrome makes DCS air-start the group.
---@param airfield InterceptAirfield
---@return { x: number, y: number, alt: number }
function AirIntercept:getRunwaySpawnPoint(airfield)
    -- Altitude of the configured fallback spawn point
    local RUNWAY_ALTITUDE_METERS = 300

    for _, airbase in ipairs(world.getAirbases()) do
        if airbase:getID() == airfield.airdromeId then
            local p = airbase:getPoint()
            return { x = p.x, y = p.z, alt = p.y }
        end
    end
    log(
        "WARNING: airdromeId "
        .. airfield.airdromeId
        .. " ("
        .. airfield.name
        .. ") not found, falling back to configured spawn point"
    )
    return { x = airfield.spawnPoint.x, y = airfield.spawnPoint.y, alt = RUNWAY_ALTITUDE_METERS }
end

---Build `coalition.addGroup` data for a flight that takes off from the
---airfield's runway and flies toward the target.
---@param airfield InterceptAirfield
---@param flightSize integer
---@param targetUnit Unit?
---@return table? groupData nil if the difficulty has no fighters or the target is gone
function AirIntercept:createInterceptorGroup(airfield, flightSize, targetUnit)
    -- Russian-made types take a numeric callsign; others take a named Chevy
    -- flight callsign
    local NUMERIC_CALLSIGN_TYPES = {
        ["MiG-29A"] = true,
        ["MiG-29S"] = true,
        ["Su-27"] = true,
        ["J-11A"] = true,
        ["MiG-21Bis"] = true,
    }
    local INTERCEPT_ALTITUDE_METERS = 6000
    -- Route speeds, m/s
    local TAKEOFF_SPEED = 200
    local INTERCEPT_SPEED = 250
    local INTERCEPTOR_FREQUENCY_MHZ = 251
    local MODULATION_AM = 0
    local NUMERIC_CALLSIGN_BASE = 100
    local NUMERIC_CALLSIGN_RANGE = 100
    local CHEVY_CALLSIGN_INDEX = 9
    local CALLSIGN_DIGIT_BASE = 10
    -- Board numbers have three digits
    local ONBOARD_NUMBER_RANGE = 1000

    local fighterConfig = UnitTemplates.Fighters[self.state.difficulty]
    if not fighterConfig or not fighterConfig.types or #fighterConfig.types == 0 then
        log("No fighter types available for difficulty: " .. tostring(self.state.difficulty))
        return nil
    end

    -- Validate target unit still exists (it may have been destroyed between spawn request and processing)
    if not targetUnit or not targetUnit:isExist() then
        log(airfield.name .. ": Target unit no longer exists, aborting spawn")
        return nil
    end

    -- Select random aircraft type
    local aircraftType = fighterConfig.types[math.random(#fighterConfig.types)]
    local payload = UnitTemplates:getPayload(self.state.difficulty, aircraftType)
    local skill = UnitTemplates:getRandomSkill(self.state.difficulty)

    local groupId = Units:getNextGroupId()
    local groupName = "Erusea-Interceptor-" .. groupId

    -- Get target position for intercept waypoint
    local spawn = self:getRunwaySpawnPoint(airfield)

    local targetPos = targetUnit:getPoint()
    local interceptPoint = {
        x = (spawn.x + targetPos.x) / 2,
        y = (spawn.y + targetPos.z) / 2,
    }

    -- Build units
    local units = {}
    for i = 1, flightSize do
        local unitId = Units:getNextUnitId()

        local unit = {
            unitId = unitId,
            name = groupName .. "-" .. i,
            type = aircraftType,
            skill = skill,
            x = spawn.x,
            y = spawn.y,
            alt = spawn.alt,
            alt_type = "BARO",
            speed = TAKEOFF_SPEED,
            heading = airfield.spawnHeading,
            psi = -airfield.spawnHeading,
            onboard_num = string.format("%03d", unitId % ONBOARD_NUMBER_RANGE),
            livery_id = "default",
            payload = payload or self.config.defaultPayload,
        }

        if NUMERIC_CALLSIGN_TYPES[aircraftType] then
            unit.callsign = NUMERIC_CALLSIGN_BASE + unitId % NUMERIC_CALLSIGN_RANGE
        else
            unit.callsign = {
                [1] = CHEVY_CALLSIGN_INDEX,
                [2] = math.floor(groupId / CALLSIGN_DIGIT_BASE) % CALLSIGN_DIGIT_BASE + 1,
                [3] = i,
                ["name"] = "Chevy" .. ((groupId % CALLSIGN_DIGIT_BASE) + 1) .. i,
            }
        end

        units[#units + 1] = unit
    end

    -- Build group data
    local groupData = {
        groupId = groupId,
        name = groupName,
        task = "CAP",
        modulation = MODULATION_AM,
        communication = true,
        frequency = INTERCEPTOR_FREQUENCY_MHZ,
        start_time = 0,
        uncontrolled = false,
        hidden = false,
        x = spawn.x,
        y = spawn.y,
        units = units,
        route = {
            points = {
                [1] = {
                    alt = spawn.alt,
                    alt_type = "BARO",
                    type = "TakeOff",
                    action = "From Runway",
                    airdromeId = airfield.airdromeId,
                    x = spawn.x,
                    y = spawn.y,
                    speed = TAKEOFF_SPEED,
                    speed_locked = true,
                    ETA = 0,
                    ETA_locked = true,
                    formation_template = "",
                    task = {
                        id = "ComboTask",
                        params = {
                            tasks = {
                                [1] = {
                                    enabled = true,
                                    auto = false,
                                    id = "EngageTargets",
                                    number = 1,
                                    params = {
                                        targetTypes = { "Air" },
                                        priority = 0,
                                    },
                                },
                                [2] = {
                                    enabled = true,
                                    auto = false,
                                    id = "WrappedAction",
                                    number = 2,
                                    params = {
                                        action = {
                                            id = "Option",
                                            params = {
                                                name = AI.Option.Air.id.ROE,
                                                value = AI.Option.Air.val.ROE.WEAPON_FREE,
                                            },
                                        },
                                    },
                                },
                                [3] = {
                                    enabled = true,
                                    auto = false,
                                    id = "WrappedAction",
                                    number = 3,
                                    params = {
                                        action = {
                                            id = "Option",
                                            params = {
                                                name = AI.Option.Air.id.RADAR_USING,
                                                value = AI.Option.Air.val.RADAR_USING.FOR_ATTACK_ONLY,
                                            },
                                        },
                                    },
                                },
                            },
                        },
                    },
                },
                [2] = {
                    alt = INTERCEPT_ALTITUDE_METERS,
                    alt_type = "BARO",
                    type = "Turning Point",
                    action = "Turning Point",
                    x = interceptPoint.x,
                    y = interceptPoint.y,
                    speed = INTERCEPT_SPEED,
                    speed_locked = true,
                    ETA = 0,
                    ETA_locked = false,
                    formation_template = "",
                    task = {
                        id = "ComboTask",
                        params = {
                            tasks = {},
                        },
                    },
                },
                [3] = {
                    alt = INTERCEPT_ALTITUDE_METERS,
                    alt_type = "BARO",
                    type = "Turning Point",
                    action = "Turning Point",
                    x = targetPos.x,
                    y = targetPos.z,
                    speed = INTERCEPT_SPEED,
                    speed_locked = true,
                    ETA = 0,
                    ETA_locked = false,
                    formation_template = "",
                    task = {
                        id = "ComboTask",
                        params = {
                            tasks = {},
                        },
                    },
                },
            },
        },
    }

    return groupData
end

---Spawn interceptors unless a cooldown or the airborne cap blocks it. The
---flight size is reduced to fit under the cap.
---@param airfield InterceptAirfield
---@param flightSize integer
---@param targetUnit Unit
---@return Group? group
function AirIntercept:spawnInterceptors(airfield, flightSize, targetUnit)
    local afState = self.state.airfieldState[airfield.name]
    local currentTime = timer.getTime()

    -- Check cooldown
    if currentTime - afState.lastSpawnTime < afState.nextCooldownDuration then
        log(airfield.name .. " on cooldown")
        return nil
    end

    -- Several airfield zones overlap; space out waves across all airfields too
    local lastGlobal = self.state.lastGlobalSpawnTime
    if lastGlobal and currentTime - lastGlobal < self.config.globalSpawnCooldown then
        log(airfield.name .. ": global spawn cooldown active")
        return nil
    end

    -- Check dynamic max airborne
    local maxAirborne = self:calculateDynamicMaxAirborne()
    if self.state.totalAirborne >= maxAirborne then
        log("Max airborne reached: " .. self.state.totalAirborne .. "/" .. maxAirborne)
        return nil
    end

    -- Limit flight size to available slots
    local availableSlots = maxAirborne - self.state.totalAirborne
    flightSize = math.min(flightSize, availableSlots)

    -- Create group data
    local groupData = self:createInterceptorGroup(airfield, flightSize, targetUnit)
    if not groupData then
        return nil
    end

    -- Spawn the group
    local group = coalition.addGroup(country.id.CJTF_RED, Group.Category.AIRPLANE, groupData)

    if group then
        afState.lastSpawnTime = currentTime
        self.state.lastGlobalSpawnTime = currentTime
        afState.nextCooldownDuration = math.random(self.config.spawnCooldownMin, self.config.spawnCooldownMax)
        afState.totalSpawned = afState.totalSpawned + 1
        self.state.totalAirborne = self.state.totalAirborne + flightSize
        afState.spawnedGroups[#afState.spawnedGroups + 1] = groupData.name
        self.state.groupAliveCount[groupData.name] = flightSize
        self.state.groupToAirfield[groupData.name] = airfield.name

        log(
            "Spawned "
            .. flightSize
            .. " interceptors from "
            .. airfield.name
            .. " ("
            .. groupData.name
            .. "), total airborne: "
            .. self.state.totalAirborne
            .. ", next cooldown: "
            .. afState.nextCooldownDuration
            .. "s"
        )

        return group
    else
        log("Failed to spawn interceptors from " .. airfield.name)
        return nil
    end
end

AirIntercept.eventHandler = {}

---Pass DEAD, CRASH, UNIT_LOST, and LAND events to the unit handlers.
---@param event table
function AirIntercept.eventHandler:onEvent(event)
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
                AirIntercept:handleUnitDeath(unitName)
            else
                log("Error getting unit name in death event: " .. tostring(unitName))
            end
        end
    elseif event.id == world.event.S_EVENT_LAND then
        AirIntercept:handleUnitLanded(event.initiator)
    end
end

---Interceptors that RTB and land would otherwise count toward the airborne
---cap forever. Free the slot now and remove the parked aircraft later.
---@param unit Unit?
function AirIntercept:handleUnitLanded(unit)
    local LANDED_DESPAWN_DELAY_SECONDS = 60

    if not unit then
        return
    end

    local ok, unitName = pcall(function()
        return unit:getName()
    end)
    if not ok or not unitName or not string.find(unitName, "Erusea-Interceptor-", 1, true) then
        return
    end

    log("Interceptor landed: " .. unitName)
    self:handleUnitDeath(unitName)

    timer.scheduleFunction(function()
        local landed = Unit.getByName(unitName)
        if landed and landed:isExist() then
            landed:destroy()
            log("Removed landed interceptor: " .. unitName)
        end
    end, nil, timer.getTime() + LANDED_DESPAWN_DELAY_SECONDS)
end

---Remove an interceptor from the airborne count, once per unit, and stop
---tracking its group when all its units are gone.
---@param unitName string "<groupName>-<N>"
function AirIntercept:handleUnitDeath(unitName)
    -- Check if this is one of our interceptors
    if not string.find(unitName, "Erusea-Interceptor-", 1, true) then
        return
    end

    -- One loss can raise DEAD, CRASH and UNIT_LOST, and a landed unit is
    -- counted on LAND before it is destroyed; count each unit only once
    if self.state.deadUnits[unitName] then
        return
    end
    self.state.deadUnits[unitName] = true

    -- Extract group name from unit name (format: "groupName-N"). An exact lookup
    -- avoids "Erusea-Interceptor-1" matching units of "Erusea-Interceptor-12".
    local groupName = string.match(unitName, "^(.*)%-%d+$")
    local aliveCount = groupName and self.state.groupAliveCount[groupName]
    if aliveCount then
        self.state.totalAirborne = math.max(0, self.state.totalAirborne - 1)
        local newCount = math.max(0, aliveCount - 1)
        self.state.groupAliveCount[groupName] = newCount

        log("Interceptor removed from airborne count: " .. unitName .. ", total airborne: " .. self.state.totalAirborne)

        -- Clean up group when all units are dead
        if newCount == 0 then
            self.state.groupAliveCount[groupName] = nil
            local afName = self.state.groupToAirfield[groupName]
            self.state.groupToAirfield[groupName] = nil

            if afName and self.state.airfieldState[afName] then
                local spawnedGroups = self.state.airfieldState[afName].spawnedGroups
                for i, name in ipairs(spawnedGroups) do
                    if name == groupName then
                        table.remove(spawnedGroups, i)
                        break
                    end
                end
            end

            log("Group " .. groupName .. " fully destroyed, removed from tracking")
        end
    end
end

---Scheduled function: request a wave from each airfield whose zone has
---airborne blue players.
---@return number nextTime
function AirIntercept:checkAirfields()
    if not self.state.enabled then
        return timer.getTime() + self.config.checkInterval
    end

    -- VeryEasy has no enemy fighters
    if self.state.difficulty == "VeryEasy" then
        return timer.getTime() + self.config.checkInterval
    end

    -- Cache airborne player positions ONCE per update cycle
    local playerData = {}
    local players = coalition.getPlayers(coalition.side.BLUE)
    for _, player in ipairs(players) do
        local isAirborne = player and player:isExist() and player:inAir()
        if isAirborne then
            local pos = player:getPoint()
            playerData[#playerData + 1] = {
                unit = player,
                x = pos.x,
                y = pos.z,
            }
        end
    end

    if #playerData == 0 then
        return timer.getTime() + self.config.checkInterval
    end

    -- Build spawn requests using cached player data (fast, no batching needed)
    local spawnRequests = {}
    for _, airfield in ipairs(self.config.airfields) do
        local intruders = {}
        for _, pData in ipairs(playerData) do
            local dist = Spatial:getDistance2D(pData, airfield.zoneCenter)
            if dist < airfield.zoneRadius then
                intruders[#intruders + 1] = pData
            end
        end

        if #intruders > 0 then
            local responseSize = self:calculateResponseSize(#intruders)
            local targetUnit = intruders[math.random(#intruders)].unit

            log(airfield.name .. ": " .. #intruders .. " intruders detected, response size: " .. responseSize)

            spawnRequests[#spawnRequests + 1] = {
                airfield = airfield,
                responseSize = responseSize,
                targetUnit = targetUnit,
            }
        end
    end

    -- Process spawn requests with time budgeting
    if #spawnRequests > 0 then
        self:processSpawnRequestsBatched(spawnRequests)
    end

    return timer.getTime() + self.config.checkInterval
end

---Process spawn requests with time budgeting.
---@param spawnRequests { airfield: InterceptAirfield, responseSize: integer, targetUnit: Unit }[]
function AirIntercept:processSpawnRequestsBatched(spawnRequests)
    BatchScheduler:processArray({
        array = spawnRequests,
        callback = function(req)
            AirIntercept:spawnInterceptors(req.airfield, req.responseSize, req.targetUnit)
        end,
    })
end

---@param difficulty string
function AirIntercept:enable(difficulty)
    self.state.difficulty = difficulty
    self.state.enabled = true
    log("Enabled with difficulty: " .. difficulty)
end

---Set up per-airfield state, add the event handler, and schedule the
---airfield check loop. Runs once. Spawning starts after `AirIntercept:enable`.
function AirIntercept:init()
    local FIRST_CHECK_DELAY_SECONDS = 10

    if self.state.initialized then
        log("Already initialized!")
        return
    end

    log("Initializing Air Intercept System...")

    -- Initialize per-airfield state
    for _, airfield in ipairs(self.config.airfields) do
        self.state.airfieldState[airfield.name] = {
            lastSpawnTime = 0,
            nextCooldownDuration = 0,
            totalSpawned = 0,
            spawnedGroups = {},
        }
    end

    -- Register event handler
    world.addEventHandler(self.eventHandler)

    -- Schedule main check loop
    timer.scheduleFunction(function(_, time)
        return AirIntercept:checkAirfields()
    end, nil, timer.getTime() + FIRST_CHECK_DELAY_SECONDS)

    self.state.initialized = true
    log("Initialization complete")
end

---@return { enabled: boolean, difficulty: string?, totalAirborne: integer, maxAirborne: integer, airfields: table<string, { totalSpawned: integer, activeGroups: integer }> }
function AirIntercept:getStats()
    local stats = {
        enabled = self.state.enabled,
        difficulty = self.state.difficulty,
        totalAirborne = self.state.totalAirborne,
        maxAirborne = self:calculateDynamicMaxAirborne(),
        airfields = {},
    }

    for afName, afState in pairs(self.state.airfieldState) do
        stats.airfields[afName] = {
            totalSpawned = afState.totalSpawned,
            activeGroups = #afState.spawnedGroups,
        }
    end

    return stats
end

env.info("[AirIntercept] Loaded successfully")
