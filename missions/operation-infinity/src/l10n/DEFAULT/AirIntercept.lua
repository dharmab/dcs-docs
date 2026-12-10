-- Guard against multiple script loads
if _G.AirInterceptLoaded then
    env.info("[AirIntercept] Script already loaded, skipping")
    return
end
_G.AirInterceptLoaded = true

---Dynamic spawning of enemy interceptors from Erusean airfields. Aircraft
---types are selected by the difficulty chosen in OperationInfinity.
---Airborne players inside the intercept zone draw interceptors from the
---launch airfield nearest to them.
AirIntercept = {}

---An Erusean airfield that launches interceptors.
---@class InterceptAirfield
---@field name string
---@field airdromeId integer
---@field position Vec2 Airbase reference point
---@field altitude number Meters

---@class InterceptCircle
---@field center Vec2
---@field radius number Meters

---Airspace where airborne players draw interceptors: inside any circle and
---outside every exclusion.
---@class InterceptZone
---@field circles InterceptCircle[]
---@field exclusions InterceptCircle[]

---@class InterceptAirfieldState
---@field lastSpawnTime number
---@field nextCooldownDuration number Seconds
---@field totalSpawned integer
---@field spawnedGroups string[] Names of groups with live units
---@field closedUntil number Mission time; the airfield does not launch before it

---Where an interceptor on the ground last made progress.
---@class InterceptGroundWatch
---@field anchor Vec2? Position when it last moved departureProgressDistance; nil until the unit is found
---@field anchorTime number Mission time at anchor
---@field leftParking boolean True once it has moved departureProgressDistance from where it was first found

---An interceptor group from spawn until its last unit is airborne.
---@class InterceptDeparture
---@field airfieldName string
---@field flightSize integer
---@field spawnTime number
---@field tookOff boolean True once any unit is airborne
---@field units table<string, InterceptGroundWatch> Units still on the ground, by name

AirIntercept.config = {
    checkInterval = 30, -- Seconds between zone checks
    -- Interceptors on the ground are checked at this interval until they take
    -- off. They start hot at parking and taxi to the runway. AI on a runway
    -- damaged by an OCA strike stops moving, and AI blocked on a taxiway
    -- stops partway.
    departureCheckInterval = 30,
    -- An aircraft that has not moved departureProgressDistance meters in this
    -- many seconds is stuck. Longer than a normal hold short of the runway.
    departureStallTimeout = 180,
    departureProgressDistance = 20,
    -- Replaces departureStallTimeout until an aircraft first leaves its
    -- parking spot, because AI can wait at parking for taxi clearance or
    -- landing traffic
    departureParkingTimeout = 360,
    -- Seconds after spawn by which every aircraft must be airborne, so one
    -- that creeps without reaching the runway is removed too
    departureDeadline = 600,
    -- Seconds a closed airfield does not launch. Most DCS craters despawn
    -- about an hour after the strike. Craters from runway-denial munitions
    -- last 8 hours or more (not verified), which is the whole mission. The
    -- strike time is unknown, so the airfield retries at this interval: a
    -- flight that gets stuck again closes it again.
    airfieldClosedDuration = 900,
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
}

AirIntercept.state = {
    initialized = false,
    enabled = false,
    ---@type string?
    difficulty = nil,
    ---Airfields that launch interceptors, set by `AirIntercept:enable`
    ---@type InterceptAirfield[]
    airfields = {},
    ---@type InterceptZone
    zone = { circles = {}, exclusions = {} },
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
    ---groupName -> departure of a group with units still on the ground
    ---@type table<string, InterceptDeparture>
    departures = {},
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

---Read an airbase's ID and reference point. The takeoff waypoint is placed on
---the reference point, because a route point that is not on the airdrome makes
---DCS air-start the group.
---@param name string
---@return InterceptAirfield? airfield nil if there is no airbase with the name
function AirIntercept:resolveAirfield(name)
    local airbase = Airbase.getByName(name)
    if not airbase then
        log("WARNING: airbase " .. name .. " not found, it will not launch interceptors")
        return nil
    end
    local p = airbase:getPoint()
    return {
        name = name,
        airdromeId = airbase:getID(),
        position = { x = p.x, y = p.z },
        altitude = p.y,
    }
end

---@param pos Vec2
---@return boolean inZone True if pos is inside a zone circle and outside every exclusion
function AirIntercept:isInZone(pos)
    for _, exclusion in ipairs(self.state.zone.exclusions) do
        if Spatial:getDistance2D(pos, exclusion.center) < exclusion.radius then
            return false
        end
    end
    for _, circle in ipairs(self.state.zone.circles) do
        if Spatial:getDistance2D(pos, circle.center) < circle.radius then
            return true
        end
    end
    return false
end

---@param pos Vec2
---@return InterceptAirfield? airfield nil if every launch airfield is closed
function AirIntercept:nearestAirfield(pos)
    local now = timer.getTime()
    local nearest, nearestDistance = nil, math.huge
    for _, airfield in ipairs(self.state.airfields) do
        local distance = Spatial:getDistance2D(pos, airfield.position)
        local isOpen = self.state.airfieldState[airfield.name].closedUntil <= now
        local isNearer = distance < nearestDistance
        if isOpen and isNearer then
            nearest, nearestDistance = airfield, distance
        end
    end
    return nearest
end

---Build `coalition.addGroup` data for a flight that starts hot at the
---airfield's parking, takes off, and flies toward the target. In multiplayer
---DCS turns every AI runway start into a hot parking start, so the flight
---starts at parking in single player too.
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

    local spawn = { x = airfield.position.x, y = airfield.position.y, alt = airfield.altitude }

    -- Get target position for intercept waypoint
    local targetPos = targetUnit:getPoint()
    local interceptPoint = {
        x = (spawn.x + targetPos.x) / 2,
        y = (spawn.y + targetPos.z) / 2,
    }
    -- Radians clockwise from north, toward the target
    local heading = math.atan2(targetPos.z - spawn.y, targetPos.x - spawn.x) % Measure.tau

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
            heading = heading,
            psi = -heading,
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
                    type = "TakeOffParkingHot",
                    action = "From Parking Area Hot",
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

    -- Several airfields can respond in one check; space out waves across all airfields too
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

        self:watchDeparture(groupData, airfield, currentTime)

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
    elseif event.id == world.event.S_EVENT_TAKEOFF then
        AirIntercept:handleUnitTakeoff(event.initiator)
    end
end

---Start watching a new group's departure. Every unit is checked each
---`config.departureCheckInterval` until it is airborne or removed.
---@param groupData table Group table passed to coalition.addGroup
---@param airfield InterceptAirfield
---@param spawnTime number
function AirIntercept:watchDeparture(groupData, airfield, spawnTime)
    ---@type InterceptDeparture
    local departure = {
        airfieldName = airfield.name,
        flightSize = #groupData.units,
        spawnTime = spawnTime,
        tookOff = false,
        units = {},
    }
    -- DCS places each aircraft at a parking spot, not at the airbase
    -- reference point the group table gives
    for _, u in ipairs(groupData.units) do
        ---@type InterceptGroundWatch
        local watch = { anchor = nil, anchorTime = spawnTime, leftParking = false }
        local unit = Unit.getByName(u.name)
        if unit and unit:isExist() then
            watch.anchor = Spatial:toVec2(unit:getPoint())
        end
        departure.units[u.name] = watch
    end
    local groupName = groupData.name
    self.state.departures[groupName] = departure

    timer.scheduleFunction(function()
        return AirIntercept:checkDeparture(groupName)
    end, nil, spawnTime + self.config.departureCheckInterval)
end

---Stop watching a unit that is airborne. The group's first airborne unit
---restarts the stall clock of the rest, which may have held for it.---@param departure InterceptDeparture
---@param unitName string
---@param now number
function AirIntercept:markAirborne(departure, unitName, now)
    if not departure.units[unitName] then
        return
    end
    departure.units[unitName] = nil
    log("Interceptor airborne: " .. unitName .. ", " .. math.floor(now - departure.spawnTime) .. "s after spawn")
    if departure.tookOff then
        return
    end
    departure.tookOff = true
    for _, watch in pairs(departure.units) do
        watch.anchorTime = now
    end
end

---Record that an interceptor took off. `checkDeparture` also polls
---`inAir`, because S_EVENT_TAKEOFF fires several seconds after liftoff.
---@param unit Unit?
function AirIntercept:handleUnitTakeoff(unit)
    if not unit then
        return
    end
    local ok, unitName = pcall(function()
        return unit:getName()
    end)
    if not ok or not unitName then
        return
    end
    local groupName = string.match(unitName, "^(Erusea%-Interceptor%-%d+)%-%d+$")
    local departure = groupName and self.state.departures[groupName]
    if departure then
        self:markAirborne(departure, unitName, timer.getTime())
    end
end

---Scheduled function: check each unit of a group that is still on the
---ground. Before any unit is airborne, the group is stuck when every unit
---has stalled; it is removed and its airfield closed, so the next intruder
---check launches from the next nearest open airfield. After that, a stalled
---unit is removed alone and the airfield stays open.
---@param groupName string
---@return number? nextTime nil when no unit of the group is left on the ground
function AirIntercept:checkDeparture(groupName)
    local departure = self.state.departures[groupName]
    if not departure then
        return nil
    end
    local config = self.config
    local now = timer.getTime()

    for unitName, watch in pairs(departure.units) do
        local unit = Unit.getByName(unitName)
        if not unit or not unit:isExist() then
            departure.units[unitName] = nil
            -- Free the slot; DCS may raise no event for a unit destroyed by
            -- another script
            self:handleUnitDeath(unitName)
        elseif unit:inAir() then
            self:markAirborne(departure, unitName, now)
        else
            local position = Spatial:toVec2(unit:getPoint())
            local anchor = watch.anchor
            if not anchor then
                watch.anchor = position
                watch.anchorTime = now
            elseif Spatial:getDistance2D(position, anchor) >= config.departureProgressDistance then
                watch.anchor = position
                watch.anchorTime = now
                watch.leftParking = true
            end
        end
    end

    local pastDeadline = now - departure.spawnTime >= config.departureDeadline
    local stalled = {}
    local unitsOnGround = 0
    for unitName, watch in pairs(departure.units) do
        unitsOnGround = unitsOnGround + 1
        local timeout = watch.leftParking and config.departureStallTimeout or config.departureParkingTimeout
        local unitStalled = now - watch.anchorTime >= timeout
        if pastDeadline or unitStalled then
            stalled[#stalled + 1] = unitName
        end
    end

    if unitsOnGround == 0 then
        self.state.departures[groupName] = nil
        return nil
    end
    local allUnitsStalled = #stalled == unitsOnGround
    if not departure.tookOff and allUnitsStalled then
        self:removeStuckGroup(groupName, departure, pastDeadline)
        return nil
    end
    if departure.tookOff then
        for _, unitName in ipairs(stalled) do
            self:removeStuckUnit(departure, unitName, pastDeadline)
        end
        if next(departure.units) == nil then
            self.state.departures[groupName] = nil
            return nil
        end
    end
    return now + config.departureCheckInterval
end

---Describe why a unit on the ground counts as stuck, for the log.
---@param pastDeadline boolean
---@return string
function AirIntercept:stuckReason(pastDeadline)
    if pastDeadline then
        return "not airborne " .. self.config.departureDeadline .. "s after spawn"
    end
    return "did not move "
        .. self.config.departureProgressDistance
        .. "m in "
        .. self.config.departureStallTimeout
        .. "s ("
        .. self.config.departureParkingTimeout
        .. "s at parking)"
end

---Remove a group none of whose units got airborne, and close its airfield.
---@param groupName string
---@param departure InterceptDeparture
---@param pastDeadline boolean
function AirIntercept:removeStuckGroup(groupName, departure, pastDeadline)
    self.state.departures[groupName] = nil
    local afState = self.state.airfieldState[departure.airfieldName]
    afState.closedUntil = timer.getTime() + self.config.airfieldClosedDuration
    log(
        departure.airfieldName
        .. ": "
        .. groupName
        .. " "
        .. self:stuckReason(pastDeadline)
        .. " and never took off, airfield closed for "
        .. self.config.airfieldClosedDuration
        .. "s"
    )

    -- Free the slots before removal; DCS may raise no event for a destroyed group
    for i = 1, departure.flightSize do
        self:handleUnitDeath(groupName .. "-" .. i)
    end
    local group = Group.getByName(groupName)
    if group and group:isExist() then
        group:destroy()
    end
end

---Remove one unit stuck on the ground after another unit of its group took
---off. The airfield stays open, because that unit got out.
---@param departure InterceptDeparture
---@param unitName string
---@param pastDeadline boolean
function AirIntercept:removeStuckUnit(departure, unitName, pastDeadline)
    departure.units[unitName] = nil
    log(departure.airfieldName .. ": " .. unitName .. " " .. self:stuckReason(pastDeadline) .. ", removed")
    -- Free the slot before removal; DCS may raise no event for a destroyed unit
    self:handleUnitDeath(unitName)
    local unit = Unit.getByName(unitName)
    if unit and unit:isExist() then
        unit:destroy()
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

---Scheduled function: request a wave from each launch airfield that is the
---nearest one to an airborne blue player in the intercept zone.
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

    -- Each intruder is assigned to the launch airfield nearest to it
    ---@type table<string, { unit: Unit, x: number, y: number }[]>
    local intrudersByAirfield = {}
    for _, pData in ipairs(playerData) do
        local airfield = self:isInZone(pData) and self:nearestAirfield(pData)
        if airfield then
            local intruders = intrudersByAirfield[airfield.name] or {}
            intruders[#intruders + 1] = pData
            intrudersByAirfield[airfield.name] = intruders
        end
    end

    -- Build spawn requests using cached player data (fast, no batching needed)
    local spawnRequests = {}
    for _, airfield in ipairs(self.state.airfields) do
        local intruders = intrudersByAirfield[airfield.name]
        if intruders then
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

---Start launching interceptors from the named airfields against airborne
---players in the zone.
---@param difficulty string
---@param airfieldNames string[] Airbases that launch interceptors
---@param zone InterceptZone
function AirIntercept:enable(difficulty, airfieldNames, zone)
    self.state.difficulty = difficulty
    self.state.zone = zone
    self.state.airfields = {}
    for _, name in ipairs(airfieldNames) do
        local airfield = self:resolveAirfield(name)
        if airfield then
            self.state.airfields[#self.state.airfields + 1] = airfield
            self.state.airfieldState[name] = {
                lastSpawnTime = 0,
                nextCooldownDuration = 0,
                totalSpawned = 0,
                spawnedGroups = {},
                closedUntil = 0,
            }
        end
    end
    self.state.enabled = true
    log(
        "Enabled with difficulty: "
        .. difficulty
        .. ", launch airfields: "
        .. table.concat(airfieldNames, ", ")
        .. ", zone circles: "
        .. #zone.circles
        .. ", exclusions: "
        .. #zone.exclusions
    )
end

---Add the event handler and schedule the intruder check loop. Runs once.
---Spawning starts after `AirIntercept:enable`.
function AirIntercept:init()
    local FIRST_CHECK_DELAY_SECONDS = 10

    if self.state.initialized then
        log("Already initialized!")
        return
    end

    log("Initializing Air Intercept System...")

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
