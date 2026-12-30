-- Carrier steering and systems. CarrierOps starts at script load, using the
-- Stennis group from the mission file.
local h = require("harness")

local KNOTS = 0.514444
local CARRIER = "CVN-74 John C. Stennis"

-- Wind blowing FROM `fromDegrees` at `speed` m/s. atmosphere.getWind returns
-- the direction the air moves toward, so negate it.
local function windFrom(fromDegrees, speed)
    local from = math.rad(fromDegrees)
    return { x = -speed * math.cos(from), z = -speed * math.sin(from) }
end

local function moveCarrierTo(env, pos)
    local unit = env.unitsByName[CARRIER]
    unit.x, unit.z = pos.x, pos.y
end

local function angleBetween(a, b)
    local diff = math.abs(a - b) % (2 * math.pi)
    return math.min(diff, 2 * math.pi - diff)
end

-- CarrierOps re-issues the systems on the Stennis's first waypoint, which
-- generate_comms.py writes from comms.json
h.test("carrier systems are re-issued from the mission file", function()
    local env = h.load()
    local group = env.groupsByName["CVN-74 Stennis"]
    local commands = {}
    for _, c in ipairs(group.commands) do
        commands[c.id] = c.params
    end
    local unitID = Unit.getByName(CARRIER):getID()
    for _, task in ipairs(group.data.route.points[1].task.params.tasks) do
        local action = task.params and task.params.action
        if action then
            local command = commands[action.id]
            h.ok(command, action.id .. " not issued")
            for key, value in pairs(action.params) do
                local expected = key == "unitId" and unitID or value
                h.eq(command[key], expected, action.id .. "." .. key)
            end
        end
    end
    h.ok(commands.ActivateACLS, "ACLS not activated")
    local unitData = group.data.units[1]
    h.eq(commands.SetFrequency.frequency, unitData.frequency, "radio frequency")
    h.eq(commands.SetFrequency.modulation, unitData.modulation, "radio modulation")
end)

h.test("into-wind course is offset for the angled deck", function()
    h.load()
    local course, speed = CarrierOps:computeIntoWindLeg(0, 10 * KNOTS)
    h.near(math.deg(course), 9, 0.01, "course")
    local headwind = 10 * KNOTS * math.cos(math.rad(9))
    h.near(speed + headwind, CarrierOps.config.carrier.windOverDeck, 0.01, "wind over deck")
end)

h.test("into-wind speed stays within limits", function()
    h.load()
    local cfg = CarrierOps.config.carrier
    local _, strongWindSpeed = CarrierOps:computeIntoWindLeg(math.rad(90), 40 * KNOTS)
    h.near(strongWindSpeed, cfg.minSpeed, 0.001, "strong wind")
    local _, calmSpeed = CarrierOps:computeIntoWindLeg(0, 0)
    h.near(calmSpeed, cfg.maxSpeed, 0.001, "calm")
end)

h.test("calm wind uses the calm course", function()
    h.load()
    local course = CarrierOps:computeIntoWindLeg(math.rad(45), 0.5)
    h.near(course, CarrierOps.config.carrier.calmCourse, 0.001)
end)

h.test("carrier repositions downwind, then runs into the wind", function()
    -- North wind; the Stennis starts near the northeast edge of the area,
    -- so the into-wind leg is too short and it repositions first
    local env = h.load({ wind = windFrom(0, 10 * KNOTS) })
    h.eq(CarrierOps.state.phase, "REPOSITION")
    h.near(CarrierOps.state.windAxis, math.rad(9), 0.001, "wind axis")

    moveCarrierTo(env, CarrierOps.state.legEnd)
    env.advance(CarrierOps.config.carrier.checkInterval)
    h.eq(CarrierOps.state.phase, "INTO_WIND")
    h.near(CarrierOps.state.legCourse, math.rad(9), 0.001, "leg course")

    local area = CarrierOps.config.opArea
    local legEnd = CarrierOps.state.legEnd
    local fromCenter = math.sqrt((legEnd.x - area.x) ^ 2 + (legEnd.y - area.y) ^ 2)
    h.near(fromCenter, area.radius - area.margin, 1, "leg should end at the turn-back circle")

    local tasks = env.groupsByName["CVN-74 Stennis"].tasks
    local route = tasks[#tasks].params.route.points
    h.near(route[2].x, legEnd.x, 0.001)
    h.near(route[2].speed, CarrierOps.state.legSpeed, 0.001)
end)

h.test("wind shift replans the into-wind leg", function()
    local env = h.load({ wind = windFrom(0, 10 * KNOTS) })
    moveCarrierTo(env, CarrierOps.state.legEnd)
    env.advance(CarrierOps.config.carrier.checkInterval)
    h.eq(CarrierOps.state.phase, "INTO_WIND")

    env.wind = windFrom(30, 10 * KNOTS)
    env.advance(CarrierOps.config.carrier.checkInterval)
    h.ok(env.logHasEvent("wind changed"))
    h.ok(angleBetween(CarrierOps.state.plannedWindFrom, math.rad(30)) < 0.001, "planned wind")
end)

h.test("small wind shift keeps the current leg", function()
    local env = h.load({ wind = windFrom(0, 10 * KNOTS) })
    moveCarrierTo(env, CarrierOps.state.legEnd)
    env.advance(CarrierOps.config.carrier.checkInterval)
    env.wind = windFrom(5, 10 * KNOTS)
    env.advance(CarrierOps.config.carrier.checkInterval)
    h.ok(not env.logHasEvent("wind changed"))
end)

h.test("escorts steer to their stations within their speed limits", function()
    local env = h.load({ wind = windFrom(0, 10 * KNOTS) })
    env.advance(CarrierOps.config.escortCheckInterval)
    for _, escort in ipairs(CarrierOps.config.escorts) do
        local tasks = env.groupsByName[escort.groupName].tasks
        h.ok(#tasks > 0, escort.groupName .. " has no route")
        local points = tasks[#tasks].params.route.points
        h.ok(points[2].speed <= escort.maxSpeed + 0.001, escort.groupName .. " over max speed")
        h.ok(points[2].speed > 0, escort.groupName .. " stopped")
    end
end)

h.test("operating area on land is logged", function()
    local env = h.load({
        surfaceAt = function()
            return land.SurfaceType.LAND
        end,
    })
    h.ok(env.logHasEvent("operating area edge not deep water"), "no warning")
    h.ok(env.logHasEvent("operating area validated", '"dryPoints":16'), "wrong count of dry points")
end)

h.test("plane guard spawns with unlimited fuel and weapons hold", function()
    local env = h.load()
    local angel = env.groupsByName[CarrierOps.config.planeGuard.groupName]
    h.ok(angel, "no plane guard")
    h.eq(angel.commands[1].id, "SetUnlimitedFuel")
    h.eq(angel.options[AI.Option.Air.id.ROE], AI.Option.Air.val.ROE.WEAPON_HOLD)
end)

-- Signed distance of `p` to the right of the line through `origin` along `course`
local function rightOf(p, origin, course)
    return -(p.x - origin.x) * math.sin(course) + (p.y - origin.y) * math.cos(course)
end

-- Orbit parameters of the recovery tanker's last route, and the waypoint where the Orbit is assigned
local function lastOrbit(env)
    local tasks = env.groupsByName[CarrierOps.config.recoveryTanker.groupName].tasks
    for _, point in ipairs(tasks[#tasks].params.route.points) do
        for _, task in ipairs(point.task.params.tasks) do
            if task.id == "Orbit" then
                return task.params, point
            end
        end
    end
end

-- Distance of `p` ahead of `origin` along `course`
local function aheadOf(p, origin, course)
    return (p.x - origin.x) * math.cos(course) + (p.y - origin.y) * math.sin(course)
end

-- Put the carrier at the end of its first leg so it starts an into-wind leg
-- across the operating area
local function startIntoWindLeg(env)
    moveCarrierTo(env, CarrierOps.state.legEnd)
    env.advance(CarrierOps.config.carrier.checkInterval)
    h.eq(CarrierOps.state.phase, "INTO_WIND")
end

h.test("recovery tanker flies a racetrack on the shore side of the into-wind leg", function()
    local env = h.load({ wind = windFrom(0, 10 * KNOTS) })
    startIntoWindLeg(env)
    h.ok(not env.logHasEvent("tanker track moved seaward"), "track is not on the shore side")

    local cfg = CarrierOps.config.recoveryTanker
    local orbit, waypoint = lastOrbit(env)
    h.eq(orbit.pattern, "Race-Track")
    h.near(waypoint.x, orbit.point.x, 1, "orbit waypoint x")
    h.near(waypoint.y, orbit.point.y, 1, "orbit waypoint y")

    -- The hot leg runs from point2 to point, along the carrier's course
    local course = CarrierOps.state.legCourse
    local legLength = aheadOf(orbit.point, orbit.point2, course)
    h.near(rightOf(orbit.point, orbit.point2, course), 0, 1, "hot leg not along the carrier's course")
    h.ok(legLength >= cfg.minTrackLength - 1, "track shorter than minTrackLength")

    -- The ARCP ends the hot leg, level with the end of the carrier's leg or
    -- beyond it when the leg was extended to minTrackLength
    local legEnd = CarrierOps.state.legEnd
    h.ok(aheadOf(orbit.point, legEnd, course) > -1, "ARCP behind the end of the carrier's leg")

    local shoreSide = rightOf(cfg.shoreReference, legEnd, course) > 0 and 1 or -1
    h.near(rightOf(orbit.point, legEnd, course) * shoreSide, cfg.offset, 1, "hot leg offset toward shore")

    local commands = env.groupsByName[cfg.groupName].commands
    h.eq(commands[#commands].params.frequency, 1190 * 1e6, "TACAN 103X frequency")
end)

h.test("recovery tanker turns clear the carrier in either direction", function()
    h.load()
    local cfg = CarrierOps.config.recoveryTanker
    h.ok(cfg.offset > Spatial:turnDiameter(cfg.speed, cfg.bank), "a turn toward the carrier crosses its leg")
end)

h.test("recovery tanker flies on the seaward side when the shore side is over land", function()
    local env = h.load({ wind = windFrom(0, 10 * KNOTS) })
    local cfg = CarrierOps.config.recoveryTanker
    local legStart = { x = -90000, y = 225000 }
    local legEnd = { x = -50000, y = 225000 }
    -- Heading north, the shore is to the east (right)
    env.surfaceAt = function(_, z)
        return z > 235000 and land.SurfaceType.LAND or land.SurfaceType.WATER
    end
    local track = CarrierOps:computeRecoveryTrack(legStart, legEnd)
    h.near(track.arcp.y, legEnd.y - cfg.offset, 1, "track is not seaward")
    h.ok(env.logHasEvent("tanker track moved seaward"))
end)

h.test("recovery tanker keeps its racetrack when the next leg runs along it", function()
    local env = h.load({ wind = windFrom(0, 10 * KNOTS) })
    local tasks = env.groupsByName[CarrierOps.config.recoveryTanker.groupName].tasks
    local count = #tasks
    moveCarrierTo(env, CarrierOps.state.legEnd)
    env.advance(CarrierOps.config.carrier.checkInterval)
    h.eq(#tasks, count, "recovery tanker retasked for the same track")

    env.wind = windFrom(40, 10 * KNOTS)
    env.advance(CarrierOps.config.carrier.checkInterval)
    h.eq(#tasks, count + 1, "recovery tanker not retasked after the wind shift")
end)

h.test("getSystemsText tolerates missing carrier actions", function()
    h.load({ wind = windFrom(0, 10 * KNOTS) })
    local groupData = MissionFile:getGroup(CarrierOps.config.carrier.groupName)
    groupData.route.points[1].task.params.tasks = {}
    local text = CarrierOps:getSystemsText()
    h.ok(text:find("MHz", 1, true) ~= nil, "frequency missing from systems text")
end)

h.test("carrier, escort, and plane guard loops stop when the carrier is destroyed", function()
    local env = h.load({ wind = windFrom(0, 10 * KNOTS) })
    env.unitsByName[CarrierOps.config.carrier.unitName].alive = false
    h.eq(CarrierOps:checkCarrier(), false, "checkCarrier did not stop")
    h.eq(CarrierOps:updateEscorts(), false, "updateEscorts did not stop")
    h.eq(CarrierOps:updatePlaneGuard(), false, "updatePlaneGuard did not stop")
end)
