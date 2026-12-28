-- Scenarios
--
-- The mission is built with ISAF on one of two sides of the map. From Krymsk,
-- players fight west to east. From Vaziani, they fight east to west. A scenario
-- lists what depends on the side: the home airbase, the target areas, and the
-- tanker tracks.
--
-- build_variants.py builds a mission for each side, with the scenario's home
-- airbase in the blue coalition.

-- Guard against multiple script loads
if _G.ScenariosLoaded then
    Logging:create("Scenarios").info("script already loaded")
    return
end
_G.ScenariosLoaded = true

---A target region offered in the F10 menu.
---@class AerodromeRegion
---@field name string
---@field aerodromes string[] Airbase names
---@field playtimes string[] Minutes, as F10 menu keys
---@field spawnConstraints? table Overrides for generation in this region
---@field allowsSA5? boolean True only where the tanker tracks are outside the SA-5's 255 km range, so it cannot shoot at players who are refueling

---A Race-Track orbit for the support aircraft. `offset` (from the home airbase)
---is the middle of the hot leg, flown on `hotLegHeading` into the ARCP at its
---far end. The hot legs point toward the target area so receivers come off the
---tanker heading for the fight.
---DCS picks the turn direction and width of a Race-Track orbit.
---@class SupportRacetrack
---@field offset Vec2 Meters
---@field legLength number Meters
---@field hotLegHeading number Radians true

---@class Scenario
---@field homeAirbase string Airbase where players spawn. Also the reference point for `supportRacetracks`
---@field playtimeMenu { key: string, label: string }[] F10 menu items, in order. `key` is minutes, as in `AerodromeRegion.playtimes`
---@field aerodromeRegions table<string, AerodromeRegion>
---@field supportRacetracks table<string, SupportRacetrack> Keyed like `aerodromeRegions`

---Scenario definitions, keyed by name, and the choice between them.
Scenarios = {}

-- Region spawnConstraints override the defaults in OperationInfinity.config:
--   angleMin/angleMax: radians clockwise from north: 0=North, pi/2=East, pi=South, 3pi/2=West
--   minDistance/maxDistance: meters from aerodrome
--   frontlineDistance: meters from the middle of the target aerodromes to the frontline
--   noFrontline: if true, skip frontline generation (logistics/defense only)

---@type table<string, Scenario>
Scenarios.definitions = {
    Krymsk = {
        homeAirbase = "Krymsk",
        playtimeMenu = {
            { key = "45", label = "45 Minutes (Western Caucasus)" },
            { key = "90", label = "90 Minutes (Central Caucasus)" },
            { key = "180", label = "180 Minutes (Eastern Caucasus)" },
        },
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
                allowsSA5 = true,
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
                allowsSA5 = true,
                -- Default spawn constraints work well for Mozdok
            },
            southeast = {
                name = "Tbilisi/Vaziani Area",
                aerodromes = { "Tbilisi-Lochini", "Vaziani" },
                playtimes = { "180" },
                allowsSA5 = true,
                -- Deep strike area - no good frontline positions, focus on defense and logistics
                spawnConstraints = {
                    noFrontline = true,
                },
            },
        },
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
    },
    Vaziani = {
        homeAirbase = "Vaziani",
        playtimeMenu = {
            { key = "45", label = "45 Minutes (Eastern and Central Caucasus)" },
            { key = "90", label = "90 Minutes (Black Sea Coast)" },
            { key = "180", label = "180 Minutes (Western Caucasus)" },
        },
        aerodromeRegions = {
            northeast = {
                name = "Mozdok Area",
                aerodromes = { "Mozdok" },
                playtimes = { "45" },
            },
            southwest_coast = {
                name = "Senaki/Kutaisi Area",
                -- Kobuleti would pull the frontline south, out of the valley
                aerodromes = { "Senaki-Kolkhi", "Kutaisi" },
                playtimes = { "45", "90" },
                -- In the coastal lowlands, west of the frontline
                spawnConstraints = {
                    angleMin = math.pi, -- South
                    angleMax = math.pi * 2, -- North, through west
                    minDistance = 5 * Measure.nauticalMile,
                    maxDistance = 15 * Measure.nauticalMile,
                    -- About 7 nm east of Kutaisi, the easternmost aerodrome.
                    -- Farther east, the valley is too narrow for the frontline.
                    frontlineDistance = 18 * Measure.nauticalMile,
                },
            },
            central_coast = {
                name = "Gudauta/Sukhumi Area",
                aerodromes = { "Gudauta", "Sukhumi-Babushara" },
                playtimes = { "90" },
                -- Mountainous terrain unsuitable for frontline - use deep strike targets
                spawnConstraints = {
                    noFrontline = true,
                    approachRoute = {
                        -- Negative offsets are southwest of this route, toward
                        -- the coastal lowlands. Inland of the route is mountains.
                        corridorOffsetMin = -15000,
                        corridorOffsetMax = 2000,
                    },
                },
            },
            northwest = {
                name = "Maykop Area",
                aerodromes = { "Maykop-Khanskaya" },
                playtimes = { "180" },
                spawnConstraints = {
                    -- Nearer Maykop, forest leaves less room for platoons
                    frontlineDistance = 32 * Measure.nauticalMile,
                },
                allowsSA5 = true,
            },
            northwest_coast = {
                name = "Krymsk Area",
                aerodromes = { "Krymsk" },
                playtimes = { "180" },
                spawnConstraints = {
                    -- The frontline is close to Krymsk because the foothills
                    -- farther east are forested. Targets are behind it.
                    frontlineDistance = 10 * Measure.nauticalMile,
                    angleMin = math.rad(210), -- SSW
                    angleMax = math.rad(380), -- NNE, through west
                    minDistance = 5 * Measure.nauticalMile,
                    maxDistance = 25 * Measure.nauticalMile,
                },
                allowsSA5 = true,
            },
        },
        -- The Caucasus ridge reaches 18,500 ft, and Shell, the lowest tanker, is
        -- at 15,000 ft. The highest terrain under these tracks, and on Shell's way
        -- to them, is about 12,300 ft. Check the terrain before moving a track.
        supportRacetracks = {
            -- Mozdok: 15 nm north of Vaziani
            northeast = {
                offset = { x = 15 * Measure.nauticalMile, y = -(4 * Measure.nauticalMile) },
                legLength = 50000,
                hotLegHeading = math.rad(344), -- toward Mozdok
            },
            -- Senaki/Kutaisi: 15 nm west of Vaziani
            southwest_coast = {
                offset = { x = 0, y = -(15 * Measure.nauticalMile) },
                legLength = 50000,
                hotLegHeading = math.rad(279), -- toward Kutaisi
            },
            -- Gudauta/Sukhumi: 50 nm WNW of Vaziani
            central_coast = {
                offset = { x = 14 * Measure.nauticalMile, y = -(48 * Measure.nauticalMile) },
                legLength = 60000,
                hotLegHeading = math.rad(287), -- along the route
            },
            -- Maykop: 80 nm WNW of Vaziani, on the direct line. At 100 nm, the
            -- Shell track would be over a 16,000 ft peak.
            northwest = {
                offset = { x = 44 * Measure.nauticalMile, y = -(67 * Measure.nauticalMile) },
                legLength = 80000,
                hotLegHeading = math.rad(303), -- toward Maykop
            },
            -- Krymsk: 190 nm WNW of Vaziani, on the direct line. Farther out,
            -- the tankers would be too close to an SA-5 near Krymsk.
            northwest_coast = {
                offset = { x = 86 * Measure.nauticalMile, y = -(169 * Measure.nauticalMile) },
                legLength = 80000,
                hotLegHeading = math.rad(297), -- toward Krymsk
            },
        },
    },
}

---Get the scenario whose home airbase is in the blue coalition. Raises an
---error if there is none.
---@return Scenario
function Scenarios:select()
    local log = Logging:create("Scenarios")
    for name, scenario in pairs(self.definitions) do
        local airbase = Airbase.getByName(scenario.homeAirbase)
        if airbase and airbase:getCoalition() == coalition.side.BLUE then
            log.info("scenario selected", { scenario = name, homeAirbase = scenario.homeAirbase })
            return scenario
        end
    end
    log.error("no scenario", { reason = "noBlueHomeAirbase" })
    error("No scenario has its home airbase in the blue coalition")
end

Logging:create("Scenarios").info("script loaded")
