-- Guard against multiple script loads
if _G.CarrierOpsLoaded then
    env.info("[CarrierOps] Script already loaded, skipping")
    return
end
_G.CarrierOpsLoaded = true

---Keeps the CVN-74 carrier strike group steaming into the wind, holds the
---escorts on station, and flies a plane guard helicopter on the carrier's
---starboard side.
---
---DCS map: x = north, y (Vec3 z) = east. Headings are clockwise from north.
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

local KNOTS_TO_MPS = 0.514444
local METERS_PER_NM = 1852
local FEET_TO_METERS = 0.3048
local TWO_PI = 2 * math.pi
local GRAVITY = 9.81 -- m/s^2

-- Height at which wind over the deck is sampled (roughly flight deck height)
local DECK_HEIGHT = 20

local HZ_PER_MHZ = 1000000

-- Carrier systems on the Stennis's first waypoint, re-applied after every
-- route change. generate_comms.py writes their settings from comms.json.
local CARRIER_SYSTEM_ACTIONS = { "ActivateBeacon", "ActivateICLS", "ActivateLink4", "ActivateACLS" }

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
        windOverDeck = 25 * KNOTS_TO_MPS,
        -- Speed limits while steaming into the wind
        minSpeed = 5 * KNOTS_TO_MPS,
        maxSpeed = 25 * KNOTS_TO_MPS,
        -- Speed while repositioning downwind (escorts must be able to keep up)
        repositionSpeed = 25 * KNOTS_TO_MPS,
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
            along = 3 * METERS_PER_NM,
            across = 1 * METERS_PER_NM,
            maxSpeed = 30 * KNOTS_TO_MPS,
        },
        {
            groupName = "CSG Destroyer 1",
            along = 1 * METERS_PER_NM,
            across = -3 * METERS_PER_NM,
            maxSpeed = 30 * KNOTS_TO_MPS,
        },
        { groupName = "CSG Destroyer 2", along = 0, across = 3 * METERS_PER_NM, maxSpeed = 30 * KNOTS_TO_MPS },
        { groupName = "CSG Frigate", along = -4 * METERS_PER_NM, across = 0, maxSpeed = 28 * KNOTS_TO_MPS },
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
        countryId = country.id.CJTF_BLUE,
        altitude = 300 * FEET_TO_METERS,
        -- Station relative to the carrier's bow (meters)
        ahead = 300,
        starboard = 900,
        -- Aim this far ahead of the station so the helo never slows to a stop
        leadDistance = 2000,
        -- Beyond this distance, fly straight to station at cruise speed
        joinDistance = 3000,
        cruiseSpeed = 120 * KNOTS_TO_MPS,
        minSpeed = 3 * KNOTS_TO_MPS,
        -- Extra speed (m/s) per meter of along-track position error
        speedGain = 0.05,
        updateInterval = 3,
        respawnDelay = 120,
    },

    -- S-3B recovery tanker: flies an Anchored track parallel to the carrier's
    -- into-wind leg, offset toward the shore so it stays clear of the Case I
    -- pattern and closer to aircraft arriving from Krymsk. The hot leg runs
    -- with the carrier and the turns go away from it.
    recoveryTanker = {
        groupName = "Arco 2",
        altitude = 8000 * FEET_TO_METERS,
        -- TAS for 250 KIAS at 8,000 ft
        speed = 145,
        -- Lateral distance from the carrier's leg to the hot leg
        offset = 5 * METERS_PER_NM,
        -- Bank angle of the end turns. The track's width (hot leg to return
        -- leg, farther from the carrier) is the turn diameter at this bank
        -- and `speed`, about 6.4 nm, so receivers can stay connected through
        -- the turns.
        bank = math.rad(20),
        -- Legs shorter than this are extended around their midpoint
        minTrackLength = 15 * METERS_PER_NM,
        -- Halve the offset up to this many times if any part of the track is over land
        offsetHalvings = 3,
        -- Keep the current track unless the new one moves this much
        retaskDistance = 3 * METERS_PER_NM,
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
    angle = angle % TWO_PI
    if angle < 0 then
        angle = angle + TWO_PI
    end
    return angle
end

---@param a number Radians
---@param b number Radians
---@return number difference Radians in [0, π]
local function angleDifference(a, b)
    local diff = math.abs(normalizeAngle(a) - normalizeAngle(b))
    if diff > math.pi then
        diff = TWO_PI - diff
    end
    return diff
end

---@param course number Radians
---@return Vec2
local function unitVector(course)
    return { x = math.cos(course), y = math.sin(course) }
end

---Offset a point by `forward` meters along `course` and `right` meters to its right.
---@param origin Vec2
---@param course number Radians
---@param forward number Meters
---@param right number Meters
---@return Vec2
local function offsetPoint(origin, course, forward, right)
    return {
        x = origin.x + forward * math.cos(course) - right * math.sin(course),
        y = origin.y + forward * math.sin(course) + right * math.cos(course),
    }
end

---@param angle number Radians
---@return integer degrees Rounded, in [0, 360]
local function toDegrees(angle)
    return math.floor(math.deg(normalizeAngle(angle)) + 0.5)
end

---@param speed number m/s
---@return integer knots Rounded
local function toKnots(speed)
    return math.floor(speed / KNOTS_TO_MPS + 0.5)
end

---Get the distance from `pos` along `course` until leaving the circle.
---@param pos Vec2
---@param course number Radians
---@param center Vec2
---@param radius number Meters
---@return number distance Meters; 0 if the course does not cross the circle
local function distanceToCircleEdge(pos, course, center, radius)
    local dir = unitVector(course)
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
    local p = unit:getPoint()
    return { x = p.x, y = p.z }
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
    local wind = atmosphere.getWind({ x = pos.x, y = DECK_HEIGHT, z = pos.y })
    local speed = math.sqrt(wind.x * wind.x + wind.z * wind.z)
    local from = normalizeAngle(math.atan2(-wind.z, -wind.x))
    return from, speed
end

---Get the carrier group from the mission file and its first-waypoint actions.
---@return table? groupData
---@return table<string, table>? actions Params keyed by action id
function CarrierOps:getCarrierMissionData()
    local groupData = Units:getMissionGroup(self.config.carrier.groupName)
    if not groupData then
        return nil, nil
    end
    return groupData, Units:getWaypointActions(groupData)
end

---Format the carrier's systems from the mission file, for example
---"254.7 MHz AM, TACAN 74X STN, ICLS 4, Link 4 336.0".
---@return string text "unknown" if the carrier group is not in the mission file
function CarrierOps:getSystemsText()
    local groupData, actions = self:getCarrierMissionData()
    if not groupData then
        return "unknown"
    end
    local unitData = groupData.units[1]
    local beacon, icls, link4 = actions.ActivateBeacon, actions.ActivateICLS, actions.ActivateLink4
    return string.format(
        "%.1f MHz %s, TACAN %d%s %s, ICLS %d, Link 4 %.1f",
        unitData.frequency / HZ_PER_MHZ,
        Units:getModulationName(unitData.modulation),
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
    local controller = carrierUnit:getGroup():getController()
    local groupData, actions = self:getCarrierMissionData()
    if not groupData then
        log("ERROR: Carrier group '" .. self.config.carrier.groupName .. "' not in the mission file")
        return
    end

    for _, actionId in ipairs(CARRIER_SYSTEM_ACTIONS) do
        local params = actions[actionId]
        if params then
            params.unitId = carrierUnit:getID()
            controller:setCommand({ id = actionId, params = params })
        else
            log("WARNING: " .. actionId .. " missing from the carrier's first waypoint")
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

    log("Carrier systems active: " .. self:getSystemsText() .. ", ACLS on")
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
        log("Into-wind leg too short (" .. math.floor(legLength) .. " m), repositioning first")
        self.state.windAxis = course
        self:startRepositionLeg(carrierUnit)
        return
    end

    local legEnd = offsetPoint(pos, course, legLength, 0)
    if not isDeepWater(legEnd) then
        log(
            "WARNING: Into-wind leg end is not deep water at ("
                .. math.floor(legEnd.x)
                .. ", "
                .. math.floor(legEnd.y)
                .. ")"
        )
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

    log(
        string.format(
            "INTO_WIND: wind from %03d at %d kt, course %03d at %d kt (WOD ~%d kt), leg %.1f nm",
            toDegrees(windFrom),
            toKnots(windSpeed),
            toDegrees(course),
            toKnots(speed),
            toKnots(speed + windSpeed * math.cos(angleDifference(course, windFrom))),
            legLength / METERS_PER_NM
        )
    )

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
    local target = offsetPoint(area, axis, -(area.radius - area.margin), 0)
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
    self:updateRecoveryTanker(target, offsetPoint(area, axis, area.radius - area.margin, 0))

    log(
        string.format(
            "REPOSITION: course %03d at %d kt, %.1f nm to downwind start point",
            toDegrees(course),
            toKnots(cfg.repositionSpeed),
            math.sqrt(dx * dx + dy * dy) / METERS_PER_NM
        )
    )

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
    local dir = unitVector(self.state.legCourse)
    return (dx * dir.x + dy * dir.y) < 0
end

---Start the next leg when the current one is complete, and replan the
---into-wind leg when the wind changes.
---@return boolean keepRunning false once the carrier is destroyed
function CarrierOps:checkCarrier()
    local carrierUnit = self:getCarrierUnit()
    if not carrierUnit then
        log("Carrier not found or destroyed; stopping carrier control")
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
            log("Wind changed, replanning into-wind leg")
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
        log("WARNING: updateEscorts: carrier leg not planned for phase " .. tostring(self.state.phase))
        return
    end
    ---@cast axis -nil
    ---@cast legCourse -nil
    ---@cast legEnd -nil

    local carrierPos = getUnitPosition2D(carrierUnit)
    local legDir = unitVector(legCourse)

    for _, escort in ipairs(self.config.escorts) do
        local group = Group.getByName(escort.groupName)
        local unit = group and group:getUnit(1)
        if unit and unit:isExist() then
            local escortPos = getUnitPosition2D(unit)
            local station = offsetPoint(carrierPos, axis, escort.along, escort.across)
            local stationEnd = offsetPoint(legEnd, axis, escort.along, escort.across)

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
    local station = offsetPoint(carrierPos, heading, cfg.ahead, cfg.starboard)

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
                payload = {
                    pylons = {},
                    fuel = 1000,
                    flare = 30,
                    chaff = 30,
                    gun = 100,
                },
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

    local ok, result = pcall(coalition.addGroup, cfg.countryId, Group.Category.HELICOPTER, groupData)
    if not ok or not result then
        log("ERROR: Failed to spawn plane guard: " .. tostring(result))
        return
    end

    local controller = result:getController()
    controller:setCommand({ id = "SetUnlimitedFuel", params = { value = true } })
    controller:setOption(AI.Option.Air.id.ROE, AI.Option.Air.val.ROE.WEAPON_HOLD)
    log("Plane guard " .. cfg.type .. " spawned on carrier's starboard side with unlimited fuel")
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
            log("Plane guard lost, respawning in " .. cfg.respawnDelay .. " s")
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
    local station = offsetPoint(carrierPos, heading, cfg.ahead, cfg.starboard)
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
        aimPoint = offsetPoint(station, heading, cfg.leadDistance, 0)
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

---@param a Vec2
---@param b Vec2
---@return number distance
local function distance2D(a, b)
    local dx = b.x - a.x
    local dy = b.y - a.y
    return math.sqrt(dx * dx + dy * dy)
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
        arcp = offsetPoint(mid, course, halfLength, hotOffset),
        center = offsetPoint(mid, course, 0, hotOffset),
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
        offsetPoint(mid, course, -halfLength, hotOffset),
        offsetPoint(mid, course, halfLength, hotOffset),
        offsetPoint(mid, course, -halfLength, returnOffset),
        offsetPoint(mid, course, halfLength, returnOffset),
        offsetPoint(mid, course, -turnReach, turnOffset),
        offsetPoint(mid, course, turnReach, turnOffset),
    }
    for _, point in ipairs(checks) do
        if not isDeepWater(point) then
            return false
        end
    end
    return true
end

---Get the diameter of a level turn.
---@param trueAirspeed number m/s
---@param bank number Radians
---@return number diameter Meters
local function turnDiameter(trueAirspeed, bank)
    return 2 * trueAirspeed * trueAirspeed / (GRAVITY * math.tan(bank))
end

---Get the width of the recovery tanker's track: its turn diameter at its
---orbit speed and bank.
---@return number width Meters
function CarrierOps:getRecoveryTrackWidth()
    local cfg = self.config.recoveryTanker
    return turnDiameter(cfg.speed, cfg.bank)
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
    local halfLength = math.max(distance2D(legStart, legEnd), cfg.minTrackLength) / 2

    local right = offsetPoint(mid, course, 0, 1)
    local left = offsetPoint(mid, course, 0, -1)
    local side = distance2D(right, cfg.shoreReference) < distance2D(left, cfg.shoreReference) and 1 or -1

    local offset = cfg.offset
    for _ = 0, cfg.offsetHalvings do
        local hotOffset = side * offset
        local returnOffset = side * (offset + width)
        if isTrackOverWater(mid, course, halfLength, hotOffset, returnOffset) then
            return anchoredTrack(mid, course, halfLength, hotOffset, returnOffset)
        end
        offset = offset / 2
    end
    log("WARNING: Recovery tanker track is over land on the shore side; flying it along the leg, turning seaward")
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
        and distance2D(track.center, current.center) < cfg.retaskDistance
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
    local groupData = Units:getMissionGroup(cfg.groupName)
    local beacon = groupData and Units:getWaypointActions(groupData).ActivateBeacon
    if beacon then
        controller:setCommand({ id = "ActivateBeacon", params = beacon })
    else
        log("WARNING: no ActivateBeacon on " .. cfg.groupName .. "'s first waypoint in the mission file")
    end

    log(
        string.format(
            "Recovery tanker track: hot leg %03d, %.1f nm legs, %.1f nm wide, %s turns, ARCP (%d, %d)",
            toDegrees(track.course),
            track.legLength / METERS_PER_NM,
            track.width / METERS_PER_NM,
            track.clockWise and "right" or "left",
            math.floor(track.arcp.x),
            math.floor(track.arcp.y)
        )
    )
end

---Log a warning for each sampled point on the operating area edge that is not
---deep water.
function CarrierOps:validateOpArea()
    local area = self.config.opArea
    local samples = 16
    local dryPoints = 0
    for i = 0, samples - 1 do
        local angle = i * TWO_PI / samples
        local pos = offsetPoint(area, angle, area.radius, 0)
        if not isDeepWater(pos) then
            dryPoints = dryPoints + 1
            log(string.format("WARNING: Operating area edge at bearing %03d is not deep water", toDegrees(angle)))
        end
    end
    if dryPoints == 0 then
        log("Operating area validated: all " .. samples .. " edge samples are deep water")
    end
end

---Start the first leg, spawn the plane guard, and schedule the carrier,
---escort, and plane guard loops.
function CarrierOps:init()
    local carrierUnit = self:getCarrierUnit()
    if not carrierUnit then
        log("ERROR: Carrier unit '" .. self.config.carrier.unitName .. "' not found; carrier ops disabled")
        return
    end

    self:validateOpArea()
    self:checkCarrier()
    self:spawnPlaneGuard(carrierUnit)

    timer.scheduleFunction(function(_, time)
        local ok, keepRunning = pcall(CarrierOps.checkCarrier, CarrierOps)
        if not ok then
            log("ERROR in checkCarrier: " .. tostring(keepRunning))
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
            log("ERROR in updateEscorts: " .. tostring(err))
        end
        return time + CarrierOps.config.escortCheckInterval
    end, nil, timer.getTime() + self.config.escortCheckInterval)

    timer.scheduleFunction(function(_, time)
        local ok, err = pcall(CarrierOps.updatePlaneGuard, CarrierOps)
        if not ok then
            log("ERROR in updatePlaneGuard: " .. tostring(err))
        end
        return time + CarrierOps.config.planeGuard.updateInterval
    end, nil, timer.getTime() + self.config.planeGuard.updateInterval)

    log("Carrier operations started")
end

CarrierOps:init()

env.info("[CarrierOps] Loaded successfully")
