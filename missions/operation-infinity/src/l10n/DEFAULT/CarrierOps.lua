-- Carrier operations
--
-- Maintains CVN-74 John C. Stennis for continuous flight operations. The
-- carrier steams into the wind at the speed that gives 25 knots of wind over
-- the deck, and repositions downwind when it reaches the edge of its operating
-- area.
--
-- Escorts hold assigned stations relative to the carrier. An SH-60B plane
-- guard holds station off the starboard side. The S-3B recovery tanker flies
-- an anchored track beside each into-wind leg.
--
-- Carrier operations begin at mission start, independent of the F10 settings.

-- Guard against multiple script loads
if _G.CarrierOpsLoaded then
    Logging:create("CarrierOps").info("script already loaded")
    return
end
_G.CarrierOpsLoaded = true

---Keeps the CVN-74 carrier strike group steaming into the wind, holds the
---escorts on station, and flies a plane guard helicopter on the carrier's
---starboard side.
CarrierOps = {}

---An Anchored orbit track. `arcp` is the forward end of the hot leg.
---@class AnchoredTrack
---@field arcp Vec2
---@field center Vec2
---@field course number Radians
---@field legLength number Meters
---@field width number Meters
---@field clockWise boolean

local log = Logging:create("CarrierOps")


CarrierOps.config = {
    -- Operating area: a circle of open water SW of Anapa (~50 nm from Krymsk)
    opArea = {
        x = -70000,
        y = 225000,
        radius = 30000,
        -- Turn back this far inside the circle edge
        margin = 2000,
    },

    carrier = {
        groupName = "CVN-74 Stennis",
        unitName = "CVN-74 John C. Stennis",
        -- Target wind over deck for launch and recovery
        windOverDeck = 25 * Measure.knot,
        -- Speed limits while steaming into the wind
        minSpeed = 5 * Measure.knot,
        maxSpeed = 25 * Measure.knot,
        -- Speed while repositioning downwind (escorts must be able to keep up)
        repositionSpeed = 25 * Measure.knot,
        -- The angled deck points ~9 degrees to port of the bow. Steering this far
        -- right of the wind puts the wind straight down the landing area.
        angledDeckOffset = math.rad(9),
        -- Course to use when the wind is calm (no preferred direction)
        calmWindSpeed = 1.0,
        calmCourse = math.rad(270),
        -- Replan the into-wind leg if the wind shifts this much
        replanWindShift = math.rad(10),
        replanWindSpeedChange = 1.5,
        -- Leg is complete within this distance of its end point
        arrivalDistance = 1500,
        checkInterval = 30,
    },

    -- Carrier radio transmitter power (W). Frequency and modulation are read
    -- from the carrier unit in the mission file.
    radioPower = 10,

    -- Escort stations, fixed relative to the into-wind axis so ships run
    -- parallel tracks and never cross during the downwind repositioning leg.
    -- along: meters toward the upwind end of the track (negative = downwind)
    -- across: meters to the right of the into-wind course (negative = left)
    escorts = {
        {
            groupName = "CSG Cruiser",
            along = 3 * Measure.nauticalMile,
            across = 1 * Measure.nauticalMile,
            maxSpeed = 30 * Measure.knot,
        },
        {
            groupName = "CSG Destroyer 1",
            along = 1 * Measure.nauticalMile,
            across = -3 * Measure.nauticalMile,
            maxSpeed = 30 * Measure.knot,
        },
        { groupName = "CSG Destroyer 2", along = 0, across = 3 * Measure.nauticalMile, maxSpeed = 30 * Measure.knot },
        { groupName = "CSG Frigate", along = -4 * Measure.nauticalMile, across = 0, maxSpeed = 28 * Measure.knot },
    },
    escortCheckInterval = 60,
    -- Extra speed (m/s) per meter of along-track position error
    escortSpeedGain = 0.002,
    escortMinSpeedFactor = 0.5,

    -- Plane guard helicopter: starboard side, clear of the Case I pattern
    -- (break, downwind, and approach are all on the port side)
    planeGuard = {
        groupName = "Angel",
        type = "SH-60B",
        countryID = country.id.CJTF_BLUE,
        altitude = 300 * Measure.foot,
        -- Station relative to the carrier's bow (meters)
        ahead = 300,
        starboard = 900,
        -- Aim this far ahead of the station so the helo never slows to a stop
        leadDistance = 2000,
        -- Beyond this distance, fly straight to station at cruise speed
        joinDistance = 3000,
        cruiseSpeed = 120 * Measure.knot,
        minSpeed = 3 * Measure.knot,
        -- Extra speed (m/s) per meter of along-track position error
        speedGain = 0.05,
        updateInterval = 3,
        respawnDelay = 120,
        payload = {
            pylons = {},
            fuel = 1000,
            flare = 30,
            chaff = 30,
            gun = 100,
        },
    },

    -- S-3B recovery tanker: flies an Anchored track parallel to the carrier's
    -- into-wind leg, offset toward the shore so it stays clear of the Case I
    -- pattern and closer to aircraft arriving from Krymsk. The hot leg runs
    -- with the carrier and the turns go away from it.
    recoveryTanker = {
        groupName = "Arco 2",
        altitude = 8000 * Measure.foot,
        -- TAS for 250 KIAS at 8,000 ft
        speed = 145,
        -- Lateral distance from the carrier's leg to the hot leg
        offset = 5 * Measure.nauticalMile,
        -- Bank angle of the end turns. The track's width (hot leg to return
        -- leg, farther from the carrier) is the turn diameter at this bank
        -- and `speed`, about 6.4 nm, so receivers can stay connected through
        -- the turns.
        bank = math.rad(20),
        -- Legs shorter than this are extended around their midpoint
        minTrackLength = 15 * Measure.nauticalMile,
        -- Halve the offset up to this many times if any part of the track is over land
        offsetHalvings = 3,
        -- Keep the current track unless the new one moves this much
        retaskDistance = 3 * Measure.nauticalMile,
        retaskAngle = math.rad(10),
        -- The track goes on the side of the leg nearest this point (Anapa)
        shoreReference = { x = -13670, y = 239630 },
    },
}

CarrierOps.state = {
    ---"INTO_WIND" or "REPOSITION"
    ---@type string?
    phase = nil,
    ---End of the current leg
    ---@type Vec2?
    legEnd = nil,
    ---Radians, course of the current leg
    ---@type number?
    legCourse = nil,
    ---m/s, carrier speed on the current leg
    ---@type number?
    legSpeed = nil,
    ---Radians, into-wind course used for escort stations
    ---@type number?
    windAxis = nil,
    ---@type number?
    plannedWindFrom = nil,
    ---@type number?
    plannedWindSpeed = nil,
    ---@type number?
    planeGuardRespawnAt = nil,
    ---Recovery tanker's Anchored track, from computeRecoveryTrack
    ---@type AnchoredTrack?
    recoveryTrack = nil,
}

---@param angle number Radians
---@return number angle Radians in [0, 2π)
local function normalizeAngle(angle)
    angle = angle % Measure.tau
    if angle < 0 then
        angle = angle + Measure.tau
    end
    return angle
end

---@param a number Radians
---@param b number Radians
---@return number difference Radians in [0, π]
local function angleDifference(a, b)
    local diff = math.abs(normalizeAngle(a) - normalizeAngle(b))
    if diff > math.pi then
        diff = Measure.tau - diff
    end
    return diff
end

---Get the distance from `pos` along `course` until leaving the circle.
---@param pos Vec2
---@param course number Radians
---@param center Vec2
---@param radius number Meters
---@return number distance Meters; 0 if the course does not cross the circle
local function distanceToCircleEdge(pos, course, center, radius)
    local dir = Spatial:unitVector(course)
    local fx = pos.x - center.x
    local fy = pos.y - center.y
    local b = fx * dir.x + fy * dir.y
    local c = fx * fx + fy * fy - radius * radius
    local discriminant = b * b - c
    if discriminant < 0 then
        return 0
    end
    return math.max(0, -b + math.sqrt(discriminant))
end

---@param pos Vec2
---@return boolean
local function isDeepWater(pos)
    local ok, surfaceType = pcall(land.getSurfaceType, { x = pos.x, y = pos.y })
    return ok and surfaceType == land.SurfaceType.WATER
end

---@param unit Unit
---@return Vec2
local function getUnitPosition2D(unit)
    return Spatial:toVec2(unit:getPoint())
end

---@param unit Unit
---@return number heading Radians
local function getUnitHeading(unit)
    local orientation = unit:getPosition()
    return normalizeAngle(math.atan2(orientation.x.z, orientation.x.x))
end

---@param unit Unit
---@return number speed Horizontal speed, m/s
local function getUnitSpeed(unit)
    local v = unit:getVelocity()
    return math.sqrt(v.x * v.x + v.z * v.z)
end

---Get the wind at deck height. atmosphere.getWind returns the vector the air
---moves TOWARD, which avoids the mission file's ambiguous wind direction
---convention.
---@param pos Vec2
---@return number from Direction the wind blows FROM, radians
---@return number speed m/s
function CarrierOps:getWindAt(pos)
    -- Height at which wind over the deck is sampled (roughly flight deck height)
    local DECK_HEIGHT = 20

    local wind = atmosphere.getWind({ x = pos.x, y = DECK_HEIGHT, z = pos.y })
    local speed = math.sqrt(wind.x * wind.x + wind.z * wind.z)
    local from = normalizeAngle(math.atan2(-wind.z, -wind.x))
    return from, speed
end

---Get the carrier group from the mission file and its first-waypoint actions.
---@return table? groupData
---@return table<string, table>? actions Params keyed by action id
function CarrierOps:getCarrierMissionData()
    local groupData = MissionFile:getGroup(self.config.carrier.groupName)
    if not groupData then
        return nil, nil
    end
    return groupData, MissionFile:getWaypointActions(groupData)
end

---Format the carrier's systems from the mission file, for example
---"254.7 MHz AM, TACAN 74X STN, ICLS 4, Link 4 336.0".
---@return string text "unknown" if the carrier group is not in the mission file
function CarrierOps:getSystemsText()
    local HZ_PER_MHZ = 1000000

    local groupData, actions = self:getCarrierMissionData()
    if not groupData then
        return "unknown"
    end
    local unitData = groupData.units[1]
    local beacon, icls, link4 = actions.ActivateBeacon, actions.ActivateICLS, actions.ActivateLink4
    return string.format(
        "%.1f MHz %s, TACAN %d%s %s, ICLS %d, Link 4 %.1f",
        unitData.frequency / HZ_PER_MHZ,
        MissionFile:getModulationName(unitData.modulation),
        beacon.channel,
        beacon.modeChannel,
        beacon.callsign,
        icls.channel,
        link4.frequency / HZ_PER_MHZ
    )
end

---Re-issue the carrier systems on the Stennis's first waypoint, and set its
---radio. Route changes turn them off.
---@param carrierUnit Unit
function CarrierOps:activateCarrierSystems(carrierUnit)
    -- Carrier systems on the Stennis's first waypoint. generate_comms.py
    -- writes their settings from comms.json.
    local CARRIER_SYSTEM_ACTIONS = { "ActivateBeacon", "ActivateICLS", "ActivateLink4", "ActivateACLS" }

    local controller = carrierUnit:getGroup():getController()
    local groupData, actions = self:getCarrierMissionData()
    if not groupData then
        log.error("carrier group not in mission", { group = self.config.carrier.groupName })
        return
    end

    for _, actionID in ipairs(CARRIER_SYSTEM_ACTIONS) do
        local params = actions[actionID]
        if params then
            params.unitId = carrierUnit:getID()
            controller:setCommand({ id = actionID, params = params })
        else
            log.warning("carrier system missing", { action = actionID })
        end
    end
    local unitData = groupData.units[1]
    controller:setCommand({
        id = "SetFrequency",
        params = {
            frequency = unitData.frequency,
            modulation = unitData.modulation,
            power = self.config.radioPower,
        },
    })

    log.info("carrier systems activated", { systems = self:getSystemsText() .. ", ACLS on" })
end

---Build a Mission task that sails from fromPos to toPos.
---@param fromPos Vec2
---@param toPos Vec2
---@param speed number m/s
---@return table task
local function shipRoute(fromPos, toPos, speed)
    ---@param pos Vec2
    ---@return table waypoint
    local function point(pos)
        return {
            x = pos.x,
            y = pos.y,
            alt = 0,
            type = "Turning Point",
            action = "Turning Point",
            speed = speed,
            speed_locked = true,
            ETA_locked = false,
            task = { id = "ComboTask", params = { tasks = {} } },
        }
    end
    return {
        id = "Mission",
        params = {
            route = {
                points = { point(fromPos), point(toPos) },
            },
        },
    }
end

---@return Unit? carrier nil if the carrier is destroyed
function CarrierOps:getCarrierUnit()
    local unit = Unit.getByName(self.config.carrier.unitName)
    if unit and unit:isExist() then
        return unit
    end
    return nil
end

---Get the into-wind course and the speed that gives the configured wind over
---the deck. In calm wind the course is `config.carrier.calmCourse`.
---@param windFrom number Radians
---@param windSpeed number m/s
---@return number course Radians
---@return number speed m/s
function CarrierOps:computeIntoWindLeg(windFrom, windSpeed)
    local cfg = self.config.carrier
    local course
    if windSpeed < cfg.calmWindSpeed then
        course = self.state.windAxis or cfg.calmCourse
    else
        course = normalizeAngle(windFrom + cfg.angledDeckOffset)
    end

    -- Headwind component along the deck after the angled deck offset
    local headwind = windSpeed * math.cos(angleDifference(course, windFrom))
    local speed = cfg.windOverDeck - headwind
    speed = math.max(cfg.minSpeed, math.min(cfg.maxSpeed, speed))
    return course, speed
end

---Route the carrier into the wind to the edge of the operating area.
---@param carrierUnit Unit
function CarrierOps:startIntoWindLeg(carrierUnit)
    local cfg = self.config.carrier
    local area = self.config.opArea
    local pos = getUnitPosition2D(carrierUnit)
    local windFrom, windSpeed = self:getWindAt(pos)
    local course, speed = self:computeIntoWindLeg(windFrom, windSpeed)

    local legLength = distanceToCircleEdge(pos, course, area, area.radius - area.margin)
    if legLength < cfg.arrivalDistance * 2 then
        log.info("into-wind leg too short", {
            legLength = math.floor(legLength),
            minLegLength = cfg.arrivalDistance * 2,
        })
        self.state.windAxis = course
        self:startRepositionLeg(carrierUnit)
        return
    end

    local legEnd = Spatial:offsetPoint(pos, course, legLength, 0)
    if not isDeepWater(legEnd) then
        log.warning("leg end not deep water", { legEnd = Logging.position(legEnd) })
    end

    self.state.phase = "INTO_WIND"
    self.state.legEnd = legEnd
    self.state.legCourse = course
    self.state.legSpeed = speed
    self.state.windAxis = course
    self.state.plannedWindFrom = windFrom
    self.state.plannedWindSpeed = windSpeed

    carrierUnit:getGroup():getController():setTask(shipRoute(pos, legEnd, speed))
    self:activateCarrierSystems(carrierUnit)
    self:updateRecoveryTanker(pos, legEnd)

    log.info("into-wind leg started", {
        windFromDegrees = Measure.toHeadingDegrees(windFrom),
        windSpeedKnots = Measure.toKnots(windSpeed),
        courseDegrees = Measure.toHeadingDegrees(course),
        speedKnots = Measure.toKnots(speed),
        windOverDeckKnots = Measure.toKnots(speed + windSpeed * math.cos(angleDifference(course, windFrom))),
        legNauticalMiles = Measure.toNauticalMiles(legLength),
        legEnd = Logging.position(legEnd),
    })

    self:updateEscorts()
end

---Route the carrier back to the downwind side of the operating area.
---@param carrierUnit Unit
function CarrierOps:startRepositionLeg(carrierUnit)
    local cfg = self.config.carrier
    local area = self.config.opArea
    local pos = getUnitPosition2D(carrierUnit)
    local axis = self.state.windAxis or cfg.calmCourse

    -- Run back to the downwind side of the area, ready for the next into-wind leg
    local target = Spatial:offsetPoint(area, axis, -(area.radius - area.margin), 0)
    local dx = target.x - pos.x
    local dy = target.y - pos.y
    local course = normalizeAngle(math.atan2(dy, dx))

    self.state.phase = "REPOSITION"
    self.state.legEnd = target
    self.state.legCourse = course
    self.state.legSpeed = cfg.repositionSpeed

    carrierUnit:getGroup():getController():setTask(shipRoute(pos, target, cfg.repositionSpeed))
    self:activateCarrierSystems(carrierUnit)
    -- Put the tanker beside the next into-wind leg, which starts at the target
    self:updateRecoveryTanker(target, Spatial:offsetPoint(area, axis, area.radius - area.margin, 0))

    log.info("reposition leg started", {
        courseDegrees = Measure.toHeadingDegrees(course),
        speedKnots = Measure.toKnots(cfg.repositionSpeed),
        legNauticalMiles = Measure.toNauticalMiles(math.sqrt(dx * dx + dy * dy)),
        legEnd = Logging.position(target),
    })

    self:updateEscorts()
end

---Check whether the carrier has reached or passed the end of its current leg.
---@param pos Vec2 Carrier position
---@return boolean
function CarrierOps:isLegComplete(pos)
    local legEnd = self.state.legEnd
    local dx = legEnd.x - pos.x
    local dy = legEnd.y - pos.y
    if math.sqrt(dx * dx + dy * dy) < self.config.carrier.arrivalDistance then
        return true
    end
    local dir = Spatial:unitVector(self.state.legCourse)
    return (dx * dir.x + dy * dir.y) < 0
end

---Start the next leg when the current one is complete, and replan the
---into-wind leg when the wind changes.
---@return boolean keepRunning false once the carrier is destroyed
function CarrierOps:checkCarrier()
    local carrierUnit = self:getCarrierUnit()
    if not carrierUnit then
        log.warning("carrier lost", { unit = self.config.carrier.unitName })
        return false
    end

    local pos = getUnitPosition2D(carrierUnit)

    if not self.state.phase then
        self:startIntoWindLeg(carrierUnit)
        return true
    end

    if self:isLegComplete(pos) then
        if self.state.phase == "INTO_WIND" then
            self:startRepositionLeg(carrierUnit)
        else
            self:startIntoWindLeg(carrierUnit)
        end
        return true
    end

    -- Replan the into-wind leg if the wind has changed significantly
    if self.state.phase == "INTO_WIND" then
        local cfg = self.config.carrier
        local windFrom, windSpeed = self:getWindAt(pos)
        local shifted = windSpeed >= cfg.calmWindSpeed
            and angleDifference(windFrom, self.state.plannedWindFrom) > cfg.replanWindShift
        local changed = math.abs(windSpeed - self.state.plannedWindSpeed) > cfg.replanWindSpeedChange
        if shifted or changed then
            log.info("wind changed", {
                plannedWindFromDegrees = Measure.toHeadingDegrees(self.state.plannedWindFrom),
                plannedWindSpeedKnots = Measure.toKnots(self.state.plannedWindSpeed),
                windFromDegrees = Measure.toHeadingDegrees(windFrom),
                windSpeedKnots = Measure.toKnots(windSpeed),
            })
            self:startIntoWindLeg(carrierUnit)
        end
    end

    return true
end

---Steer each escort toward its station relative to the carrier, adjusting
---speed to close the distance along the leg.
function CarrierOps:updateEscorts()
    local carrierUnit = self:getCarrierUnit()
    if not carrierUnit or not self.state.phase then
        return
    end

    local axis = self.state.windAxis
    local legCourse = self.state.legCourse
    local legEnd = self.state.legEnd
    local legIsPlanned = axis and legCourse and legEnd
    if not legIsPlanned then
        log.warning("escort update without leg", { phase = tostring(self.state.phase) })
        return
    end
    ---@cast axis -nil
    ---@cast legCourse -nil
    ---@cast legEnd -nil

    local carrierPos = getUnitPosition2D(carrierUnit)
    local legDir = Spatial:unitVector(legCourse)

    for _, escort in ipairs(self.config.escorts) do
        local group = Group.getByName(escort.groupName)
        local unit = group and group:getUnit(1)
        if unit and unit:isExist() then
            local escortPos = getUnitPosition2D(unit)
            local station = Spatial:offsetPoint(carrierPos, axis, escort.along, escort.across)
            local stationEnd = Spatial:offsetPoint(legEnd, axis, escort.along, escort.across)

            -- Speed up or slow down to close the along-track gap to station
            local alongError = (station.x - escortPos.x) * legDir.x + (station.y - escortPos.y) * legDir.y
            local speed = self.state.legSpeed + alongError * self.config.escortSpeedGain
            speed = math.max(self.state.legSpeed * self.config.escortMinSpeedFactor, math.min(escort.maxSpeed, speed))

            group:getController():setTask(shipRoute(escortPos, stationEnd, speed))
        end
    end
end

---Spawn the plane guard helicopter on the carrier's starboard side, with
---unlimited fuel and weapons hold.
---@param carrierUnit Unit
function CarrierOps:spawnPlaneGuard(carrierUnit)
    local cfg = self.config.planeGuard
    local carrierPos = getUnitPosition2D(carrierUnit)
    local heading = getUnitHeading(carrierUnit)
    local station = Spatial:offsetPoint(carrierPos, heading, cfg.ahead, cfg.starboard)

    local groupData = {
        name = cfg.groupName,
        task = "Transport",
        units = {
            [1] = {
                name = cfg.groupName .. "-1",
                type = cfg.type,
                skill = "Excellent",
                x = station.x,
                y = station.y,
                alt = cfg.altitude,
                alt_type = "RADIO",
                speed = getUnitSpeed(carrierUnit),
                heading = heading,
                payload = cfg.payload,
            },
        },
        route = {
            points = {
                [1] = {
                    x = station.x,
                    y = station.y,
                    alt = cfg.altitude,
                    alt_type = "RADIO",
                    type = "Turning Point",
                    action = "Turning Point",
                    speed = cfg.cruiseSpeed,
                    task = { id = "ComboTask", params = { tasks = {} } },
                },
            },
        },
    }

    log.info("plane guard spawning", { group = cfg.groupName, unitType = cfg.type })
    local ok, result = pcall(coalition.addGroup, cfg.countryID, Group.Category.HELICOPTER, groupData)
    if not ok or not result then
        log.error("plane guard spawn failed", { group = cfg.groupName, reason = tostring(result) })
        return
    end

    local controller = result:getController()
    controller:setCommand({ id = "SetUnlimitedFuel", params = { value = true } })
    controller:setOption(AI.Option.Air.id.ROE, AI.Option.Air.val.ROE.WEAPON_HOLD)
    log.info("plane guard spawned", { group = cfg.groupName, unitType = cfg.type })
end

---Keep the plane guard on station beside the carrier, and respawn it after a
---delay if it is lost.
function CarrierOps:updatePlaneGuard()
    local cfg = self.config.planeGuard
    local carrierUnit = self:getCarrierUnit()
    if not carrierUnit then
        return
    end

    local group = Group.getByName(cfg.groupName)
    local unit = group and group:getUnit(1)
    if not unit or not unit:isExist() then
        local now = timer.getTime()
        if not self.state.planeGuardRespawnAt then
            self.state.planeGuardRespawnAt = now + cfg.respawnDelay
            log.info("plane guard lost", { group = cfg.groupName, respawnDelay = cfg.respawnDelay })
        elseif now >= self.state.planeGuardRespawnAt then
            self.state.planeGuardRespawnAt = nil
            if group then
                group:destroy()
            end
            self:spawnPlaneGuard(carrierUnit)
        end
        return
    end

    local carrierPos = getUnitPosition2D(carrierUnit)
    local heading = getUnitHeading(carrierUnit)
    local carrierSpeed = getUnitSpeed(carrierUnit)
    local station = Spatial:offsetPoint(carrierPos, heading, cfg.ahead, cfg.starboard)
    local heloPos = getUnitPosition2D(unit)

    local dx = station.x - heloPos.x
    local dy = station.y - heloPos.y
    local distance = math.sqrt(dx * dx + dy * dy)

    local aimPoint
    local speed
    if distance > cfg.joinDistance then
        aimPoint = station
        speed = cfg.cruiseSpeed
    else
        -- Fly toward a point ahead of station, matching the carrier's speed and
        -- adding a correction for any along-track gap
        aimPoint = Spatial:offsetPoint(station, heading, cfg.leadDistance, 0)
        local alongError = dx * math.cos(heading) + dy * math.sin(heading)
        speed = carrierSpeed + alongError * cfg.speedGain
        speed = math.max(cfg.minSpeed, math.min(cfg.cruiseSpeed, speed))
    end

    ---@param pos Vec2
    ---@return table waypoint
    local function point(pos)
        return {
            x = pos.x,
            y = pos.y,
            alt = cfg.altitude,
            alt_type = "RADIO",
            type = "Turning Point",
            action = "Turning Point",
            speed = speed,
            speed_locked = true,
            task = { id = "ComboTask", params = { tasks = {} } },
        }
    end

    group:getController():setTask({
        id = "Mission",
        params = { route = { points = { point(heloPos), point(aimPoint) } } },
    })
end

---Build an Anchored track whose hot leg runs along `course` beside the leg
---midpoint `mid`. The ARCP is the forward end of the hot leg.
---@param mid Vec2
---@param course number Radians
---@param halfLength number Meters
---@param hotOffset number Meters to the right of `mid` (negative is left)
---@param returnOffset number Meters to the right of `mid` (negative is left)
---@return AnchoredTrack
local function anchoredTrack(mid, course, halfLength, hotOffset, returnOffset)
    return {
        arcp = Spatial:offsetPoint(mid, course, halfLength, hotOffset),
        center = Spatial:offsetPoint(mid, course, 0, hotOffset),
        course = course,
        legLength = 2 * halfLength,
        width = math.abs(returnOffset - hotOffset),
        -- Right turns put the return leg on the right of the hot leg
        clockWise = returnOffset > hotOffset,
    }
end

---Check that both legs' ends and both turns' outer edges are over water.
---Parameters are as for `anchoredTrack`.
---@param mid Vec2
---@param course number Radians
---@param halfLength number Meters
---@param hotOffset number Meters
---@param returnOffset number Meters
---@return boolean
local function isTrackOverWater(mid, course, halfLength, hotOffset, returnOffset)
    local turnOffset = (hotOffset + returnOffset) / 2
    local turnReach = halfLength + math.abs(returnOffset - hotOffset) / 2
    local checks = {
        Spatial:offsetPoint(mid, course, -halfLength, hotOffset),
        Spatial:offsetPoint(mid, course, halfLength, hotOffset),
        Spatial:offsetPoint(mid, course, -halfLength, returnOffset),
        Spatial:offsetPoint(mid, course, halfLength, returnOffset),
        Spatial:offsetPoint(mid, course, -turnReach, turnOffset),
        Spatial:offsetPoint(mid, course, turnReach, turnOffset),
    }
    for _, point in ipairs(checks) do
        if not isDeepWater(point) then
            return false
        end
    end
    return true
end

---Get the width of the recovery tanker's track: its turn diameter at its
---orbit speed and bank.
---@return number width Meters
function CarrierOps:getRecoveryTrackWidth()
    local cfg = self.config.recoveryTanker
    return Spatial:turnDiameter(cfg.speed, cfg.bank)
end

---Compute an Anchored track beside the leg from legStart to legEnd: the hot
---leg runs with the carrier on the shore side, and the tanker turns away from
---the carrier so the return leg is farther toward shore. The whole oval is
---over water.
---@param legStart Vec2
---@param legEnd Vec2
---@return AnchoredTrack
function CarrierOps:computeRecoveryTrack(legStart, legEnd)
    local cfg = self.config.recoveryTanker
    local width = self:getRecoveryTrackWidth()
    local course = normalizeAngle(math.atan2(legEnd.y - legStart.y, legEnd.x - legStart.x))
    local mid = { x = (legStart.x + legEnd.x) / 2, y = (legStart.y + legEnd.y) / 2 }
    local halfLength = math.max(Spatial:getDistance2D(legStart, legEnd), cfg.minTrackLength) / 2

    local right = Spatial:offsetPoint(mid, course, 0, 1)
    local left = Spatial:offsetPoint(mid, course, 0, -1)
    local rightIsShoreward = Spatial:getDistance2D(right, cfg.shoreReference)
        < Spatial:getDistance2D(left, cfg.shoreReference)
    local side = rightIsShoreward and 1 or -1

    local offset = cfg.offset
    for _ = 0, cfg.offsetHalvings do
        local hotOffset = side * offset
        local returnOffset = side * (offset + width)
        if isTrackOverWater(mid, course, halfLength, hotOffset, returnOffset) then
            return anchoredTrack(mid, course, halfLength, hotOffset, returnOffset)
        end
        offset = offset / 2
    end
    log.warning("tanker track over land", { fallback = "alongLegTurningSeaward" })
    return anchoredTrack(mid, course, halfLength, 0, -side * width)
end

---Send the recovery tanker to an Anchored track beside the into-wind leg that
---runs from legStart to legEnd. Keeps the current track if the new one is close.
---@param legStart Vec2
---@param legEnd Vec2
function CarrierOps:updateRecoveryTanker(legStart, legEnd)
    local cfg = self.config.recoveryTanker
    local group = Group.getByName(cfg.groupName)
    local unit = group and group:getUnit(1)
    if not unit or not unit:isExist() then
        return
    end

    local track = self:computeRecoveryTrack(legStart, legEnd)
    local current = self.state.recoveryTrack
    if
        current
        and Spatial:getDistance2D(track.center, current.center) < cfg.retaskDistance
        and angleDifference(track.course, current.course) < cfg.retaskAngle
    then
        return
    end
    self.state.recoveryTrack = track

    local pos = getUnitPosition2D(unit)
    local controller = group:getController()
    controller:setTask({
        id = "Mission",
        params = {
            route = {
                points = {
                    {
                        x = pos.x,
                        y = pos.y,
                        alt = cfg.altitude,
                        alt_type = "BARO",
                        type = "Turning Point",
                        action = "Turning Point",
                        speed = cfg.speed,
                        speed_locked = true,
                        task = {
                            id = "ComboTask",
                            params = { tasks = { { id = "Tanker", params = {} } } },
                        },
                    },
                    -- DCS anchors an Anchored orbit at the waypoint where the task
                    -- is assigned and ignores the Orbit's `point`, so this
                    -- waypoint must be at the ARCP
                    {
                        x = track.arcp.x,
                        y = track.arcp.y,
                        alt = cfg.altitude,
                        alt_type = "BARO",
                        type = "Turning Point",
                        action = "Turning Point",
                        speed = cfg.speed,
                        speed_locked = true,
                        task = {
                            id = "ComboTask",
                            params = {
                                tasks = {
                                    { id = "Tanker", params = {} },
                                    {
                                        id = "Orbit",
                                        params = {
                                            pattern = "Anchored",
                                            point = track.arcp,
                                            hotLegDir = track.course,
                                            legLength = track.legLength,
                                            width = track.width,
                                            clockWise = track.clockWise,
                                            altitude = cfg.altitude,
                                            speed = cfg.speed,
                                        },
                                    },
                                },
                            },
                        },
                    },
                },
            },
        },
    })

    -- A new route can drop the beacon, as it does on ships, so re-issue the
    -- one on the tanker's first waypoint in the mission file
    local groupData = MissionFile:getGroup(cfg.groupName)
    local beacon = groupData and MissionFile:getWaypointActions(groupData).ActivateBeacon
    if beacon then
        controller:setCommand({ id = "ActivateBeacon", params = beacon })
    else
        log.warning("tanker beacon missing", { group = cfg.groupName })
    end

    log.info("tanker track set", {
        group = cfg.groupName,
        hotLegDegrees = Measure.toHeadingDegrees(track.course),
        legNauticalMiles = Measure.toNauticalMiles(track.legLength),
        widthNauticalMiles = Measure.toNauticalMiles(track.width),
        turns = track.clockWise and "right" or "left",
        arcp = Logging.position(track.arcp),
    })
end

---Log a warning for each sampled point on the operating area edge that is not
---deep water.
function CarrierOps:validateOpArea()
    local OP_AREA_EDGE_SAMPLES = 16

    local area = self.config.opArea
    local samples = OP_AREA_EDGE_SAMPLES
    local dryPoints = 0
    for i = 0, samples - 1 do
        local angle = i * Measure.tau / samples
        local pos = Spatial:offsetPoint(area, angle, area.radius, 0)
        if not isDeepWater(pos) then
            dryPoints = dryPoints + 1
            log.warning("operating area edge not deep water", { bearingDegrees = Measure.toHeadingDegrees(angle) })
        end
    end
    log.info("operating area validated", { samples = samples, dryPoints = dryPoints })
end

---Start the first leg, spawn the plane guard, and schedule the carrier,
---escort, and plane guard loops.
function CarrierOps:init()
    local carrierUnit = self:getCarrierUnit()
    if not carrierUnit then
        log.error("carrier not found", { unit = self.config.carrier.unitName })
        return
    end

    self:validateOpArea()
    self:checkCarrier()
    self:spawnPlaneGuard(carrierUnit)

    timer.scheduleFunction(function(_, time)
        local ok, keepRunning = pcall(CarrierOps.checkCarrier, CarrierOps)
        if not ok then
            log.error("loop failed", { loop = "checkCarrier", reason = tostring(keepRunning) })
            return time + CarrierOps.config.carrier.checkInterval
        end
        if keepRunning then
            return time + CarrierOps.config.carrier.checkInterval
        end
        return nil
    end, nil, timer.getTime() + self.config.carrier.checkInterval)

    timer.scheduleFunction(function(_, time)
        local ok, err = pcall(CarrierOps.updateEscorts, CarrierOps)
        if not ok then
            log.error("loop failed", { loop = "updateEscorts", reason = tostring(err) })
        end
        return time + CarrierOps.config.escortCheckInterval
    end, nil, timer.getTime() + self.config.escortCheckInterval)

    timer.scheduleFunction(function(_, time)
        local ok, err = pcall(CarrierOps.updatePlaneGuard, CarrierOps)
        if not ok then
            log.error("loop failed", { loop = "updatePlaneGuard", reason = tostring(err) })
        end
        return time + CarrierOps.config.planeGuard.updateInterval
    end, nil, timer.getTime() + self.config.planeGuard.updateInterval)

    log.info("carrier ops started")
end

CarrierOps:init()

log.info("script loaded")
