-- Operation Infinity main script
--
-- Generates a randomized battlefield for each session. Players select a
-- difficulty and a target area in the F10 Mission Settings menu.  When
-- both settings are made, the menu is removed and the
-- battlefield is generated.
--
-- After generation, the F10 map shows the target aerodromes, the FEBA, and
-- hint circles around targets and armor concentrations. Each flight receives
-- an F10 Mission Info item with target aerodrome coordinates in lat/long and
-- MGRS, support aircraft frequencies and TACAN channels, and tanker tracks.

-- Guard against multiple script loads (belt-and-suspenders with trigger flag)
if _G.OperationInfinityLoaded then
    env.info("[OperationInfinity] Script already loaded, skipping re-initialization")
    return
end
_G.OperationInfinityLoaded = true

---Main mission script: F10 menu, battlefield orchestration, and coordinate display.
OperationInfinity = {}

---A target region offered in the F10 menu.
---@class AerodromeRegion
---@field name string
---@field aerodromes string[] Airbase names
---@field playtimes string[] Minutes, as F10 menu keys
---@field spawnConstraints? table Overrides for generation in this region

---@class SupportAircraft
---@field name string Group name in the mission file
---@field role? string
---@field altitudeFt number
---@field iasKnots number
---@field tankerType? string

---Anchored orbit geometry for a support aircraft.
---@class SupportOrbit
---@field arcp Vec2 Forward end of the hot leg
---@field hotLegDir number Radians
---@field legLength number Meters
---@field width number Meters
---@field clockWise boolean

---Dynamic spawn template group that contains a player slot.
---@class TemplateSlot
---@field groupID number
---@field groupName string

---Center of a target placed by BattlefieldGeneration.
---@class PlacedTarget: Vec2
---@field isApproachRoute boolean

OperationInfinity.config = {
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

    -- Aerodrome regions - geographic clusters for each playtime
    -- aerodromes: RED airbase names; positions are read into state.aerodromes at init
    -- spawnConstraints: optional overrides for ISAF spawn positioning
    --   angleMin/angleMax: radians clockwise from north: 0=North, pi/2=East, pi=South, 3pi/2=West
    --   minDistance/maxDistance: meters from aerodrome
    --   noFrontline: if true, skip frontline generation (logistics/defense only)
    ---@type table<string, AerodromeRegion>
    aerodromeRegions = {
        northwest = {
            name = "Maykop Area",
            aerodromes = { "Maykop-Khanskaya" },
            playtimes = { "45" },
            -- Default spawn constraints work well for Maykop
        },
        central_coast = {
            name = "Gudauta/Sukhumi Area",
            aerodromes = { "Gudauta", "Sukhumi-Babushara" },
            playtimes = { "45", "90" },
            -- Mountainous terrain unsuitable for frontline - use deep strike targets
            spawnConstraints = {
                noFrontline = true,
                -- Overrides for config.approachRoute. This is a 45-minute region,
                -- so targets start ~60 nm from Krymsk instead of ~140 nm and are
                -- denser, giving players regular contact along the coast.
                approachRoute = {
                    safeZoneRadius = 50 * Measure.nauticalMile,
                    waypointFractions = { 0.35, 0.45, 0.55, 0.65, 0.75, 0.85, 0.94 },
                    targetsPerWaypoint = {
                        patrolCount = { 4, 6 },
                        armorCount = { 1, 3 },
                        convoyCount = { 0, 1 },
                        checkpointCount = { 1, 2 },
                    },
                    -- Positive offsets are southwest of this route, toward the
                    -- coastal lowlands. Inland of the route is mountains.
                    corridorOffsetMin = -5000,
                    corridorOffsetMax = 8000,
                },
            },
        },
        southwest_coast = {
            name = "Kobuleti/Senaki/Kutaisi Area",
            aerodromes = { "Kobuleti", "Senaki-Kolkhi", "Kutaisi" },
            playtimes = { "90" },
            -- Southeast of the target aerodromes, in the Erusean rear, looking for flat areas
            spawnConstraints = {
                angleMin = math.pi * 0.5, -- East
                angleMax = math.pi, -- South (SE quadrant)
                minDistance = 5 * Measure.nauticalMile, -- ~5 nm
                maxDistance = 15 * Measure.nauticalMile, -- ~15 nm
            },
        },
        northeast = {
            name = "Mozdok Area",
            aerodromes = { "Mozdok" },
            playtimes = { "180" },
            -- Default spawn constraints work well for Mozdok
        },
        southeast = {
            name = "Tbilisi/Vaziani Area",
            aerodromes = { "Tbilisi-Lochini", "Vaziani" },
            playtimes = { "180" },
            -- Deep strike area - no good frontline positions, focus on defense and logistics
            spawnConstraints = {
                noFrontline = true,
            },
        },
    },

    -- Battlefield spawning distances from aerodromes
    battlefieldDistance = {
        min = 10 * Measure.nauticalMile, -- 10 nm
        max = 40 * Measure.nauticalMile, -- 40 nm
    },

    -- Enemy fighter response (AirIntercept). Airborne players within
    -- targetRadius of a target or frontline platoon draw interceptors, unless
    -- they are inside the range of an ISAF Patriot launcher.
    airIntercept = {
        -- Covers BVR missile and stand-off weapon launch ranges
        targetRadius = 40 * Measure.nauticalMile,
        patriotLauncherType = "Patriot ln",
        -- ThreatRange of "Patriot ln" in Quaggles' DCS Lua Datamine
        -- (_G/db/Units/Cars/Car/Patriot ln.lua)
        patriotRange = 100000,
        -- Difficulties on which approach route targets also draw interceptors
        approachRouteDifficulties = { Hard = true },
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
        -- Minimum distance from Krymsk - safe zone (no approach route targets)
        safeZoneRadius = 120 * Measure.nauticalMile, -- 120 nm
        -- Waypoints as fraction of distance from Krymsk to target centroid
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
        -- the right of the route as seen from Krymsk.
        corridorOffsetMin = -8000,
        corridorOffsetMax = 8000,
    },

    -- Player and support aircraft airbase name. Position is read into state.homeAirbase at init.
    homeAirbase = "Krymsk",

    -- Support aircraft tracks by region. Each is an Anchored orbit: `offset`
    -- (from Krymsk) is the middle of the hot leg, flown on `hotLegHeading`
    -- (radians true) into the ARCP at its far end. The hot legs point toward
    -- the target area so receivers come off the tanker heading for the fight.
    -- See docs/scripting/reference/ai/tasks.md#anchored-pattern-geometry.
    supportRacetracks = {
        -- Maykop: 15 nm south of Krymsk
        northwest = {
            offset = { x = -(15 * Measure.nauticalMile), y = 0 },
            legLength = 50000,
            hotLegHeading = math.pi, -- southbound
        },
        -- Gudauta/Sukhumi: 50 nm SE of Krymsk (~130 degrees, toward the target area)
        central_coast = {
            offset = { x = -(50 * Measure.nauticalMile * 0.64), y = 50 * Measure.nauticalMile * 0.77 },
            legLength = 60000,
            hotLegHeading = math.pi * 0.75, -- 135, along the route
        },
        -- Kobuleti/Senaki/Kutaisi: 50 nm SE of Krymsk
        southwest_coast = {
            offset = { x = -(50 * Measure.nauticalMile * 0.64), y = 50 * Measure.nauticalMile * 0.77 },
            legLength = 60000,
            hotLegHeading = math.pi * 0.75,
        },
        -- Mozdok: 100 nm east of Krymsk along the Krymsk-Mozdok axis (~98 degrees)
        northeast = {
            offset = { x = -(100 * Measure.nauticalMile * 0.14), y = 100 * Measure.nauticalMile * 0.99 },
            legLength = 80000,
            hotLegHeading = math.pi / 2, -- eastbound
        },
        -- Tbilisi: 180 nm SE of Krymsk (~117 degrees)
        southeast = {
            offset = { x = -(180 * Measure.nauticalMile * 0.45), y = 180 * Measure.nauticalMile * 0.89 },
            legLength = 80000,
            hotLegHeading = math.pi * 0.65, -- 117, along the route
        },
    },

    -- Bank angle of the turns at each end of a support track. Each track's
    -- width is the turn diameter at this bank and the aircraft's orbit TAS
    -- (about 12 nm for Texaco), so receivers can stay connected through the
    -- turns.
    supportTrackBank = math.rad(20),
    -- Each support aircraft's track is shifted this far right of the previous
    -- one; altitude blocks keep them apart where the ovals overlap
    supportTrackSpacing = 5000,
    -- Turn direction of every support track (false = left turns)
    supportTrackClockwise = false,

    -- Support aircraft group names, orbit altitudes (feet MSL) and target
    -- indicated airspeeds (knots). The Orbit task takes TAS in m/s, which is
    -- derived at runtime from IAS and altitude (see indicatedToTrueAirspeed).
    -- Each aircraft gets its own altitude block; no per-index offset is added.
    ---@type SupportAircraft[]
    supportAircraft = {
        {
            name = "Magic",
            role = "in-game E-3A AWACS, datalink only, no voice",
            altitudeFt = 30000,
            iasKnots = 280,
        },
        -- Tanker radio and TACAN are read from the group in the mission file
        { name = "Texaco", altitudeFt = 20000, iasKnots = 280, tankerType = "boom" },
        { name = "Arco", altitudeFt = 18000, iasKnots = 250, tankerType = "drogue" },
        { name = "Shell", altitudeFt = 15000, iasKnots = 200, tankerType = "slow boom" },
    },

    -- SAM site counts by difficulty
    samCounts = {
        Easy = {
            SA2Incomplete = { 1, 2 },
            SA9 = { 1, 2 },
            SA13 = { 1, 2 },
        },
        Normal = {
            SA2 = { 0, 1 },
            SA3 = { 1, 2 },
            SA6 = { 1, 2 },
            SA8 = { 2, 3 },
            EWR = { 2, 3 },
        },
        Hard = {
            SA10 = { 1, 1 },
            SA11 = { 1, 2 },
            SA6 = { 1, 2 },
            SA15 = { 2, 3 },
            EWR = { 2, 4 },
        },
    },
}

OperationInfinity.state = {
    initialized = false,
    missionGenerated = false,

    -- Airbase positions read at init: { name, x, y }
    ---@type { name: string, x: number, y: number }?
    homeAirbase = nil,
    aerodromes = {}, -- Keyed by airbase name

    -- Settings (locked when first player selects both)
    difficulty = nil,
    -- Target selection: either a playtime (random region) or a region key
    playtime = nil,
    chosenRegionKey = nil,
    settingsLockedBy = nil,

    -- Generated battlefield
    battlefield = {
        ---@type { name: string }?
        region = nil, -- Selected aerodrome region
        regionKey = nil, -- Key of the selected region (for racetrack lookup)
        targetAerodromes = {}, -- Aerodromes in the selected region
        frontline = {
            ---@type Vec2?
            center = nil, -- Center point of the frontline
            ---@type Vec2?
            axis = nil, -- Direction vector along the frontline
            ---@type Vec2?
            approachDir = nil, -- Direction vector from Krymsk toward enemy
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
    difficultyMenu = nil,
    playtimeMenu = nil,
    regionMenu = nil,

    -- Player tracking
    knownPlayers = {},

    -- Dynamic spawn template groups, keyed by unit ID. Set by init
    ---@type table<number, TemplateSlot>
    templateSlots = {},

    -- Players in a template slot who are waiting to be moved to spectators,
    -- keyed by player ID
    pendingTemplateKicks = {},

    -- Group IDs with per-group F10 items, keyed by group name
    menuGroups = {},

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
local COMPLETION_MESSAGE_SECONDS = 15
local INFO_MESSAGE_SECONDS = 30
local MISSION_END_MESSAGE_SECONDS = 60

-- Scheduling delays and intervals (seconds)
local FIRE_TARGET_FIRST_UPDATE_DELAY = 15
local COORDINATES_DELAY = 3
local WELCOME_DELAY = 3
local ORBIT_FIRST_CHECK_DELAY = 60
local ORBIT_CHECK_INTERVAL = 30
local MISSION_TIMER_INTERVAL = 10
local PLAYER_CHECK_FIRST_DELAY = 2
local PLAYER_CHECK_INTERVAL = 5

local log = Logging:create("OperationInfinity")
local logError = Logging:createError("OperationInfinity")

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
        local why = vGroup.spawnFailed and "failed to spawn" or "destroyed"
        log("Removed hint for " .. vGroup.name .. " (" .. why .. ")")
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
        log("Removed enemy concentration marker at " .. Spatial:formatPosition(center))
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
        log("No ISAF positions for frontline, skipping FEBA shape")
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
        -- Fall back to sorting by x coordinate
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
    trigger.action.textToAll(
        coalition.side.BLUE,
        self:nextMarkerID(),
        {
            x = centerPos.x - centerPos.engageDir.x * FEBA_LABEL_OFFSET_METERS,
            y = land.getHeight(centerPos),
            z = centerPos.y - centerPos.engageDir.y * FEBA_LABEL_OFFSET_METERS,
        },
        FEBA_LINE_COLOR,
        TRANSPARENT, -- background
        FEBA_LABEL_FONT_SIZE,
        true, -- readOnly
        "FEBA"
    )

    log("Added FEBA shape with " .. #positions .. " positions")
end

---Select a random region that offers the given playtime.
---@param playtime string Minutes, as an F10 menu key
---@return { key: string, region: AerodromeRegion }? selected nil if no region offers the playtime
function OperationInfinity:selectRegionForPlaytime(playtime)
    local matchingRegions = {}
    for key, region in pairs(self.config.aerodromeRegions) do
        for _, pt in ipairs(region.playtimes) do
            if pt == playtime then
                matchingRegions[#matchingRegions + 1] = { key = key, region = region }
                break
            end
        end
    end
    if #matchingRegions == 0 then
        log("WARNING: No regions match playtime " .. playtime)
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
---@return string[] names Sorted by name
function OperationInfinity:getInterceptAirfields()
    local home = self.state.homeAirbase
    if not home then
        logError("Home airbase position is not resolved; no airfields launch interceptors")
        return {}
    end
    local nearestTargetDistance = math.huge
    for _, aerodrome in ipairs(self.state.battlefield.targetAerodromes) do
        nearestTargetDistance = math.min(nearestTargetDistance, Spatial:getDistance2D(home, aerodrome))
    end

    local names = {}
    for name, aerodrome in pairs(self.state.aerodromes) do
        local isAtOrBeyondTargetArea = Spatial:getDistance2D(home, aerodrome) >= nearestTargetDistance
        if isAtOrBeyondTargetArea then
            names[#names + 1] = name
        end
    end
    table.sort(names)
    return names
end

---Build the intercept zone: a circle around each frontline platoon and each
---placed target, minus the range of each ISAF Patriot launcher. Approach
---route targets count only on the difficulties in
---`config.airIntercept.approachRouteDifficulties`.
---@return InterceptZone
function OperationInfinity:buildInterceptZone()
    local config = self.config.airIntercept
    local battlefield = self.state.battlefield
    local includeApproachRoute = config.approachRouteDifficulties[self.state.difficulty] == true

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
        local drawsInterceptors = includeApproachRoute or not target.isApproachRoute
        if drawsInterceptors then
            addCircle(target)
        end
    end

    ---@type InterceptCircle[]
    local exclusions = {}
    for _, group in ipairs(coalition.getGroups(coalition.side.BLUE, Group.Category.GROUND)) do
        for _, unit in ipairs(group:getUnits()) do
            if unit:getTypeName() == config.patriotLauncherType then
                exclusions[#exclusions + 1] = { center = Spatial:toVec2(unit:getPoint()), radius = config.patriotRange }
            end
        end
    end
    if #exclusions == 0 then
        log("WARNING: no " .. config.patriotLauncherType .. " found, the intercept zone has no exclusions")
    end

    return { circles = circles, exclusions = exclusions }
end

---Add the coalition-wide F10 Mission Settings menu: difficulty, target by
---duration, and target aerodrome.
function OperationInfinity:setupMenu()
    -- Create root menu
    self.state.settingsMenu = missionCommands.addSubMenuForCoalition(coalition.side.BLUE, "Mission Settings", nil)

    -- Difficulty submenu
    self.state.difficultyMenu =
        missionCommands.addSubMenuForCoalition(coalition.side.BLUE, "Difficulty", self.state.settingsMenu)

    local difficulties = {
        { key = "VeryEasy", label = "Very Easy (Training - no enemies shoot back)" },
        { key = "Easy", label = "Easy (Light defenses, IR missiles only)" },
        { key = "Normal", label = "Normal (IADS, semi-active radar missiles)" },
        { key = "Hard", label = "Hard (Layered IADS, active radar missiles)" },
    }

    for _, diff in ipairs(difficulties) do
        missionCommands.addCommandForCoalition(coalition.side.BLUE, diff.label, self.state.difficultyMenu, function()
            OperationInfinity:selectDifficulty(diff.key)
        end)
    end

    -- Playtime submenu
    self.state.playtimeMenu = missionCommands.addSubMenuForCoalition(
        coalition.side.BLUE,
        "Select Target by Duration",
        self.state.settingsMenu
    )

    local playtimes = {
        { key = "45", label = "45 Minutes (Western Caucasus)" },
        { key = "90", label = "90 Minutes (Central Caucasus)" },
        { key = "180", label = "180 Minutes (Eastern Caucasus)" },
    }

    for _, pt in ipairs(playtimes) do
        missionCommands.addCommandForCoalition(coalition.side.BLUE, pt.label, self.state.playtimeMenu, function()
            OperationInfinity:selectPlaytime(pt.key)
        end)
    end

    -- Target aerodrome submenu
    self.state.regionMenu =
        missionCommands.addSubMenuForCoalition(coalition.side.BLUE, "Select Target Aerodrome", self.state.settingsMenu)

    for _, key in ipairs(self:getRegionKeysInMenuOrder()) do
        local label = self.config.aerodromeRegions[key].name
        missionCommands.addCommandForCoalition(coalition.side.BLUE, label, self.state.regionMenu, function()
            OperationInfinity:selectRegion(key)
        end)
    end
end

---Tell the coalition when settings can no longer change.
---@return boolean generated True if the mission is already generated
function OperationInfinity:rejectIfGenerated()
    if self.state.missionGenerated then
        trigger.action.outTextForCoalition(coalition.side.BLUE, "Mission already generated!", SETTING_MESSAGE_SECONDS)
    end
    return self.state.missionGenerated
end

---F10 menu command. Generates the mission once a target is also chosen.
---@param difficulty string "VeryEasy", "Easy", "Normal", or "Hard"
function OperationInfinity:selectDifficulty(difficulty)
    if self:rejectIfGenerated() then
        return
    end

    self.state.difficulty = difficulty
    trigger.action.outTextForCoalition(coalition.side.BLUE, "Difficulty set to: " .. difficulty, SETTING_MESSAGE_SECONDS)

    self:checkAndGenerate()
end

---F10 menu command: target a random region with this playtime. Replaces a
---chosen region. Generates the mission once a difficulty is also chosen.
---@param playtime string Minutes, as an F10 menu key
function OperationInfinity:selectPlaytime(playtime)
    if self:rejectIfGenerated() then
        return
    end

    self.state.playtime = playtime
    self.state.chosenRegionKey = nil
    trigger.action.outTextForCoalition(
        coalition.side.BLUE,
        "Playtime set to: " .. playtime .. " minutes",
        SETTING_MESSAGE_SECONDS
    )

    self:checkAndGenerate()
end

---F10 menu command: target this region. Replaces a chosen playtime.
---Generates the mission once a difficulty is also chosen.
---@param regionKey string Key in `config.aerodromeRegions`
function OperationInfinity:selectRegion(regionKey)
    if self:rejectIfGenerated() then
        return
    end

    self.state.chosenRegionKey = regionKey
    self.state.playtime = nil
    local regionName = self.config.aerodromeRegions[regionKey].name
    trigger.action.outTextForCoalition(coalition.side.BLUE, "Target set to: " .. regionName, SETTING_MESSAGE_SECONDS)

    self:checkAndGenerate()
end

---Lock settings and generate the battlefield once a difficulty and a target
---are chosen.
function OperationInfinity:checkAndGenerate()
    local targetIsChosen = self.state.playtime ~= nil or self.state.chosenRegionKey ~= nil
    if self.state.difficulty and targetIsChosen and not self.state.missionGenerated then
        self:lockSettings()
        self:generateBattlefield()
    end
end

---Remove the Mission Settings menu.
function OperationInfinity:lockSettings()
    -- Remove menu items
    if self.state.settingsMenu then
        missionCommands.removeItemForCoalition(coalition.side.BLUE, self.state.settingsMenu)
        self.state.settingsMenu = nil
        self.state.difficultyMenu = nil
        self.state.playtimeMenu = nil
        self.state.regionMenu = nil
    end
end

---Select the target region and run battlefield generation as a batched
---sequence of steps.
function OperationInfinity:generateBattlefield()
    self.state.missionGenerated = true

    local selected = self:selectTargetRegion()
    if not selected then
        local message = "No region available for playtime " .. tostring(self.state.playtime)
        logError(message)
        trigger.action.outTextForCoalition(coalition.side.BLUE, "ERROR: " .. message, ERROR_MESSAGE_SECONDS)
        return
    end

    self.state.battlefield.region = selected.region
    self.state.battlefield.regionKey = selected.key
    self.state.battlefield.targetAerodromes = {}
    self.state.battlefield.spawnConstraints = selected.region.spawnConstraints or {}

    -- Populate target aerodromes from the selected region
    for _, name in ipairs(selected.region.aerodromes) do
        self.state.battlefield.targetAerodromes[#self.state.battlefield.targetAerodromes + 1] =
            self.state.aerodromes[name]
    end

    -- Build virtualization notice for longer missions. A region chosen
    -- directly counts as its shortest playtime.
    local effectivePlaytime = self.state.playtime or selected.region.playtimes[1]
    local virtNote = ""
    if effectivePlaytime == "90" or effectivePlaytime == "180" then
        local spawnNm = Measure.toNauticalMiles(Virtualization.config.spawnDistance)
        virtNote = "\n\nNote: For performance, ground units are virtualized "
            .. "and spawn when a player is within "
            .. spawnNm
            .. " nm."
    end

    log(
        "Generating battlefield - Difficulty: "
        .. self.state.difficulty
        .. ", Playtime: "
        .. tostring(self.state.playtime)
        .. ", Region: "
        .. selected.region.name
    )

    Virtualization.config.maxVirtualUnits = self.config.maxSpawnedUnits - self.config.airDefenseUnitReserve

    -- Store context for async generation
    local genContext = {
        selected = selected,
        virtNote = virtNote,
    }

    ---Show a generation progress message to the blue coalition.
    ---@param msg string
    local function progress(msg)
        trigger.action.outTextForCoalition(coalition.side.BLUE, msg, PROGRESS_MESSAGE_SECONDS)
    end

    ---Build an air defense step function, skipped on Very Easy, where no
    ---enemies shoot back.
    ---@param msg string Progress message
    ---@param generate fun(self: table, onComplete: fun()) BattlefieldGeneration method
    ---@return fun(ctx: table, done: fun())
    local function airDefenseStep(msg, generate)
        return function(_, done)
            if OperationInfinity.state.difficulty == "VeryEasy" then
                done()
                return
            end
            progress(msg)
            generate(BattlefieldGeneration, done)
        end
    end

    -- Run generation as async sequence
    BatchScheduler:runSequence({
        context = genContext,
        steps = {
            {
                name = "frontline",
                fn = function(ctx, done)
                    progress("Generating frontline...")
                    BattlefieldGeneration:generateFrontlineBatched(done)
                end,
            },
            {
                name = "behind_lines",
                fn = function(ctx, done)
                    progress("Deploying enemy forces...")
                    BattlefieldGeneration:generateBehindLinesTargetsBatched(done)
                end,
            },
            {
                name = "approach_route",
                fn = function(ctx, done)
                    progress("Deploying approach route targets...")
                    BattlefieldGeneration:generateApproachRouteTargetsBatched(done)
                end,
            },
            {
                name = "air_defenses",
                fn = airDefenseStep("Deploying air defenses...", BattlefieldGeneration.generateAirDefensesBatched),
            },
            {
                name = "ewrs",
                fn = airDefenseStep("Deploying radar networks...", BattlefieldGeneration.generateEWRsBatched),
            },
            {
                name = "airbase_shorad",
                fn = airDefenseStep(
                    "Deploying airbase defenses...",
                    BattlefieldGeneration.generateAirbaseSHORADBatched
                ),
            },
            {
                name = "init_systems",
                fn = function(ctx, done)
                    progress("Initializing combat systems...")
                    Virtualization:init()
                    Virtualization:spawnPermanentGroupsBatched(function()
                        AirIntercept:init()
                        AirIntercept:enable(
                            OperationInfinity.state.difficulty,
                            OperationInfinity:getInterceptAirfields(),
                            OperationInfinity:buildInterceptZone()
                        )
                        IADS:init()
                        IADS:enable(OperationInfinity.state.difficulty)
                        -- Start fire target wandering for visual interest
                        timer.scheduleFunction(function(_, time)
                            BattlefieldGeneration:updateFireTargets()
                            return time + OperationInfinity.config.frontline.fireTargetWanderInterval
                        end, nil, timer.getTime() + FIRE_TARGET_FIRST_UPDATE_DELAY)
                        done()
                    end)
                end,
            },
            {
                name = "markers",
                fn = function(ctx, done)
                    progress("Generating map markers...")
                    OperationInfinity:generateMapMarkersBatched(done)
                end,
            },
            {
                name = "support_aircraft",
                fn = function(ctx, done)
                    progress("Launching support aircraft...")
                    OperationInfinity:activateSupportAircraft(OperationInfinity.state.battlefield.regionKey)
                    done()
                end,
            },
        },
        onComplete = function(ctx)
            -- Display completion message
            local playtimeLine = ""
            if OperationInfinity.state.playtime then
                playtimeLine = "Playtime: " .. OperationInfinity.state.playtime .. " minutes\n"
            end
            local completionMsg = "=== OPERATION INFINITY ===\n"
                .. "Difficulty: "
                .. OperationInfinity.state.difficulty
                .. "\n"
                .. playtimeLine
                .. "Target Area: "
                .. ctx.selected.region.name
                .. "\n\n"
                .. "BATTLEFIELD READY\n\n"
                .. "Good hunting, pilots!"
                .. ctx.virtNote
            trigger.action.outTextForCoalition(coalition.side.BLUE, completionMsg, COMPLETION_MESSAGE_SECONDS)

            -- Display coordinates after a short delay
            timer.scheduleFunction(function()
                OperationInfinity:displayCoordinates()
            end, nil, timer.getTime() + COORDINATES_DELAY)

            -- Add Mission Info menu for on-demand target info
            OperationInfinity:setupMissionInfoMenu()

            log("Battlefield generation complete")
        end,
    })
end

---Format a position as latitude/longitude (degrees and decimal minutes) and MGRS.
---@param pos Vec2
---@return string latLon
---@return string mgrs
function OperationInfinity:formatCoordinates(pos)
    local MINUTES_PER_DEGREE = 60

    -- Convert to Lat/Lon
    local lat, lon, alt = coord.LOtoLL({ x = pos.x, y = 0, z = pos.y })

    -- Convert to MGRS
    local mgrs = coord.LLtoMGRS(lat, lon)
    local mgrsStr = mgrs.UTMZone
        .. mgrs.MGRSDigraph
        .. " "
        .. string.format("%05d", math.floor(mgrs.Easting))
        .. " "
        .. string.format("%05d", math.floor(mgrs.Northing))

    -- Format Lat/Lon
    local latDir = lat >= 0 and "N" or "S"
    local lonDir = lon >= 0 and "E" or "W"
    local latDeg = math.floor(math.abs(lat))
    local latMin = (math.abs(lat) - latDeg) * MINUTES_PER_DEGREE
    local lonDeg = math.floor(math.abs(lon))
    local lonMin = (math.abs(lon) - lonDeg) * MINUTES_PER_DEGREE

    local llStr = string.format("%02d*%06.3f'%s %03d*%06.3f'%s", latDeg, latMin, latDir, lonDeg, lonMin, lonDir)

    return llStr, mgrsStr
end

---Show the target area, target aerodrome coordinates, support assets, and
---difficulty.
---@param groupID? number Group to show the message to; nil shows it to the blue coalition
function OperationInfinity:displayCoordinates(groupID)
    if not self.state.missionGenerated then
        return
    end

    local region = self.state.battlefield.region
    local aerodromes = self.state.battlefield.targetAerodromes

    -- Build list of aerodrome coordinates
    local coordLines = {}
    for _, aerodrome in ipairs(aerodromes) do
        local llStr, mgrsStr = self:formatCoordinates(aerodrome)
        coordLines[#coordLines + 1] = string.format("  %s:\n    MGRS: %s\n    LL: %s", aerodrome.name, mgrsStr, llStr)
    end

    local msg = string.format(
        "=== TARGET AREA ===\n"
        .. "%s\n\n"
        .. "Target Aerodromes:\n%s\n\n"
        .. "Support Assets:\n%s\n\n"
        .. "Difficulty: %s\n"
        .. "Good hunting!",
        region.name,
        table.concat(coordLines, "\n"),
        self:getSupportAssetText(),
        self.state.difficulty
    )

    -- No group means the generation-complete announcement, which goes to everyone
    if groupID then
        trigger.action.outTextForGroup(groupID, msg, INFO_MESSAGE_SECONDS)
    else
        trigger.action.outTextForCoalition(coalition.side.BLUE, msg, INFO_MESSAGE_SECONDS)
    end
end

---Format the bearing (degrees true) and range (nm) of `point` from Krymsk, as "112/45".
---@param point Vec2
---@return string
function OperationInfinity:formatFromHome(point)
    local direction, range = Spatial:getDirection(self.state.homeAirbase, point)
    local bearing = Measure.toHeadingDegrees(math.atan2(direction.y, direction.x))
    return string.format("%03d/%d", bearing, Measure.toNauticalMiles(range))
end

---Format the radio and TACAN of a mission-file group.
---@param groupName string
---@return string text "unknown" if the group is not in the mission file
local function missionCommsText(groupName)
    local groupData = MissionFile:getGroup(groupName)
    if not groupData then
        return "unknown"
    end
    return MissionFile:getAircraftCommsText(groupData)
end

---Format the callsigns and frequencies of all support assets, one per line.
---Once a region is selected, also the tanker track and each tanker's ARCP.
---@return string
function OperationInfinity:getSupportAssetText()
    -- CarrierOps.config.recoveryTanker.speed is the TAS for this IAS
    local RECOVERY_TANKER_KIAS = 250

    local regionKey = self.state.battlefield.regionKey
    local lines = {}
    for i, aircraft in ipairs(self.config.supportAircraft) do
        if aircraft.tankerType then
            local line = string.format(
                "  %s (%s): %s, %d ft, %d KIAS",
                aircraft.name,
                aircraft.tankerType,
                missionCommsText(aircraft.name),
                aircraft.altitudeFt,
                aircraft.iasKnots
            )
            if regionKey then
                line = line .. ", ARCP " .. self:formatFromHome(self:getSupportOrbit(regionKey, i).arcp) .. " Krymsk"
            end
            lines[#lines + 1] = line
        else
            lines[#lines + 1] = string.format("  %s (%s)", aircraft.name, aircraft.role)
        end
    end
    if regionKey then
        local orbit = self:getSupportOrbit(regionKey, 1)
        lines[#lines + 1] = string.format(
            "  Tanker tracks: hot leg %03dT ends at the ARCP, %s turns, %d nm legs",
            Measure.toHeadingDegrees(orbit.hotLegDir),
            orbit.clockWise and "right" or "left",
            Measure.toNauticalMiles(orbit.legLength)
        )
    end
    lines[#lines + 1] = "  CVN-74 Stennis: " .. CarrierOps:getSystemsText()
    -- Arco 2-1 is a mission-file group steered by CarrierOps, not on the regional racetrack
    local recovery = CarrierOps.config.recoveryTanker
    lines[#lines + 1] = string.format(
        "  Arco 2-1 (S-3B basket): %s, %d ft, %d KIAS beside the carrier's into-wind leg",
        missionCommsText(recovery.groupName),
        Measure.toFeet(recovery.altitude),
        RECOVERY_TANKER_KIAS
    )
    return table.concat(lines, "\n")
end

---Add (or replace) the group's F10 Mission Info command.
---@param groupID number
function OperationInfinity:addMissionInfoMenu(groupID)
    missionCommands.removeItemForGroup(groupID, { "Mission Info" })
    missionCommands.addCommandForGroup(groupID, "Mission Info", nil, function()
        OperationInfinity:displayCoordinates(groupID)
    end)
end

---Add the Mission Info command for every known player group.
function OperationInfinity:setupMissionInfoMenu()
    for _, groupID in pairs(self.state.menuGroups) do
        self:addMissionInfoMenu(groupID)
    end
end

---Record a player group and, once the mission is generated, add its Mission
---Info command. Mission Info is per-group so replies go only to the requesting
---group. Called for every player group by `OperationInfinity:checkForNewPlayers`.
---@param group Group
function OperationInfinity:setupGroupMenus(group)
    local groupName = group:getName()
    if self.state.menuGroups[groupName] then
        return
    end
    local groupID = group:getID()
    self.state.menuGroups[groupName] = groupID

    if self.state.missionGenerated then
        self:addMissionInfoMenu(groupID)
    end
end

---Add the FEBA shape, aerodrome objective marks, target hints, and enemy
---concentration circles to the F10 map, in batches.
---@param onComplete? fun()
function OperationInfinity:generateMapMarkersBatched(onComplete)
    -- Aerodrome objective marks are this far (min/max meters) from the aerodrome
    local OBJECTIVE_MARK_OFFSET_METERS = { 1000, 3000 }

    log("Generating map markers (batched)...")

    -- Build array of all markers to create
    local markerItems = {}

    -- FEBA shape (single frontline)
    markerItems[#markerItems + 1] = {
        type = "feba_shape",
    }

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

    BatchScheduler:processArray({
        array = markerItems,
        callback = function(item)
            if item.type == "feba_shape" then
                OperationInfinity:addFEBAShape()
            elseif item.type == "enemy_concentration" then
                OperationInfinity:addEnemyConcentration(item.concentration)
                log("Added enemy concentration with " .. #item.concentration.groups .. " platoons")
            elseif item.type == "target_hint" then
                OperationInfinity:addTargetHint(item.vGroup)
                log("Added target hint: " .. item.vGroup.hint .. " for " .. item.vGroup.name)
            else
                OperationInfinity:addMarker(item.label, item.pos)
                log("Added " .. item.type .. " marker: " .. item.label)
            end
        end,
        onComplete = function()
            log("Map markers generated")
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
        log("WARNING: No racetrack config for region '" .. tostring(regionKey) .. "', using default")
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

---@param aircraft SupportAircraft
---@return number altitude Meters
---@return number tas True airspeed, m/s
local function supportOrbitAltitudeAndSpeed(aircraft)
    local altitude = aircraft.altitudeFt * Measure.foot
    return altitude, indicatedToTrueAirspeed(aircraft.iasKnots * Measure.knot, altitude)
end

---Get the Anchored orbit geometry for a support aircraft. Each aircraft's hot
---leg is shifted right of the previous one by `config.supportTrackSpacing`,
---and its width is its turn diameter at `config.supportTrackBank`.
---@param regionKey string
---@param index integer Index in `config.supportAircraft`
---@return SupportOrbit
function OperationInfinity:getSupportOrbit(regionKey, index)
    local track = self:getRacetrackPosition(regionKey)
    local heading = track.hotLegHeading
    local right = (index - 1) * self.config.supportTrackSpacing
    local forward = track.legLength / 2
    local _, speed = supportOrbitAltitudeAndSpeed(self.config.supportAircraft[index])
    return {
        arcp = Spatial:offsetPoint(track, heading, forward, right),
        hotLegDir = heading,
        legLength = track.legLength,
        width = Spatial:turnDiameter(speed, self.config.supportTrackBank),
        clockWise = self.config.supportTrackClockwise,
    }
end

---Activate support aircraft with unlimited fuel and send them to their
---orbits for the region.
---@param regionKey string
function OperationInfinity:activateSupportAircraft(regionKey)
    local racetrack = self:getRacetrackPosition(regionKey)

    log("Activating support aircraft for region: " .. tostring(regionKey))
    log(
        string.format(
            "Support track hot leg center (%d, %d), hot leg %03d",
            math.floor(racetrack.x),
            math.floor(racetrack.y),
            Measure.toHeadingDegrees(racetrack.hotLegHeading)
        )
    )

    for i, aircraft in ipairs(self.config.supportAircraft) do
        -- Activate late activation group (spawns the aircraft)
        local group = Group.getByName(aircraft.name)
        if group then
            group:activate()
            -- The mission can run 8 hours; without this the aircraft go
            -- bingo, RTB and are never replaced
            group:getController():setCommand({ id = "SetUnlimitedFuel", params = { value = true } })
            log("Activated group with unlimited fuel: " .. aircraft.name)
        else
            log("WARNING: Could not find group to activate: " .. aircraft.name)
        end

        -- Each aircraft's track is shifted right of the previous one; altitude
        -- separation comes from each aircraft's own altitudeFt block
        local orbit = self:getSupportOrbit(regionKey, i)

        local orbitAltitude, orbitSpeed = supportOrbitAltitudeAndSpeed(aircraft)

        -- Schedule orbit task to be pushed once aircraft is airborne
        local orbitTask = {
            id = "Orbit",
            params = {
                pattern = "Anchored",
                point = orbit.arcp,
                hotLegDir = orbit.hotLegDir,
                legLength = orbit.legLength,
                width = orbit.width,
                clockWise = orbit.clockWise,
                altitude = orbitAltitude,
                speed = orbitSpeed,
            },
        }
        local groupName = aircraft.name
        local logArcpX = math.floor(orbit.arcp.x)
        local logArcpY = math.floor(orbit.arcp.y)

        ---Push the orbit task once the aircraft is airborne. Called by
        ---timer.scheduleFunction.
        ---@return number? nextTime Time of the next check, or nil once the task is pushed
        local function checkAndPushOrbit()
            local grp = Group.getByName(groupName)
            if not grp or not grp:isExist() then
                return timer.getTime() + ORBIT_CHECK_INTERVAL -- Group not ready yet, retry
            end

            local unit = grp:getUnit(1)
            if not unit or not unit:isExist() then
                return timer.getTime() + ORBIT_CHECK_INTERVAL -- Unit not ready yet, retry
            end

            -- Check if airborne (inAir returns true when not on ground)
            if unit:inAir() then
                local ctrl = grp:getController()
                if ctrl then
                    ctrl:pushTask(orbitTask)
                    log("Pushed orbit task to " .. groupName .. " with ARCP (" .. logArcpX .. ", " .. logArcpY .. ")")
                end
                return nil -- Done, stop polling
            else
                return timer.getTime() + ORBIT_CHECK_INTERVAL -- Not airborne yet
            end
        end

        -- Start polling after an initial delay; the groups air-start over Krymsk
        timer.scheduleFunction(checkAndPushOrbit, nil, timer.getTime() + ORBIT_FIRST_CHECK_DELAY)

        log(
            "Will push orbit task to "
            .. aircraft.name
            .. " once airborne, alt "
            .. aircraft.altitudeFt
            .. " ft, "
            .. aircraft.iasKnots
            .. " KIAS ("
            .. math.floor(orbitSpeed)
            .. " m/s TAS), ARCP ("
            .. logArcpX
            .. ", "
            .. logArcpY
            .. ")"
        )
    end
end

---Record the group ID and name of every dynamic spawn template group in the
---mission file.
function OperationInfinity:findTemplateGroups()
    for _, groupData in ipairs(MissionFile:getGroups()) do
        if groupData.dynSpawnTemplate then
            for _, unitData in ipairs(groupData.units) do
                self.state.templateSlots[unitData.unitId] = { groupID = groupData.groupId, groupName = groupData.name }
            end
        end
    end
end

---Find the template group of a slot ID. A slot ID is the unit ID, followed by
---`_` and the seat number for the back seats of multi-seat aircraft.
---@param slotID string
---@return TemplateSlot? template nil if the slot is not in a template group
function OperationInfinity:getTemplateSlot(slotID)
    local unitID = tonumber(string.match(slotID, "^(%d+)"))
    return unitID and self.state.templateSlots[unitID]
end

---Tell a player in a dynamic spawn template slot to use dynamic spawn, then
---move them to spectators after `TEMPLATE_SLOT_KICK_DELAY`. Template groups
---are listed as ordinary slots, but late activation keeps their aircraft from
---spawning, so the player has no aircraft.
---@param playerID number
---@param slotID string
---@param template TemplateSlot
function OperationInfinity:rejectTemplateSlot(playerID, slotID, template)
    local TEMPLATE_SLOT_KICK_DELAY = 10

    if self.state.pendingTemplateKicks[playerID] then
        return
    end
    self.state.pendingTemplateKicks[playerID] = true
    local playerName = net.get_name(playerID)
    log("Player " .. playerName .. " selected template slot " .. template.groupName .. "; moving to spectators")

    local message = "=== WRONG SLOT ===\n\n"
        .. "This slot is a dynamic spawn template and is not flyable.\n\n"
        .. "Return to the slot list and choose Dynamic Spawn at Krymsk or on the Stennis.\n\n"
        .. "You will be moved to spectators in "
        .. TEMPLATE_SLOT_KICK_DELAY
        .. " seconds."
    trigger.action.outTextForGroup(
        template.groupID,
        message,
        TEMPLATE_SLOT_KICK_DELAY,
        true -- Clear other messages so this one is not lost among them
    )
    -- The group's aircraft does not exist, so also send the message in chat
    net.send_chat_to(message, playerID)

    timer.scheduleFunction(function()
        OperationInfinity.state.pendingTemplateKicks[playerID] = nil
        local stillInSlot = net.get_player_info(playerID, "slot") == slotID
        if not stillInSlot then
            log("Player " .. playerName .. " left template slot " .. template.groupName .. " before being moved")
            return
        end
        net.force_player_slot(playerID, 0, "")
        log("Moved player " .. playerName .. " from template slot " .. template.groupName .. " to spectators")
    end, nil, timer.getTime() + TEMPLATE_SLOT_KICK_DELAY)
end

---Move every player in a dynamic spawn template slot to spectators.
function OperationInfinity:checkTemplateSlots()
    for _, playerID in ipairs(net.get_player_list()) do
        local slotID = net.get_player_info(playerID, "slot") or ""
        local template = self:getTemplateSlot(slotID)
        if template then
            self:rejectTemplateSlot(playerID, slotID, template)
        end
    end
end

---Set up F10 menus for every player group, and send each new player a welcome
---message, or the mission info once the mission is generated.
function OperationInfinity:checkForNewPlayers()
    local players = coalition.getPlayers(coalition.side.BLUE)

    for _, player in ipairs(players) do
        local group = player and player:isExist() and player:getGroup()
        if group then
            self:setupGroupMenus(group)

            local name = player:getName()
            if not self.state.knownPlayers[name] then
                local groupID = group:getID()
                self.state.knownPlayers[name] = true
                log("New player joined: " .. name)

                -- Schedule welcome/status message after a short delay
                timer.scheduleFunction(function()
                    if OperationInfinity.state.missionGenerated then
                        -- Mission already generated - show coordinates
                        OperationInfinity:displayCoordinates(groupID)
                    else
                        -- Mission not yet generated - show welcome message with instructions
                        trigger.action.outTextForGroup(
                            groupID,
                            "=== OPERATION INFINITY ===\n\n"
                            .. "Welcome to Operation Infinity!\n\n"
                            .. "Use the F10 menu to select:\n"
                            .. "  1. Difficulty\n"
                            .. "  2. Target, by duration or by aerodrome\n\n"
                            .. "The first player to make both selections locks the settings for all players.\n\n"
                            .. "Support assets will launch after settings are selected.\n\n"
                            .. "See your kneeboard for comms plan",
                            INFO_MESSAGE_SECONDS
                        )
                    end
                end, nil, timer.getTime() + WELCOME_DELAY)
            end
        end
    end
end

---Get mission settings and the stats of Virtualization, AirIntercept, and IADS.
---@return table
function OperationInfinity:getStats()
    local virtStats = Virtualization:getStats()
    local airStats = AirIntercept:getStats()
    local iadsStats = IADS:getStats()

    return {
        missionGenerated = self.state.missionGenerated,
        difficulty = self.state.difficulty,
        playtime = self.state.playtime,
        frontlinePlatoons = #self.state.battlefield.frontline.isafPositions,
        virtualization = virtStats,
        airIntercept = airStats,
        iads = iadsStats,
    }
end

---Schedule the mission time limit: warnings before the end, then the end
---message and `config.missionEndFlag`.
function OperationInfinity:startMissionTimer()
    log("Starting mission timer - " .. self.config.missionDuration .. " seconds")

    ---Issue due time warnings, and end the mission when time runs out. Called
    ---by timer.scheduleFunction.
    ---@param currentTime number
    ---@return number? nextTime Time of the next check, or nil after the mission ends
    local function checkMissionTime(_, currentTime)
        local missionTime = timer.getTime()
        local timeRemaining = OperationInfinity.config.missionDuration - missionTime

        for _, warning in ipairs(OperationInfinity.config.missionWarnings) do
            if
                timeRemaining <= warning.remaining
                and not OperationInfinity.state.missionTimer.warningsIssued[warning.remaining]
            then
                OperationInfinity.state.missionTimer.warningsIssued[warning.remaining] = true
                trigger.action.outTextForCoalition(
                    coalition.side.BLUE,
                    "=== MISSION TIME WARNING ===\n\n"
                    .. warning.text
                    .. " remaining until mission end.\n\n"
                    .. "RTB and land before time expires!",
                    INFO_MESSAGE_SECONDS
                )
                log("Mission time warning: " .. warning.text .. " remaining")
            end
        end

        if timeRemaining <= 0 and not OperationInfinity.state.missionTimer.expired then
            OperationInfinity.state.missionTimer.expired = true
            local durationHours = string.format("%g", OperationInfinity.config.missionDuration / Measure.hour)
            trigger.action.outTextForCoalition(
                coalition.side.BLUE,
                "=== MISSION COMPLETE ===\n\n"
                .. "The "
                .. durationHours
                .. "-hour operation window has ended.\n\n"
                .. "Mission will restart shortly.\n\n"
                .. "Thank you for flying!",
                MISSION_END_MESSAGE_SECONDS
            )
            log("Mission time expired - setting end flag")
            trigger.action.setUserFlag(OperationInfinity.config.missionEndFlag, 1)
            return nil
        end

        return currentTime + MISSION_TIMER_INTERVAL
    end

    timer.scheduleFunction(checkMissionTime, nil, timer.getTime() + MISSION_TIMER_INTERVAL)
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

---Read airbase positions, add the F10 menu, and start the mission timer and
---player check loop. Runs once.
function OperationInfinity:init()
    if self.state.initialized then
        log("Already initialized!")
        return
    end

    log("Initializing Operation Infinity...")

    self:resolveAirbasePositions()
    self:findTemplateGroups()

    -- Random number generator seeding is not required in this environment

    -- Setup F10 menus
    self:setupMenu()

    -- Start mission time limit countdown
    self:startMissionTimer()

    -- Start player check loop - runs early to catch singleplayer and first multiplayer joiners
    -- The welcome message is displayed by checkForNewPlayers when players are detected
    timer.scheduleFunction(function(_, time)
        OperationInfinity:checkTemplateSlots()
        OperationInfinity:checkForNewPlayers()
        return time + PLAYER_CHECK_INTERVAL
    end, nil, timer.getTime() + PLAYER_CHECK_FIRST_DELAY)

    self.state.initialized = true
    log("Initialization complete")
end

OperationInfinity:init()

env.info("[OperationInfinity] Loaded successfully")
