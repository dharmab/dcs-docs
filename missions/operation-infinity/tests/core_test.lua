-- Shared helpers: Spatial, IDs, Formations, BatchScheduler, Terrain, and
-- OperationInfinity utility functions
local h = require("harness")

local NM = 1852

h.test("random points stay inside the radius", function()
    h.load()
    local center = { x = 1000, y = -2000 }
    for _ = 1, 500 do
        local p = Spatial:randomPointInRadius(center, 300)
        h.ok(Spatial:getDistance2D(p, center) <= 300, "point outside radius")
    end
end)

h.test("offsetPoint moves forward along the course and right of it", function()
    h.load()
    local origin = { x = 100, y = 200 }
    -- Course east: forward is +y (east), right is -x (south)
    local p = Spatial:offsetPoint(origin, math.pi / 2, 1000, 50)
    h.near(p.x, 50, 1e-9)
    h.near(p.y, 1200, 1e-9)
end)

h.test("centroid is the mean of the points", function()
    h.load()
    local c = Spatial:centroid({ { x = 0, y = 0 }, { x = 30, y = 0 }, { x = 0, y = 60 } })
    h.near(c.x, 10, 1e-9)
    h.near(c.y, 20, 1e-9)
end)

h.test("turn diameter at 45 degrees of bank", function()
    h.load()
    -- 2 * v^2 / (g * tan(45 degrees)) = 2 * 100^2 / 9.81
    h.near(Spatial:turnDiameter(100, math.rad(45)), 2 * 100 * 100 / 9.81, 1e-6)
end)

h.test("IDs count up from 1001", function()
    h.load()
    h.eq(IDs:getNextGroupID(), 1001)
    h.eq(IDs:getNextGroupID(), 1002)
    h.eq(IDs:getNextUnitID(), 1001)
end)

h.test("generated IDs start above the mission file's IDs", function()
    local env = h.load()
    local maxGroupID, maxUnitID = 0, 0
    for _, g in ipairs(env.groups) do
        maxGroupID = math.max(maxGroupID, g.data.groupId or 0)
        for _, u in ipairs(g.data.units) do
            maxUnitID = math.max(maxUnitID, u.unitId or 0)
        end
    end
    h.ok(IDs.state.groupCounter >= maxGroupID, "group IDs overlap the mission file")
    h.ok(IDs.state.unitCounter >= maxUnitID, "unit IDs overlap the mission file")
end)

h.test("formations have one position per unit and keep spacing", function()
    h.load()
    for _, formation in pairs(Formations.FormationType) do
        for count = 1, 8 do
            local positions = Formations:getFormationPositions(count, formation, 30)
            h.eq(#positions, count, formation)
            for i = 1, count do
                for j = i + 1, count do
                    h.ok(Spatial:getDistance2D(positions[i], positions[j]) >= 20, formation .. " units too close")
                end
            end
        end
    end
end)

h.test("unknown formation falls back to a line", function()
    h.load()
    local positions = Formations:getFormationPositions(3, "BOGUS", 10)
    h.eq(positions[1].y, -10)
    h.eq(positions[3].y, 10)
end)

h.test("formations are oriented along the facing", function()
    h.load()
    local east = math.pi / 2
    local noJitter = { jitterMin = 0, jitterMax = 0, facing = east }
    -- A line facing east spreads north-south
    noJitter.formation = "LINE"
    local line = Formations:buildPlatoonUnits({ { type = "M1A2", count = 4 } }, { x = 0, y = 0 }, noJitter)
    h.near(line[1].y, 0, 1e-9)
    h.ok(math.abs(line[4].x - line[1].x) > 50, "line not spread across the facing")
    -- A wedge facing east trails west of its lead
    noJitter.formation = "WEDGE"
    local wedge = Formations:buildPlatoonUnits({ { type = "M1A2", count = 3 } }, { x = 0, y = 0 }, noJitter)
    h.ok(wedge[2].y < wedge[1].y and wedge[3].y < wedge[1].y, "wedge trails ahead of its lead")
    for _, u in ipairs(wedge) do
        h.near(u.heading, east, math.rad(10) + 1e-9)
    end
end)

-- SAM_LAUNCHER_RETRY_SHRINK of 0.08 over 6 attempts in BattlefieldGeneration
local LAST_RETRY_SCALE = 0.6

---Distance between two positions in meters.
---@param a Vec2
---@param b Vec2
---@return number
local function distance(a, b)
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end

h.test("SA-2 launchers ring the site around its Fan Song, with the P-19 a few hundred meters away", function()
    h.load()
    OperationInfinity.state.battlefield.frontline.approachDir = { x = 0, y = 1 }
    local center = { x = 1000, y = 2000 }
    local ring = UnitTemplates.SAMLauncherRings.SA2
    local remoteRing = UnitTemplates.SAMRemoteRings.SA2
    local units = BattlefieldGeneration:buildSAMUnits("SA2", UnitTemplates.SAMSites.SA2, center)
    assert(units, "SA2 site has no layout")
    local launcherCount = 0
    for _, u in ipairs(units) do
        local dist = distance(u, center)
        if u.type == "S_75M_Volhov" then
            launcherCount = launcherCount + 1
            -- Retries on blocked ground pull launchers inward, to at most 60%
            -- of the rolled radius
            local minDist = (ring.radius - ring.jitter) * LAST_RETRY_SCALE - 1e-6
            local onRing = dist >= minDist and dist <= ring.radius + ring.jitter + 1e-6
            h.ok(onRing, u.type .. " is " .. dist .. " m from the center, not on the ring")
        elseif u.type == "p-19 s-125 sr" then
            local onRemoteRing = math.abs(dist - remoteRing.radius) <= remoteRing.jitter + 1e-6
            h.ok(onRemoteRing, u.type .. " is " .. dist .. " m from the center, not on the remote ring")
            h.ok(dist >= 100 and dist < 1000, u.type .. " is " .. dist .. " m from the center")
        else
            h.eq(u.type, "SNR_75V")
            h.ok(dist < 1e-6, u.type .. " is " .. dist .. " m from the center")
        end
    end
    h.eq(launcherCount, 6)
end)

h.test("SA-10 launchers scatter around its track radar, with search radars kilometers away", function()
    h.load()
    OperationInfinity.state.battlefield.frontline.approachDir = { x = 0, y = 1 }
    local template = UnitTemplates.SAMSites.SA10
    local launcherTypes, remoteTypes = {}, {}
    for _, def in ipairs(template) do
        if def.launcher then
            launcherTypes[def.type] = true
        elseif def.remote then
            remoteTypes[def.type] = true
        end
    end
    h.ok(next(launcherTypes) ~= nil, "SA10 template marks no launchers")
    h.ok(next(remoteTypes) ~= nil, "SA10 template marks no remote units")
    local center = { x = 1000, y = 2000 }
    local scatter = UnitTemplates.SAMLauncherScatter.SA10
    local remoteRing = UnitTemplates.SAMRemoteRings.SA10
    local units = BattlefieldGeneration:buildSAMUnits("SA10", template, center)
    assert(units, "SA10 launchers were not scattered")
    local launchers = {}
    local remoteCount = 0
    local centerType = nil
    for _, u in ipairs(units) do
        local dist = distance(u, center)
        if launcherTypes[u.type] then
            launchers[#launchers + 1] = u
            local inScatter = dist >= scatter.minDistance - 1e-6 and dist <= scatter.maxDistance + 1e-6
            h.ok(inScatter, u.type .. " is " .. dist .. " m from the center, outside the scatter distances")
        elseif remoteTypes[u.type] then
            remoteCount = remoteCount + 1
            local onRemoteRing = math.abs(dist - remoteRing.radius) <= remoteRing.jitter + 1e-6
            h.ok(onRemoteRing, u.type .. " is " .. dist .. " m from the center, not on the remote ring")
            h.ok(dist >= 2000, u.type .. " is only " .. dist .. " m from the center")
        else
            h.ok(dist < 50, u.type .. " is " .. dist .. " m from the center, outside the core")
            if dist < 1e-6 then
                centerType = u.type
            end
        end
    end
    for i = 1, #launchers do
        for j = i + 1, #launchers do
            local spacing = distance(launchers[i], launchers[j])
            h.ok(spacing >= scatter.minSpacing, "launchers " .. i .. " and " .. j .. " are " .. spacing .. " m apart")
        end
    end
    h.eq(#launchers, 6)
    h.eq(remoteCount, 2)
    h.eq(centerType, "S-300PS 40B6M tr")
end)

h.test("a SAM site has no layout when its launchers cannot be spaced apart", function()
    h.load()
    local template = { { type = "Kub 2P25 ln", count = 2, launcher = true } }
    local scatter = UnitTemplates.SAMLauncherScatter.SA6
    -- Two launchers no farther apart than the scatter's width cannot be minSpacing apart
    UnitTemplates.SAMLauncherScatter.SA6 = { minDistance = 100, maxDistance = 100, minSpacing = 1000 }
    local units = BattlefieldGeneration:buildSAMUnits("SA6", template, { x = 1000, y = 2000 })
    UnitTemplates.SAMLauncherScatter.SA6 = scatter
    h.eq(units, nil)
end)

h.test("every SAM site with launchers or remote units has a layout for them", function()
    h.load()
    for samType, template in pairs(UnitTemplates.SAMSites) do
        for _, def in ipairs(template) do
            if def.launcher then
                local ring = UnitTemplates.SAMLauncherRings[samType]
                local scatter = UnitTemplates.SAMLauncherScatter[samType]
                h.ok(ring or scatter, samType .. " has no launcher ring or scatter")
            end
            if def.remote then
                h.ok(UnitTemplates.SAMRemoteRings[samType], samType .. " has no remote ring")
            end
        end
    end
end)

h.test("rotation preserves distance", function()
    h.load()
    local p = Formations:rotatePosition({ x = 30, y = 40 }, 1.234)
    h.near(math.sqrt(p.x * p.x + p.y * p.y), 50, 1e-9)
end)

h.test("platoon units follow the template", function()
    h.load()
    local template = { { type = "T-72B", count = 2 }, { type = "BMP-2", count = 3 } }
    local units = Formations:buildPlatoonUnits(template, { x = 0, y = 0 }, { formation = "LINE", facing = 0 })
    h.eq(#units, 5)
    h.eq(units[1].type, "T-72B")
    h.eq(units[5].type, "BMP-2")
    for _, u in ipairs(units) do
        h.ok(math.sqrt(u.x * u.x + u.y * u.y) < 100, "unit far from center")
    end
end)

h.test("processArray visits every item in order, then completes", function()
    local env = h.load()
    local seen, completed = {}, 0
    BatchScheduler:processArray({
        array = { "a", "b", "c" },
        callback = function(item, index)
            seen[#seen + 1] = item .. index
        end,
        onComplete = function()
            completed = completed + 1
        end,
    })
    env.advance(1)
    h.eq(table.concat(seen, ","), "a1,b2,c3")
    h.eq(completed, 1)
end)

---Process items and return how many ran in each scheduled call. Mission time
---does not change during a call, so items with the same time share a call.
---@param env table Mock environment from h.load
---@param count integer
---@param itemsPerCall? integer
---@return integer[] itemCounts
---@return number[] times Mission time of each call
local function itemsInEachCall(env, count, itemsPerCall)
    local items, itemCounts, times = {}, {}, {}
    for i = 1, count do
        items[i] = i
    end
    BatchScheduler:processArray({
        name = "test",
        array = items,
        itemsPerCall = itemsPerCall,
        callback = function()
            local now = timer.getTime()
            if times[#times] ~= now then
                times[#times + 1] = now
                itemCounts[#itemCounts + 1] = 0
            end
            itemCounts[#itemCounts] = itemCounts[#itemCounts] + 1
        end,
    })
    env.advance(10)
    return itemCounts, times
end

h.test("processArray runs one item per call by default", function()
    local env = h.load()
    h.eq(table.concat(itemsInEachCall(env, 4), ","), "1,1,1,1")
end)

h.test("processArray splits the array by itemsPerCall", function()
    local env = h.load()
    h.eq(table.concat(itemsInEachCall(env, 7, 3), ","), "3,3,1")
    h.eq(table.concat(itemsInEachCall(env, 6, 3), ","), "3,3")
end)

h.test("processArray waits longer than a frame between calls", function()
    local SLOW_FRAME_SECONDS = 1 / 30
    local env = h.load()
    local _, times = itemsInEachCall(env, 3)
    h.ok(times[2] - times[1] > SLOW_FRAME_SECONDS, "second call due in the same frame")
    h.ok(times[3] - times[2] > SLOW_FRAME_SECONDS, "third call due in the same frame")
end)

h.test("processArray runs a returned function in the next call, before the next item", function()
    local env = h.load()
    local seen, times = {}, {}
    local function record(entry)
        seen[#seen + 1] = entry
        times[#times + 1] = timer.getTime()
    end
    local completed = 0
    BatchScheduler:processArray({
        name = "test",
        array = { "a", "b" },
        callback = function(item)
            record(item .. "1")
            return function()
                record(item .. "2")
                return function()
                    record(item .. "3")
                end
            end
        end,
        onComplete = function()
            completed = completed + 1
        end,
    })
    env.advance(10)
    h.eq(table.concat(seen, ","), "a1,a2,a3,b1,b2,b3")
    h.eq(completed, 1)
    for i = 2, #times do
        h.ok(times[i] > times[i - 1], "two parts ran in one call")
    end
end)

h.test("processArray skips to the next item when a returned function fails", function()
    local env = h.load()
    local seen, completed = {}, 0
    BatchScheduler:processArray({
        name = "test",
        array = { "a", "b" },
        callback = function(item)
            return function()
                if item == "a" then
                    error("boom")
                end
                seen[#seen + 1] = item
            end
        end,
        onComplete = function()
            completed = completed + 1
        end,
    })
    env.advance(10)
    h.eq(table.concat(seen, ","), "b")
    h.eq(completed, 1)
    h.ok(env.logHasEvent("batch item failed", "boom"), "error not logged")
end)

h.test("processArray completes immediately for an empty array", function()
    h.load()
    local completed = false
    BatchScheduler:processArray({
        array = {},
        callback = function() end,
        onComplete = function()
            completed = true
        end,
    })
    h.ok(completed)
end)

h.test("repeatEvery continues after an error and stops when the function returns false", function()
    local env = h.load()
    local start = timer.getTime()
    local times = {}
    BatchScheduler:repeatEvery({
        name = "test",
        log = Logging:create("Test"),
        interval = 10,
        firstDelay = 1,
        fn = function()
            times[#times + 1] = timer.getTime() - start
            if #times == 2 then
                error("second call failed")
            end
            return #times < 4
        end,
    })
    env.advance(100)
    h.eq(table.concat(times, ","), "1,11,21,31")
    h.ok(env.logHasEvent("loop failed", "second call failed"), "error not logged")
end)

h.test("runSequence runs steps in order and stops on error", function()
    local env = h.load()
    local ran, failedStep = {}, nil
    BatchScheduler:runSequence({
        steps = {
            {
                name = "one",
                fn = function(_, done)
                    ran[#ran + 1] = "one"
                    done()
                end,
            },
            {
                name = "two",
                fn = function(_, done)
                    ran[#ran + 1] = "two"
                    done("boom")
                end,
            },
            {
                name = "three",
                fn = function(_, done)
                    ran[#ran + 1] = "three"
                    done()
                end,
            },
        },
        onError = function(_, stepName)
            failedStep = stepName
        end,
    })
    env.advance(1)
    h.eq(table.concat(ran, ","), "one,two")
    h.eq(failedStep, "two")
end)

---@param env table Mock environment from h.load
---@return boolean found True if an env.error line was logged
local function hasErrorLine(env)
    for _, line in ipairs(env.log) do
        if line:find("^ERROR ") then
            return true
        end
    end
    return false
end

h.test("processArray logs an item that raises an error and processes the rest", function()
    local env = h.load()
    local seen, completed = {}, false
    BatchScheduler:processArray({
        array = { "a", "b", "c" },
        callback = function(item)
            if item == "b" then
                error("boom")
            end
            seen[#seen + 1] = item
        end,
        onComplete = function()
            completed = true
        end,
    })
    env.advance(1)
    h.eq(table.concat(seen, ","), "a,c")
    h.ok(completed, "onComplete not called")
    h.ok(hasErrorLine(env), "no error logged")
end)

h.test("runSequence stops and logs when a step raises an error", function()
    local env = h.load()
    local ran = {}
    BatchScheduler:runSequence({
        steps = {
            {
                name = "one",
                fn = function()
                    error("boom")
                end,
            },
            {
                name = "two",
                fn = function(_, done)
                    ran[#ran + 1] = "two"
                    done()
                end,
            },
        },
    })
    env.advance(1)
    h.eq(#ran, 0)
    h.ok(hasErrorLine(env), "no error logged")
end)

-- Points from TerrainData.lua decoded by hand: row 1 is "0,227,32,2,...",
-- so columns 1-227 are blocked and columns 228-259 are open
h.test("land cover mask decodes run lengths", function()
    h.load()
    local cell = TerrainData.cellSize
    local function cellCenter(row, column)
        return { x = TerrainData.northX - (row - 0.5) * cell, y = TerrainData.westZ + (column - 0.5) * cell }
    end
    h.ok(Terrain:isBlockedLandCover(cellCenter(1, 1)), "column 1 should be blocked")
    h.ok(Terrain:isBlockedLandCover(cellCenter(1, 227)), "column 227 should be blocked")
    h.ok(not Terrain:isBlockedLandCover(cellCenter(1, 228)), "column 228 should be open")
    h.ok(Terrain:isBlockedLandCover(cellCenter(1, 260)), "column 260 should be blocked")
    h.ok(not Terrain:isBlockedLandCover({ x = TerrainData.northX + cell, y = TerrainData.westZ }), "outside mask")
end)

h.test("units may stand on open ground but not in forest or water", function()
    h.load()
    local surface = land.SurfaceType
    local town = { x = -276848, y = 646568 }
    h.ok(Terrain:isValidUnitPosition(town), "Senaki rejected")

    local forest = { x = -320000, y = 643000 }
    h.eq(land.getSurfaceType(forest), surface.LAND, "test needs forest on land")
    h.ok(not Terrain:isValidUnitPosition(forest), "forest accepted")

    -- The land cover mask does not block this cell, so only the surface type
    -- rejects it
    local water = { x = -287000, y = 642000 }
    h.ok(not Terrain:isBlockedLandCover(water), "test needs water that the mask does not block")
    h.ok(not Terrain:isValidUnitPosition(water), "water accepted")
end)

h.test("aerodrome spawn points respect region constraints", function()
    h.load()
    local aerodrome = { x = 0, y = 0 }
    local constraints = { angleMin = math.pi * 0.5, angleMax = math.pi, minDistance = 5 * NM, maxDistance = 15 * NM }
    for _ = 1, 200 do
        local p = BattlefieldGeneration:randomPointNearAerodrome(aerodrome, constraints)
        local d = Spatial:getDistance2D(p, aerodrome)
        h.ok(d >= 5 * NM - 1 and d <= 15 * NM + 1, "distance " .. d)
        local angle = math.atan2(p.y, p.x)
        h.ok(angle >= math.pi * 0.5 - 1e-9 and angle <= math.pi + 1e-9, "angle " .. angle)
    end
end)

h.test("every region has a support racetrack", function()
    h.load()
    for key in pairs(OperationInfinity.config.aerodromeRegions) do
        h.ok(OperationInfinity.config.supportRacetracks[key], "no racetrack for " .. key)
    end
end)

h.test("support tracks run along the hot leg and end at the ARCP", function()
    h.load()
    local cfg = OperationInfinity.config
    for key in pairs(cfg.supportRacetracks) do
        local track = OperationInfinity:getRacetrackPosition(key)
        for i = 1, #cfg.supportAircraft do
            local orbit = OperationInfinity:getSupportOrbit(key, i)
            local dx = orbit.arcp.x - track.x
            local dy = orbit.arcp.y - track.y
            local heading = track.hotLegHeading
            local ahead = dx * math.cos(heading) + dy * math.sin(heading)
            local right = -dx * math.sin(heading) + dy * math.cos(heading)
            h.near(ahead, track.legLength / 2, 1, key .. " ARCP not at the end of the hot leg")
            h.near(right, (i - 1) * cfg.supportTrackSpacing, 1, key .. " track " .. i .. " spacing")
            h.eq(orbit.hotLegDir, heading)
            local legStart = Spatial:offsetPoint(orbit.arcp, heading, -track.legLength, 0)
            h.near(orbit.legStart.x, legStart.x, 1, key .. " leg start x")
            h.near(orbit.legStart.y, legStart.y, 1, key .. " leg start y")
        end
    end
    -- Mozdok's track runs along the Krymsk-Mozdok axis, not across it
    h.near(cfg.supportRacetracks.northeast.hotLegHeading, math.pi / 2, 1e-9, "Mozdok track not east-west")
end)

h.test("support asset text briefs the tanker ARCPs once a region is selected", function()
    h.load()
    h.ok(not OperationInfinity:getSupportAssetText():find("ARCP"), "ARCP briefed before a region is selected")
    OperationInfinity.state.battlefield.regionKey = "northeast"
    local text = OperationInfinity:getSupportAssetText()
    h.ok(text:find("Texaco %(boom%).-ARCP %d%d%d/%d+ Krymsk"), "no Texaco ARCP in:\n" .. text)
    h.ok(text:find("hot leg 090T ends at the ARCP, %d+ nm legs"), "no track line in:\n" .. text)
end)

-- Senaki from docs/data/terrains/Caucasus/places.csv: 42.285411 N,
-- 42.045822 E. The MGRS value is from the Python mgrs package.
h.test("coordinates format as degrees and decimal minutes", function()
    h.load()
    local ll, mgrs = OperationInfinity:formatCoordinates({ x = -276848.2, y = 646568.0 })
    h.eq(ll, "42*17.125'N 042*02.749'E")
    h.eq(mgrs, "38TKM 56427 85692")
end)

-- Open ground near Gudauta where a generated depot was placed
local OPEN_GROUND = { x = -195445, y = 528525 }

-- Replace the mock's road lookup; rawset keeps the type checker from
-- reporting a redefinition of the stubbed API
local function setNearestRoad(x, y)
    rawset(land, "getClosestPointOnRoads", function()
        return x, y
    end)
end

local function buildOneUnit(pos)
    return { { type = "Ural-375", x = pos.x, y = pos.y } }
end

h.test("road-bound layouts are placed near the road nearest the anchor", function()
    h.load()
    local road = { x = OPEN_GROUND.x - 3000, y = OPEN_GROUND.y }
    setNearestRoad(road.x, road.y)
    local maxRoadDistance = 200
    local anchor = { x = road.x + 3000, y = road.y }
    local pos = assert(
        Terrain:findValidLayout(anchor, 300, buildOneUnit, { maxRoadDistance = maxRoadDistance }),
        "no position found"
    )
    h.ok(Spatial:getDistance2D(pos, road) <= maxRoadDistance, "position is too far from the road")
end)

h.test("positions near a building are rejected", function()
    h.load()
    -- Senaki, a town in landcover.tif
    local town = { x = -276848, y = 646568 }
    h.ok(Terrain:hasSceneryNearby(town), "no building in Senaki")
    h.ok(not Terrain:hasSceneryNearby(OPEN_GROUND), "building on open ground")
end)

h.test("layouts with maxUnitSlope skip positions where a unit is on a slope", function()
    h.load()
    -- Flat ground except a 10 degree hillside east of OPEN_GROUND.y + 20
    local hillStart = OPEN_GROUND.y + 20
    local grade = math.tan(math.rad(10))
    rawset(land, "getHeight", function(p)
        return math.max(0, p.y - hillStart) * grade
    end)
    local function buildPair(pos)
        return { { type = "Ural-375", x = pos.x, y = pos.y }, { type = "FARP Tent", x = pos.x, y = pos.y + 30 } }
    end
    local options = { maxUnitSlope = 4 }
    h.eq(Terrain:findValidLayout(OPEN_GROUND, 0, buildPair, options, 0), nil)
    -- Without the option, the center check alone accepts it
    h.ok(Terrain:findValidLayout(OPEN_GROUND, 0, buildPair, {}, 0), "flat center rejected")
    local west = { x = OPEN_GROUND.x, y = OPEN_GROUND.y - 100 }
    h.ok(Terrain:findValidLayout(west, 0, buildPair, options, 0), "flat layout rejected")
end)

h.test("layouts with landCoverClearance skip positions next to forest", function()
    h.load()
    -- Forest starts 150 m east of OPEN_GROUND
    local forestStart = OPEN_GROUND.y + 150
    rawset(Terrain, "isBlockedLandCover", function(_, p)
        return p.y >= forestStart
    end)
    local options = { landCoverClearance = 200 }
    h.eq(Terrain:findValidLayout(OPEN_GROUND, 0, buildOneUnit, options, 0), nil)
    -- Without the option, the unit's own cell is open
    h.ok(Terrain:findValidLayout(OPEN_GROUND, 0, buildOneUnit, {}, 0), "open position rejected")
    local west = { x = OPEN_GROUND.x, y = OPEN_GROUND.y - 100 }
    h.ok(Terrain:findValidLayout(west, 0, buildOneUnit, options, 0), "clear position rejected")
end)

h.test("road-bound layouts are skipped when the nearest road is too far", function()
    h.load()
    local farAway = OPEN_GROUND.x - Terrain.config.maxRoadSnapDistance - 1000
    setNearestRoad(farAway, OPEN_GROUND.y)
    local pos = Terrain:findValidLayout(OPEN_GROUND, 300, buildOneUnit, { maxRoadDistance = 200 })
    h.eq(pos, nil)
end)
