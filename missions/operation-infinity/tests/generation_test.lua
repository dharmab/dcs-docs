-- Full battlefield generation across every start, difficulty, era, region, and
-- playtime
local h = require("harness")

-- Every era on Hard, which has every SAM type, and every other difficulty once
local SETTINGS = {
    { difficulty = "TrainingAirToGround", era = "Eighties" },
    { difficulty = "TrainingAirToAir", era = "PostColdWar" },
    { difficulty = "Normal", era = "Eighties" },
    { difficulty = "Hard", era = "Seventies" },
    { difficulty = "Hard", era = "Eighties" },
    { difficulty = "Hard", era = "PostColdWar" },
}
local DEFAULT_SEED_COUNT = 3
-- GENERATION_SEEDS=N runs seeds 1 through N, for longer soak runs
local seedCount = tonumber(os.getenv("GENERATION_SEEDS") or DEFAULT_SEED_COUNT)
assert(seedCount and seedCount >= 1, "GENERATION_SEEDS must be a positive number")
local SEEDS = {}
for seed = 1, seedCount do
    SEEDS[seed] = seed
end
local GENERATION_COMPLETE = "battlefield generated"

-- Put a player over every target aerodrome and every virtual group so all
-- of them spawn, then check the spawned world
local function spawnEverything(env)
    for i, vGroup in ipairs(Virtualization.state.virtualGroups) do
        env.addPlayer("Spawner-" .. i, vGroup.center.x, vGroup.center.y)
    end
    env.advance(120)
end

local function checkUniqueIDs(env)
    local groupIDs, groupNames, unitIDs, unitNames = {}, {}, {}, {}
    for _, g in ipairs(env.groups) do
        local id = g.groupID
        h.ok(not groupIDs[id], "duplicate group ID " .. tostring(id) .. " (" .. g.name .. ")")
        groupIDs[id] = g.name
        h.ok(not groupNames[g.name], "duplicate group name " .. g.name)
        groupNames[g.name] = true
        for _, u in ipairs(g.units) do
            h.ok(not unitIDs[u.unitID], "duplicate unit ID " .. tostring(u.unitID) .. " (" .. u.name .. ")")
            unitIDs[u.unitID] = true
            h.ok(not unitNames[u.name], "duplicate unit name " .. u.name)
            unitNames[u.name] = true
        end
    end
end

local function checkUnitData(env)
    for _, g in ipairs(env.spawnedGroups()) do
        h.ok(#g.units > 0, g.name .. " has no units")
        for _, u in ipairs(g.units) do
            h.ok(type(u.type) == "string" and u.type ~= "", u.name .. " has no type")
            h.ok(u.x == u.x and u.z == u.z, u.name .. " has a NaN position")
        end
    end
end

-- Every virtualized unit type has a role tag for its unit name
local function checkRoleTags()
    for _, groups in ipairs({ Virtualization.state.virtualGroups, Virtualization.state.permanentGroups }) do
        for _, vGroup in ipairs(groups) do
            for _, vUnit in ipairs(vGroup.units) do
                h.ok(UnitTemplates.RoleTags[vUnit.type] ~= nil, vUnit.type .. " has no role tag in " .. vGroup.name)
            end
        end
    end
end

-- Every ground unit, not only its group's center, is on open ground
local function checkGroundPlacement(env)
    for _, g in ipairs(env.spawnedGroups()) do
        if g.category == Group.Category.GROUND then
            for _, u in ipairs(g.units) do
                local pos = { x = u.x, y = u.z }
                h.ok(Terrain:isValidUnitPosition(pos), u.name .. " is on forest or water")
            end
        end
    end
end

-- Every EWR, SAM, SHORAD, and artillery unit, not only its group's center, is on ground that is
-- within the slope limit for its group
local function checkUnitSlopes()
    local limits = {
        { pattern = "^FRE%-AD%-EWR", maxSlope = math.rad(1) },
        { pattern = "^FRE%-AD%-SA", maxSlope = math.rad(10) },
        { pattern = "SHORAD", maxSlope = math.rad(10) },
        { pattern = "^FRE%-BL%-Artillery%-", maxSlope = math.rad(8) },
    }
    for _, groups in ipairs({ Virtualization.state.virtualGroups, Virtualization.state.permanentGroups }) do
        for _, vGroup in ipairs(groups) do
            for _, limit in ipairs(limits) do
                if vGroup.name:find(limit.pattern) then
                    for _, unit in ipairs(vGroup.units) do
                        local slope = Terrain:calculateMaxSlope(unit, Terrain.config.unitSampleRadius)
                        local message = string.format("%s is on a %.1f degree slope", unit.name, math.deg(slope))
                        h.ok(slope <= limit.maxSlope, message)
                    end
                end
            end
        end
    end
end

-- Every battlefield has at least the minimum artillery count and a supply
-- depot to attack
local function checkRequiredTargets(label)
    local config = OperationInfinity.config
    local constraints = OperationInfinity.state.battlefield.spawnConstraints
    local cfg = (constraints and constraints.noFrontline) and config.deepStrike or config.behindLines
    local artillery, depots = 0, 0
    for _, vGroup in ipairs(Virtualization.state.virtualGroups) do
        if vGroup.name:find("^FRE%-BL%-Artillery%-%d+$") then
            artillery = artillery + 1
        elseif vGroup.name:find("^FRE%-BL%-Depot%-%d+$") then
            depots = depots + 1
        end
    end
    local minArtillery = cfg.artilleryCount[1]
    h.ok(artillery >= minArtillery, artillery .. " artillery batteries (want " .. minArtillery .. ") in " .. label)
    h.ok(depots > 0, "no supply depot in " .. label)
end

local function countEWRs()
    local ewrs = 0
    for _, pGroup in ipairs(Virtualization.state.permanentGroups) do
        if pGroup.name:find("^FRE%-AD%-EWR%-") then
            ewrs = ewrs + 1
        end
    end
    return ewrs
end

-- Every spawned EWR has the EWR task and RED alarm state
local function checkEWRsActive(env)
    for _, pGroup in ipairs(Virtualization.state.permanentGroups) do
        if pGroup.name:find("^FRE%-AD%-EWR%-") then
            local group = env.groupsByName[pGroup.spawnedGroupName]
            local hasTask = false
            local alarmState = nil
            for i, task in ipairs(group.data.route.points[1].task.params.tasks) do
                h.eq(task.number, i, pGroup.name .. " task number")
                hasTask = hasTask or task.id == "EWR"
                local action = task.params.action
                if action and action.id == "Option" and action.params.name == AI.Option.Ground.id.ALARM_STATE then
                    alarmState = action.params.value
                end
            end
            h.ok(hasTask, pGroup.name .. " has no EWR task")
            h.eq(alarmState, AI.Option.Ground.val.ALARM_STATE.RED, pGroup.name .. " alarm state")
        end
    end
end

-- Compound vehicles and statics are on open ground and off the road
local COMPOUND_ROAD_CLEARANCE_METERS = 15
local function checkCompoundPlacement(env, era)
    local templatesByPrefix = {
        Depot = UnitTemplates.SupplyDepot,
        Encampment = UnitTemplates.Encampment,
        RepairPoint = UnitTemplates.RepairPoint,
    }
    local function checkPosition(name, pos)
        h.ok(Terrain:isValidUnitPosition(pos), name .. " is on forest or water")
        local roadDistance = Terrain:getDistanceToNearestRoad(pos)
        local message = name .. " is " .. math.floor(roadDistance) .. " m from a road"
        h.ok(roadDistance >= COMPOUND_ROAD_CLEARANCE_METERS, message)
    end

    local staticsByCompound = {}
    for _, static in ipairs(env.statics) do
        local compoundName = static.data.name:match("^(.+)%-Static%-%d+$")
        staticsByCompound[compoundName] = (staticsByCompound[compoundName] or 0) + 1
    end

    local compoundStatics = 0
    for _, vGroup in ipairs(Virtualization.state.virtualGroups) do
        local prefix = vGroup.name:match("^FRE%-BL%-(%a+)%-%d+$")
        local template = templatesByPrefix[prefix]
        if template then
            -- A compound with a SHORAD escort has one vehicle fewer
            local eraFixedVehicles = template.eraFixedVehicles and template.eraFixedVehicles[era] or {}
            local fixedCount = #template.fixedVehicles + #eraFixedVehicles
            local minVehicles = fixedCount + template.vehicleCount[1] - 1
            local maxVehicles = fixedCount + template.vehicleCount[2]
            local hasVehicleCount = #vGroup.units >= minVehicles and #vGroup.units <= maxVehicles
            h.ok(hasVehicleCount, vGroup.name .. " has " .. #vGroup.units .. " vehicles")
            for i, unit in ipairs(vGroup.units) do
                checkPosition(vGroup.name .. " unit " .. i, unit)
            end

            -- Statics with a chance may be left out of any compound
            local requiredStatics = 0
            for _, def in ipairs(template.statics) do
                if not def.chance then
                    requiredStatics = requiredStatics + 1
                end
            end
            local staticCount = staticsByCompound[vGroup.name] or 0
            compoundStatics = compoundStatics + staticCount
            local hasStaticCount = staticCount >= requiredStatics and staticCount <= #template.statics
            h.ok(hasStaticCount, vGroup.name .. " has " .. staticCount .. " statics")
        end
    end
    h.eq(compoundStatics, #env.statics, "statics outside a compound")
    for _, static in ipairs(env.statics) do
        local data = static.data
        h.eq(static.countryID, country.id.CJTF_RED, data.name .. " country")
        h.ok(type(data.category) == "string" and type(data.shape_name) == "string", data.name .. " has no category")
        checkPosition(data.name, data)
    end
end

-- Hinted targets (artillery, compounds, fuel storage) are spread out, so two
-- hints rarely mark the same spot. Closer pairs are allowed only where one of
-- them was logged as a crowded fallback placement.
local MIN_TARGET_SEPARATION_METERS = 1000
local function checkTargetSeparation(env)
    local function wasCrowded(vGroup)
        local pos = Logging.position(vGroup.center)
        local position = '"position":{"x":' .. pos.x .. ',"y":' .. pos.y .. "}"
        return env.logHasEvent("crowded placement", position)
    end
    local targets = {}
    for _, vGroup in ipairs(Virtualization.state.virtualGroups) do
        if vGroup.hint then
            targets[#targets + 1] = vGroup
        end
    end
    for i = 1, #targets do
        for j = i + 1, #targets do
            local a, b = targets[i], targets[j]
            local distance = Spatial:getDistance2D(a.center, b.center)
            local message = a.name .. " and " .. b.name .. " are " .. math.floor(distance) .. " m apart"
            local spaced = distance >= MIN_TARGET_SEPARATION_METERS
            h.ok(spaced or wasCrowded(a) or wasCrowded(b), message .. " without a crowded fallback")
        end
    end
end

-- Each artillery or compound SHORAD escort is 1-2 vehicles of the era's
-- SHORAD types, within about 2 km of the target it guards (layout search can
-- move it up to 200 m from its anchor)
local MAX_TARGET_SHORAD_DISTANCE_METERS = 2200
local function checkTargetSHORAD(era)
    local shoradTypes = {}
    for _, def in ipairs(UnitTemplates.SHORAD[era]) do
        shoradTypes[def.type] = true
    end
    -- Escort names do not say which target they guard, so check each escort
    -- against the nearest target that can have one
    local targets = {}
    for _, vGroup in ipairs(Virtualization.state.virtualGroups) do
        local kind = vGroup.name:match("^FRE%-BL%-(%a+)%-%d+$")
        if kind == "Artillery" or kind == "Depot" or kind == "Encampment" or kind == "RepairPoint" then
            targets[#targets + 1] = vGroup
        end
    end
    for _, vGroup in ipairs(Virtualization.state.virtualGroups) do
        if vGroup.name:find("^FRE%-BL%-SHORAD%-%d+$") then
            h.ok(#vGroup.units >= 1 and #vGroup.units <= 2, vGroup.name .. " has " .. #vGroup.units .. " units")
            for _, u in ipairs(vGroup.units) do
                h.ok(shoradTypes[u.type], vGroup.name .. " has non-SHORAD type " .. u.type)
            end
            local nearest = math.huge
            for _, target in ipairs(targets) do
                nearest = math.min(nearest, Spatial:getDistance2D(vGroup.center, target.center))
            end
            local message = vGroup.name .. " is " .. math.floor(nearest) .. " m from the nearest target"
            h.ok(nearest <= MAX_TARGET_SHORAD_DISTANCE_METERS, message)
        end
    end
end

-- Erusean air defense units face the ISAF side: toward the home airfield, give or take
-- the frontline's angle and per-unit variance
local function checkAirDefenseFacing()
    local home = OperationInfinity.state.homeAirbase
    for _, pGroup in ipairs(Virtualization.state.permanentGroups) do
        if not pGroup.name:find("^FRE%-AD%-EWR%-") then
            local dx = home.x - pGroup.center.x
            local dy = home.y - pGroup.center.y
            local dist = math.sqrt(dx * dx + dy * dy)
            for _, u in ipairs(pGroup.units) do
                local cosine = (math.cos(u.heading) * dx + math.sin(u.heading) * dy) / dist
                h.ok(cosine > 0, pGroup.name .. " " .. u.type .. " faces away from ISAF")
            end
        end
    end
end

-- Ground unit types on the ISAF faction lists, read from the docs so the
-- check follows them, and in the ISAF platoons of every era
local function isafGroundTypes()
    local types = {}
    for _, year in ipairs({ "2004", "2005" }) do
        local doc = h.readFile(h.missionDir .. "/../../../docs/factions/isaf-" .. year .. ".md")
        local groundSection = doc:match("## Ground Units\n(.-)\n## ")
        for unitType in groundSection:gmatch("%- %[([^%]]+)%]") do
            types[unitType] = true
        end
    end
    for era, template in pairs(UnitTemplates.ISAFPlatoon) do
        types[UnitTemplates.ISAFAmmoTruck[era]] = true
        for _, def in ipairs(template) do
            types[def.type] = true
        end
    end
    return types
end

-- Erusean groups use no ISAF vehicles, so players can tell friend from foe
local function checkNoIsafTypesInRedGroups()
    local isafTypes = isafGroundTypes()
    h.ok(next(isafTypes) ~= nil, "no ISAF ground types read from docs/factions")
    local groupLists = { Virtualization.state.virtualGroups, Virtualization.state.permanentGroups }
    for _, groups in ipairs(groupLists) do
        for _, group in ipairs(groups) do
            local isRed = group.countryID == country.id.CJTF_RED
            if isRed then
                for _, unit in ipairs(group.units) do
                    h.ok(not isafTypes[unit.type], group.name .. " uses ISAF type " .. unit.type)
                end
            end
        end
    end
end

-- No two air defense units are on the same spot
local function checkUnitSpacing()
    for _, pGroup in ipairs(Virtualization.state.permanentGroups) do
        for i = 1, #pGroup.units do
            for j = i + 1, #pGroup.units do
                local distance = Spatial:getDistance2D(pGroup.units[i], pGroup.units[j])
                h.ok(distance > 1, pGroup.name .. " units " .. i .. " and " .. j .. " overlap")
            end
        end
    end
end

-- Virtual and permanent groups together fit the mission's unit budget
local function checkUnitBudget()
    local config = OperationInfinity.config
    local virtualUnits = Virtualization:getRegisteredUnitCount()
    local permanentUnits = 0
    for _, pGroup in ipairs(Virtualization.state.permanentGroups) do
        permanentUnits = permanentUnits + #pGroup.units
    end
    h.ok(permanentUnits <= config.airDefenseUnitReserve, permanentUnits .. " permanent units exceed the reserve")
    local totalUnits = virtualUnits + permanentUnits
    h.ok(totalUnits <= config.maxSpawnedUnits, totalUnits .. " units exceed maxSpawnedUnits")
end

local function checkLog(env)
    for _, line in ipairs(env.log) do
        h.ok(not line:find("ERROR") and not line:find("Error"), "error logged: " .. line)
    end
    local unknown = {}
    for name in pairs(env.unknown) do
        unknown[#unknown + 1] = name
    end
    table.sort(unknown)
    h.eq(#unknown, 0, "scripts used APIs missing from dcs_mock.lua: " .. table.concat(unknown, ", "))
end

-- With this seed on macOS, the first five tries at a required artillery battery
-- find no position. math.random uses the C library's rand(), so on another
-- operating system the seed generates a different battlefield.
h.test("places the required targets when several tries find no position", function()
    local seed = 32735
    local env = h.load({ seed = seed, start = "Vaziani" })
    h.generate(env, "Normal", "180", "northwest_coast", "Eighties")
    checkRequiredTargets("seed " .. seed)
    h.ok(not env.logHasEvent("required target not placed"), "a required target was not placed")
end)

local combos = h.regionPlaytimes()
for _, combo in ipairs(combos) do
    for _, settings in ipairs(SETTINGS) do
        local difficulty, era = settings.difficulty, settings.era
        local name = string.format("%s to %s %s min on %s in %s", combo.start, combo.region, combo.playtime, difficulty,
            era)
        h.test(name .. " generates a consistent battlefield", function()
            for _, seed in ipairs(SEEDS) do
                local env = h.load({ seed = seed, start = combo.start })
                h.generate(env, difficulty, combo.playtime, combo.region, era)
                h.ok(env.logHasEvent(GENERATION_COMPLETE), "generation did not complete (seed " .. seed .. ")")
                checkRequiredTargets(name .. " seed " .. seed)
                h.ok(countEWRs() > 0, "no EWR in " .. name .. " seed " .. seed)
                checkEWRsActive(env)
                checkCompoundPlacement(env, era)
                checkTargetSeparation(env)
                checkTargetSHORAD(era)
                checkUnitSpacing()
                checkUnitSlopes()
                checkUnitBudget()
                checkNoIsafTypesInRedGroups()
                checkAirDefenseFacing()
                checkRoleTags()
                spawnEverything(env)
                for _, vGroup in ipairs(Virtualization.state.virtualGroups) do
                    h.ok(vGroup.isSpawned, vGroup.name .. " did not spawn with a player overhead")
                end
                for _, pGroup in ipairs(Virtualization.state.permanentGroups) do
                    h.ok(pGroup.isSpawned, pGroup.name .. " permanent group did not spawn")
                end
                checkUniqueIDs(env)
                checkUnitData(env)
                checkGroundPlacement(env)
                checkLog(env)
            end
        end)
    end
end

-- DCS spawns a default vehicle in place of an unknown type string instead of
-- failing, so a typo turns MANPADS soldiers into tanks. Generation runs only
-- see the types their seeds roll, so walk every template instead.
h.test("every ground unit type in UnitTemplates is a DCS type", function()
    h.load()
    local doc = h.readFile(h.missionDir .. "/../../../docs/units/ground.md")
    local known = {}
    for unitType in doc:gmatch("`([^`]+)`") do
        known[unitType] = true
    end
    local airTables = { Fighters = true, FighterPayloads = true, EraFighterPayloads = true }
    local used = {}
    local function collect(t)
        -- Statics carry a category; they are checked by spawning, not here
        if type(t.type) == "string" and t.category == nil then
            used[t.type] = true
        end
        for _, value in pairs(t) do
            if type(value) == "table" then
                collect(value)
            end
        end
    end
    for name, value in pairs(UnitTemplates) do
        if type(value) == "table" and not airTables[name] then
            collect(value)
        end
    end
    for unitType, alternatives in pairs(UnitTemplates.Substitutions) do
        used[unitType] = true
        for _, alternative in ipairs(alternatives) do
            used[alternative] = true
        end
    end
    for _, truckType in pairs(UnitTemplates.ISAFAmmoTruck) do
        used[truckType] = true
    end
    used[UnitTemplates.AmmoTruck] = true
    for unitType in pairs(used) do
        h.ok(known[unitType], unitType .. " is not a type in docs/units/ground.md")
    end
end)

-- Count live red ground groups by whether their first waypoint sets weapons hold
-- and whether it has a FireAtPoint task
local function countFireControl(env)
    local counts = { groups = 0, holdFire = 0, fireAtPoint = 0 }
    for _, g in ipairs(env.spawnedGroups()) do
        if g.category == Group.Category.GROUND and g.side == coalition.side.RED then
            counts.groups = counts.groups + 1
            for _, task in ipairs(g.data.route.points[1].task.params.tasks) do
                local action = task.id == "WrappedAction" and task.params.action
                local isWeaponsHold = action
                    and action.id == "Option"
                    and action.params.name == AI.Option.Ground.id.ROE
                    and action.params.value == AI.Option.Ground.val.ROE.WEAPON_HOLD
                if isWeaponsHold then
                    counts.holdFire = counts.holdFire + 1
                elseif task.id == "FireAtPoint" then
                    counts.fireAtPoint = counts.fireAtPoint + 1
                end
            end
        end
    end
    return counts
end

h.test("every red ground group holds fire on the training difficulties", function()
    for _, difficulty in ipairs({ "TrainingAirToGround", "TrainingAirToAir" }) do
        local env = h.load()
        h.generate(env, difficulty, "45", "northwest")
        spawnEverything(env)
        local counts = countFireControl(env)
        h.ok(counts.groups > 0, difficulty .. ": no red ground groups")
        h.eq(counts.holdFire, counts.groups, difficulty .. ": groups that hold fire")
        -- A FireAtPoint task would let the group shoot at aircraft
        h.eq(counts.fireAtPoint, 0, difficulty .. ": groups with FireAtPoint")
        for _, g in ipairs(env.spawnedGroups()) do
            local isRedGround = g.category == Group.Category.GROUND and g.side == coalition.side.RED
            if isRedGround then
                h.eq(#g.tasks, 0, g.name .. " tasks set after spawn")
            end
        end
    end
end)

h.test("red ground groups do not hold fire on Normal and Hard", function()
    for _, difficulty in ipairs({ "Normal", "Hard" }) do
        local env = h.load()
        h.generate(env, difficulty, "45", "northwest")
        spawnEverything(env)
        local counts = countFireControl(env)
        h.eq(counts.holdFire, 0, difficulty .. ": groups that hold fire")
        h.ok(counts.fireAtPoint > 0, difficulty .. ": no group has FireAtPoint")
    end
end)

-- Site counts by SAM type, from the names of the permanent groups
local function countSAMSites()
    local counts = {}
    for _, pGroup in ipairs(Virtualization.state.permanentGroups) do
        local samType = pGroup.name:match("^FRE%-AD%-(SA%d+)%-%d+$")
        if samType then
            counts[samType] = (counts[samType] or 0) + 1
        end
    end
    return counts
end

h.test("very hard SAMs spawn only on Hard, and easier SAMs replace them", function()
    for _, era in ipairs({ "Eighties", "PostColdWar" }) do
        for _, difficulty in ipairs({ "TrainingAirToGround", "TrainingAirToAir", "Normal", "Hard" }) do
            local label = difficulty .. " " .. era
            local env = h.load()
            h.generate(env, difficulty, "180", "northeast", era)
            local counts = countSAMSites()
            local veryHardSites = (counts.SA10 or 0) + (counts.SA11 or 0)
            if difficulty == "Hard" then
                h.ok(veryHardSites > 0, label .. " has no very hard SAMs")
            else
                h.eq(veryHardSites, 0, label .. " very hard SAMs")
                h.ok((counts.SA2 or 0) + (counts.SA6 or 0) > 0, label .. " has no substitutes")
            end
        end
    end
end)

h.test("the SA-5 spawns only on Hard in regions outside its range of the tanker tracks", function()
    local SA5_RANGE_METERS = IADS.siteTypes.SA5.maxRange
    -- Farthest an SA-5 launcher is from its aerodrome: 15 km to the site
    -- anchor, 3 km of terrain search, and 3.5 km to the launcher
    local MAX_SITE_DISTANCE_METERS = 21500
    for _, combo in ipairs(combos) do
        for _, difficulty in ipairs({ "Normal", "Hard" }) do
            local label = combo.start .. " to " .. combo.region .. " " .. difficulty
            local env = h.load({ start = combo.start })
            h.generate(env, difficulty, combo.playtime, combo.region, "Seventies")
            local allowsSA5 = OperationInfinity.state.battlefield.region.allowsSA5 == true
            local expected = (allowsSA5 and difficulty == "Hard") and 1 or 0
            h.eq(countSAMSites().SA5 or 0, expected, label .. " SA-5 sites")

            local nearestTrack = math.huge
            for i in ipairs(OperationInfinity.config.supportAircraft) do
                local orbit = OperationInfinity:getSupportOrbit(combo.region, i)
                for _, aerodrome in ipairs(OperationInfinity.state.battlefield.targetAerodromes) do
                    nearestTrack = math.min(nearestTrack, Spatial:getDistance2D(orbit.arcp, aerodrome))
                end
            end
            local tracksAreSafe = nearestTrack > SA5_RANGE_METERS + MAX_SITE_DISTANCE_METERS
            h.eq(allowsSA5, tracksAreSafe, label .. " allowsSA5, nearest ARCP " .. math.floor(nearestTrack) .. " m")
        end
    end
end)

-- DCS ignores an unknown livery, so a typo is only visible in the game
h.test("liveries exist and have the intended schemes", function()
    h.load()
    local schemes = {}
    for line in h.readFile(h.missionDir .. "/../../../docs/data/liveries.csv"):gmatch("[^\r\n]+") do
        -- Quoted fields can contain commas. No livery used here has a quoted ID.
        line = line:gsub('"[^"]*"', "")
        local unitTypes, liveryID, scheme = line:match("^[^,]*,[^,]*,([^,]*),([^,]*),[^,]*,([^,]*),")
        for unitType in (unitTypes or ""):gmatch("[^;]+") do
            schemes[unitType .. "/" .. liveryID] = scheme
        end
    end
    local groundSchemes = { ["woodland"] = true, ["green and tan"] = true }
    for unitType, liveryID in pairs(UnitTemplates.GroundLiveries) do
        local key = unitType .. "/" .. liveryID
        h.ok(UnitTemplates.RoleTags[unitType], unitType .. " is not a ground unit type")
        h.ok(groundSchemes[schemes[key]], key .. " is " .. tostring(schemes[key]))
    end
    local fighterSchemes = {
        ["woodland"] = true,
        ["green and tan"] = true,
        ["desert"] = true,
        ["dark gray"] = true,
        ["black"] = true,
    }
    -- Types with no livery in those schemes
    local grayTypes = { ["MiG-25PD"] = true, ["MiG-29A"] = true, ["Su-27"] = true }
    for aircraftType, liveries in pairs(UnitTemplates.FighterLiveries) do
        for _, liveryID in ipairs(liveries) do
            local key = aircraftType .. "/" .. liveryID
            local isAllowed = fighterSchemes[schemes[key]] or (grayTypes[aircraftType] and schemes[key] == "gray")
            h.ok(isAllowed, key .. " is " .. tostring(schemes[key]))
        end
    end
end)

h.test("generated ground units spawn with their liveries", function()
    local env = h.load()
    h.generate(env, "Normal", "45", "northwest")
    spawnEverything(env)
    for _, groups in ipairs({ Virtualization.state.virtualGroups, Virtualization.state.permanentGroups }) do
        for _, vGroup in ipairs(groups) do
            local groupData = Virtualization:buildGroupData(vGroup)
            for _, unit in ipairs(groupData and groupData.units or {}) do
                h.eq(unit.livery_id, UnitTemplates.GroundLiveries[unit.type], unit.name .. " livery")
            end
        end
    end
end)

-- First era of each ground unit type that does not fit every era
local FIRST_ERAS = {
    ["M-1 Abrams"] = "Eighties",
    ["M-2 Bradley"] = "Eighties",
    ["leopard-2A4"] = "Eighties",
    ["T-72B"] = "Eighties",
    ["T-80B"] = "Eighties",
    ["BMP-2"] = "Eighties",
    ["BTR-80"] = "Eighties",
    ["TPZ"] = "Eighties",
    ["VAB_Mephisto"] = "Eighties",
    ["Gepard"] = "Eighties",
    ["Strela-10M3"] = "Eighties",
    ["Roland ADS"] = "Eighties",
    ["SA-18 Igla manpad"] = "Eighties",
    ["Uragan_BM-27"] = "Eighties",
    ["KAMAZ Truck"] = "Eighties",
    ["1L13 EWR"] = "Eighties",
    ["M6 Linebacker"] = "PostColdWar",
    ["CHAP_M1083"] = "PostColdWar",
    ["Leclerc"] = "PostColdWar",
    ["Leopard-2A5"] = "PostColdWar",
    ["Leopard-2"] = "PostColdWar",
    ["T-80UD"] = "PostColdWar",
    ["T-90"] = "PostColdWar",
    ["BMP-3"] = "PostColdWar",
    ["2S6 Tunguska"] = "PostColdWar",
    ["Tor 9A331"] = "PostColdWar",
    ["SAU Msta"] = "PostColdWar",
    ["Smerch_HE"] = "PostColdWar",
    ["55G6 EWR"] = "PostColdWar",
}
local ERA_ORDER = { Seventies = 1, Eighties = 2, PostColdWar = 3 }

-- Generation runs only see the types their seeds roll, so walk every template
-- of the era and the substitutes of its types
h.test("no era has ground equipment from a later era", function()
    h.load()
    local groundTemplates = {
        "ISAFPlatoon",
        "EruseaPlatoons",
        "SHORAD",
        "AirbaseSHORAD",
        "EWRs",
        "LogisticsConvoy",
        "ArtilleryBatteries",
        "SupplyDepot",
        "Encampment",
        "RepairPoint",
        "ScatteredPatrols",
        "Checkpoint",
        "ArmorPatrols",
    }
    for era, eraOrder in pairs(ERA_ORDER) do
        local used = { [UnitTemplates.ISAFAmmoTruck[era]] = true, [UnitTemplates.AmmoTruck] = true }
        local function collect(t)
            local isOtherEra = t.eras and not t.eras[era]
            if isOtherEra then
                return
            end
            local isUnit = type(t.type) == "string" and t.category == nil
            if isUnit then
                used[t.type] = true
                for _, substitute in ipairs(UnitTemplates.Substitutions[t.type] or {}) do
                    used[substitute] = true
                end
            end
            for key, value in pairs(t) do
                local isOtherEraKey = ERA_ORDER[key] and key ~= era
                if type(value) == "table" and not isOtherEraKey then
                    collect(value)
                end
            end
        end
        for _, name in ipairs(groundTemplates) do
            h.ok(UnitTemplates[name], "no template " .. name)
            collect(UnitTemplates[name])
        end
        for unitType in pairs(used) do
            local firstEra = FIRST_ERAS[unitType]
            h.ok(not firstEra or ERA_ORDER[firstEra] <= eraOrder, era .. " has " .. unitType)
        end
    end
end)

h.test("generated groups have no equipment from a later era", function()
    for era, eraOrder in pairs(ERA_ORDER) do
        for seed = 1, 5 do
            local env = h.load({ seed = seed })
            h.generate(env, "Hard", "180", "southeast", era)
            for _, groups in ipairs({ Virtualization.state.virtualGroups, Virtualization.state.permanentGroups }) do
                for _, group in ipairs(groups) do
                    for _, unit in ipairs(group.units) do
                        local firstEra = FIRST_ERAS[unit.type]
                        local fitsEra = not firstEra or ERA_ORDER[firstEra] <= eraOrder
                        h.ok(fitsEra, era .. ": " .. group.name .. " has " .. unit.type)
                    end
                end
            end
        end
    end
end)

h.test("settings can only be chosen once", function()
    local env = h.load()
    h.generate(env, "Normal", "45", "northwest")
    local groupCount = #env.groups
    OperationInfinity:selectDifficulty("Hard")
    env.advance(600)
    h.eq(OperationInfinity.state.difficulty, "Normal")
    h.eq(#env.groups, groupCount, "a second generation spawned groups")
end)

h.test("each settings menu command sets its own setting", function()
    local env = h.load()
    local config, state = OperationInfinity.config, OperationInfinity.state
    -- Without a difficulty, no choice starts generation
    for _, era in ipairs(config.eraMenuOrder) do
        env.runMenu(config.eraLabels[era])
        h.eq(state.era, era)
    end
    for _, weapons in ipairs(config.availableWeaponsMenuOrder) do
        env.runMenu(config.availableWeaponsLabels[weapons])
        h.eq(state.availableWeapons, weapons)
    end
    for _, playtime in ipairs(config.playtimeMenu) do
        env.runMenu(playtime.label)
        h.eq(state.playtime, playtime.key)
    end
    for key, region in pairs(config.aerodromeRegions) do
        env.runMenu(region.name)
        h.eq(state.chosenRegionKey, key)
    end
    h.ok(not state.missionGenerated, "generated without a difficulty")
end)

h.test("F10 menu choices start generation and remove the settings menu", function()
    local env = h.load()
    env.runMenu("Normal: Enemies are active. Certain long-range SAMs are disabled.")
    h.ok(not OperationInfinity.state.missionGenerated, "generated before era and playtime were chosen")
    env.runMenu("1980s")
    h.ok(not OperationInfinity.state.missionGenerated, "generated before playtime was chosen")
    env.runMenu("45 Minutes (Western Caucasus)")
    env.advance(600)
    h.ok(env.logHasEvent(GENERATION_COMPLETE))
    for _, m in ipairs(env.menus) do
        h.ok(m.name ~= "Mission Settings", "settings menu still present")
    end
end)

h.test("F10 target aerodrome choice generates that region", function()
    local env = h.load()
    env.runMenu("Gudauta/Sukhumi Area")
    h.ok(not OperationInfinity.state.missionGenerated, "generated before difficulty and era were chosen")
    env.runMenu("Normal: Enemies are active. Certain long-range SAMs are disabled.")
    h.ok(not OperationInfinity.state.missionGenerated, "generated before era was chosen")
    env.runMenu("Post Cold War")
    env.advance(600)
    h.ok(env.logHasEvent(GENERATION_COMPLETE))
    h.eq(OperationInfinity.state.battlefield.regionKey, "central_coast")
    h.eq(OperationInfinity.state.playtime, nil)
end)

-- Run one generation with every terrain slope reported as slopeDegrees
local function generateWithSlope(slopeDegrees)
    local combo = combos[1]
    local env = h.load({ start = combo.start })
    ---@diagnostic disable-next-line: duplicate-set-field
    Terrain.calculateMaxSlope = function()
        return math.rad(slopeDegrees)
    end
    h.generate(env, "Normal", combo.playtime, combo.region)
    return env
end

h.test("no EWR is placed when no ground is flat enough", function()
    local env = generateWithSlope(2)
    h.eq(countEWRs(), 0)
    h.ok(env.logHasEvent("required EWR not placed"))
    h.ok(env.logHasEvent(GENERATION_COMPLETE), "generation did not complete")
end)

h.test("the first EWR is retried until flat ground is found", function()
    local combo = combos[1]
    local env = h.load({ start = combo.start })
    -- No layout fits in the first tries. Each try searches 15 areas.
    local FAILED_AREAS = 15 * 4
    local areas = 0
    local findValidLayout = Terrain.findValidLayout
    ---@diagnostic disable-next-line: duplicate-set-field
    Terrain.findValidLayout = function(self, center, radius, buildUnits, options, maxAttempts)
        local isEWR = options and options.maxUnitSlope == math.rad(1)
        if isEWR then
            areas = areas + 1
            if areas <= FAILED_AREAS then
                return nil
            end
        end
        return findValidLayout(self, center, radius, buildUnits, options, maxAttempts)
    end
    h.generate(env, "Normal", combo.playtime, combo.region)
    h.ok(countEWRs() > 0, "no EWR")
    h.ok(areas > FAILED_AREAS, "did not retry past failed tries")
    h.ok(env.logHasEvent("required EWR placed"), "required EWR placement not logged")
end)

h.test("no SAM site or SHORAD is placed when every unit would be on steep ground", function()
    local combo = combos[1]
    local env = h.load({ start = combo.start })
    -- Every unit's own ground is steep, but every group's center is flat
    local calculateMaxSlope = Terrain.calculateMaxSlope
    ---@diagnostic disable-next-line: duplicate-set-field
    Terrain.calculateMaxSlope = function(self, center, sampleRadius)
        return sampleRadius and math.rad(12) or calculateMaxSlope(self, center)
    end
    h.generate(env, "Normal", combo.playtime, combo.region)
    for _, groups in ipairs({ Virtualization.state.virtualGroups, Virtualization.state.permanentGroups }) do
        for _, vGroup in ipairs(groups) do
            local isAirDefense = vGroup.name:find("^FRE%-AD%-SA") or vGroup.name:find("SHORAD", 1, true)
            h.ok(not isAirDefense, vGroup.name .. " is on steep ground")
        end
    end
    h.ok(env.logHasEvent("SAM site not placed"))
end)

-- Generate one SA-3 site where each unit is on ground of unitSlope(pos) degrees.
-- Returns the slope under the steepest radar of each layout that was considered,
-- and of the layout that was placed.
local function placeSiteOnSlopes(unitSlope)
    local combo = combos[1]
    local env = h.load({ start = combo.start })
    h.generate(env, "Normal", combo.playtime, combo.region)
    local calculateMaxSlope = Terrain.calculateMaxSlope
    ---@diagnostic disable-next-line: duplicate-set-field
    Terrain.calculateMaxSlope = function(self, center, sampleRadius)
        return sampleRadius and math.rad(unitSlope(center)) or calculateMaxSlope(self, center)
    end
    local function radarSlope(units)
        local steepest = 0
        for _, unit in ipairs(units) do
            if unit.type == "snr s-125 tr" or unit.type == "p-19 s-125 sr" then
                steepest = math.max(steepest, unitSlope(unit))
            end
        end
        return steepest
    end
    local considered = {}
    local findValidLayout = Terrain.findValidLayout
    ---@diagnostic disable-next-line: duplicate-set-field
    Terrain.findValidLayout = function(...)
        local pos, units = findValidLayout(...)
        if units then
            considered[#considered + 1] = radarSlope(units)
        end
        return pos, units
    end
    h.ok(BattlefieldGeneration:generateSAMSite("SA3", UnitTemplates.SAMSites.SA3), "site not placed")
    local groups = Virtualization.state.permanentGroups
    return considered, radarSlope(groups[#groups].units)
end

h.test("a SAM site uses the layout with the flattest radars", function()
    -- 2 to 9 degrees, depending on the position
    local considered, placed = placeSiteOnSlopes(function(pos)
        return 2 + (math.floor(pos.x) * 7 + math.floor(pos.y) * 13) % 8
    end)
    h.ok(#considered > 1, "only one layout considered")
    h.eq(placed, math.min(unpack(considered)))
end)

h.test("a SAM site uses the first layout whose radars are on flat ground", function()
    local considered = placeSiteOnSlopes(function()
        return 1
    end)
    h.eq(#considered, 1)
end)

h.test("the ground slope under every generated group is logged", function()
    local combo = combos[1]
    local env = h.load({ start = combo.start })
    h.generate(env, "Normal", combo.playtime, combo.region)
    local groups = #Virtualization.state.virtualGroups + #Virtualization.state.permanentGroups
    h.eq(#env.logEvents("ground slope measured"), groups)
    h.ok(env.logHasEvent("ground slopes measured", '"groups":' .. groups))
end)

h.test("every region has a target aerodrome menu item", function()
    for _, start in ipairs(h.starts) do
        local env = h.load({ start = start })
        for _, region in pairs(OperationInfinity.config.aerodromeRegions) do
            local found = false
            for _, m in ipairs(env.menus) do
                if m.name == region.name and m.fn then
                    found = true
                end
            end
            h.ok(found, start .. ": no menu item for " .. region.name)
        end
    end
end)

h.test("every playtime in the menu has a region", function()
    for _, start in ipairs(h.starts) do
        h.load({ start = start })
        local playtimeMenu = OperationInfinity.config.playtimeMenu
        h.eq(#playtimeMenu, 3, start .. " playtimes")
        for _, playtime in ipairs(playtimeMenu) do
            local selected = OperationInfinity:selectRegionForPlaytime(playtime.key)
            h.ok(selected, start .. ": no region for " .. playtime.key)
        end
    end
end)

h.test("support aircraft activate with unlimited fuel and orbit once airborne", function()
    local env = h.load()
    h.generate(env, "Normal", "180", "northeast")
    for _, aircraft in ipairs(OperationInfinity.config.supportAircraft) do
        local g = env.groupsByName[aircraft.name]
        h.ok(g, "no group " .. aircraft.name)
        h.ok(g.active, aircraft.name .. " not activated")
        h.eq(g.commands[#g.commands].id, "SetUnlimitedFuel", aircraft.name)
        g.units[1].inAir = true
    end
    env.advance(60)
    for i, aircraft in ipairs(OperationInfinity.config.supportAircraft) do
        local g = env.groupsByName[aircraft.name]
        local mission = g.tasks[#g.tasks]
        h.eq(mission and mission.id, "Mission", aircraft.name .. " route")
        local points = mission.params.route.points
        local roleTaskID = aircraft.tankerType and "Tanker" or "AWACS"
        h.eq(#points, 2, aircraft.name .. " waypoints")
        h.eq(#points[1].task.params.tasks, 1, aircraft.name .. " tasks in transit")
        h.eq(points[1].task.params.tasks[1].id, roleTaskID, aircraft.name .. " role task in transit")
        local orbit = OperationInfinity:getSupportOrbit("northeast", i)
        local arcp = orbit.arcp
        h.near(points[2].x, arcp.x, 1, aircraft.name .. " orbit waypoint x")
        h.near(points[2].y, arcp.y, 1, aircraft.name .. " orbit waypoint y")
        local tasks = points[2].task.params.tasks
        -- The role task rides with the Orbit; a bare pushed Orbit left the
        -- tanker silent to "Intent to refuel"
        h.eq(tasks[1].id, roleTaskID, aircraft.name .. " role task")
        if aircraft.tankerType then
            h.eq(g.commands[#g.commands].id, "ActivateBeacon", aircraft.name .. " TACAN re-issued")
        end
        local task = tasks[2]
        h.ok(task and task.id == "Orbit", aircraft.name .. " has no orbit task")
        -- Arco left its track while refueling a player from an Anchored orbit
        h.eq(task.params.pattern, "Race-Track", aircraft.name .. " orbit pattern")
        h.near(Spatial:getDistance2D(task.params.point, arcp), 0, 1, aircraft.name .. " orbit point")
        h.near(Spatial:getDistance2D(task.params.point2, orbit.legStart), 0, 1, aircraft.name .. " orbit point2")
        h.near(task.params.altitude, aircraft.altitude, 1, aircraft.name .. " orbit altitude")
        h.ok(task.params.speed > aircraft.ias, aircraft.name .. " TAS should exceed IAS at altitude")
    end
end)

h.test("players get one short mission summary with the target coordinates", function()
    local env = h.load()
    h.generate(env, "Normal", "90")

    ---Check that exactly one message has the heading, and that it lists every
    ---target aerodrome with its coordinates.
    ---@param heading string
    local function checkSummary(heading)
        local summary
        for _, m in ipairs(env.messages) do
            if m:find(heading, 1, true) then
                h.ok(not summary, "more than one message with " .. heading)
                summary = m
            end
        end
        h.ok(summary, "no message with " .. heading)
        local settings = "Difficulty: Normal, Era: 1980s, Player Weapons: Unrestricted"
        h.ok(summary:find(settings, 1, true), "settings in:\n" .. summary)
        for _, aerodrome in ipairs(OperationInfinity.state.battlefield.targetAerodromes) do
            local mgrs = OperationInfinity:formatMGRS(aerodrome)
            h.ok(summary:find(aerodrome.name .. ": " .. mgrs, 1, true), "no coordinates of " .. aerodrome.name)
        end
    end
    checkSummary("=== BATTLEFIELD READY ===")

    env.messages = {}
    env.addPlayer("Viper", 0, 0)
    env.advance(15)
    checkSummary("=== OPERATION INFINITY ===")
end)

h.test("the mission summary names the era that weapons are restricted to", function()
    local env = h.load()
    OperationInfinity:selectAvailableWeapons("era")
    h.generate(env, "Normal", "90")
    local summary = OperationInfinity:getMissionSummaryText()
    h.ok(summary:find("Player Weapons: Restricted to 1980s", 1, true), "weapons in:\n" .. summary)
end)

h.test("mission end message states the configured duration", function()
    local env = h.load()
    OperationInfinity.config.missionDuration = 2 * Measure.hour
    env.advance(2 * Measure.hour + Measure.minute)
    local found = false
    for _, m in ipairs(env.messages) do
        if m:find("The 2-hour operation window has ended", 1, true) then
            found = true
        end
    end
    h.ok(found, "no end message with the 2-hour duration")
end)

h.test("mission end flag is set when time runs out", function()
    local env = h.load()
    local limit = OperationInfinity.config.missionDuration
    env.advance(limit - 60)
    h.eq(env.flags[OperationInfinity.config.missionEndFlag], nil)
    env.advance(120)
    h.eq(env.flags[OperationInfinity.config.missionEndFlag], 1)
end)
