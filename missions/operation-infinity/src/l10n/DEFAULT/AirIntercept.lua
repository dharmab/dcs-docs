-- Enemy interceptors
--
-- Erusean airfields near the target area launch interceptors against blue
-- aircraft in the intercept zone. The intercept zone covers the frontline and
-- the target area, excluding the engagement range of ISAF SAM batteries.
--
-- Intruders are assigned to the open airfield nearest them, the front
-- airfield. Airfields farther from the ISAF home base than the front airfield
-- are rear airfields. The front airfield launches frontline fighters. When
-- intruders are within rearLaunchRange of the front airfield, they can shoot
-- its fighters during takeoff and climb, so most waves, or part of a wave,
-- launch long-range interceptors from a rear airfield instead. If no rear
-- airfield is open, the front airfield makes a last stand and launches both
-- roles.
--
-- Two or more players flying toward an airfield draw a wave before they reach
-- the intercept zone, so that it meets them on the way in. The number of
-- interceptors is random, and larger packages tend to draw more. The wave
-- launches only when no players are in the zone and no interceptors are active.
--
-- Interceptors take minutes to start, taxi, and take off. An airfield does not
-- launch if an intruder is near it or would fly near it in that time, so
-- interceptors do not take off right under a player.
--
-- The era decides the aircraft types and their missiles. Training (A2G) has no
-- interceptors. On Training (A2A), interceptors launch but hold fire.
--
-- Interceptors return to base when they run out of air-to-air missiles.
--
-- The maximum number of airborne interceptors scales with the number of
-- players, weighted by aircraft role. Air superiority fighters have the
-- highest weight, followed by multirole fighters, then attack aircraft and
-- trainers.
--
-- A destroyed interceptor is not replaced for a random 5 to 13 minutes, and
-- an airfield waits as long between waves. Small groups of players wait a
-- quarter longer.
--
-- A lone intruder faces at most 3 interceptors at a time, however many players
-- are elsewhere, and both waits are twice as long. When more players enter the
-- zone, waits already running are shortened to match.
--
-- Interceptors start from parking. If a flight fails to take off, for example
-- because of runway craters, its airfield is closed. A closed airfield retries
-- every 15 minutes and remains closed while flights still fail to take off.
-- While an airfield is closed, the next nearest open airfield launches in its
-- place.

-- Guard against multiple script loads
if _G.AirIntercept then
    Logging:create("AirIntercept").info("script already loaded")
    return
end

---Spawns enemy interceptors from Erusean airfields to attack airborne players.
---Call `AirIntercept:init` to start the script, then `AirIntercept:enable` to
---set the airfields that launch interceptors and the zone they defend.
---
---The number of interceptors that can be active at once is limited. Each active
---interceptor occupies one slot, starting when it spawns. The slot is freed when
---the interceptor lands or is removed because it is stuck on the ground. When
---an interceptor is destroyed, its slot is freed after a delay, so that a
---replacement does not launch immediately.
---
---To follow the code, start at `AirIntercept:checkAirfields`, which runs on a
---timer and decides when to request a wave. The functions after it are in the
---order that a wave uses them.
AirIntercept = {}

---An Erusean airfield that launches interceptors.
---@class InterceptAirfield
---@field name string
---@field airdromeID integer
---@field position Vec2 Airbase reference point
---@field altitude number Meters
---@field depth integer 1 for the airfield nearest the front; larger is farther back

---Part of a wave: where it launches from, which fighters it uses, and how
---many.
---@class InterceptLaunch
---@field airfield InterceptAirfield
---@field role FighterRole
---@field flightSize integer
---@field reason string `lastStand`, `intrudersOutsideRearLaunchRange`, `frontLaunchChosen`, or `rearLaunchChosen`

---An airborne blue player at its position.
---@class InterceptIntruder: Vec2
---@field unit Unit
---@field velocity Vec2 m/s

---Why an airfield cannot launch now.
---@class InterceptLaunchBlock
---@field reason string `airfieldCooldown` or `intruderNearAtTakeoff`
---@field cooldownRemainingSeconds integer? For `airfieldCooldown`
---@field closestApproachNm integer? For `intruderNearAtTakeoff`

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
---@field cooldownScale number `AirIntercept:cooldownScale()` that nextCooldownDuration includes
---@field closedUntil number Mission time; the airfield does not launch before it
---@field hasIntruders boolean True while airborne intruders are assigned to this airfield
---@field lastBlockByRole table<string, string> Last launch block reason logged at info, by role

---A destroyed interceptor that still occupies a slot.
---@class InterceptSlotDelay
---@field groupName string
---@field startTime number
---@field duration number Seconds
---@field scale number `AirIntercept:cooldownScale()` that duration includes

---The size drawn for the wave against a raid.
---@class InterceptRaidDraw
---@field raidSize integer Players in the raid when the size was drawn
---@field responseSize integer
---@field expires number Mission time

---An interceptor group with units that have not died, landed, or been removed.
---@class InterceptGroup
---@field airfieldName string
---@field activeCount integer Units that occupy a slot

---Where an interceptor on the ground last made progress.
---@class InterceptGroundWatch
---@field anchor Vec2? Position when it last moved departureProgressDistance; nil until the unit is found
---@field anchorTime number Mission time at anchor
---@field leftParking boolean True once it has moved departureProgressDistance from where it was first found

---An interceptor group from spawn until its last unit is airborne.
---@class InterceptDeparture
---@field groupName string
---@field airfieldName string
---@field spawnTime number
---@field tookOff boolean True once any unit is airborne
---@field units table<string, InterceptGroundWatch> Units still on the ground, by name

AirIntercept.config = {
    checkInterval = 30, -- Seconds between zone checks
    -- Players this close to the player leading a raid are part of it. Players in
    -- a package can fly several miles apart, and the wave must be sized for all
    -- of them, not only for the first one to arrive.
    raidRadius = 40 * Measure.nauticalMile,

    -- Interceptors in a wave against intruders in the zone, by number of
    -- intruders. More intruders use the last entry.
    zoneResponseSizes = { 1, 1, 2, 3, 4 },
    -- Interceptors in the wave against a raid, by number of players. Each list
    -- entry is equally likely, and larger raids use the last list. The sizes
    -- for one and two players are small because the players also face the waves
    -- in the zone.
    raidResponseSizes = {
        { 0 },
        { 0, 1, 1, 2 },
        { 2, 2, 3, 4 },
        { 2, 3, 4, 4 },
    },
    -- Seconds that a drawn size is kept. Otherwise, a raid that drew 0 would
    -- draw again at every check until it drew a wave. Longer than a slow
    -- aircraft takes to fly from the raid range to the zone.
    raidDrawDuration = 20 * Measure.minute,

    -- Most interceptors active at once, before the bonus for more players
    baseMaxActive = 4,
    -- The bonus for more players does not raise the limit above this number
    maxActiveCap = 8,
    -- While only one player is airborne in the intercept zone, at most this many
    -- interceptors are active, even if many players are airborne elsewhere
    loneIntruderMaxActive = 3,

    spawnCooldownMin = 5 * Measure.minute, -- Minimum seconds between spawns
    spawnCooldownMax = 13 * Measure.minute, -- Maximum seconds between spawns
    globalSpawnCooldown = 3 * Measure.minute, -- Minimum seconds between spawns from ANY airfield
    -- Below this weighted player count, spawnCooldownMin and spawnCooldownMax
    -- are multiplied by smallGroupCooldownScale. 5 is above two air
    -- superiority fighters (4) and three multirole fighters (4.5), and below
    -- four multirole fighters (6). The unscaled cooldown is balanced for four or
    -- more players and is too short for two.
    smallGroupWeightedCount = 5,
    smallGroupCooldownScale = 1.25,
    -- While only one player is airborne in the intercept zone, spawnCooldownMin
    -- and spawnCooldownMax are multiplied by this number instead of
    -- smallGroupCooldownScale
    loneIntruderCooldownScale = 2,

    -- Intruders this close to the front airfield can launch on its fighters
    -- before they climb and form up. A CAP flies a racetrack (CAP lane) whose
    -- hot end is at missile range from the airfield, so its cold end is one
    -- lane length farther out. Sum of AIM-120 launch range at altitude and a
    -- typical lane length.
    rearLaunchRange = (40 + 30) * Measure.nauticalMile,
    -- Against intruders inside rearLaunchRange, the chance that a wave of
    -- two or more aircraft splits between the front airfield and a rear
    -- airfield. Waves that do not split launch whole from one of them, for
    -- variety.
    waveSplitChance = 0.5,
    -- Chance that a whole wave launches from a rear airfield, and the share
    -- of a split wave that does. A fractional aircraft in a split is rounded
    -- up or down at random. The rest launch from the front airfield.
    rearLaunchChance = 0.75,
    -- An airfield does not launch if any intruder, holding its course and
    -- speed, would come within minTakeoffSeparation of it in the next
    -- departureLeadTime seconds. Interceptors can take from 3 to 7 minutes to
    -- start, taxi, and take off. In that time, a fast intruder can fly 45 nm.
    -- Without this check, interceptors could take off within missile range of a
    -- player who had no warning of them.
    departureLeadTime = 5 * Measure.minute,
    minTakeoffSeparation = 20 * Measure.nauticalMile,

    -- Interceptors on the ground are checked at this interval until they take
    -- off. They start hot at parking and taxi to the runway. AI on a runway
    -- damaged by an OCA strike stops moving, and AI blocked on a taxiway
    -- stops partway.
    departureCheckInterval = 30,
    -- An aircraft that has not moved departureProgressDistance meters in this
    -- many seconds is stuck. Longer than a normal hold short of the runway.
    departureStallTimeout = 3 * Measure.minute,
    departureProgressDistance = 20,
    -- Replaces departureStallTimeout until an aircraft first leaves its
    -- parking spot, because AI can wait at parking for taxi clearance or
    -- landing traffic
    departureParkingTimeout = 6 * Measure.minute,
    -- Seconds after spawn by which every aircraft must be airborne, so one
    -- that creeps without reaching the runway is removed too
    departureDeadline = 10 * Measure.minute,
    -- Seconds a closed airfield does not launch. Most DCS craters despawn
    -- about an hour after the strike. Craters from runway-denial munitions
    -- last 8 hours or more (not verified), which is the whole mission. The
    -- strike time is unknown, so the airfield retries at this interval: a
    -- flight that gets stuck again closes it again.
    airfieldClosedDuration = 15 * Measure.minute,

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
        -- Trainer/light attack (weight 0.5)
        ["C-101EB"] = 0.5,
        ["C-101CC"] = 0.5,
        ["MB-339A"] = 0.5,
        ["L-39C"] = 0.5,
        ["L-39ZA"] = 0.5,
        -- Transport (weight 0.25)
        ["C-130J-30"] = 0.25,
    },
}

AirIntercept.state = {
    initialized = false,
    enabled = false,
    ---@type Era?
    era = nil,
    holdFire = false,
    ---Meters from an airfield at which inbound players draw a wave before they
    ---enter the zone; 0 to wait until they enter it
    raidRange = 0,
    ---@type InterceptRaidDraw?
    raidDraw = nil,
    ---Airfields that launch interceptors, set by `AirIntercept:enable`
    ---@type InterceptAirfield[]
    airfields = {},
    ---@type InterceptZone
    zone = { circles = {}, exclusions = {} },
    ---Runtime state per airfield name
    ---@type table<string, InterceptAirfieldState>
    airfieldState = {},
    ---Active interceptor groups by group name
    ---@type table<string, InterceptGroup>
    groups = {},
    ---groupName -> departure of a group with units still on the ground
    ---@type table<string, InterceptDeparture>
    departures = {},
    ---unitName -> delay before the slot of a destroyed interceptor is freed
    ---@type table<string, InterceptSlotDelay>
    slotDelays = {},
    ---unitName -> true for units that died, landed, or were removed as stuck;
    ---DEAD/CRASH/UNIT_LOST can all fire for one unit
    ---@type table<string, boolean>
    goneUnits = {},
    ---@type number?
    lastGlobalSpawnTime = nil,
    ---Last global block reason logged at info, so repeated ticks log at debug
    ---@type string?
    lastGlobalBlockReason = nil,
    ---Airfield of the last inbound raid logged at info
    ---@type string?
    lastRaidAirfield = nil,
}

local log = Logging:create("AirIntercept")

---Log a launch block at info when the reason changes, and at debug while the
---same block persists across timer checks.
---@param logger Logger
---@param previousReason string?
---@param reason string
---@param fields LogFields
local function logLaunchBlock(logger, previousReason, reason, fields)
    fields.reason = reason
    if previousReason ~= reason then
        logger.info("launch blocked", fields)
    else
        logger.debug("launch blocked", fields)
    end
end

---Get a unit's name. An event initiator can be an object that no longer
---exists, whose getName raises an error.
---@param unit Unit?
---@return string? unitName nil if the unit is nil or has no name
local function safeUnitName(unit)
    if not unit then
        return nil
    end
    local ok, unitName = pcall(function()
        return unit:getName()
    end)
    if not ok then
        log.warning("unit name unreadable", { reason = tostring(unitName) })
        return nil
    end
    return unitName
end

---Add the event handler and schedule the intruder check loop. Runs once.
---Spawning starts after `AirIntercept:enable`.
function AirIntercept:init()
    local FIRST_CHECK_DELAY_SECONDS = 10

    if self.state.initialized then
        log.warning("already initialized")
        return
    end

    -- Register event handler
    world.addEventHandler(self.eventHandler)

    BatchScheduler:repeatEvery({
        name = "checkAirfields",
        log = log,
        interval = self.config.checkInterval,
        firstDelay = FIRST_CHECK_DELAY_SECONDS,
        fn = function()
            AirIntercept:checkAirfields()
        end,
    })

    self.state.initialized = true
    log.info("initialized")
end

---Start launching interceptors from the named airfields against airborne
---players in the zone.
---@param options { era: Era, holdFire?: boolean, raidRange?: number } holdFire makes interceptors fly toward players without shooting. raidRange is the distance in meters from an airfield at which inbound players draw a wave before they enter the zone; without it, they draw none until they enter.
---@param airfieldNames string[] Airbases that launch interceptors, from the front to the rear
---@param zone InterceptZone
function AirIntercept:enable(options, airfieldNames, zone)
    self.state.era = options.era
    self.state.holdFire = options.holdFire == true
    self.state.raidRange = options.raidRange or 0
    self.state.zone = zone
    self.state.airfields = {}
    self.state.lastGlobalBlockReason = nil
    self.state.lastRaidAirfield = nil
    for depth, name in ipairs(airfieldNames) do
        local airfield = self:resolveAirfield(name, depth)
        if airfield then
            self.state.airfields[#self.state.airfields + 1] = airfield
            self.state.airfieldState[name] = {
                lastSpawnTime = 0,
                nextCooldownDuration = 0,
                cooldownScale = 1,
                closedUntil = 0,
                hasIntruders = false,
                lastBlockByRole = {},
            }
        end
    end
    self.state.enabled = true
    log.info("air intercept enabled", {
        era = options.era,
        holdFire = self.state.holdFire,
        raidRangeNm = Measure.toNauticalMiles(self.state.raidRange),
        launchAirfields = airfieldNames,
        zoneCircles = #zone.circles,
        zoneExclusions = #zone.exclusions,
    })
end

---Read an airbase's ID and reference point. The takeoff waypoint is placed on
---the reference point, because a route point that is not on the airdrome makes
---DCS air-start the group.
---@param name string
---@param depth integer
---@return InterceptAirfield? airfield nil if there is no airbase with the name
function AirIntercept:resolveAirfield(name, depth)
    local airbase = Airbase.getByName(name)
    if not airbase then
        log.warning("airfield not found", { airfield = name })
        return nil
    end
    local p = airbase:getPoint()
    return {
        name = name,
        airdromeID = airbase:getID(),
        position = { x = p.x, y = p.z },
        altitude = p.y,
        depth = depth,
    }
end

---Request a wave against the intruders of each launch airfield that is the
---nearest one to an airborne blue player in the intercept zone.
---`AirIntercept:planLaunch` chooses the airfields that launch it. While the
---zone is empty, request a wave against an inbound raid instead.
function AirIntercept:checkAirfields()
    if not self.state.enabled then
        return
    end

    local airbornePlayers = self:findAirbornePlayers()
    local zoneIntruders = self:findZoneIntruders(airbornePlayers)
    if #zoneIntruders == 0 then
        self.state.lastGlobalBlockReason = nil
        for _, afState in pairs(self.state.airfieldState) do
            afState.hasIntruders = false
            afState.lastBlockByRole = {}
        end
        self:launchAgainstRaid(airbornePlayers)
        return
    end
    self.state.lastRaidAirfield = nil

    local cooldownScale = self:cooldownScale(#zoneIntruders)
    self:shortenTimers(#zoneIntruders, cooldownScale)

    if self:checkGlobalBlock(#zoneIntruders) then
        return
    end

    -- Each intruder is assigned to the launch airfield nearest to it, and
    -- each airfield's wave targets the intruders assigned to it.
    -- `AirIntercept:isThreatened` checks every intruder in the zone instead.
    -- Otherwise, a wave against intruders at the front airfield could launch
    -- its rear part from a rear airfield that another player is flying over.
    ---@type table<string, InterceptIntruder[]>
    local intrudersByAirfield = {}
    for _, intruder in ipairs(zoneIntruders) do
        local airfield = self:nearestAirfield(intruder)
        if airfield then
            local intruders = intrudersByAirfield[airfield.name] or {}
            intruders[#intruders + 1] = intruder
            intrudersByAirfield[airfield.name] = intruders
        end
    end

    for _, airfield in ipairs(self.state.airfields) do
        if not intrudersByAirfield[airfield.name] then
            local afState = self.state.airfieldState[airfield.name]
            afState.hasIntruders = false
            afState.lastBlockByRole = {}
        end
    end

    -- globalSpawnCooldown allows at most one wave per check
    for _, airfield in ipairs(self.state.airfields) do
        local intruders = intrudersByAirfield[airfield.name]
        if intruders then
            local afState = self.state.airfieldState[airfield.name]
            local responseSize = self:calculateResponseSize(#intruders)
            local targetUnit = intruders[math.random(#intruders)].unit
            local fields = {
                airfield = airfield.name,
                intruders = #intruders,
                responseSize = responseSize,
                target = targetUnit:getName(),
            }
            if afState.hasIntruders then
                log.debug("intruders detected", fields)
            else
                log.info("intruders detected", fields)
                afState.hasIntruders = true
            end
            if self:launchWave(airfield, zoneIntruders, responseSize, targetUnit, cooldownScale) > 0 then
                break
            end
        end
    end
end

---Launch a wave against a raid that has not reached the intercept zone. Does
---nothing while any interceptor is active, so a raid draws one wave on its way
---in.
---@param airbornePlayers? InterceptIntruder[] Already-fetched airborne players outside exclusions
function AirIntercept:launchAgainstRaid(airbornePlayers)
    local raid, front, lead = self:findRaid(airbornePlayers)
    if not front or not lead then
        self.state.lastRaidAirfield = nil
        return
    end
    local activeCount = self:activeInterceptorCount()
    if activeCount > 0 then
        log.debug("raid skipped", {
            reason = "interceptorsActive",
            airfield = front.name,
            raidSize = #raid,
            activeInterceptors = activeCount,
        })
        return
    end
    local responseSize = self:raidResponseSize(#raid)
    if responseSize == 0 then
        log.debug("raid skipped", { reason = "drewNoInterceptors", airfield = front.name, raidSize = #raid })
        return
    end
    local fields = {
        airfield = front.name,
        raidSize = #raid,
        responseSize = responseSize,
        target = lead.unit:getName(),
        leadDistanceNm = Measure.toNauticalMiles(Spatial:getDistance2D(lead, front.position)),
    }
    if self.state.lastRaidAirfield == front.name then
        log.debug("raid detected", fields)
    else
        log.info("raid detected", fields)
        self.state.lastRaidAirfield = front.name
    end
    -- A raid only launches while the intercept zone is empty
    local cooldownScale = self:cooldownScale(0)
    if self:launchWave(front, raid, responseSize, lead.unit, cooldownScale) > 0 then
        self.state.raidDraw = nil
        self.state.lastRaidAirfield = nil
    end
end

---Find the airborne blue players outside every exclusion.
---@return InterceptIntruder[]
function AirIntercept:findAirbornePlayers()
    local airborne = {}
    for _, player in ipairs(coalition.getPlayers(coalition.side.BLUE)) do
        local isAirborne = player and player:isExist() and player:inAir()
        if isAirborne then
            local position = Spatial:toVec2(player:getPoint())
            if not self:isExcluded(position) then
                airborne[#airborne + 1] = {
                    unit = player,
                    x = position.x,
                    y = position.y,
                    velocity = Spatial:toVec2(player:getVelocity()),
                }
            end
        end
    end
    return airborne
end

---Check whether a position is inside any zone circle.
---@param circles InterceptCircle[]
---@param pos Vec2
---@return boolean
local function inZoneCircle(circles, pos)
    for _, circle in ipairs(circles) do
        if Spatial:getDistance2D(pos, circle.center) < circle.radius then
            return true
        end
    end
    return false
end

---Find the airborne blue players in the intercept zone.
---@param airbornePlayers? InterceptIntruder[] Already-fetched airborne players outside exclusions
---@return InterceptIntruder[]
function AirIntercept:findZoneIntruders(airbornePlayers)
    local players = airbornePlayers or self:findAirbornePlayers()
    local circles = self.state.zone.circles
    local intruders = {}
    for _, player in ipairs(players) do
        if inZoneCircle(circles, player) then
            intruders[#intruders + 1] = player
        end
    end
    return intruders
end

---Check whether a position is in the intercept zone.
---@param pos Vec2
---@return boolean inZone True if pos is inside a zone circle and outside every exclusion
function AirIntercept:isInZone(pos)
    if self:isExcluded(pos) then
        return false
    end
    return inZoneCircle(self.state.zone.circles, pos)
end

---Check whether a position is in an exclusion, where players never draw
---interceptors.
---@param pos Vec2
---@return boolean
function AirIntercept:isExcluded(pos)
    for _, exclusion in ipairs(self.state.zone.exclusions) do
        if Spatial:getDistance2D(pos, exclusion.center) < exclusion.radius then
            return true
        end
    end
    return false
end

---Find the package of players flying toward a launch airfield. The lead is the
---player nearest an open airfield, among those within `state.raidRange` of it
---and getting closer to it. Every player within `config.raidRadius` of the lead
---is in the raid.
---@param airbornePlayers? InterceptIntruder[] Already-fetched airborne players outside exclusions
---@return InterceptIntruder[] raid Empty if no player is inbound
---@return InterceptAirfield? front The airfield nearest the lead; nil if no player is inbound
---@return InterceptIntruder? lead
function AirIntercept:findRaid(airbornePlayers)
    if self.state.raidRange <= 0 then
        return {}, nil, nil
    end
    local players = airbornePlayers or self:findAirbornePlayers()
    local lead, front, leadDistance = nil, nil, self.state.raidRange
    for _, player in ipairs(players) do
        local airfield = self:nearestAirfield(player)
        if airfield then
            local toAirfield = { x = airfield.position.x - player.x, y = airfield.position.y - player.y }
            -- Players on their way home do not draw a wave
            local isInbound = toAirfield.x * player.velocity.x + toAirfield.y * player.velocity.y > 0
            local distance = Spatial:getDistance2D(player, airfield.position)
            if isInbound and distance < leadDistance then
                lead, front, leadDistance = player, airfield, distance
            end
        end
    end

    local raid = {}
    if lead then
        for _, player in ipairs(players) do
            if Spatial:getDistance2D(player, lead) <= self.config.raidRadius then
                raid[#raid + 1] = player
            end
        end
    end
    return raid, front, lead
end

---Get the open launch airfield nearest a position.
---@param pos Vec2
---@return InterceptAirfield? airfield nil if every launch airfield is closed
function AirIntercept:nearestAirfield(pos)
    local nearest, nearestDistance = nil, math.huge
    for _, airfield in ipairs(self.state.airfields) do
        local distance = Spatial:getDistance2D(pos, airfield.position)
        local isNearer = distance < nearestDistance
        if self:isOpen(airfield) and isNearer then
            nearest, nearestDistance = airfield, distance
        end
    end
    return nearest
end

---Check whether an airfield is open, that is, not closed after a stuck departure.
---@param airfield InterceptAirfield
---@return boolean
function AirIntercept:isOpen(airfield)
    return self.state.airfieldState[airfield.name].closedUntil <= timer.getTime()
end

---Get the distance from an airfield to the nearest intruder.
---@param airfield InterceptAirfield
---@param intruders InterceptIntruder[]
---@return number meters Distance from the airfield to the nearest intruder; math.huge if there are none
function AirIntercept:nearestIntruderDistance(airfield, intruders)
    local nearest = math.huge
    for _, intruder in ipairs(intruders) do
        nearest = math.min(nearest, Spatial:getDistance2D(intruder, airfield.position))
    end
    return nearest
end

---Check whether intruders are near enough to an airfield to attack aircraft
---that launch from it.
---@param airfield InterceptAirfield
---@param intruders InterceptIntruder[]
---@return boolean threatened True if any intruder is within `config.rearLaunchRange` of the airfield
function AirIntercept:isThreatened(airfield, intruders)
    return self:nearestIntruderDistance(airfield, intruders) < self.config.rearLaunchRange
end

---Get the closest that any intruder would come to an airfield while
---interceptors start, taxi, and take off, if each holds its course and speed.
---@param airfield InterceptAirfield
---@param intruders InterceptIntruder[]
---@return number meters Closest distance within `config.departureLeadTime`; math.huge if there are no intruders
function AirIntercept:closestApproach(airfield, intruders)
    local closest = math.huge
    for _, intruder in ipairs(intruders) do
        local velocity = intruder.velocity
        local toAirfield = { x = airfield.position.x - intruder.x, y = airfield.position.y - intruder.y }
        local speedSquared = velocity.x * velocity.x + velocity.y * velocity.y
        local time = 0
        if speedSquared > 0 then
            -- Negative if the intruder is flying away, so it is closest now
            local timeToClosest = (toAirfield.x * velocity.x + toAirfield.y * velocity.y) / speedSquared
            time = math.max(0, math.min(timeToClosest, self.config.departureLeadTime))
        end
        local position = { x = intruder.x + velocity.x * time, y = intruder.y + velocity.y * time }
        closest = math.min(closest, Spatial:getDistance2D(position, airfield.position))
    end
    return closest
end

---Get the number of interceptors in a wave against a number of intruders.
---@param intruderCount integer
---@return integer flightSize From `config.zoneResponseSizes`; 0 if there are no intruders
function AirIntercept:calculateResponseSize(intruderCount)
    if intruderCount <= 0 then
        return 0
    end
    local sizes = self.config.zoneResponseSizes
    return sizes[math.min(intruderCount, #sizes)]
end

---Get the number of interceptors in a wave against a raid, drawn at random
---from `config.raidResponseSizes`. A zero draw is kept for
---`config.raidDrawDuration` unless more players join the raid; a positive
---draw is kept for the same raid size until a wave launches or the draw
---expires.
---@param raidSize integer Players in the raid
---@return integer flightSize 0 if the raid draws no wave
function AirIntercept:raidResponseSize(raidSize)
    if raidSize <= 0 then
        return 0
    end

    local now = timer.getTime()
    local draw = self.state.raidDraw
    if draw and now < draw.expires then
        local reuseZeroDraw = draw.responseSize == 0 and raidSize <= draw.raidSize
        local reusePositiveDraw = draw.responseSize > 0 and raidSize == draw.raidSize
        if reuseZeroDraw or reusePositiveDraw then
            return draw.responseSize
        end
    end

    local sizesByRaidSize = self.config.raidResponseSizes
    local sizes = sizesByRaidSize[math.min(raidSize, #sizesByRaidSize)]
    local responseSize = sizes[math.random(#sizes)]
    self.state.raidDraw = {
        raidSize = raidSize,
        responseSize = responseSize,
        expires = now + self.config.raidDrawDuration,
    }
    log.info("raid response drawn", { raidSize = raidSize, responseSize = responseSize })
    return responseSize
end

---Count interceptors that have not died, landed, or been removed, including
---those still on the ground.
---@return integer
function AirIntercept:activeInterceptorCount()
    local count = 0
    for _, group in pairs(self.state.groups) do
        count = count + group.activeCount
    end
    return count
end

---Get the most interceptors that can be active against a number of intruders.
---A lone intruder gets at most `config.loneIntruderMaxActive`.
---@param intruderCount integer Intruders in the zone, or players in the raid
---@return integer
function AirIntercept:maxActiveAgainst(intruderCount)
    local maxActive = self:calculateDynamicMaxActive()
    if intruderCount == 1 then
        return math.min(maxActive, self.config.loneIntruderMaxActive)
    end
    return maxActive
end

---Get `config.baseMaxActive`, plus log2 of the weighted player count,
---capped at `config.maxActiveCap`. Weighted counts below 1 add nothing.
---@return integer
function AirIntercept:calculateDynamicMaxActive()
    local weightedCount = self:calculateWeightedPlayerCount()
    -- log2 without +1, so two multirole players (3) add one interceptor and
    -- four (6) add two. With log2(count + 1), both would add two, which is too
    -- hard for two players.
    local playerBonus = math.floor(math.log(math.max(weightedCount, 1)) / math.log(2))
    local dynamicMax = self.config.baseMaxActive + playerBonus

    return math.min(dynamicMax, self.config.maxActiveCap)
end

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

---Get the range of an airfield's cooldown between waves, and of the delay
---before a destroyed interceptor's slot is freed, multiplied by `scale` (or
---`AirIntercept:cooldownScale()` if omitted).
---@param scale? number
---@return integer minSeconds
---@return integer maxSeconds
function AirIntercept:spawnCooldownRange(scale)
    local resolvedScale = scale or self:cooldownScale()
    return math.floor(self.config.spawnCooldownMin * resolvedScale),
        math.floor(self.config.spawnCooldownMax * resolvedScale)
end

---Get the multiplier for cooldowns and slot delays. A lone intruder gets the
---largest, and small groups of players get a larger one than large groups.
---@param zoneIntruderCount? integer Airborne intruders in the zone; counted if omitted
---@return number
function AirIntercept:cooldownScale(zoneIntruderCount)
    local intruders = zoneIntruderCount or #self:findZoneIntruders()
    if intruders == 1 then
        return self.config.loneIntruderCooldownScale
    end
    if self:calculateWeightedPlayerCount() < self.config.smallGroupWeightedCount then
        return self.config.smallGroupCooldownScale
    end
    return 1
end

---Shorten running cooldowns and slot delays that were drawn with a larger
---scale than the current one, for example against a lone intruder who has
---since been joined by other players. Timers are never lengthened.
---@param intruderCount integer Airborne intruders in the zone
---@param cooldownScale? number Scale from `AirIntercept:cooldownScale`; computed if omitted
function AirIntercept:shortenTimers(intruderCount, cooldownScale)
    -- A lone intruder who leaves the zone or dies also lowers the scale, but
    -- that must not bring the next wave sooner
    if intruderCount < 2 then
        return
    end
    local scale = cooldownScale or self:cooldownScale(intruderCount)
    local now = timer.getTime()

    for airfieldName, afState in pairs(self.state.airfieldState) do
        if afState.cooldownScale > scale then
            local previousDuration = afState.nextCooldownDuration
            local wasRunning = now - afState.lastSpawnTime < previousDuration
            afState.nextCooldownDuration = previousDuration * scale / afState.cooldownScale
            afState.cooldownScale = scale
            if wasRunning then
                log.info("airfield cooldown shortened", {
                    airfield = airfieldName,
                    intruders = intruderCount,
                    previousCooldownSeconds = math.floor(previousDuration),
                    cooldownSeconds = math.floor(afState.nextCooldownDuration),
                })
            end
        end
    end

    for unitName, delay in pairs(self.state.slotDelays) do
        if delay.scale > scale then
            local previousDuration = delay.duration
            delay.duration = previousDuration * scale / delay.scale
            delay.scale = scale
            log.info("interceptor slot delay shortened", {
                group = delay.groupName,
                unit = unitName,
                intruders = intruderCount,
                previousDelaySeconds = math.floor(previousDuration),
                delaySeconds = math.floor(delay.duration),
            })
            self:scheduleSlotRelease(unitName, delay)
        end
    end
end

---Check whether the global spawn cooldown or active interceptor cap blocks a
---launch. Logs at info when the block reason changes and at debug while the
---same block persists.
---@param intruderCount integer
---@param logger? Logger Defaults to the module logger
---@return boolean blocked
function AirIntercept:checkGlobalBlock(intruderCount, logger)
    local blockLog = logger or log
    local currentTime = timer.getTime()
    local lastGlobal = self.state.lastGlobalSpawnTime
    if lastGlobal and currentTime - lastGlobal < self.config.globalSpawnCooldown then
        local remaining = math.floor(self.config.globalSpawnCooldown - (currentTime - lastGlobal))
        logLaunchBlock(blockLog, self.state.lastGlobalBlockReason, "globalCooldown", {
            cooldownRemainingSeconds = remaining,
        })
        self.state.lastGlobalBlockReason = "globalCooldown"
        return true
    end

    local maxActive = self:maxActiveAgainst(intruderCount)
    local activeCount = self:activeInterceptorCount()
    if activeCount >= maxActive then
        logLaunchBlock(blockLog, self.state.lastGlobalBlockReason, "maxActive", {
            activeInterceptors = activeCount,
            maxActive = maxActive,
            intruders = intruderCount,
        })
        self.state.lastGlobalBlockReason = "maxActive"
        return true
    end

    self.state.lastGlobalBlockReason = nil
    return false
end

---Launch a wave against a front airfield's intruders unless the global
---cooldown is running or every slot is occupied. The wave is reduced to the
---number of free slots, then split by `AirIntercept:planLaunch`.
---@param front InterceptAirfield
---@param intruders InterceptIntruder[] Every intruder in the zone, or every player in the raid
---@param flightSize integer
---@param targetUnit Unit
---@param cooldownScale? number Scale from `AirIntercept:cooldownScale`; computed if omitted
---@return integer launched Aircraft spawned
function AirIntercept:launchWave(front, intruders, flightSize, targetUnit, cooldownScale)
    local frontLog = log.with({ airfield = front.name })

    -- Several airfields can respond in one check; space out waves across all airfields too
    if self:checkGlobalBlock(#intruders, frontLog) then
        return 0
    end

    local currentTime = timer.getTime()
    local maxActive = self:maxActiveAgainst(#intruders)
    local activeCount = self:activeInterceptorCount()
    local waveSize = math.min(flightSize, maxActive - activeCount)

    local parts = self:planLaunch(front, intruders, waveSize)
    if #parts == 0 then
        return 0
    end

    frontLog.info("wave launching", {
        requestedSize = flightSize,
        waveSize = waveSize,
        parts = #parts,
        activeInterceptors = activeCount,
        maxActive = maxActive,
        intruders = #intruders,
    })
    local scale = cooldownScale or self:cooldownScale()
    local launched = 0
    for _, part in ipairs(parts) do
        if self:spawnInterceptors(part, targetUnit, scale) then
            launched = launched + part.flightSize
        end
    end
    -- A failed part is logged by spawnInterceptors
    if launched > 0 then
        self.state.lastGlobalSpawnTime = currentTime
    end
    frontLog.info("wave launched", { aircraft = launched, waveSize = waveSize })
    return launched
end

---Split a wave against a front airfield's intruders into parts by where
---they launch from and which fighters they use. See `config.waveSplitChance`
---and `config.rearLaunchChance`.
---@param front InterceptAirfield The open airfield that the wave's intruders are assigned to
---@param intruders InterceptIntruder[] Every intruder in the zone, or every player in the raid
---@param flightSize integer Aircraft in the whole wave
---@return InterceptLaunch[] parts Up to two, each with at least one aircraft; none if no chosen airfield can launch now
function AirIntercept:planLaunch(front, intruders, flightSize)
    local rear = self:rearAirfields(front)
    if #rear == 0 or not self:isThreatened(front, intruders) then
        return self:planFrontOnly(front, intruders, flightSize, #rear)
    end

    local waveLog = log.with({ airfield = front.name })
    local rearCount, splitWave = self:drawRearCount(flightSize)
    local frontCount = flightSize - rearCount

    local frontBlock = nil
    if frontCount > 0 then
        frontBlock = self:launchBlock(front, intruders)
    end
    local rearAirfield = nil
    if rearCount > 0 then
        rearAirfield = self:selectRearAirfield(rear, intruders, waveLog)
    end

    local afState = self.state.airfieldState[front.name]
    local frontIsBlocked = frontBlock ~= nil
    local rearIsBlocked = rearCount > 0 and rearAirfield == nil
    -- A part whose airfield cannot launch now joins the other part of a split
    -- wave. A wave that does not split is not moved to another airfield.
    -- Otherwise, players who wait over an airfield to shoot down aircraft as
    -- they take off would get a wave every global cooldown instead of every
    -- airfield cooldown.
    local frontCanLaunch = frontCount > 0 and not frontIsBlocked
    local rearCanLaunch = rearCount > 0 and not rearIsBlocked
    local waveBlocked = not frontCanLaunch and not rearCanLaunch

    if frontBlock then
        local previousReason = waveBlocked and afState.lastBlockByRole.frontline or nil
        logLaunchBlock(waveLog, previousReason, frontBlock.reason, {
            launchAirfield = front.name,
            role = "frontline",
            flightSize = frontCount,
            cooldownRemainingSeconds = frontBlock.cooldownRemainingSeconds,
            closestApproachNm = frontBlock.closestApproachNm,
        })
        if waveBlocked then
            afState.lastBlockByRole.frontline = frontBlock.reason
        end
    end
    if rearIsBlocked then
        local previousReason = waveBlocked and afState.lastBlockByRole.longRange or nil
        logLaunchBlock(waveLog, previousReason, "noRearAirfieldReady", {
            role = "longRange",
            flightSize = rearCount,
        })
        if waveBlocked then
            afState.lastBlockByRole.longRange = "noRearAirfieldReady"
        end
    end

    if waveBlocked then
        return {}
    end
    afState.lastBlockByRole = {}
    if frontIsBlocked and rearCanLaunch then
        waveLog.info("blocked aircraft reassigned", {
            launchAirfield = rearAirfield.name,
            role = "longRange",
            aircraft = frontCount,
        })
        frontCount, rearCount = 0, flightSize
    elseif rearIsBlocked and frontCanLaunch then
        waveLog.info("blocked aircraft reassigned", {
            launchAirfield = front.name,
            role = "frontline",
            aircraft = rearCount,
        })
        frontCount, rearCount = flightSize, 0
    end

    waveLog.info("launch planned", {
        reason = "intrudersInsideRearLaunchRange",
        flightSize = flightSize,
        nearestIntruderNm = Measure.toNauticalMiles(self:nearestIntruderDistance(front, intruders)),
        openRearAirfields = #rear,
        splitWave = splitWave,
        frontCount = frontCount,
        rearCount = rearCount,
        rearAirfield = rearAirfield and rearAirfield.name,
    })
    local parts = {}
    if frontCount > 0 then
        parts[#parts + 1] = {
            airfield = front,
            role = "frontline",
            flightSize = frontCount,
            reason = "frontLaunchChosen",
        }
    end
    if rearCount > 0 then
        parts[#parts + 1] = {
            airfield = rearAirfield,
            role = "longRange",
            flightSize = rearCount,
            reason = "rearLaunchChosen",
        }
    end
    return parts
end

---Choose at random how many aircraft of a wave launch from a rear airfield. If
---the wave splits, some of them do. Otherwise, either all or none of them do.
---@param flightSize integer Aircraft in the whole wave
---@return integer rearCount
---@return boolean splitWave
function AirIntercept:drawRearCount(flightSize)
    local canSplit = flightSize > 1
    local splitWave = canSplit and math.random() < self.config.waveSplitChance
    if not splitWave then
        local launchesFromRear = math.random() < self.config.rearLaunchChance
        return launchesFromRear and flightSize or 0, false
    end

    local rearShare = flightSize * self.config.rearLaunchChance
    local rearCount = math.floor(rearShare)
    local roundUp = math.random() < rearShare - rearCount
    if roundUp then
        rearCount = rearCount + 1
    end
    return rearCount, rearCount > 0 and rearCount < flightSize
end

---Plan a wave that launches whole from the front airfield, or nothing if it
---cannot launch now. Without an open rear airfield, the wave is a last stand
---and uses the fighters of both roles.
---@param front InterceptAirfield
---@param intruders InterceptIntruder[] Every intruder in the zone, or every player in the raid
---@param flightSize integer
---@param openRearAirfields integer
---@return InterceptLaunch[] parts One part, or none
function AirIntercept:planFrontOnly(front, intruders, flightSize, openRearAirfields)
    local frontLog = log.with({ airfield = front.name })
    local role, reason = "frontline", "intrudersOutsideRearLaunchRange"
    if openRearAirfields == 0 then
        role, reason = "all", "lastStand"
    end

    local afState = self.state.airfieldState[front.name]
    local block = self:launchBlock(front, intruders)
    if block then
        logLaunchBlock(frontLog, afState.lastBlockByRole[role], block.reason, {
            launchAirfield = front.name,
            role = role,
            partReason = reason,
            flightSize = flightSize,
            cooldownRemainingSeconds = block.cooldownRemainingSeconds,
            closestApproachNm = block.closestApproachNm,
        })
        afState.lastBlockByRole[role] = block.reason
        return {}
    end
    afState.lastBlockByRole = {}
    local fields = { reason = reason, flightSize = flightSize }
    if openRearAirfields > 0 then
        fields.nearestIntruderNm = Measure.toNauticalMiles(self:nearestIntruderDistance(front, intruders))
        fields.openRearAirfields = openRearAirfields
    end
    frontLog.info("launch planned", fields)
    return { { airfield = front, role = role, flightSize = flightSize, reason = reason } }
end

---Get the open airfields behind an airfield, nearest to it first.
---@param front InterceptAirfield
---@return InterceptAirfield[]
function AirIntercept:rearAirfields(front)
    local rear = {}
    for _, airfield in ipairs(self.state.airfields) do
        local isBehind = airfield.depth > front.depth
        if isBehind and self:isOpen(airfield) then
            rear[#rear + 1] = airfield
        end
    end
    table.sort(rear, function(a, b)
        return Spatial:getDistance2D(a.position, front.position) < Spatial:getDistance2D(b.position, front.position)
    end)
    return rear
end

---Choose the rear airfield for the rear part of a wave. Rear airfields that
---cannot launch now (`AirIntercept:launchBlock`) are skipped. A threatened
---rear airfield is used only if every rear airfield that can launch is
---threatened, because intruders near it can attack its launches the same as at
---the front airfield.
---@param rear InterceptAirfield[] Nearest the front airfield first
---@param intruders InterceptIntruder[] Every intruder in the zone, or every player in the raid
---@param waveLog table Logger with the front airfield's fields
---@return InterceptAirfield? airfield nil if no rear airfield can launch now
function AirIntercept:selectRearAirfield(rear, intruders, waveLog)
    local fallback = nil
    for _, airfield in ipairs(rear) do
        local block = self:launchBlock(airfield, intruders)
        if block then
            waveLog.debug("rear airfield skipped", {
                reason = block.reason,
                rearAirfield = airfield.name,
                cooldownRemainingSeconds = block.cooldownRemainingSeconds,
                closestApproachNm = block.closestApproachNm,
            })
        elseif self:isThreatened(airfield, intruders) then
            waveLog.debug("rear airfield skipped", {
                reason = "intrudersInsideRearLaunchRange",
                rearAirfield = airfield.name,
                nearestIntruderNm = Measure.toNauticalMiles(self:nearestIntruderDistance(airfield, intruders)),
            })
            fallback = fallback or airfield
        else
            return airfield
        end
    end
    if fallback then
        waveLog.info("rear airfield fallback", {
            reason = "allReadyRearAirfieldsThreatened",
            rearAirfield = fallback.name,
        })
    end
    return fallback
end

---Check whether an airfield can launch now.
---@param airfield InterceptAirfield
---@param intruders InterceptIntruder[] Every intruder in the zone, or every player in the raid
---@return InterceptLaunchBlock? block nil if the airfield can launch
function AirIntercept:launchBlock(airfield, intruders)
    local afState = self.state.airfieldState[airfield.name]
    local cooldownRemaining = afState.nextCooldownDuration - (timer.getTime() - afState.lastSpawnTime)
    if cooldownRemaining > 0 then
        return { reason = "airfieldCooldown", cooldownRemainingSeconds = math.floor(cooldownRemaining) }
    end
    local closestApproach = self:closestApproach(airfield, intruders)
    if closestApproach < self.config.minTakeoffSeparation then
        return { reason = "intruderNearAtTakeoff", closestApproachNm = Measure.toNauticalMiles(closestApproach) }
    end
    return nil
end

---Spawn one part of a wave and start its airfield's cooldown.
---@param part InterceptLaunch
---@param targetUnit Unit
---@param cooldownScale? number Scale from `AirIntercept:cooldownScale`; computed if omitted
---@return Group? group
function AirIntercept:spawnInterceptors(part, targetUnit, cooldownScale)
    local airfield = part.airfield
    local flightSize = part.flightSize
    local afState = self.state.airfieldState[airfield.name]
    local currentTime = timer.getTime()
    local airfieldLog = log.with({ airfield = airfield.name })

    -- Create group data
    local groupData = self:createInterceptorGroup(airfield, flightSize, targetUnit, part.role)
    if not groupData then
        return nil
    end

    local groupLog = airfieldLog.with({ group = groupData.name })
    groupLog.info("interceptors launching", {
        aircraftType = groupData.units[1].type,
        livery = groupData.units[1].livery_id,
        role = part.role,
        reason = part.reason,
        skill = groupData.units[1].skill,
        flightSize = flightSize,
    })
    local ok, result = pcall(coalition.addGroup, country.id.CJTF_RED, Group.Category.AIRPLANE, groupData)
    local group = ok and result or nil

    if not group then
        groupLog.error("interceptor spawn failed", {
            reason = ok and "addGroup returned nil" or tostring(result),
        })
        return nil
    end

    local scale = cooldownScale or self:cooldownScale()
    afState.lastSpawnTime = currentTime
    afState.nextCooldownDuration = math.random(self:spawnCooldownRange(scale))
    afState.cooldownScale = scale
    self.state.groups[groupData.name] = { airfieldName = airfield.name, activeCount = flightSize }

    groupLog.info("interceptors spawned", {
        flightSize = flightSize,
        activeInterceptors = self:activeInterceptorCount(),
        nextCooldownSeconds = afState.nextCooldownDuration,
    })

    self:watchDeparture(groupData, airfield, currentTime)

    return group
end

-- Russian-made types take a numeric callsign; others take a named Chevy
-- flight callsign
local NUMERIC_CALLSIGN_TYPES = {
    ["MiG-23MLD"] = true,
    ["MiG-29A"] = true,
    ["MiG-29S"] = true,
    ["Su-27"] = true,
    ["J-11A"] = true,
    ["MiG-21Bis"] = true,
    ["MiG-25PD"] = true,
}
-- Takeoff route speed, m/s
local TAKEOFF_SPEED = 200

---Build a route turning point with no tasks.
---@param x number
---@param y number
---@param alt number Meters
---@param speed number m/s
---@return table
local function turningPoint(x, y, alt, speed)
    return {
        alt = alt,
        alt_type = "BARO",
        type = "Turning Point",
        action = "Turning Point",
        x = x,
        y = y,
        speed = speed,
        speed_locked = true,
        ETA = 0,
        ETA_locked = false,
        formation_template = "",
        task = { id = "ComboTask", params = { tasks = {} } },
    }
end

---Build the aircraft unit entries for an interceptor flight.
---@param spec { flightSize: integer, groupID: integer, groupName: string, aircraftType: string, skill: string, liveryID: string, payload: table, spawn: { x: number, y: number, alt: number }, heading: number }
---@return table[] units
local function buildInterceptorUnits(spec)
    local NUMERIC_CALLSIGN_BASE = 100
    local NUMERIC_CALLSIGN_RANGE = 100
    local CHEVY_CALLSIGN_INDEX = 9
    local CALLSIGN_DIGIT_BASE = 10
    -- Board numbers have three digits
    local ONBOARD_NUMBER_RANGE = 1000

    local units = {}
    for i = 1, spec.flightSize do
        local unitID = IDs:getNextUnitID()
        local callsign
        if NUMERIC_CALLSIGN_TYPES[spec.aircraftType] then
            callsign = NUMERIC_CALLSIGN_BASE + unitID % NUMERIC_CALLSIGN_RANGE
        else
            callsign = {
                [1] = CHEVY_CALLSIGN_INDEX,
                [2] = math.floor(spec.groupID / CALLSIGN_DIGIT_BASE) % CALLSIGN_DIGIT_BASE + 1,
                [3] = i,
                ["name"] = "Chevy" .. ((spec.groupID % CALLSIGN_DIGIT_BASE) + 1) .. i,
            }
        end

        units[#units + 1] = {
            unitId = unitID,
            name = Names:interceptorUnit(spec.groupName, i),
            type = spec.aircraftType,
            skill = spec.skill,
            x = spec.spawn.x,
            y = spec.spawn.y,
            alt = spec.spawn.alt,
            alt_type = "BARO",
            speed = TAKEOFF_SPEED,
            heading = spec.heading,
            psi = -spec.heading,
            onboard_num = string.format("%03d", unitID % ONBOARD_NUMBER_RANGE),
            livery_id = spec.liveryID,
            payload = spec.payload,
            callsign = callsign,
        }
    end
    return units
end

---Build the three-waypoint route from hot parking to the target position, with
---enroute air engagement and weapon/sensor options on waypoint 1.
---@param spec { airfield: InterceptAirfield, targetPos: Vec3, rulesOfEngagement: integer }
---@return table route
local function buildInterceptRoute(spec)
    local INTERCEPT_ALTITUDE_METERS = 6000
    local INTERCEPT_SPEED = 250

    local airfield = spec.airfield
    local targetPos = spec.targetPos
    local interceptPoint = {
        x = (airfield.position.x + targetPos.x) / 2,
        y = (airfield.position.y + targetPos.z) / 2,
    }

    return {
        points = {
            [1] = {
                alt = airfield.altitude,
                alt_type = "BARO",
                type = "TakeOffParkingHot",
                action = "From Parking Area Hot",
                airdromeId = airfield.airdromeID,
                x = airfield.position.x,
                y = airfield.position.y,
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
                            [2] = Tasks:optionTask(2, AI.Option.Air.id.ROE, spec.rulesOfEngagement),
                            [3] = Tasks:optionTask(
                                3,
                                AI.Option.Air.id.RADAR_USING,
                                AI.Option.Air.val.RADAR_USING.FOR_ATTACK_ONLY
                            ),
                            -- Not ALWAYS_USE, because some missiles home on a jammer
                            [4] = Tasks:optionTask(
                                4,
                                AI.Option.Air.id.ECM_USING,
                                AI.Option.Air.val.ECM_USING.USE_IF_ONLY_LOCK_BY_RADAR
                            ),
                            -- Not all weapons, because then an interceptor out of missiles
                            -- would stay to attack with its gun
                            [5] = Tasks:optionTask(
                                5,
                                AI.Option.Air.id.RTB_ON_OUT_OF_AMMO,
                                Weapon.flag.AnyAAM
                            ),
                        },
                    },
                },
            },
            [2] = turningPoint(interceptPoint.x, interceptPoint.y, INTERCEPT_ALTITUDE_METERS, INTERCEPT_SPEED),
            [3] = turningPoint(targetPos.x, targetPos.z, INTERCEPT_ALTITUDE_METERS, INTERCEPT_SPEED),
        },
    }
end

---Build `coalition.addGroup` data for a flight that starts hot at the
---airfield's parking, takes off, and flies toward the target. In multiplayer
---DCS turns every AI runway start into a hot parking start, so the flight
---starts at parking in single player too.
---@param airfield InterceptAirfield
---@param flightSize integer
---@param targetUnit Unit?
---@param role FighterRole
---@return table? groupData nil if the target is gone
function AirIntercept:createInterceptorGroup(airfield, flightSize, targetUnit, role)
    local INTERCEPTOR_FREQUENCY_MHZ = 251
    local MODULATION_AM = 0

    if not targetUnit or not targetUnit:isExist() then
        log.info("intercept target gone", { airfield = airfield.name })
        return nil
    end

    local era = self.state.era
    ---@cast era -nil
    local fighterTypes = UnitTemplates:getFighterTypes(era, role)
    local aircraftType = fighterTypes[math.random(#fighterTypes)]
    local payload = UnitTemplates:getFighterPayload(era, aircraftType) or self.config.defaultPayload
    local skill = UnitTemplates:getRandomSkill()
    local liveryID = UnitTemplates:getRandomFighterLivery(aircraftType)
    local rulesOfEngagement = AI.Option.Air.val.ROE.WEAPON_FREE
    if self.state.holdFire then
        rulesOfEngagement = AI.Option.Air.val.ROE.WEAPON_HOLD
    end

    local groupID = IDs:getNextGroupID()
    local groupName = Names:interceptorGroup()
    local spawn = { x = airfield.position.x, y = airfield.position.y, alt = airfield.altitude }
    local targetPos = targetUnit:getPoint()
    -- Radians clockwise from north, toward the target
    local heading = math.atan2(targetPos.z - spawn.y, targetPos.x - spawn.x) % Measure.tau

    return {
        groupId = groupID,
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
        units = buildInterceptorUnits({
            flightSize = flightSize,
            groupID = groupID,
            groupName = groupName,
            aircraftType = aircraftType,
            skill = skill,
            liveryID = liveryID,
            payload = payload,
            spawn = spawn,
            heading = heading,
        }),
        route = buildInterceptRoute({
            airfield = airfield,
            targetPos = targetPos,
            rulesOfEngagement = rulesOfEngagement,
        }),
    }
end

---Start watching a new group's departure. Every unit is checked each
---`config.departureCheckInterval` until it is airborne or removed.
---@param groupData table Group table passed to coalition.addGroup
---@param airfield InterceptAirfield
---@param spawnTime number
function AirIntercept:watchDeparture(groupData, airfield, spawnTime)
    ---@type InterceptDeparture
    local departure = {
        groupName = groupData.name,
        airfieldName = airfield.name,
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

    BatchScheduler:repeatEvery({
        name = "checkDeparture",
        log = log.with({ group = groupName }),
        interval = self.config.departureCheckInterval,
        fn = function()
            return AirIntercept:checkDeparture(groupName)
        end,
    })
end

---Check each unit of a group that is still on the ground. Before any unit is
---airborne, the group is stuck when every unit has stalled; it is removed and
---its airfield closed, so the next intruder check launches from the next
---nearest open airfield. After that, a stalled unit is removed alone and the
---airfield stays open.
---@param groupName string
---@return boolean keepRunning false when no unit of the group is left on the ground
function AirIntercept:checkDeparture(groupName)
    local departure = self.state.departures[groupName]
    if not departure then
        return false
    end
    local config = self.config
    local now = timer.getTime()

    for unitName, watch in pairs(departure.units) do
        local unit = Unit.getByName(unitName)
        if not unit or not unit:isExist() then
            departure.units[unitName] = nil
            -- Free the slot; DCS may raise no event for a unit destroyed by
            -- another script
            self:releaseUnitNow(unitName)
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
    ---@type table<string, string>
    local stalledReasons = {}
    local stalledCount = 0
    local unitsOnGround = 0
    for unitName, watch in pairs(departure.units) do
        unitsOnGround = unitsOnGround + 1
        local timeout = watch.leftParking and config.departureStallTimeout or config.departureParkingTimeout
        local unitStalled = now - watch.anchorTime >= timeout
        if pastDeadline then
            stalledReasons[unitName] = "departureDeadline"
            stalledCount = stalledCount + 1
        elseif unitStalled then
            stalledReasons[unitName] = watch.leftParking and "stalledTaxiing" or "stalledAtParking"
            stalledCount = stalledCount + 1
        end
    end

    if unitsOnGround == 0 then
        self.state.departures[groupName] = nil
        return false
    end
    local allUnitsStalled = stalledCount == unitsOnGround
    if not departure.tookOff and allUnitsStalled then
        local reason = pastDeadline and "departureDeadline" or "allUnitsStalled"
        self:removeStuckGroup(groupName, departure, reason)
        return false
    end
    if departure.tookOff then
        for unitName, reason in pairs(stalledReasons) do
            self:removeStuckUnit(departure, unitName, reason)
        end
        if next(departure.units) == nil then
            self.state.departures[groupName] = nil
            return false
        end
    end
    return true
end

---Stop watching a unit that is airborne. The group's first airborne unit
---restarts the stall clock of the rest, which may have held for it.
---@param departure InterceptDeparture
---@param unitName string
---@param now number
function AirIntercept:markAirborne(departure, unitName, now)
    if not departure.units[unitName] then
        return
    end
    departure.units[unitName] = nil
    log.info("interceptor airborne", {
        group = departure.groupName,
        unit = unitName,
        airfield = departure.airfieldName,
        secondsAfterSpawn = math.floor(now - departure.spawnTime),
    })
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
    local unitName = safeUnitName(unit)
    if not unitName then
        return
    end
    local groupName = Names:interceptorGroupOf(unitName)
    local departure = groupName and self.state.departures[groupName]
    if departure then
        self:markAirborne(departure, unitName, timer.getTime())
    end
end

---Remove a group none of whose units got airborne, and close its airfield.
---@param groupName string
---@param departure InterceptDeparture
---@param reason string `departureDeadline` or `allUnitsStalled`
function AirIntercept:removeStuckGroup(groupName, departure, reason)
    self.state.departures[groupName] = nil
    local afState = self.state.airfieldState[departure.airfieldName]
    afState.closedUntil = timer.getTime() + self.config.airfieldClosedDuration
    log.warning("interceptor group stuck", {
        group = groupName,
        airfield = departure.airfieldName,
        reason = reason,
        secondsAfterSpawn = math.floor(timer.getTime() - departure.spawnTime),
        airfieldClosedSeconds = self.config.airfieldClosedDuration,
    })

    -- Free the slots before removal; DCS may raise no event for a destroyed group
    for unitName in pairs(departure.units) do
        self:releaseUnitNow(unitName)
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
---@param reason string `departureDeadline`, `stalledAtParking`, or `stalledTaxiing`
function AirIntercept:removeStuckUnit(departure, unitName, reason)
    departure.units[unitName] = nil
    log.warning("interceptor unit stuck", {
        group = departure.groupName,
        unit = unitName,
        airfield = departure.airfieldName,
        reason = reason,
        secondsAfterSpawn = math.floor(timer.getTime() - departure.spawnTime),
    })
    -- Free the slot before removal; DCS may raise no event for a destroyed unit
    self:releaseUnitNow(unitName)
    local unit = Unit.getByName(unitName)
    if unit and unit:isExist() then
        unit:destroy()
    end
end

AirIntercept.eventHandler = {}

---Pass DEAD, CRASH, UNIT_LOST, LAND, and TAKEOFF events to the unit handlers.
---@param event table
function AirIntercept.eventHandler:onEvent(event)
    local id = event.id
    local isLoss = id == world.event.S_EVENT_DEAD
        or id == world.event.S_EVENT_CRASH
        or id == world.event.S_EVENT_UNIT_LOST
    local isHandled = isLoss or id == world.event.S_EVENT_LAND or id == world.event.S_EVENT_TAKEOFF
    if not isHandled then
        return
    end

    local ok, err = pcall(function()
        if isLoss then
            local unitName = safeUnitName(event.initiator)
            if unitName then
                AirIntercept:handleUnitKilled(unitName)
            end
        elseif id == world.event.S_EVENT_LAND then
            AirIntercept:handleUnitLanded(event.initiator)
        elseif id == world.event.S_EVENT_TAKEOFF then
            AirIntercept:handleUnitTakeoff(event.initiator)
        end
    end)
    if not ok then
        log.error("event handler failed", { eventID = id, reason = tostring(err) })
    end
end

---Free the slot of a destroyed interceptor after a random delay in
---`AirIntercept:spawnCooldownRange()`, so that a replacement does not launch
---immediately. `AirIntercept:releaseUnitNow` frees the slots of landed and
---stuck interceptors without a delay.
---@param unitName string "<groupName>-<N>"
function AirIntercept:handleUnitKilled(unitName)
    local groupName = self:markUnitGone(unitName)
    if not groupName then
        return
    end

    local scale = self:cooldownScale()
    local delay = math.random(self:spawnCooldownRange(scale))
    log.info("interceptor destroyed", {
        group = groupName,
        unit = unitName,
        slotFreesInSeconds = delay,
    })
    ---@type InterceptSlotDelay
    local slotDelay = {
        groupName = groupName,
        startTime = timer.getTime(),
        duration = delay,
        scale = scale,
    }
    self.state.slotDelays[unitName] = slotDelay
    self:scheduleSlotRelease(unitName, slotDelay)
end

---Free the slot of an interceptor that landed, and remove the parked aircraft
---later. If the slot were not freed, interceptors that return to base would
---occupy their slots for the rest of the mission.
---@param unit Unit?
function AirIntercept:handleUnitLanded(unit)
    local LANDED_DESPAWN_DELAY_SECONDS = 60

    local unitName = safeUnitName(unit)
    local groupName = unitName and Names:interceptorGroupOf(unitName)
    if not unitName or not groupName then
        return
    end

    local groupLog = log.with({ group = groupName, unit = unitName })
    groupLog.info("interceptor landed")
    self:releaseUnitNow(unitName)

    timer.scheduleFunction(function()
        local landed = Unit.getByName(unitName)
        if landed and landed:isExist() then
            landed:destroy()
            groupLog.info("interceptor removed")
        end
    end, nil, timer.getTime() + LANDED_DESPAWN_DELAY_SECONDS)
end

---Free an interceptor's slot now, once per unit. Used for
---interceptors that landed or were removed.
---@param unitName string "<groupName>-<N>"
function AirIntercept:releaseUnitNow(unitName)
    local groupName = self:markUnitGone(unitName)
    if groupName then
        self:releaseSlot(groupName, unitName)
    end
end

---Mark an interceptor as gone, once per unit.
---@param unitName string "<groupName>-<N>"
---@return string? groupName nil if the unit is not an interceptor or is already gone
function AirIntercept:markUnitGone(unitName)
    local groupName = Names:interceptorGroupOf(unitName)
    if not groupName then
        return nil
    end

    -- One loss can raise DEAD, CRASH and UNIT_LOST, and a landed unit is
    -- counted on LAND before it is destroyed; count each unit only once
    if self.state.goneUnits[unitName] then
        return nil
    end
    self.state.goneUnits[unitName] = true
    return groupName
end

---Free a destroyed interceptor's slot when its delay ends, or now if it has
---ended. After a delay is shortened, this is called again, and the release
---scheduled earlier does nothing.
---@param unitName string "<groupName>-<N>"
---@param slotDelay InterceptSlotDelay
function AirIntercept:scheduleSlotRelease(unitName, slotDelay)
    local function release()
        if self.state.slotDelays[unitName] == slotDelay then
            self.state.slotDelays[unitName] = nil
            self:releaseSlot(slotDelay.groupName, unitName)
        end
    end

    local releaseTime = slotDelay.startTime + slotDelay.duration
    if releaseTime <= timer.getTime() then
        release()
    else
        timer.scheduleFunction(release, nil, releaseTime)
    end
end

---Decrement the group's active count, and stop tracking the group when all
---its units are gone.
---@param groupName string
---@param unitName string
function AirIntercept:releaseSlot(groupName, unitName)
    local group = self.state.groups[groupName]
    if not group then
        return
    end
    group.activeCount = group.activeCount - 1
    log.info("interceptor slot released", {
        unit = unitName,
        group = groupName,
        activeInterceptors = self:activeInterceptorCount(),
    })

    if group.activeCount <= 0 then
        self.state.groups[groupName] = nil
        log.info("interceptor group untracked", {
            group = groupName,
        })
    end
end

log.info("script loaded")
