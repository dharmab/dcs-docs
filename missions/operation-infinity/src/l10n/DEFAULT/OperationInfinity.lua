-- Operation Infinity main script
--
-- Generates a randomized battlefield for each session. Players select a
-- difficulty, an era, and a target area in the F10 Mission Settings menu, and
-- can optionally restrict weapons to the era. When the difficulty, era, and
-- target area are selected, the menu is removed and the battlefield is
-- generated.
--
-- After generation, the F10 map shows the target aerodromes, the FEBA, and
-- hint circles around targets and armor concentrations. A message lists the
-- target aerodromes with their MGRS coordinates.

-- Guard against multiple script loads (belt-and-suspenders with trigger flag)
if _G.OperationInfinity then
    Logging:create("OperationInfinity").info("script already loaded")
    return
end

---Main mission script: F10 menu, battlefield orchestration, and coordinate display.
OperationInfinity = {}

---@class SupportAircraft
---@field name string Group name in the mission file
---@field altitude number Meters MSL
---@field ias number Indicated airspeed, m/s
---@field tankerType? string

---Race-Track orbit geometry for a support aircraft.
---@class SupportOrbit
---@field arcp Vec2 Forward end of the hot leg
---@field legStart Vec2 Rear end of the hot leg
---@field hotLegDir number Radians
---@field legLength number Meters

---Center of a target placed by BattlefieldGeneration.
---@class PlacedTarget: Vec2
---@field isApproachRoute boolean

---What a difficulty level changes. The era sets the equipment.
---@class DifficultySettings
---@field label string
---@field description string Shown after the label in the F10 menu
---@field groundHoldsFire boolean Ground targets and air defenses never shoot
---@field interceptors "none"|"holdFire"|"engage"
---@field veryHardSAMs boolean False replaces the types in `UnitTemplates.VeryHardSAMSubstitutes`

local scenario = Scenarios.selected

OperationInfinity.config = {
    homeAirbase = scenario.homeAirbase,
    playtimeMenu = scenario.playtimeMenu,
    aerodromeRegions = scenario.aerodromeRegions,
    supportRacetracks = scenario.supportRacetracks,

    ---@type table<string, DifficultySettings>
    difficulties = {
        TrainingAirToGround = {
            label = "Training (A2G)",
            description = "Ground targets hold fire. Interceptors do not spawn.",
            groundHoldsFire = true,
            interceptors = "none",
            veryHardSAMs = false,
        },
        TrainingAirToAir = {
            label = "Training (A2A)",
            description = "Ground targets hold fire. Interceptors spawn but hold fire.",
            groundHoldsFire = true,
            interceptors = "holdFire",
            veryHardSAMs = false,
        },
        Normal = {
            label = "Normal",
            description = "Enemies are active. Certain long-range SAMs are disabled.",
            groundHoldsFire = false,
            interceptors = "engage",
            veryHardSAMs = false,
        },
        Hard = {
            label = "Hard",
            description = "Enemies are active. All SAMs are enabled.",
            groundHoldsFire = false,
            interceptors = "engage",
            veryHardSAMs = true,
        },
    },
    difficultyMenuOrder = { "TrainingAirToGround", "TrainingAirToAir", "Normal", "Hard" },

    -- F10 menu labels of the eras
    ---@type table<Era, string>
    eraLabels = {
        Seventies = "1960s-1970s",
        Eighties = "1980s",
        PostColdWar = "Post Cold War",
    },
    eraMenuOrder = { "Seventies", "Eighties", "PostColdWar" },

    -- F10 menu labels of the available weapons
    ---@type table<"all"|"era", string>
    availableWeaponsLabels = {
        all = "All Weapons",
        era = "Era Approximate Weapons",
    },
    availableWeaponsMenuOrder = { "all", "era" },

    -- Ground unit budget. The scripting engine becomes unreliable above about
    -- 1000 units (docs/wisdom.md), and aircraft, ships, and weapons also count.
    maxSpawnedUnits = 600,
    -- Part of maxSpawnedUnits held back for permanent air defense groups,
    -- which are generated after the virtualized target groups
    airDefenseUnitReserve = 100,

    -- Mission time limit (seconds)
    missionDuration = 8 * Measure.hour,
    missionWarnings = {
        { remaining = 1 * Measure.hour, text = "1 hour" },
        { remaining = 30 * Measure.minute, text = "30 minutes" },
        { remaining = 15 * Measure.minute, text = "15 minutes" },
        { remaining = 10 * Measure.minute, text = "10 minutes" },
        { remaining = 5 * Measure.minute, text = "5 minutes" },
    },
    missionEndFlag = "MISSION_TIME_EXPIRED",

    -- Battlefield spawning distances from aerodromes
    battlefieldDistance = {
        min = 10 * Measure.nauticalMile, -- 10 nm
        max = 40 * Measure.nauticalMile, -- 40 nm
    },

    -- Enemy fighter response (AirIntercept). Airborne players within
    -- targetRadius of a target or frontline platoon draw interceptors, unless
    -- they are inside the range of an ISAF SAM launcher.
    airIntercept = {
        -- Covers BVR missile and stand-off weapon launch ranges
        targetRadius = 40 * Measure.nauticalMile,
        -- Meters, by unit type: ThreatRange in Quaggles' DCS Lua Datamine
        -- (_G/db/Units/Cars/Car/Patriot ln.lua and NASAMS_LN_C.lua)
        launcherRanges = {
            ["Patriot ln"] = 100000,
            ["NASAMS_LN_C"] = 15000,
        },
        -- Players flying toward an Erusean airfield draw interceptors at this
        -- distance from it, before they reach a target. Shorter in regions
        -- where a support aircraft's ARCP is near the airfields, so players
        -- are at least supportSeparation past the ARCP first. Otherwise,
        -- players who are refueling would draw interceptors to the tankers.
        maxRaidRange = 150 * Measure.nauticalMile,
        supportSeparation = 20 * Measure.nauticalMile,
    },

    -- Frontline generation parameters
    frontline = {
        platoonSpacingMin = 2 * Measure.nauticalMile, -- 2 nm (minimum between platoons)
        platoonSpacingMax = 8 * Measure.nauticalMile, -- 8 nm (maximum between platoons)
        platoonCountMin = 4, -- Minimum platoons along frontline
        platoonCountMax = 8, -- Maximum platoons along frontline
        -- The line bends as the sum of curveWaveCount sine waves along its
        -- axis, each with a random amplitude, wavelength, and phase
        curveWaveCount = 2,
        curveAmplitudeMin = 500, -- Meters toward or away from the enemy, per wave
        curveAmplitudeMax = 3000,
        curveWavelengthMin = 25000, -- Meters along the axis
        curveWavelengthMax = 70000,
        wobbleMax = 800, -- Max random offset of each platoon off the curve
        -- Max rotation of each engagement off the curve's local normal
        engagementSkewMax = math.rad(25),
        terrainSearchRadius = 1000, -- Search radius for flat terrain
        engagementDistanceMin = 300, -- Minimum meters between opposing platoons
        engagementDistanceMax = 1000, -- Maximum meters between opposing platoons
        fireOffset = 300, -- Meters offset for FireAtPoint (fire past enemies, not at them)
        fireTargetWanderInterval = 15, -- Seconds between target position updates
        fireTargetWanderRadius = 150, -- Meters to randomly wander fire targets
        enemyPlatoonsMin = 2, -- Min enemy platoons per friendly platoon
        enemyPlatoonsMax = 3, -- Max enemy platoons per friendly platoon
        enemySpreadRadius = 150, -- Mean meters to spread enemy platoons around engagement area
    },

    -- Behind-lines targets (normal frontline operations)
    behindLines = {
        convoyCount = { 3, 5 }, -- Min/max convoys
        artilleryCount = { 3, 5 }, -- Min/max artillery batteries
        -- Artillery is kept at least this far behind the frontline curve, out
        -- of ISAF direct fire. Each battery type's depth behind the platoon
        -- it shells is in UnitTemplates.ArtilleryBatteries.
        artilleryMinBehindFrontline = 2 * Measure.nauticalMile,
        patrolCount = { 16, 22 }, -- Min/max patrol groups (scattered small groups)
        depotCount = { 3, 5 }, -- Supply depots in the rear area
        -- Depots are placed between a target aerodrome and this far behind
        -- the frontline (min/max meters)
        depotRearOffset = { 2 * Measure.nauticalMile, 5 * Measure.nauticalMile },
        -- Encampments are placed like depots
        encampmentCount = { 1, 2 },
        -- Repair points are this far behind a random frontline platoon
        -- (min/max meters), and no closer to the front than artillery
        repairPointCount = { 1, 2 },
        repairPointRearOffset = { 2 * Measure.nauticalMile, 4 * Measure.nauticalMile },
    },

    -- Deep strike targets (noFrontline regions like Tbilisi)
    -- More logistics and defense targets to compensate for no frontline
    deepStrike = {
        convoyCount = { 6, 10 }, -- More logistics convoys
        artilleryCount = { 4, 6 }, -- More artillery
        patrolCount = { 24, 32 }, -- More scattered patrols
        depotCount = { 3, 5 }, -- Supply depots
        fuelTankCount = { 4, 8 }, -- Fuel storage
        encampmentCount = { 1, 2 },
        repairPointCount = { 1, 2 },
    },

    -- F10 map hints for groups registered with a hint label (artillery, depots,
    -- encampments, repair points, fuel storage). Each hint is a circle of this
    -- radius placed so the target is inside it but off center. Removed when the
    -- group is destroyed.
    targetHints = {
        radius = 1500,
        -- The target is at most this fraction of the radius from the circle
        -- center, leaving room for the group's own spread inside the circle
        maxOffsetFraction = 0.8,
    },

    -- F10 map circles over the frontline where Erusea platoons are massed:
    -- one per ISAF platoon facing at least minPlatoons of them. The circle
    -- holds every unit of those platoons, centered off their middle so it
    -- shows the general area only. Removed when all of them are destroyed.
    enemyConcentrations = {
        minPlatoons = 2,
        radius = 1500,
        -- The circle center is at most this fraction of the slack (radius
        -- minus the buildup's own extent) from the middle of the buildup
        maxOffsetFraction = 0.8,
        label = "ARMOR",
    },

    -- Approach route targets - enemies along flight path to deep strike zones
    -- Only applies to regions with noFrontline = true
    approachRoute = {
        -- Minimum distance from the home airbase - safe zone (no approach route targets)
        safeZoneRadius = 120 * Measure.nauticalMile, -- 120 nm
        -- Waypoints as fraction of distance from the home airbase to target centroid
        -- Start at 0.82 to respect 120 nm safe zone
        waypointFractions = { 0.82, 0.88, 0.94 },
        -- Radius around each waypoint for target placement
        waypointRadius = 12000,
        -- Target counts per waypoint
        targetsPerWaypoint = {
            patrolCount = { 3, 5 },
            armorCount = { 1, 2 },
            convoyCount = { 0, 1 },
            checkpointCount = { 1, 2 },
        },
        -- Lateral offset from the approach corridor in meters. Positive is to
        -- the right of the route as seen from the home airbase.
        corridorOffsetMin = -8000,
        corridorOffsetMax = 8000,
    },

    -- Each support aircraft's track is shifted this far right of the previous
    -- one; altitude blocks keep them apart where the ovals overlap
    supportTrackSpacing = 5000,

    -- Support aircraft group names, orbit altitudes (meters MSL) and target
    -- indicated airspeeds (m/s). The Orbit task takes TAS in m/s, which is
    -- derived at runtime from IAS and altitude (see indicatedToTrueAirspeed).
    -- Each aircraft gets its own altitude block; no per-index offset is added.
    ---@type SupportAircraft[]
    supportAircraft = {
        -- In-game E-3A AWACS, datalink only, no voice
        { name = "Magic", altitude = 30000 * Measure.foot, ias = 280 * Measure.knot },
        -- Tanker radio and TACAN are read from the group in the mission file
        { name = "Texaco", altitude = 20000 * Measure.foot, ias = 280 * Measure.knot, tankerType = "boom" },
        { name = "Arco", altitude = 18000 * Measure.foot, ias = 250 * Measure.knot, tankerType = "drogue" },
        { name = "Shell", altitude = 15000 * Measure.foot, ias = 200 * Measure.knot, tankerType = "slow boom" },
    },

    -- SAM site counts by era (min/max). Very hard SAMs are replaced by easier
    -- types on every difficulty but Hard (see
    -- UnitTemplates.VeryHardSAMSubstitutes).
    ---@type table<Era, table<string, integer[]>>
    samCounts = {
        Seventies = {
            SA2 = { 0, 1 },
            SA3 = { 1, 2 },
            SA5 = { 1, 1 },
            SA6 = { 0, 1 },
            SA8 = { 1, 2 },
        },
        Eighties = {
            SA2 = { 0, 1 },
            SA3 = { 1, 1 },
            SA6 = { 0, 1 },
            SA8 = { 2, 3 },
            SA10 = { 0, 1 },
            SA11 = { 1, 1 },
        },
        PostColdWar = {
            SA6 = { 1, 1 },
            SA10 = { 1, 1 },
            SA11 = { 1, 2 },
            SA15 = { 2, 3 },
        },
    },
    -- EWR site counts by era (min/max)
    ---@type table<Era, integer[]>
    ewrCounts = {
        Seventies = { 2, 3 },
        Eighties = { 2, 3 },
        PostColdWar = { 2, 4 },
    },
}

OperationInfinity.state = {
    initialized = false,
    missionGenerated = false,

    -- Airbase positions read at init: { name, x, y }
    ---@type { name: string, x: number, y: number }?
    homeAirbase = nil,
    aerodromes = {}, -- Keyed by airbase name

    -- Settings (locked when players have selected all of them)
    ---@type string? Key in config.difficulties
    difficulty = nil,
    ---@type Era?
    era = nil,
    -- "era" removes the weapons that are newer than the era
    ---@type "all"|"era"
    availableWeapons = "all",
    -- Target selection: either a playtime (random region) or a region key
    playtime = nil,
    chosenRegionKey = nil,

    -- Generated battlefield
    battlefield = {
        ---@type AerodromeRegion?
        region = nil, -- Selected aerodrome region
        regionKey = nil, -- Key of the selected region (for racetrack lookup)
        targetAerodromes = {}, -- Aerodromes in the selected region
        frontline = {
            ---@type Vec2?
            center = nil, -- Center point of the frontline
            ---@type Vec2?
            axis = nil, -- Direction vector along the frontline
            ---@type Vec2?
            approachDir = nil, -- Direction vector from the home airbase toward enemy
            curve = {}, -- Sine waves that bend the line; see BattlefieldGeneration:frontlineDepthAt
            isafPositions = {}, -- ISAF platoon positions for FEBA visualization, each with an engageDir
            -- Erusea platoons facing each ISAF platoon: { groups = vGroup[] }
            enemyConcentrations = {},
        },
        spawnConstraints = nil, -- Region-specific spawn constraints
        ---@type PlacedTarget[]
        placedTargets = {}, -- Centers of targets placed so far, kept apart by BattlefieldGeneration
    },

    -- Menu tracking
    settingsMenu = nil,

    -- Player tracking
    knownPlayers = {},

    -- Marker counter
    markerCounter = 1000,

    -- Mission timer state
    missionTimer = {
        warningsIssued = {},
        expired = false,
    },
}

-- Constants used by more than one function, and the message duration and
-- scheduling families. Other constants are declared in the function that
-- uses them.
local LINE_TYPE_SOLID = 1
local LINE_TYPE_DASHED = 2

-- How long messages stay on screen (seconds)
local PROGRESS_MESSAGE_SECONDS = 5
local SETTING_MESSAGE_SECONDS = 10
local ERROR_MESSAGE_SECONDS = 15
local INFO_MESSAGE_SECONDS = 30
local MISSION_END_MESSAGE_SECONDS = 60

-- Scheduling delays and intervals (seconds)
local FIRE_TARGET_FIRST_UPDATE_DELAY = 15
local WELCOME_DELAY = 3
local ORBIT_FIRST_CHECK_DELAY = 60
local ORBIT_CHECK_INTERVAL = 30
local MISSION_TIMER_INTERVAL = 10
local PLAYER_CHECK_FIRST_DELAY = 2
local PLAYER_CHECK_INTERVAL = 5

local log = Logging:create("OperationInfinity")

---Show a message to the blue coalition.
---@param text string
---@param seconds number How long the message stays on screen
local function messageBlue(text, seconds)
    trigger.action.outTextForCoalition(coalition.side.BLUE, text, seconds)
end

---Allocate an ID for an F10 map mark or drawing. Marks and drawings share
---one ID space.
---@return integer id
function OperationInfinity:nextMarkerID()
    self.state.markerCounter = self.state.markerCounter + 1
    return self.state.markerCounter
end

---Add a read-only F10 map mark for the blue coalition.
---@param text string
---@param pos Vec2
---@return integer id Mark ID, for trigger.action.removeMark
function OperationInfinity:addMarker(text, pos)
    local id = self:nextMarkerID()
    trigger.action.markToCoalition(
        id,
        text,
        Spatial:toVec3OnGround(pos),
        coalition.side.BLUE,
        true, -- readOnly (players cannot delete)
        "" -- no announcement message
    )
    return id
end

---Draw a hint circle that contains the group somewhere inside it, plus a
---labelled mark at the circle center. Both are removed when the group dies.
---@param vGroup VirtualGroup A group with a hint label
function OperationInfinity:addTargetHint(vGroup)
    local HINT_LINE_COLOR = { 0.9, 0.2, 0.2, 1.0 }
    local HINT_FILL_COLOR = { 0.9, 0.2, 0.2, 0.15 }

    local cfg = self.config.targetHints
    local center = Spatial:randomPointInRadius(vGroup.center, cfg.radius * cfg.maxOffsetFraction)

    local circleID = self:nextMarkerID()
    trigger.action.circleToAll(
        coalition.side.BLUE,
        circleID,
        Spatial:toVec3OnGround(center),
        cfg.radius,
        HINT_LINE_COLOR,
        HINT_FILL_COLOR,
        LINE_TYPE_DASHED,
        true, -- readOnly
        ""
    )
    local markID = self:addMarker(vGroup.hint, center)

    vGroup.hintCenter = center
    vGroup.onDestroyed = function()
        trigger.action.removeMark(circleID)
        trigger.action.removeMark(markID)
        log.info("target hint removed", {
            group = vGroup.name,
            hint = vGroup.hint,
            reason = vGroup.spawnFailed and "spawnFailed" or "destroyed",
        })
    end
end

---Draw a circle over a frontline buildup of Erusea platoons, plus a labelled
---mark at its center. Both are removed once every platoon in it is destroyed.
---@param concentration { groups: VirtualGroup[], center?: Vec2, radius?: number } center and radius are set here
function OperationInfinity:addEnemyConcentration(concentration)
    local CONCENTRATION_LINE_COLOR = { 1.0, 0.5, 0.0, 1.0 }
    local CONCENTRATION_FILL_COLOR = { 1.0, 0.5, 0.0, 0.2 }

    local cfg = self.config.enemyConcentrations
    local groups = concentration.groups

    local groupCenters = {}
    for i, vGroup in ipairs(groups) do
        groupCenters[i] = vGroup.center
    end
    local middle = Spatial:centroid(groupCenters)
    local extent = 0
    for _, vGroup in ipairs(groups) do
        for _, unit in ipairs(vGroup.units) do
            extent = math.max(extent, Spatial:getDistance2D(middle, unit))
        end
    end

    -- A buildup wider than the configured radius gets a circle just big enough
    local radius = math.max(cfg.radius, extent)
    local center = Spatial:randomPointInRadius(middle, (radius - extent) * cfg.maxOffsetFraction)

    local circleID = self:nextMarkerID()
    trigger.action.circleToAll(
        coalition.side.BLUE,
        circleID,
        Spatial:toVec3OnGround(center),
        radius,
        CONCENTRATION_LINE_COLOR,
        CONCENTRATION_FILL_COLOR,
        LINE_TYPE_SOLID,
        true, -- readOnly
        ""
    )
    local markID = self:addMarker(cfg.label, center)
    concentration.center = center
    concentration.radius = radius

    ---Remove the concentration's circle and marker once every group in it is
    ---destroyed.
    local function removeIfAllDestroyed()
        for _, vGroup in ipairs(groups) do
            if not vGroup.destroyed then
                return
            end
        end
        trigger.action.removeMark(circleID)
        trigger.action.removeMark(markID)
        log.info("enemy concentration removed", { center = Logging.position(center) })
    end
    for _, vGroup in ipairs(groups) do
        local previous = vGroup.onDestroyed
        vGroup.onDestroyed = function(...)
            if previous then
                previous(...)
            end
            removeIfAllDestroyed()
        end
    end
end

---Draw the FEBA (forward edge of the battle area) line and arrows through the
---ISAF platoon positions.
function OperationInfinity:addFEBAShape()
    local FEBA_LINE_COLOR = { 0.2, 0.4, 0.9, 1.0 }
    local FEBA_ARROW_FILL_COLOR = { 0.2, 0.4, 0.9, 0.5 }
    local TRANSPARENT = { 0, 0, 0, 0 }
    local FEBA_ARROW_LENGTH_METERS = 400
    local FEBA_LABEL_OFFSET_METERS = 200
    local FEBA_LABEL_FONT_SIZE = 12

    local frontline = self.state.battlefield.frontline
    local positions = frontline.isafPositions

    if #positions < 1 then
        log.info("FEBA skipped", { reason = "noISAFPositions" })
        return
    end

    -- Sort positions along the frontline axis for consistent line drawing
    local axis = frontline.axis
    if axis then
        -- Project each position onto the frontline axis and sort by that value
        table.sort(positions, function(a, b)
            local projA = a.x * axis.x + a.y * axis.y
            local projB = b.x * axis.x + b.y * axis.y
            return projA < projB
        end)
    else
        log.warning("frontline axis missing", { fallback = "xCoordinate" })
        table.sort(positions, function(a, b)
            return a.x < b.x
        end)
    end

    -- Draw line segments connecting friendly positions along the front
    for i = 1, #positions - 1 do
        trigger.action.lineToAll(
            coalition.side.BLUE,
            self:nextMarkerID(),
            Spatial:toVec3OnGround(positions[i]),
            Spatial:toVec3OnGround(positions[i + 1]),
            FEBA_LINE_COLOR,
            LINE_TYPE_SOLID,
            true, -- readOnly
            ""
        )
    end

    -- Draw arrows from each ISAF position pointing toward its Erusea platoons
    for _, pos in ipairs(positions) do
        local arrowEnd = {
            x = pos.x + pos.engageDir.x * FEBA_ARROW_LENGTH_METERS,
            y = pos.y + pos.engageDir.y * FEBA_ARROW_LENGTH_METERS,
        }
        trigger.action.arrowToAll(
            coalition.side.BLUE,
            self:nextMarkerID(),
            Spatial:toVec3OnGround(arrowEnd),
            Spatial:toVec3OnGround(pos),
            FEBA_LINE_COLOR,
            FEBA_ARROW_FILL_COLOR,
            LINE_TYPE_SOLID,
            true, -- readOnly
            ""
        )
    end

    -- Add FEBA label at center of the frontline (behind friendly lines)
    local centerPos = positions[math.ceil(#positions / 2)]
    local labelPos = {
        x = centerPos.x - centerPos.engageDir.x * FEBA_LABEL_OFFSET_METERS,
        y = centerPos.y - centerPos.engageDir.y * FEBA_LABEL_OFFSET_METERS,
    }
    trigger.action.textToAll(
        coalition.side.BLUE,
        self:nextMarkerID(),
        Spatial:toVec3OnGround(labelPos),
        FEBA_LINE_COLOR,
        TRANSPARENT, -- background
        FEBA_LABEL_FONT_SIZE,
        true, -- readOnly
        "FEBA"
    )

    log.debug("FEBA drawn", { positions = #positions })
end

---Select a random region that offers the given playtime.
---@param playtime string Minutes, as an F10 menu key
---@return { key: string, region: AerodromeRegion }? selected nil if no region offers the playtime
function OperationInfinity:selectRegionForPlaytime(playtime)
    local matchingRegions = {}
    for _, key in ipairs(self:getRegionKeysInMenuOrder()) do
        local region = self.config.aerodromeRegions[key]
        for _, pt in ipairs(region.playtimes) do
            if pt == playtime then
                matchingRegions[#matchingRegions + 1] = { key = key, region = region }
                break
            end
        end
    end
    if #matchingRegions == 0 then
        log.warning("no region for playtime", { playtime = playtime })
        return nil
    end
    return matchingRegions[math.random(#matchingRegions)]
end

---Get region keys ordered by shortest playtime, then name, for the F10 menu.
---@return string[]
function OperationInfinity:getRegionKeysInMenuOrder()
    local regions = self.config.aerodromeRegions
    local keys = {}
    for key in pairs(regions) do
        keys[#keys + 1] = key
    end
    table.sort(keys, function(a, b)
        local playtimeA = tonumber(regions[a].playtimes[1])
        local playtimeB = tonumber(regions[b].playtimes[1])
        if playtimeA ~= playtimeB then
            return playtimeA < playtimeB
        end
        return regions[a].name < regions[b].name
    end)
    return keys
end

---Get the region to generate: the region chosen directly, or a random region
---for the chosen playtime.
---@return { key: string, region: AerodromeRegion }?
function OperationInfinity:selectTargetRegion()
    local regionKey = self.state.chosenRegionKey
    if regionKey then
        return { key = regionKey, region = self.config.aerodromeRegions[regionKey] }
    end
    return self:selectRegionForPlaytime(self.state.playtime)
end

---Get the Erusean airbases that launch interceptors: the selected region's
---aerodromes and every region aerodrome at least as far from the home
---airbase. Aerodromes closer to the home airbase than the target area do not
---launch.
---@return string[] names Nearest the home airbase first, which is the front to rear order AirIntercept:enable takes
function OperationInfinity:getInterceptAirfields()
    local home = self.state.homeAirbase
    if not home then
        log.error("home airbase unresolved", { consequence = "noInterceptAirfields" })
        return {}
    end
    local nearestTargetDistance = math.huge
    for _, aerodrome in ipairs(self.state.battlefield.targetAerodromes) do
        nearestTargetDistance = math.min(nearestTargetDistance, Spatial:getDistance2D(home, aerodrome))
    end

    local names, distances = {}, {}
    for name, aerodrome in pairs(self.state.aerodromes) do
        local distance = Spatial:getDistance2D(home, aerodrome)
        if distance >= nearestTargetDistance then
            names[#names + 1] = name
            distances[name] = distance
        end
    end
    -- Ties by name, so the order does not depend on pairs()
    table.sort(names, function(a, b)
        if distances[a] ~= distances[b] then
            return distances[a] < distances[b]
        end
        return a < b
    end)
    return names
end

---Get the distance from an interceptor airfield at which inbound players draw
---interceptors. See `config.airIntercept.maxRaidRange`.
---@param airfieldNames string[] Airbases that launch interceptors
---@return number meters
function OperationInfinity:getRaidRange(airfieldNames)
    local config = self.config.airIntercept
    local regionKey = self.state.battlefield.regionKey
    ---@cast regionKey -nil
    local region = self.config.aerodromeRegions[regionKey]
    local noTankers = region and region.noTankers
    local range = config.maxRaidRange
    for i, aircraft in ipairs(self.config.supportAircraft) do
        local skipTanker = aircraft.tankerType and noTankers
        if not skipTanker then
            local arcp = self:getSupportOrbit(regionKey, i).arcp
            for _, name in ipairs(airfieldNames) do
                local distance = Spatial:getDistance2D(arcp, self.state.aerodromes[name])
                range = math.min(range, distance - config.supportSeparation)
            end
        end
    end
    return math.max(range, 0)
end

---Build the intercept zone: a circle around each frontline platoon and each
---placed target, minus the range of each ISAF SAM launcher. Approach
---route targets do not draw interceptors.
---@return InterceptZone
function OperationInfinity:buildInterceptZone()
    local config = self.config.airIntercept
    local battlefield = self.state.battlefield

    ---@type InterceptCircle[]
    local circles = {}
    ---@param pos Vec2
    local function addCircle(pos)
        circles[#circles + 1] = { center = { x = pos.x, y = pos.y }, radius = config.targetRadius }
    end
    for _, platoon in ipairs(battlefield.frontline.isafPositions) do
        addCircle(platoon)
    end
    for _, target in ipairs(battlefield.placedTargets) do
        if not target.isApproachRoute then
            addCircle(target)
        end
    end

    ---@type InterceptCircle[]
    local exclusions = {}
    for _, group in ipairs(coalition.getGroups(coalition.side.BLUE, Group.Category.GROUND) or {}) do
        for _, unit in ipairs(group:getUnits() or {}) do
            local range = config.launcherRanges[unit:getTypeName()]
            if range then
                exclusions[#exclusions + 1] = { center = Spatial:toVec2(unit:getPoint()), radius = range }
            end
        end
    end
    if #exclusions == 0 then
        log.warning("intercept zone without exclusions", { reason = "noSAMLaunchers" })
    end

    return { circles = circles, exclusions = exclusions }
end

---Add the coalition-wide F10 Mission Settings menu: difficulty, era, available
---weapons, target by duration, and target aerodrome.
function OperationInfinity:setupMenu()
    local settingsMenu = missionCommands.addSubMenuForCoalition(coalition.side.BLUE, "Mission Settings", nil)
    self.state.settingsMenu = settingsMenu

    ---Add a submenu of choices for one setting.
    ---@param name string
    ---@param onSelect fun(self: table, key: any) Method called with the key of the chosen command
    ---@return fun(key: string, label: string) addChoice Adds a command to the submenu
    local function addSubmenu(name, onSelect)
        local menu = missionCommands.addSubMenuForCoalition(coalition.side.BLUE, name, settingsMenu)
        return function(key, label)
            missionCommands.addCommandForCoalition(coalition.side.BLUE, label, menu, function()
                onSelect(OperationInfinity, key)
            end)
        end
    end

    local addDifficulty = addSubmenu("Difficulty", self.selectDifficulty)
    for _, key in ipairs(self.config.difficultyMenuOrder) do
        local settings = self.config.difficulties[key]
        addDifficulty(key, settings.label .. ": " .. settings.description)
    end

    local addEra = addSubmenu("Era", self.selectEra)
    for _, key in ipairs(self.config.eraMenuOrder) do
        addEra(key, self.config.eraLabels[key])
    end

    local addWeapons = addSubmenu("Restrict Weapons", self.selectAvailableWeapons)
    for _, key in ipairs(self.config.availableWeaponsMenuOrder) do
        addWeapons(key, self.config.availableWeaponsLabels[key])
    end

    local addPlaytime = addSubmenu("Select Target by Duration", self.selectPlaytime)
    for _, playtime in ipairs(self.config.playtimeMenu) do
        addPlaytime(playtime.key, playtime.label)
    end

    local addRegion = addSubmenu("Select Target Aerodrome", self.selectRegion)
    for _, key in ipairs(self:getRegionKeysInMenuOrder()) do
        addRegion(key, self.config.aerodromeRegions[key].name)
    end
end

---Tell the coalition when settings can no longer change.
---@return boolean generated True if the mission is already generated
function OperationInfinity:rejectIfGenerated()
    if self.state.missionGenerated then
        messageBlue("Mission already generated!", SETTING_MESSAGE_SECONDS)
    end
    return self.state.missionGenerated
end

---F10 menu command. Generates the mission once an era and a target are also
---chosen.
---@param difficulty string Key in `config.difficulties`
function OperationInfinity:selectDifficulty(difficulty)
    if self:rejectIfGenerated() then
        return
    end

    self.state.difficulty = difficulty
    log.info("setting selected", { difficulty = difficulty })
    local label = self.config.difficulties[difficulty].label
    messageBlue("Difficulty set to: " .. label, SETTING_MESSAGE_SECONDS)

    self:checkAndGenerate()
end

---F10 menu command. Generates the mission once a difficulty and a target are
---also chosen.
---@param era Era
function OperationInfinity:selectEra(era)
    if self:rejectIfGenerated() then
        return
    end

    self.state.era = era
    log.info("setting selected", { era = era })
    local label = self.config.eraLabels[era]
    messageBlue("Era set to: " .. label, SETTING_MESSAGE_SECONDS)

    self:checkAndGenerate()
end

---F10 menu command. Sets which weapons are in stock once the mission is
---generated. This setting is optional, so choosing it never starts generation.
---@param availableWeapons "all"|"era"
function OperationInfinity:selectAvailableWeapons(availableWeapons)
    if self:rejectIfGenerated() then
        return
    end

    self.state.availableWeapons = availableWeapons
    log.info("setting selected", { availableWeapons = availableWeapons })
    local label = self.config.availableWeaponsLabels[availableWeapons]
    messageBlue("Weapons set to: " .. label, SETTING_MESSAGE_SECONDS)
end

---F10 menu command: target a random region with this playtime. Replaces a
---chosen region. Generates the mission once a difficulty and an era are also
---chosen.
---@param playtime string Minutes, as an F10 menu key
function OperationInfinity:selectPlaytime(playtime)
    if self:rejectIfGenerated() then
        return
    end

    self.state.playtime = playtime
    self.state.chosenRegionKey = nil
    log.info("setting selected", { playtime = playtime })
    messageBlue("Playtime set to: " .. playtime .. " minutes", SETTING_MESSAGE_SECONDS)

    self:checkAndGenerate()
end

---F10 menu command: target this region. Replaces a chosen playtime.
---Generates the mission once a difficulty and an era are also chosen.
---@param regionKey string Key in `config.aerodromeRegions`
function OperationInfinity:selectRegion(regionKey)
    if self:rejectIfGenerated() then
        return
    end

    self.state.chosenRegionKey = regionKey
    self.state.playtime = nil
    log.info("setting selected", { region = regionKey })
    local regionName = self.config.aerodromeRegions[regionKey].name
    messageBlue("Target set to: " .. regionName, SETTING_MESSAGE_SECONDS)

    self:checkAndGenerate()
end

---Lock settings and generate the battlefield once a difficulty, an era, and a
---target are chosen.
function OperationInfinity:checkAndGenerate()
    local targetIsChosen = self.state.playtime ~= nil or self.state.chosenRegionKey ~= nil
    local allSettingsChosen = self.state.difficulty ~= nil and self.state.era ~= nil and targetIsChosen
    if allSettingsChosen and not self.state.missionGenerated then
        self:generateBattlefield()
    end
end

---Remove the Mission Settings menu.
function OperationInfinity:lockSettings()
    -- Remove menu items
    if self.state.settingsMenu then
        missionCommands.removeItemForCoalition(coalition.side.BLUE, self.state.settingsMenu)
        self.state.settingsMenu = nil
    end
end

---Select the target region and run battlefield generation as a batched
---sequence of steps.
function OperationInfinity:generateBattlefield()
    local selected = self:selectTargetRegion()
    if not selected then
        local message = "No region available for playtime " .. tostring(self.state.playtime)
        log.error("battlefield generation failed", {
            reason = "noRegionForPlaytime",
            playtime = tostring(self.state.playtime),
        })
        messageBlue("ERROR: " .. message, ERROR_MESSAGE_SECONDS)
        return
    end

    self.state.missionGenerated = true
    self:lockSettings()

    self.state.battlefield.region = selected.region
    self.state.battlefield.regionKey = selected.key
    self.state.battlefield.targetAerodromes = {}
    self.state.battlefield.spawnConstraints = selected.region.spawnConstraints or {}

    -- Populate target aerodromes from the selected region
    for _, name in ipairs(selected.region.aerodromes) do
        self.state.battlefield.targetAerodromes[#self.state.battlefield.targetAerodromes + 1] =
            self.state.aerodromes[name]
    end

    local difficultySettings = self.config.difficulties[self.state.difficulty]
    Virtualization.config.redHoldsFire = difficultySettings.groundHoldsFire
    Virtualization.config.maxVirtualUnits = self.config.maxSpawnedUnits - self.config.airDefenseUnitReserve
    local generationStartTime = timer.getTime()

    log.info("battlefield generating", {
        difficulty = self.state.difficulty,
        era = self.state.era,
        availableWeapons = self.state.availableWeapons,
        playtime = tostring(self.state.playtime),
        region = selected.key,
        regionChosenByPlayer = self.state.chosenRegionKey ~= nil,
        maxVirtualUnits = Virtualization.config.maxVirtualUnits,
    })

    if self.state.availableWeapons == "era" then
        Warehouses:restrictToEra(self.state.era)
    end

    ---Show a generation progress message to the blue coalition.
    ---@param msg string
    local function progress(msg)
        messageBlue(msg, PROGRESS_MESSAGE_SECONDS)
    end

    -- Run generation as async sequence
    BatchScheduler:runSequence({
        steps = {
            {
                name = "frontline",
                fn = function(_, done)
                    progress("Generating frontline...")
                    BattlefieldGeneration:generateFrontlineBatched(done)
                end,
            },
            {
                name = "behind_lines",
                fn = function(_, done)
                    progress("Deploying enemy forces...")
                    BattlefieldGeneration:generateBehindLinesTargetsBatched(done)
                end,
            },
            {
                name = "approach_route",
                fn = function(_, done)
                    progress("Deploying approach route targets...")
                    BattlefieldGeneration:generateApproachRouteTargetsBatched(done)
                end,
            },
            {
                name = "air_defenses",
                fn = function(_, done)
                    progress("Deploying air defenses...")
                    BattlefieldGeneration:generateAirDefensesBatched(done)
                end,
            },
            {
                name = "ewrs",
                fn = function(_, done)
                    progress("Deploying radar networks...")
                    BattlefieldGeneration:generateEWRsBatched(done)
                end,
            },
            {
                name = "airbase_shorad",
                fn = function(_, done)
                    progress("Deploying airbase defenses...")
                    BattlefieldGeneration:generateAirbaseSHORADBatched(done)
                end,
            },
            {
                name = "init_systems",
                fn = function(_, done)
                    progress("Initializing combat systems...")
                    Virtualization:init()
                    Virtualization:spawnPermanentGroupsBatched(function()
                        if difficultySettings.interceptors == "none" then
                            log.info("interceptors skipped", { difficulty = OperationInfinity.state.difficulty })
                        else
                            local airfieldNames = OperationInfinity:getInterceptAirfields()
                            AirIntercept:init()
                            AirIntercept:enable(
                                {
                                    era = OperationInfinity.state.era,
                                    holdFire = difficultySettings.interceptors == "holdFire",
                                    raidRange = OperationInfinity:getRaidRange(airfieldNames),
                                },
                                airfieldNames,
                                OperationInfinity:buildInterceptZone()
                            )
                        end
                        -- SAM sites that hold fire leave their radars on, so
                        -- players can practice finding and attacking them
                        if difficultySettings.groundHoldsFire then
                            log.info("emission control skipped", { reason = "groundHoldsFire" })
                        else
                            IADS:enable(OperationInfinity.state.battlefield.targetAerodromes)
                        end
                        -- Start fire target wandering for visual interest
                        BatchScheduler:repeatEvery({
                            name = "fireTargetWander",
                            log = log,
                            interval = OperationInfinity.config.frontline.fireTargetWanderInterval,
                            firstDelay = FIRE_TARGET_FIRST_UPDATE_DELAY,
                            fn = function()
                                BattlefieldGeneration:updateFireTargets()
                            end,
                        })
                        done()
                    end)
                end,
            },
            {
                name = "markers",
                fn = function(_, done)
                    progress("Generating map markers...")
                    OperationInfinity:generateMapMarkersBatched(done)
                end,
            },
            {
                name = "support_aircraft",
                fn = function(_, done)
                    progress("Launching support aircraft...")
                    OperationInfinity:activateSupportAircraft(OperationInfinity.state.battlefield.regionKey)
                    done()
                end,
            },
        },
        onComplete = function()
            messageBlue(
                "=== BATTLEFIELD READY ===\n" .. OperationInfinity:getMissionSummaryText(),
                INFO_MESSAGE_SECONDS
            )

            BattlefieldGeneration:logPlacementSummary()
            BattlefieldGeneration:logGroundSlopes()
            local stats = Virtualization:getStats()
            log.info("battlefield generated", {
                durationSeconds = math.floor(timer.getTime() - generationStartTime),
                virtualGroups = stats.totalGroups,
                virtualUnits = stats.totalUnits,
                permanentGroups = #Virtualization.state.permanentGroups,
            })
        end,
        onError = function(err, stepName)
            messageBlue(
                "ERROR: Battlefield generation failed during " .. tostring(stepName) .. ": " .. tostring(err),
                ERROR_MESSAGE_SECONDS
            )
        end,
    })
end

---Format a position as MGRS, for example "38TKM 56427 85692".
---@param pos Vec2
---@return string
function OperationInfinity:formatMGRS(pos)
    local lat, lon = coord.LOtoLL({ x = pos.x, y = 0, z = pos.y })
    local mgrs = coord.LLtoMGRS(lat, lon)
    return string.format(
        "%s%s %05d %05d",
        mgrs.UTMZone,
        mgrs.MGRSDigraph,
        math.floor(mgrs.Easting),
        math.floor(mgrs.Northing)
    )
end

---Format the target area, the MGRS coordinates of its aerodromes, and the
---mission settings. Requires a selected region.
---@return string
function OperationInfinity:getMissionSummaryText()
    local lines = { "Target Area: " .. self.state.battlefield.region.name }
    for _, aerodrome in ipairs(self.state.battlefield.targetAerodromes) do
        lines[#lines + 1] = "  " .. aerodrome.name .. ": " .. self:formatMGRS(aerodrome)
    end
    local era = self.config.eraLabels[self.state.era]
    lines[#lines + 1] = string.format(
        "Difficulty: %s, Era: %s, Player Weapons: %s",
        self.config.difficulties[self.state.difficulty].label,
        era,
        self.state.availableWeapons == "era" and "Restricted to " .. era or "Unrestricted"
    )
    return table.concat(lines, "\n")
end

---Add the FEBA shape, aerodrome objective marks, target hints, and enemy
---concentration circles to the F10 map, in batches.
---@param onComplete? fun()
function OperationInfinity:generateMapMarkersBatched(onComplete)
    -- Aerodrome objective marks are this far (min/max meters) from the aerodrome
    local OBJECTIVE_MARK_OFFSET_METERS = { 1000, 3000 }


    -- Build array of all markers to create
    local markerItems = {}

    -- FEBA shape (single frontline)
    if #self.state.battlefield.frontline.isafPositions > 0 then
        markerItems[#markerItems + 1] = {
            type = "feba_shape",
        }
    else
        log.info("FEBA skipped", { reason = "noISAFPositions" })
    end

    -- Aerodrome objective markers
    for _, aerodrome in ipairs(self.state.battlefield.targetAerodromes) do
        markerItems[#markerItems + 1] = {
            type = "aerodrome",
            label = "OBJ " .. string.upper(aerodrome.name),
            pos = Spatial:randomPointInRing(
                aerodrome,
                OBJECTIVE_MARK_OFFSET_METERS[1],
                OBJECTIVE_MARK_OFFSET_METERS[2]
            ),
        }
    end

    -- Frontline buildups of Erusea platoons
    local minPlatoons = self.config.enemyConcentrations.minPlatoons
    for _, concentration in ipairs(self.state.battlefield.frontline.enemyConcentrations) do
        if #concentration.groups >= minPlatoons then
            markerItems[#markerItems + 1] = {
                type = "enemy_concentration",
                concentration = concentration,
            }
        end
    end

    -- Fuzzed hints for groups registered with a hint label
    for _, vGroup in ipairs(Virtualization.state.virtualGroups) do
        if vGroup.hint and not vGroup.destroyed then
            markerItems[#markerItems + 1] = {
                type = "target_hint",
                vGroup = vGroup,
            }
        end
    end

    local markerCounts = {}
    BatchScheduler:processArray({
        name = "mapMarkers",
        array = markerItems,
        callback = function(item)
            if item.type == "feba_shape" then
                OperationInfinity:addFEBAShape()
            elseif item.type == "enemy_concentration" then
                OperationInfinity:addEnemyConcentration(item.concentration)
                log.debug("enemy concentration drawn", { platoons = #item.concentration.groups })
            elseif item.type == "target_hint" then
                OperationInfinity:addTargetHint(item.vGroup)
                log.debug("target hint drawn", { group = item.vGroup.name, hint = item.vGroup.hint })
            else
                OperationInfinity:addMarker(item.label, item.pos)
                log.debug("marker drawn", { markerType = item.type, label = item.label })
            end
            markerCounts[item.type] = (markerCounts[item.type] or 0) + 1
        end,
        onComplete = function()
            log.info("map markers drawn", { markers = markerCounts })
            if onComplete then
                onComplete()
            end
        end,
    })
end

---Get the support track for a region: the middle of the hot leg, its heading,
---and its length. Unknown regions use the northwest track.
---@param regionKey string
---@return { x: number, y: number, legLength: number, hotLegHeading: number }
function OperationInfinity:getRacetrackPosition(regionKey)
    local racetrack = self.config.supportRacetracks[regionKey]
    if not racetrack then
        -- Default to northwest if region not found
        log.warning("racetrack defaulted", { region = tostring(regionKey), fallback = "northwest" })
        racetrack = self.config.supportRacetracks.northwest
    end
    local homeAirbase = self.state.homeAirbase
    return {
        x = homeAirbase.x + racetrack.offset.x,
        y = homeAirbase.y + racetrack.offset.y,
        legLength = racetrack.legLength,
        hotLegHeading = racetrack.hotLegHeading,
    }
end

---Convert indicated airspeed to true airspeed using the ISA troposphere
---density model (valid below 11 km). Treats IAS as EAS.
---@param iasMps number m/s
---@param altitudeMeters number
---@return number tas m/s
local function indicatedToTrueAirspeed(iasMps, altitudeMeters)
    local ISA_SEA_LEVEL_DENSITY = 1.225 -- kg/m^3
    local ISA_LAPSE_FACTOR = 2.25577e-5 -- per meter, troposphere
    local ISA_DENSITY_EXPONENT = 4.25588

    local density = ISA_SEA_LEVEL_DENSITY * (1 - ISA_LAPSE_FACTOR * altitudeMeters) ^ ISA_DENSITY_EXPONENT
    return iasMps * math.sqrt(ISA_SEA_LEVEL_DENSITY / density)
end

---Compute orbit altitude and true airspeed for a support aircraft.
---@param aircraft SupportAircraft
---@return number altitude Meters
---@return number tas True airspeed, m/s
local function supportOrbitAltitudeAndSpeed(aircraft)
    return aircraft.altitude, indicatedToTrueAirspeed(aircraft.ias, aircraft.altitude)
end

---Get the Race-Track orbit geometry for a support aircraft. Each aircraft's
---hot leg is shifted right of the previous one by `config.supportTrackSpacing`.
---@param regionKey string
---@param index integer Index in `config.supportAircraft`
---@return SupportOrbit
function OperationInfinity:getSupportOrbit(regionKey, index)
    local track = self:getRacetrackPosition(regionKey)
    local heading = track.hotLegHeading
    local right = (index - 1) * self.config.supportTrackSpacing
    local forward = track.legLength / 2
    return {
        arcp = Spatial:offsetPoint(track, heading, forward, right),
        legStart = Spatial:offsetPoint(track, heading, -forward, right),
        hotLegDir = heading,
        legLength = track.legLength,
    }
end

---Activate one support aircraft and send it to its track.
---@param regionKey string
---@param index integer Index in `config.supportAircraft`
function OperationInfinity:activateSupportGroup(regionKey, index)
    local aircraft = self.config.supportAircraft[index]
    local aircraftLog = log.with({ group = aircraft.name })
    -- Activate late activation group (spawns the aircraft)
    local group = Group.getByName(aircraft.name)
    if not group then
        aircraftLog.warning("support aircraft not found")
        return
    end

    local activateOk, activateErr = pcall(group.activate, group)
    if not activateOk then
        aircraftLog.error("support aircraft activate failed", { reason = tostring(activateErr) })
        return
    end
    local controller = group:getController()
    if controller then
        -- The mission can run 8 hours; without this the aircraft go
        -- bingo, RTB and are never replaced
        local fuelOk, fuelErr = pcall(controller.setCommand, controller, {
            id = "SetUnlimitedFuel",
            params = { value = true },
        })
        if not fuelOk then
            aircraftLog.error("unlimited fuel command failed", { reason = tostring(fuelErr) })
        end
    else
        aircraftLog.error("support aircraft controller missing")
    end
    aircraftLog.info("support aircraft activated")

    -- Each aircraft's track is shifted right of the previous one; altitude
    -- separation comes from each aircraft's own altitude block
    local orbit = self:getSupportOrbit(regionKey, index)

    local orbitAltitude, orbitSpeed = supportOrbitAltitudeAndSpeed(aircraft)

    -- Not an Anchored orbit: in DCS 2.9.34 Arco left an Anchored orbit while
    -- refueling a player, circling and climbing from 18,000 to 26,800 ft
    local orbitTask = {
        id = "Orbit",
        params = {
            pattern = "Race-Track",
            point = orbit.arcp,
            point2 = orbit.legStart,
            altitude = orbitAltitude,
            speed = orbitSpeed,
        },
    }
    local groupName = aircraft.name
    -- The role's en-route task goes in the same ComboTask as the Orbit.
    -- With a bare Orbit pushed over the mission file route, a tanker did
    -- not answer "Intent to refuel" (server test, 2026-12-12). It is also
    -- on the first waypoint so the aircraft does its job in transit.
    local roleTaskID = aircraft.tankerType and "Tanker" or "AWACS"

    ---Replace the route with one that flies to the ARCP and orbits, once
    ---the aircraft is airborne.
    ---@return boolean keepRunning false once the orbit is set
    local function checkAndSetOrbit()
        local grp = Group.getByName(groupName)
        if not grp or not grp:isExist() then
            return true -- Group not ready yet, retry
        end

        local unit = grp:getUnit(1)
        if not unit or not unit:isExist() then
            return true -- Unit not ready yet, retry
        end

        -- Check if airborne (inAir returns true when not on ground)
        if not unit:inAir() then
            return true
        end

        local ctrl = grp:getController()
        if not ctrl then
            aircraftLog.error("orbit controller missing")
            return false
        end

        local pos = unit:getPoint()
        local taskOk, taskErr = pcall(ctrl.setTask, ctrl, {
            id = "Mission",
            params = {
                route = {
                    points = {
                        {
                            x = pos.x,
                            y = pos.z,
                            alt = orbitAltitude,
                            alt_type = "BARO",
                            type = "Turning Point",
                            action = "Turning Point",
                            speed = orbitSpeed,
                            speed_locked = true,
                            task = {
                                id = "ComboTask",
                                params = { tasks = { { id = roleTaskID, params = {} } } },
                            },
                        },
                        -- The orbit starts at the ARCP
                        {
                            x = orbit.arcp.x,
                            y = orbit.arcp.y,
                            alt = orbitAltitude,
                            alt_type = "BARO",
                            type = "Turning Point",
                            action = "Turning Point",
                            speed = orbitSpeed,
                            speed_locked = true,
                            task = {
                                id = "ComboTask",
                                params = { tasks = { { id = roleTaskID, params = {} }, orbitTask } },
                            },
                        },
                    },
                },
            },
        })
        if not taskOk then
            aircraftLog.error("orbit task failed", { reason = tostring(taskErr) })
            return false
        end

        -- A new route can drop the beacon, so re-issue the one on
        -- the first waypoint in the mission file
        local groupData = MissionFile:getGroup(groupName)
        local beacon = groupData and MissionFile:getWaypointActions(groupData).ActivateBeacon
        if beacon then
            local beaconOk, beaconErr = pcall(ctrl.setCommand, ctrl, { id = "ActivateBeacon", params = beacon })
            if not beaconOk then
                aircraftLog.error("beacon command failed", { reason = tostring(beaconErr) })
            end
        end
        aircraftLog.info("orbit set", { roleTask = roleTaskID, beacon = beacon ~= nil })
        return false -- Done, stop polling
    end

    -- Start polling after an initial delay; the groups air-start over the home airbase
    BatchScheduler:repeatEvery({
        name = "supportOrbit:" .. groupName,
        log = aircraftLog,
        interval = ORBIT_CHECK_INTERVAL,
        firstDelay = ORBIT_FIRST_CHECK_DELAY,
        fn = checkAndSetOrbit,
    })

    aircraftLog.info("orbit planned", {
        altitudeFeet = Measure.toFeet(aircraft.altitude),
        iasKnots = Measure.toKnots(aircraft.ias),
        tasKnots = Measure.toKnots(orbitSpeed),
        arcp = Logging.position(orbit.arcp),
        legNauticalMiles = Measure.toNauticalMiles(orbit.legLength),
    })
end

---Activate support aircraft with unlimited fuel and send them to their
---orbits for the region.
---@param regionKey string
function OperationInfinity:activateSupportAircraft(regionKey)
    local racetrack = self:getRacetrackPosition(regionKey)

    log.info("support aircraft activating", {
        region = tostring(regionKey),
        hotLegCenter = Logging.position(racetrack),
        hotLegDegrees = Measure.toHeadingDegrees(racetrack.hotLegHeading),
    })

    local region = self.config.aerodromeRegions[regionKey]
    local noTankers = region and region.noTankers
    for i, aircraft in ipairs(self.config.supportAircraft) do
        if aircraft.tankerType and noTankers then
            log.info("tanker not needed", { group = aircraft.name, region = regionKey })
        else
            self:activateSupportGroup(regionKey, i)
        end
    end
end

---Send each new player a welcome message, or the mission summary once the mission is generated.
function OperationInfinity:checkForNewPlayers()
    local players = coalition.getPlayers(coalition.side.BLUE) or {}

    for _, player in ipairs(players) do
        if player and player:isExist() then
            local group = player:getGroup()
            local name = player:getName()
            if group and not self.state.knownPlayers[name] then
                local groupID = group:getID()
                self.state.knownPlayers[name] = true
                log.info("player joined", {
                    player = name,
                    group = group:getName(),
                    unitType = player:getTypeName(),
                })

                -- Schedule welcome/status message after a short delay
                timer.scheduleFunction(function()
                    local ok, err = pcall(function()
                        if OperationInfinity.state.missionGenerated then
                            trigger.action.outTextForGroup(
                                groupID,
                                "=== OPERATION INFINITY ===\n" .. OperationInfinity:getMissionSummaryText(),
                                INFO_MESSAGE_SECONDS
                            )
                        else
                            -- Mission not yet generated - show welcome message with instructions
                            trigger.action.outTextForGroup(
                                groupID,
                                "=== OPERATION INFINITY ===\n\n"
                                .. "Welcome to Operation Infinity!\n\n"
                                .. "Use the F10 menu to select:\n"
                                .. "  1. Difficulty\n"
                                .. "  2. Era\n"
                                .. "  3. Target, by duration or by aerodrome\n\n"
                                .. "Settings lock for all players once all three are selected.\n\n"
                                .. "To limit weapons to the era, use the Restrict Weapons menu first.\n\n"
                                .. "Support assets will launch after settings are selected.\n\n"
                                .. "See your kneeboard for comms plan",
                                INFO_MESSAGE_SECONDS
                            )
                        end
                    end)
                    if not ok then
                        log.error("welcome message failed", { player = name, reason = tostring(err) })
                    end
                end, nil, timer.getTime() + WELCOME_DELAY)
            end
        end
    end
end

---Schedule the mission time limit: warnings before the end, then the end
---message and `config.missionEndFlag`.
function OperationInfinity:startMissionTimer()
    log.info("mission timer started", { missionDurationSeconds = self.config.missionDuration })

    ---Issue due time warnings, and end the mission when time runs out.
    ---@return boolean keepRunning false after the mission ends
    local function checkMissionTime()
        local missionTime = timer.getTime()
        local timeRemaining = OperationInfinity.config.missionDuration - missionTime

        for _, warning in ipairs(OperationInfinity.config.missionWarnings) do
            if
                timeRemaining <= warning.remaining
                and not OperationInfinity.state.missionTimer.warningsIssued[warning.remaining]
            then
                OperationInfinity.state.missionTimer.warningsIssued[warning.remaining] = true
                messageBlue(
                    "=== MISSION TIME WARNING ===\n\n"
                    .. warning.text
                    .. " remaining until mission end.\n\n"
                    .. "RTB and land before time expires!",
                    INFO_MESSAGE_SECONDS
                )
                log.info("mission time warning", { remainingSeconds = warning.remaining })
            end
        end

        if timeRemaining <= 0 and not OperationInfinity.state.missionTimer.expired then
            OperationInfinity.state.missionTimer.expired = true
            local durationHours = string.format("%g", OperationInfinity.config.missionDuration / Measure.hour)
            messageBlue(
                "=== MISSION COMPLETE ===\n\n"
                .. "The "
                .. durationHours
                .. "-hour operation window has ended.\n\n"
                .. "Mission will restart shortly.\n\n"
                .. "Thank you for flying!",
                MISSION_END_MESSAGE_SECONDS
            )
            log.info("mission time expired", { missionEndFlag = OperationInfinity.config.missionEndFlag })
            trigger.action.setUserFlag(OperationInfinity.config.missionEndFlag, 1)
            return false
        end

        return true
    end

    BatchScheduler:repeatEvery({
        name = "missionTimer",
        log = log,
        interval = MISSION_TIMER_INTERVAL,
        fn = checkMissionTime,
    })
end

---Raises an error if the airbase is not found.
---@param name string
---@return { name: string, x: number, y: number }
local function getAirbasePosition(name)
    local airbase = Airbase.getByName(name)
    if not airbase then
        error("Airbase not found: " .. name)
    end
    local p = airbase:getPoint()
    return { name = name, x = p.x, y = p.z }
end

---Read the home airbase and region aerodrome positions from the airbases.
function OperationInfinity:resolveAirbasePositions()
    self.state.homeAirbase = getAirbasePosition(self.config.homeAirbase)
    for _, region in pairs(self.config.aerodromeRegions) do
        for _, name in ipairs(region.aerodromes) do
            self.state.aerodromes[name] = getAirbasePosition(name)
        end
    end
end

---Read airbase positions, stock weapons, add the F10 menu, and start the mission timer and
---player check loop. Runs once.
function OperationInfinity:init()
    if self.state.initialized then
        log.warning("already initialized")
        return
    end

    self:resolveAirbasePositions()
    Warehouses:stockAllWeapons()

    -- Random number generator seeding is not required in this environment

    -- Setup F10 menus
    self:setupMenu()

    -- Start mission time limit countdown
    self:startMissionTimer()

    -- Start player check loop - runs early to catch singleplayer and first multiplayer joiners
    -- The welcome message is displayed by checkForNewPlayers when players are detected
    BatchScheduler:repeatEvery({
        name = "checkForNewPlayers",
        log = log,
        interval = PLAYER_CHECK_INTERVAL,
        firstDelay = PLAYER_CHECK_FIRST_DELAY,
        fn = function()
            OperationInfinity:checkForNewPlayers()
        end,
    })

    self.state.initialized = true
    log.info("initialized")
end

OperationInfinity:init()

log.info("script loaded")
