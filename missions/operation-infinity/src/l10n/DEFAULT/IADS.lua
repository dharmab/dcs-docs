-- Integrated air defense system (IADS)
--
-- On Normal and Hard, long-range SAM sites operate under emission control
-- (EMCON). A site's radars remain off until cued, which denies early RWR
-- warning and anti-radiation missile (ARM) targeting. Rules, in priority
-- order:
--
-- 1. ARM defense: a site shuts down its radars when an ARM aimed at it is
--    within a randomized time to impact, and remains dark for a random period.
-- 2. Missile guidance: a site keeps radiating while its own missiles are in
--    flight.
-- 3. Cueing: a site radiates when an early warning radar (EWR) track is
--    within its cue range, or when ground observers report a low-altitude
--    aircraft near a target aerodrome.
-- 4. Autonomous operation: a site with no operational EWR nearby radiates at
--    random intervals.
--
-- SHORAD systems (SA-8, SA-15) are not under emission control and use default
-- DCS AI behavior. On the training difficulties, no site is under emission
-- control: SAM sites hold fire and leave their radars on.

-- Guard against multiple script loads
if _G.IADS then
    Logging:create("IADS").info("script already loaded")
    return
end

---Turns SAM site radars on and off with `Group:enableEmission`. Only site
---types with role "SAM" in `IADS.siteTypes` are registered.
---
---`IADS:update` runs on a timer. It collects cued targets, then calls
---`IADS:evaluateSite` for each site. `evaluateSite` checks four rules in
---order and applies the first that matches. A site that matches none is dark.
---
---1. HARM defense: `IADS:handleShot` tracks blue ARMs from `S_EVENT_SHOT`,
---   and `IADS:checkARM` darkens each site an ARM is aimed at.
---2. Guiding: `handleShot` records the site's own missiles. The site emits
---   while any of them exist.
---3. Cueing: `IADS:getEWRTargets` reads EWR radar detections, and
---   `IADS:getSpyTargets` adds spy reports. A spy report is the position of a
---   low-flying blue aircraft near a target aerodrome, as reported by ground
---   observers. It becomes a cued target after a random delay and expires
---   after a fixed time. A cued target within the site's cue range turns it
---   on.
---4. Autonomous: a site with no live EWR in range pulses its radar on a
---   random schedule (`IADS:updatePulse`).
IADS = {}

---@class IADSEWR
---@field pGroup VirtualGroup
---@field name string
---@field center Vec2
---@field alive boolean

---A SAM site under emission control.
---@class IADSSite
---@field pGroup VirtualGroup
---@field name string
---@field siteType string Key in `IADS.siteTypes`
---@field center Vec2
---@field maxRange number Meters
---@field cueRange number Meters
---@field autonomousRange number Meters
---@field alive boolean
---@field emitting boolean
---@field missiles Weapon[] Own missiles in flight
---@field lastCueTime number
---@field lastCueSource? string
---@field darkUntil number HARM dark period end time
---@field autonomous boolean
---@field pulseOnUntil? number End time of the current autonomous pulse
---@field nextPulseTime number

---@class TrackedARM
---@field weapon Weapon
---@field rolls table<IADSSite, number> Shutdown ETA roll per site
---@field triggered table<IADSSite, boolean> True once this ARM shut the site down

---@class CuedTarget: Vec2
---@field source "ewrCue"|"spyReport"

---@class SpyReport: Vec2
---@field activeAt number
---@field expiresAt number

IADS.config = {
    initialUpdateDelay = 5, -- Seconds before the first main update
    updateInterval = 10, -- Seconds between main updates
    harmUpdateInterval = 2, -- Seconds between ARM checks while an ARM is in flight
    ewrDetectionRange = 250000, -- 250 km: a site with no live EWR this close runs autonomously
    cueRangeFraction = 0.75, -- Fraction of max range at which EWR/spy cues turn a site on
    autonomousRangeFraction = 0.5, -- Fraction of max range at which a pulsing site holds on its own track
    cueHoldTime = 20, -- Seconds a site stays on after its last cue (hysteresis)
    autonomousTrackHoldTime = 20, -- Seconds a pulsing site stays on after its own radar's last track
    harmCone = math.rad(15), -- Half-angle of the cone around an ARM's velocity vector (radians)
    harmMinSpeed = 50, -- Below this horizontal speed (m/s) an ARM's heading is meaningless
    harmShutdownETAMin = 30, -- Seconds before impact: shutdown ETA range
    harmShutdownETAMax = 60,
    darkPeriodMin = 60, -- Seconds a site stays dark after a HARM shutdown
    darkPeriodMax = 180,
    pulseOnMin = 10, -- Autonomous pulse on duration (seconds)
    pulseOnMax = 20,
    pulseOffMin = 90, -- Autonomous pulse off duration (seconds)
    pulseOffMax = 240,
    spyCycleMin = 120, -- Seconds between spy report cycles
    spyCycleMax = 240,
    spyDelayMin = 20, -- Seconds before a spy report reaches the IADS
    spyDelayMax = 40,
    spyReportDuration = 60, -- Seconds a spy report stays a cued target
    spyMinAltitudeAGL = 100 * Measure.foot,
    spyMaxAltitudeAGL = 5000 * Measure.foot,
    spyTerritoryRadius = 60000, -- 60 km around each target aerodrome
}

---Site types keyed by the samCounts key. maxRange is the launcher ThreatRange
---from Quaggles' DCS Lua datamine (DCS 2.9.27). role "SAM" sites are under
---emission control; role "SHORAD" sites stay on DCS default AI. Sites with
---hasPointDefense get a SHORAD site of the era's `UnitTemplates.PointDefense`
---type 1-3 km away at generation.
---@type table<string, { role: "SAM"|"SHORAD", maxRange?: number, hasPointDefense?: boolean }>
IADS.siteTypes = {
    SA2 = { role = "SAM", maxRange = 43000 },
    SA3 = { role = "SAM", maxRange = 18000, hasPointDefense = true },
    SA5 = { role = "SAM", maxRange = 255000, hasPointDefense = true },
    SA6 = { role = "SAM", maxRange = 25000, hasPointDefense = true },
    SA10 = { role = "SAM", maxRange = 120000, hasPointDefense = true },
    SA11 = { role = "SAM", maxRange = 50000, hasPointDefense = true },
    SA8 = { role = "SHORAD" },
    SA15 = { role = "SHORAD" },
}

IADS.state = {
    enabled = false,
    ---@type IADSEWR[]
    ewrs = {},
    ---@type IADSSite[]
    samSites = {},
    ---Spawned group name -> SAM site
    ---@type table<string, IADSSite>
    sitesByGroupName = {},
    ---@type TrackedARM[]
    trackedARMs = {},
    harmLoopRunning = false,
    ---@type Vec2[]
    spyAerodromes = {},
    ---@type SpyReport[]
    spyReports = {},
    nextSpyReportTime = 0,
    ---Cued targets from the last main update
    ---@type CuedTarget[]
    cuedTargets = {},
}

local log = Logging:create("IADS")

---Register an EWR whose radar detections cue SAM sites.
---@param pGroup VirtualGroup Returned by `Virtualization:registerPermanentGroup`. The live group name (`pGroup.spawnedGroupName`) is resolved at lookup time.
function IADS:registerEWR(pGroup)
    self.state.ewrs[#self.state.ewrs + 1] = {
        pGroup = pGroup,
        name = pGroup.name,
        center = pGroup.center,
        alive = true,
    }
    log.debug("EWR registered", { site = pGroup.name })
end

---Register a SAM site for emission control.
---@param pGroup VirtualGroup Returned by `Virtualization:registerPermanentGroup`
---@param siteType string Key in `IADS.siteTypes`
---@return IADSSite? samSite nil if the site type is not under emission control
function IADS:registerSAMSite(pGroup, siteType)
    local typeData = self.siteTypes[siteType]
    if not typeData or typeData.role ~= "SAM" then
        log.debug("site not under emission control", {
            site = pGroup.name,
            siteType = siteType,
        })
        return nil
    end

    local samSite = {
        pGroup = pGroup,
        name = pGroup.name,
        siteType = siteType,
        center = pGroup.center,
        maxRange = typeData.maxRange,
        cueRange = typeData.maxRange * self.config.cueRangeFraction,
        autonomousRange = typeData.maxRange * self.config.autonomousRangeFraction,
        alive = true,
        emitting = false,
        missiles = {}, -- Own missiles in flight
        lastCueTime = -math.huge,
        lastCueSource = nil,
        darkUntil = 0,
        autonomous = false,
        pulseOnUntil = nil,
        nextPulseTime = 0,
    }

    self.state.samSites[#self.state.samSites + 1] = samSite
    log.debug("SAM site registered", {
        site = pGroup.name,
        siteType = siteType,
        cueRangeMeters = math.floor(samSite.cueRange),
        autonomousRangeMeters = math.floor(samSite.autonomousRange),
    })

    return samSite
end

---@param pGroup VirtualGroup
---@return Group? group The live DCS group, or nil if it is dead
local function getLiveGroup(pGroup)
    if not pGroup.spawnedGroupName then
        return nil
    end
    local group = Group.getByName(pGroup.spawnedGroupName)
    if not group or not group:isExist() or group:getSize() == 0 then
        return nil
    end
    return group
end

---@param object Unit|Weapon|nil A detected object
---@return boolean
local function isBlueAircraft(object)
    if not object or not object:isExist() then
        return false
    end
    -- Detections include weapons, whose getDesc().category is a Weapon.Category
    -- value that can equal a Unit.Category value
    local objectIsUnit = object:getCategory() == Object.Category.UNIT
    if not objectIsUnit then
        return false
    end
    if object:getCoalition() ~= coalition.side.BLUE then
        return false
    end
    local category = object:getDesc().category
    return category == Unit.Category.AIRPLANE or category == Unit.Category.HELICOPTER
end

---Turn the site's radar on or off, and log the change.
---@param samSite IADSSite
---@param active boolean
---@param reason string Written to the log
function IADS:setEmission(samSite, active, reason)
    if samSite.emitting == active then
        return
    end

    local group = getLiveGroup(samSite.pGroup)
    if not group then
        return
    end

    group:enableEmission(active)
    samSite.emitting = active
    log.info("radar emission changed", {
        site = samSite.name,
        spawnedGroup = samSite.pGroup.spawnedGroupName,
        emitting = active,
        reason = reason,
    })
end

---Rule 1 (HARM defense): roll the ARM time to impact at which a site shuts
---down.
---@return number eta Seconds
function IADS:rollShutdownETA()
    local min = self.config.harmShutdownETAMin
    local spread = self.config.harmShutdownETAMax - min
    local r = math.random()
    return min + spread * (1 - r * r)
end

---Rule 1 (HARM defense): track an ARM in flight, and start the HARM loop if
---it is not running.
---@param weapon Weapon
function IADS:trackARM(weapon)
    self.state.trackedARMs[#self.state.trackedARMs + 1] = {
        weapon = weapon,
        rolls = {}, -- SAM site -> shutdown ETA roll
        triggered = {}, -- SAM site -> true once this ARM shut it down
    }
    log.info("ARM tracked", {
        weaponType = weapon:getTypeName(),
        armsInFlight = #self.state.trackedARMs,
    })

    if not self.state.harmLoopRunning then
        self.state.harmLoopRunning = true
        log.info("HARM loop started")
        BatchScheduler:repeatEvery({
            name = "harmLoop",
            log = log,
            interval = self.config.harmUpdateInterval,
            fn = function()
                return IADS:updateARMs()
            end,
        })
    end
end

---Rule 1 (HARM defense): turn the site's radar off for a random dark period.
---@param samSite IADSSite
---@param now number
---@param reason string Written to the log
function IADS:startDarkPeriod(samSite, now, reason)
    local darkUntil = now + Spatial:randomBetween(self.config.darkPeriodMin, self.config.darkPeriodMax)
    if darkUntil > samSite.darkUntil then
        samSite.darkUntil = darkUntil
    end
    log.info("dark period started", {
        site = samSite.name,
        darkSeconds = math.floor(samSite.darkUntil - now),
        reason = reason,
    })
    self:setEmission(samSite, false, reason)
end

---Rule 1 (HARM defense): check whether an ARM is aimed at one site and start a
---dark period once its time to impact drops below the site's rolled ETA.
---@param arm TrackedARM
---@param samSite IADSSite
---@param pos Vec3
---@param vel Vec3
---@param speed number Horizontal m/s
---@param cosCone number Cosine of the HARM cone half-angle
---@param now number
local function checkARMAgainstSite(arm, samSite, pos, vel, speed, cosCone, now)
    if not samSite.alive then
        return
    end

    local dx = samSite.center.x - pos.x
    local dy = samSite.center.y - pos.z
    local distance = math.sqrt(dx * dx + dy * dy)
    if distance == 0 then
        return
    end

    local cosAngle = (dx * vel.x + dy * vel.z) / (distance * speed)
    if cosAngle < cosCone then
        return
    end

    local eta = distance / speed
    local roll = arm.rolls[samSite]
    if not roll then
        roll = IADS:rollShutdownETA()
        arm.rolls[samSite] = roll
        log.info("ARM aimed at site", {
            site = samSite.name,
            etaSeconds = math.floor(eta),
            shutdownETASeconds = math.floor(roll),
        })
    end

    if not arm.triggered[samSite] and eta <= roll then
        arm.triggered[samSite] = true
        IADS:startDarkPeriod(samSite, now, "harmETA")
    end
end

---Rule 1 (HARM defense): start a dark period at each live site the ARM is
---aimed at, once its time to impact drops below the site's rolled ETA.
---@param arm TrackedARM
---@param now number
function IADS:checkARM(arm, now)
    local pos = arm.weapon:getPoint()
    local vel = arm.weapon:getVelocity()
    -- Horizontal geometry only: HARMs loft, so the 3D velocity points high early on
    local speed = math.sqrt(vel.x * vel.x + vel.z * vel.z)
    if speed < self.config.harmMinSpeed then
        return
    end

    local cosCone = math.cos(self.config.harmCone)

    for _, samSite in ipairs(self.state.samSites) do
        checkARMAgainstSite(arm, samSite, pos, vel, speed, cosCone, now)
    end
end

---Rule 1 (HARM defense): check every ARM in flight.
---@return boolean keepRunning False when no ARMs remain in flight
function IADS:updateARMs()
    local now = timer.getTime()
    local remaining = {}

    for _, arm in ipairs(self.state.trackedARMs) do
        if arm.weapon:isExist() then
            remaining[#remaining + 1] = arm
            self:checkARM(arm, now)
        end
    end
    self.state.trackedARMs = remaining

    if #remaining == 0 then
        self.state.harmLoopRunning = false
        log.info("HARM loop stopped")
        return false
    end

    return true
end

---Rule 2 (keep guiding): remove the site's missiles that are no longer in flight.
---@param samSite IADSSite
local function pruneMissiles(samSite)
    local remaining = {}
    for _, weapon in ipairs(samSite.missiles) do
        if weapon:isExist() then
            remaining[#remaining + 1] = weapon
        end
    end
    samSite.missiles = remaining
end

---Rule 3 (cueing): append radar detections from all live EWRs, without
---duplicates.
---@param cuedTargets CuedTarget[] Appended to
function IADS:getEWRTargets(cuedTargets)
    local seen = {}
    for _, ewr in ipairs(self.state.ewrs) do
        if ewr.alive then
            local group = getLiveGroup(ewr.pGroup)
            if not group then
                ewr.alive = false
                log.info("EWR destroyed", { site = ewr.name })
            else
                local targets = group:getController():getDetectedTargets(Controller.Detection.RADAR)
                for _, target in ipairs(targets) do
                    local object = target.object
                    if isBlueAircraft(object) then
                        local id = object:getID()
                        if not seen[id] then
                            seen[id] = true
                            local pos = Spatial:toVec2(object:getPoint())
                            cuedTargets[#cuedTargets + 1] = { x = pos.x, y = pos.y, source = "ewrCue" }
                        end
                    end
                end
            end
        end
    end
end

---@param pos Vec2
---@param aerodromes Vec2[]
---@param radius number Meters
---@return boolean
local function isInSpyTerritory(pos, aerodromes, radius)
    for _, aerodrome in ipairs(aerodromes) do
        if Spatial:getDistance2D(pos, aerodrome) < radius then
            return true
        end
    end
    return false
end

---Rule 3 (cueing): civilians with phones report low-flying blue aircraft near
---the target aerodromes. Each report becomes active after a random delay.
---@param now number
function IADS:runSpyCycle(now)
    local aerodromes = self.state.spyAerodromes
    local reported = 0

    for _, category in ipairs({ Group.Category.AIRPLANE, Group.Category.HELICOPTER }) do
        for _, group in ipairs(coalition.getGroups(coalition.side.BLUE, category)) do
            for _, unit in ipairs(group:getUnits()) do
                if unit:isExist() and unit:inAir() then
                    local pos = unit:getPoint()
                    local pos2D = Spatial:toVec2(pos)
                    local agl = pos.y - land.getHeight(pos2D)
                    local inSpyAltitude = agl >= self.config.spyMinAltitudeAGL and agl < self.config.spyMaxAltitudeAGL
                    if inSpyAltitude and isInSpyTerritory(pos2D, aerodromes, self.config.spyTerritoryRadius) then
                        local activeAt = now + Spatial:randomBetween(self.config.spyDelayMin, self.config.spyDelayMax)
                        self.state.spyReports[#self.state.spyReports + 1] = {
                            x = pos2D.x,
                            y = pos2D.y,
                            activeAt = activeAt,
                            expiresAt = activeAt + self.config.spyReportDuration,
                        }
                        reported = reported + 1
                    end
                end
            end
        end
    end

    local spyLog = reported > 0 and log.info or log.debug
    spyLog("spy cycle completed", { reported = reported })
end

---Rule 3 (cueing): run a spy cycle when one is due, then append active spy
---reports and drop expired ones.
---@param now number
---@param cuedTargets CuedTarget[] Appended to
function IADS:getSpyTargets(now, cuedTargets)
    if now >= self.state.nextSpyReportTime then
        self:runSpyCycle(now)
        self.state.nextSpyReportTime = now + Spatial:randomBetween(self.config.spyCycleMin, self.config.spyCycleMax)
    end

    local remaining = {}
    for _, report in ipairs(self.state.spyReports) do
        if now < report.expiresAt then
            remaining[#remaining + 1] = report
            if now >= report.activeAt then
                cuedTargets[#cuedTargets + 1] = { x = report.x, y = report.y, source = "spyReport" }
            end
        end
    end
    self.state.spyReports = remaining
end

---@param samSite IADSSite
---@param cuedTargets CuedTarget[]
---@return string? source Source of the first cued target inside the site's cue range
local function findCue(samSite, cuedTargets)
    for _, target in ipairs(cuedTargets) do
        if Spatial:getDistance2D(target, samSite.center) < samSite.cueRange then
            return target.source
        end
    end
    return nil
end

---Rule 4 (autonomous fallback): a site with no live EWR within
---`config.ewrDetectionRange` runs autonomously.
---@param samSite IADSSite
---@return boolean
function IADS:hasLiveEWRNear(samSite)
    for _, ewr in ipairs(self.state.ewrs) do
        if ewr.alive and Spatial:getDistance2D(ewr.center, samSite.center) < self.config.ewrDetectionRange then
            return true
        end
    end
    return false
end

---@param samSite IADSSite
---@param group Group The site's live group
---@return boolean tracking True when the site's own radar tracks a blue aircraft inside autonomous range
local function ownRadarHasTarget(samSite, group)
    local targets = group:getController():getDetectedTargets(Controller.Detection.RADAR)
    for _, target in ipairs(targets) do
        local object = target.object
        if isBlueAircraft(object) then
            local pos = Spatial:toVec2(object:getPoint())
            if Spatial:getDistance2D(pos, samSite.center) < samSite.autonomousRange then
                return true
            end
        end
    end
    return false
end

---Rule 4 (autonomous fallback): turn the radar on for a random pulse, and
---re-evaluate the site when the pulse ends.
---@param samSite IADSSite
---@param now number
function IADS:startPulse(samSite, now)
    local pulseOnUntil = now + Spatial:randomBetween(self.config.pulseOnMin, self.config.pulseOnMax)
    samSite.pulseOnUntil = pulseOnUntil
    self:setEmission(samSite, true, "autonomousPulse")

    -- Pulses are shorter than the main loop, so end them on their own timer
    timer.scheduleFunction(function()
        if samSite.pulseOnUntil == pulseOnUntil then
            local ok, err = pcall(function()
                IADS:evaluateSite(samSite, timer.getTime(), IADS.state.cuedTargets)
            end)
            if not ok then
                log.error("pulse end failed", { site = samSite.name, reason = tostring(err) })
            end
        end
        return nil
    end, nil, pulseOnUntil)
end

---Rule 4 (autonomous fallback): continue, extend, end, or start a pulse. A
---pulse is extended while the site's own radar tracks a target.
---@param samSite IADSSite
---@param group Group The site's live group
---@param now number
function IADS:updatePulse(samSite, group, now)
    if samSite.pulseOnUntil then
        if now < samSite.pulseOnUntil then
            self:setEmission(samSite, true, "autonomousPulse")
            return
        end
        if ownRadarHasTarget(samSite, group) then
            samSite.pulseOnUntil = now + self.config.autonomousTrackHoldTime
            log.info("pulse held", { site = samSite.name })
            self:setEmission(samSite, true, "autonomousTrack")
            return
        end
        samSite.pulseOnUntil = nil
        samSite.nextPulseTime = now + Spatial:randomBetween(self.config.pulseOffMin, self.config.pulseOffMax)
        self:setEmission(samSite, false, "pulseOver")
        return
    end

    if now >= samSite.nextPulseTime then
        self:startPulse(samSite, now)
        return
    end

    self:setEmission(samSite, false, "betweenPulses")
end

---Apply the emission control rules to a site, in priority order.
---@param samSite IADSSite
---@param now number
---@param cuedTargets CuedTarget[]
function IADS:evaluateSite(samSite, now, cuedTargets)
    if not samSite.alive then
        return
    end

    local group = getLiveGroup(samSite.pGroup)
    if not group then
        samSite.alive = false
        samSite.emitting = false
        log.info("SAM site destroyed", { site = samSite.name })
        return
    end

    -- Rule 1: HARM dark period
    if now < samSite.darkUntil then
        self:setEmission(samSite, false, "harmDarkPeriod")
        return
    end

    -- Rule 2: own missiles in flight
    pruneMissiles(samSite)
    if #samSite.missiles > 0 then
        self:setEmission(samSite, true, "guiding")
        return
    end

    -- Rule 3: EWR and spy cues, with hysteresis
    local cueSource = findCue(samSite, cuedTargets)
    if cueSource then
        samSite.lastCueTime = now
        samSite.lastCueSource = cueSource
    end
    if now - samSite.lastCueTime < self.config.cueHoldTime then
        self:setEmission(samSite, true, samSite.lastCueSource)
        return
    end

    -- Rule 4: autonomous fallback
    local autonomous = not self:hasLiveEWRNear(samSite)
    if autonomous ~= samSite.autonomous then
        samSite.autonomous = autonomous
        if autonomous then
            samSite.pulseOnUntil = nil
            samSite.nextPulseTime = now + Spatial:randomBetween(self.config.pulseOffMin, self.config.pulseOffMax)
            log.info("site autonomous", {
                site = samSite.name,
                ewrDetectionRangeMeters = self.config.ewrDetectionRange,
            })
        end
    end
    if autonomous then
        self:updatePulse(samSite, group, now)
        return
    end

    self:setEmission(samSite, false, "noCue")
end

---Collect cued targets and evaluate every site.
function IADS:update()
    local now = timer.getTime()

    local cuedTargets = {}
    self:getEWRTargets(cuedTargets)
    self:getSpyTargets(now, cuedTargets)
    self.state.cuedTargets = cuedTargets

    for _, samSite in ipairs(self.state.samSites) do
        self:evaluateSite(samSite, now, cuedTargets)
    end
end

IADS.eventHandler = {}

---Pass SHOT events to `IADS:handleShot`.
---@param event table
function IADS.eventHandler:onEvent(event)
    if event.id ~= world.event.S_EVENT_SHOT or not event.weapon or not event.initiator then
        return
    end

    local ok, err = pcall(function()
        IADS:handleShot(event.initiator, event.weapon)
    end)
    if not ok then
        log.error("shot event failed", { reason = tostring(err) })
    end
end

---Track blue ARMs (rule 1) and missiles fired by SAM sites (rule 2).
---@param initiator Unit
---@param weapon Weapon
function IADS:handleShot(initiator, weapon)
    if weapon:getDesc().guidance == Weapon.GuidanceType.RADAR_PASSIVE then
        if initiator:getCoalition() == coalition.side.BLUE then
            self:trackARM(weapon)
        end
        return
    end

    local group = initiator:getGroup()
    if not group then
        return
    end
    local samSite = self.state.sitesByGroupName[group:getName()]
    if samSite then
        samSite.missiles[#samSite.missiles + 1] = weapon
        log.info("SAM fired", {
            site = samSite.name,
            weaponType = weapon:getTypeName(),
            missilesInFlight = #samSite.missiles,
        })
        self:setEmission(samSite, true, "guiding")
    end
end

---Start emission control. Without this call, sites use DCS default AI. Call after
---Virtualization has spawned the permanent groups, so spawnedGroupName is set
---for every registered site and EWR. Runs once.
---@param spyAerodromes? Vec2[] Target aerodrome positions for spy reports
function IADS:enable(spyAerodromes)
    if self.state.enabled then
        log.warning("already enabled")
        return
    end

    self.state.enabled = true
    self.state.spyAerodromes = spyAerodromes or {}
    log.info("emission control enabled", {
        samSites = #self.state.samSites,
        ewrs = #self.state.ewrs,
        spyAerodromes = #self.state.spyAerodromes,
    })

    -- Alarm state RED keeps tracks, so a site fires as soon as it emits
    for _, samSite in ipairs(self.state.samSites) do
        local group = getLiveGroup(samSite.pGroup)
        if group then
            self.state.sitesByGroupName[samSite.pGroup.spawnedGroupName] = samSite
            group:getController():setOption(AI.Option.Ground.id.ALARM_STATE, AI.Option.Ground.val.ALARM_STATE.RED)
            group:enableEmission(false)
            samSite.emitting = false
        else
            samSite.alive = false
            log.warning("SAM site not spawned", {
                site = samSite.name,
            })
        end
    end

    local firstSpyCycleDelay = Spatial:randomBetween(self.config.spyCycleMin, self.config.spyCycleMax)
    self.state.nextSpyReportTime = timer.getTime() + firstSpyCycleDelay

    world.addEventHandler(self.eventHandler)

    BatchScheduler:repeatEvery({
        name = "update",
        log = log,
        interval = self.config.updateInterval,
        firstDelay = self.config.initialUpdateDelay,
        fn = function()
            IADS:update()
        end,
    })
end

log.info("script loaded")
