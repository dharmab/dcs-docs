-- The missions build_variants.py builds, and the scenario each start selects
local h = require("harness")

h.test("the Krymsk day variant is the source mission", function()
    ---Raise an error at the first difference between two values.
    ---@param built any
    ---@param source any
    ---@param path string
    local function checkEqual(built, source, path)
        if type(built) ~= "table" or type(source) ~= "table" then
            h.eq(built, source, path)
            return
        end
        for key in pairs(source) do
            checkEqual(built[key], source[key], path .. "." .. tostring(key))
        end
        for key in pairs(built) do
            h.ok(source[key] ~= nil, path .. "." .. tostring(key) .. " is not in the source")
        end
    end
    local dir = h.variantDirs.Krymsk
    for path, name in pairs({
        mission = "mission",
        warehouses = "warehouses",
        ["l10n/DEFAULT/dictionary"] = "dictionary",
    }) do
        checkEqual(h.loadDataFile(dir .. "/" .. path, name), h.loadDataFile(h.missionDir .. "/" .. path, name), path)
    end
end)

h.test("conditions set the date, temperature, and clouds", function()
    for _, start in ipairs(h.starts) do
        ---Load the mission of this start with other conditions.
        ---@param label string Label of the conditions in variants.json
        ---@return table mission
        local function loadConditions(label)
            local dir = h.variantDirs[start]:gsub("Day Partly Cloudy$", label)
            return h.loadDataFile(dir .. "/mission", "mission")
        end
        local rain = loadConditions("Day Light Rain")
        h.eq(rain.date.Month, 7)
        h.ok(rain.weather.season.temperature > 0, start .. ": rain is above freezing")
        h.eq(rain.weather.clouds.preset, "RainyPreset4")
        h.eq(rain.weather.clouds.base, 3500)

        local clear = loadConditions("Winter Clear")
        h.eq(clear.date.Month, 1)
        h.eq(clear.weather.clouds.preset, nil)
        h.eq(clear.weather.clouds.iprecptns, 0)

        local snow = loadConditions("Winter Light Snow")
        h.eq(snow.date.Month, 1)
        h.ok(snow.weather.season.temperature < 0, start .. ": snow is below freezing")
        h.eq(snow.weather.clouds.preset, "RainyPreset4")
        h.eq(snow.weather.clouds.base, 3000)
    end
end)

h.test("the blue home airfield selects the scenario", function()
    for _, start in ipairs(h.starts) do
        h.load({ start = start })
        h.eq(OperationInfinity.state.homeAirbase.name, start)
        for _, region in pairs(OperationInfinity.config.aerodromeRegions) do
            for _, name in ipairs(region.aerodromes) do
                h.eq(Airbase.getByName(name):getCoalition(), coalition.side.RED, start .. ": target " .. name)
            end
        end
    end
end)

h.test("every region has a support track that is nearer home than the frontline", function()
    for _, combo in ipairs(h.regionPlaytimes()) do
        local env = h.load({ start = combo.start })
        local label = combo.start .. " to " .. combo.region
        h.ok(OperationInfinity.config.supportRacetracks[combo.region], label .. ": no racetrack")
        h.generate(env, "Normal", combo.playtime, combo.region)
        if OperationInfinity.state.battlefield.frontline.center then
            for i in ipairs(OperationInfinity.config.supportAircraft) do
                local arcp = OperationInfinity:getSupportOrbit(combo.region, i).arcp
                h.ok(BattlefieldGeneration:distanceBehindFrontline(arcp) < 0, label .. ": ARCP behind the front")
            end
        end
    end
end)

h.test("SAM batteries are on open ground and in range of the home airfield", function()
    for _, start in ipairs(h.starts) do
        h.load({ start = start })
        local home = assert(OperationInfinity.state.homeAirbase)
        local zone = OperationInfinity:buildInterceptZone()
        h.ok(#zone.exclusions > 0, start .. ": no SAM launchers")
        local units = 0
        for _, group in ipairs(coalition.getGroups(coalition.side.BLUE, Group.Category.GROUND)) do
            for _, unit in ipairs(group:getUnits()) do
                units = units + 1
                local pos = Spatial:toVec2(unit:getPoint())
                h.ok(Terrain:isValidUnitPosition(pos), start .. ": " .. unit:getName() .. " is on forest or water")
                -- Half the range, so that they engage before a threat reaches it
                local maxDistance = zone.exclusions[1].radius / 2
                local distance = Spatial:getDistance2D(pos, home)
                h.ok(distance < maxDistance, start .. ": " .. unit:getName() .. " is far from home")
            end
        end
        h.ok(units > 0, start .. ": no SAM units")
    end
end)

h.test("the carrier group and recovery tanker start in the scenario's operating area", function()
    for _, start in ipairs({ "Krymsk", "Batumi" }) do
        local env = h.load({ start = start })
        local area = assert(CarrierOps.config.opArea)
        for bearingDegrees = 0, 345, 15 do
            for _, fraction in ipairs({ 0, 0.25, 0.5, 0.75, 1 }) do
                local bearing = math.rad(bearingDegrees)
                local distance = area.radius * fraction
                local point = { x = area.x + distance * math.cos(bearing), y = area.y + distance * math.sin(bearing) }
                local label = start .. ": " .. distance .. " m from the area center at " .. bearingDegrees .. " degrees"
                h.eq(land.getSurfaceType(point), land.SurfaceType.WATER, label)
            end
        end
        local carrier = Spatial:toVec2(CarrierOps:getCarrierUnit():getPoint())
        h.ok(Spatial:getDistance2D(carrier, area) < area.radius, start .. ": carrier outside its area")
        local tanker = env.groupsByName[CarrierOps.config.recoveryTanker.groupName].data
        -- The build moves both by the same distance
        h.near(tanker.x, area.x, 1, start .. ": recovery tanker x")
        h.near(tanker.y, area.y, 1, start .. ": recovery tanker y")
        local track = assert(CarrierOps.state.recoveryTrack)
        for _, point in ipairs({ track.legStart, track.center, track.arcp }) do
            h.eq(land.getSurfaceType(point), land.SurfaceType.WATER, start .. ": recovery track surface")
        end
    end
end)

h.test("only the AWACS flies for a region without tankers", function()
    local env = h.load({ start = "Batumi" })
    h.generate(env, "Normal", "45", "southwest_coast")
    for _, aircraft in ipairs(OperationInfinity.config.supportAircraft) do
        local activated = env.logHasEvent("support aircraft activated", '"group":"' .. aircraft.name .. '"')
        h.eq(activated, aircraft.tankerType == nil, aircraft.name .. " activated")
    end
    local text = OperationInfinity:getSupportAssetText()
    h.ok(not text:find("Texaco"), "Texaco in:\n" .. text)
    h.ok(text:find("No tankers"), "no explanation in:\n" .. text)
    h.ok(text:find("Arco 2%-1"), "no recovery tanker in:\n" .. text)
end)

h.test("interceptors reach the target area nearest home", function()
    local env = h.load({ start = "Batumi" })
    h.generate(env, "Normal", "45", "southwest_coast")
    for _, target in ipairs(OperationInfinity.state.battlefield.placedTargets) do
        h.ok(AirIntercept:isInZone(target), "a target is in range of the ISAF SAMs")
    end
end)

h.test("the Vaziani mission runs without the carrier", function()
    local env = h.load({ start = "Vaziani" })
    h.ok(not CarrierOps:hasCarrier(), "carrier in the mission")
    h.eq(env.groupsByName[CarrierOps.config.recoveryTanker.groupName], nil, "recovery tanker")
    h.eq(env.groupsByName[CarrierOps.config.planeGuard.groupName], nil, "plane guard")
    h.ok(env.logHasEvent("carrier ops skipped"))

    OperationInfinity.state.battlefield.regionKey = "northeast"
    local text = OperationInfinity:getSupportAssetText()
    h.ok(text:find("Texaco %(boom%).-ARCP %d%d%d/%d+ Vaziani"), "no Texaco ARCP in:\n" .. text)
    h.ok(not text:find("Stennis") and not text:find("Arco 2"), "carrier assets in:\n" .. text)
end)

h.test("player aircraft are stocked and linked at the home airfield", function()
    for _, start in ipairs(h.starts) do
        local env = h.load({ start = start })
        local warehouses = h.loadDataFile(h.variantDirs[start] .. "/warehouses", "warehouses")
        local homeID = Airbase.getByName(start):getID()
        local templates = {}
        for _, g in ipairs(env.groups) do
            templates[g.groupID] = g.data
        end
        local planes = 0
        for unitType, stock in pairs(warehouses.airports[homeID].aircrafts.planes) do
            planes = planes + 1
            local template = assert(templates[stock.linkDynTempl], start .. ": no template for " .. unitType)
            h.eq(template.units[1].type, unitType, template.name .. " type")
            h.eq(template.route.points[1].airdromeId, homeID, start .. ": " .. template.name .. " airfield")
        end
        h.ok(planes > 0, start .. ": no player aircraft")
        for id, airport in pairs(warehouses.airports) do
            h.eq(airport.dynamicSpawn == true, id == homeID, start .. ": dynamic spawn at airfield " .. id)
        end
    end
end)
