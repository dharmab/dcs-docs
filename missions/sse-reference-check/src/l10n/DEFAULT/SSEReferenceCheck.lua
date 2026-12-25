-- Logs what the simulator's scripting API really does, so that the reference
-- pages under docs/scripting can be checked against it. Every line starts with
-- SSECHECK. See this mission's README for how to run it.

local PREFIX = "SSECHECK "
local MAX_DEPTH = 6
local MAX_LINE = 900
local BLUE = country.id.CJTF_BLUE

---Write one result line to dcs.log, split if it is long.
---@param topic string
---@param text string
local function report(topic, text)
    text = string.gsub(text, "[\r\n]", " ")
    for start = 1, math.max(#text, 1), MAX_LINE do
        env.info(PREFIX .. topic .. " | " .. string.sub(text, start, start + MAX_LINE - 1))
    end
end

---Turn a value into readable text. Table keys are sorted.
---@param value any
---@param depth? integer
---@return string
local function serialize(value, depth)
    depth = depth or 0
    if type(value) == "string" then
        return string.format("%q", value)
    elseif type(value) == "number" then
        return string.format("%.14g", value)
    elseif type(value) ~= "table" then
        return tostring(value)
    elseif value.id_ then
        local ok, name = pcall(function()
            return value:getName()
        end)
        return "<object " .. tostring(ok and name or value.id_) .. ">"
    elseif depth >= MAX_DEPTH then
        return "{...}"
    end
    local keys = {}
    for key in pairs(value) do
        keys[#keys + 1] = key
    end
    table.sort(keys, function(a, b)
        if type(a) == "number" and type(b) == "number" then
            return a < b
        end
        return tostring(a) < tostring(b)
    end)
    local parts = {}
    for _, key in ipairs(keys) do
        parts[#parts + 1] = tostring(key) .. "=" .. serialize(value[key], depth + 1)
    end
    return "{" .. table.concat(parts, ", ") .. "}"
end

---Call a function and log its return values, or its error.
---@param topic string
---@param callback function
---@return any result The first return value, or nil after an error
local function probe(topic, callback)
    local function pack(...)
        return { n = select("#", ...), ... }
    end
    local results = pack(pcall(callback))
    if not results[1] then
        report(topic, "ERROR " .. tostring(results[2]))
        return nil
    end
    local parts = {}
    for index = 2, results.n do
        parts[#parts + 1] = serialize(results[index])
    end
    report(topic, #parts > 0 and table.concat(parts, ", ") or "(no return value)")
    return results[2]
end

---Run a section after a delay. An error in one section does not stop the others.
---@param delay number Seconds from now
---@param name string
---@param callback function
local function after(delay, name, callback)
    timer.scheduleFunction(function()
        local ok, err = pcall(callback)
        if not ok then
            report("section." .. name, "ERROR " .. tostring(err))
        end
    end, nil, timer.getTime() + delay)
end

---Log each constant and function name in a table, and in the tables inside it.
---@param path string
---@param value table
---@param seen table<table, boolean>
local function dumpAPI(path, value, seen)
    if seen[value] then
        return
    end
    seen[value] = true
    local keys = {}
    for key in pairs(value) do
        if type(key) == "string" then
            keys[#keys + 1] = key
        end
    end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local child = value[key]
        local childPath = path .. "." .. key
        if type(child) == "table" then
            if key ~= "parentClass_" and key ~= "eventHandlers" and key ~= "persistenceHandlers" then
                dumpAPI(childPath, child, seen)
            end
        else
            report("api", childPath .. " = " .. (type(child) == "function" and "function" or serialize(child)))
        end
    end
end

---Log the enums and function names of every documented singleton and class.
local function checkAPI()
    local names = {
        "AI", "Airbase", "Controller", "Group", "Object", "SceneryObject", "Spot", "StaticObject", "Unit", "Warehouse",
        "Weapon", "atmosphere", "coalition", "coord", "land", "missionCommands", "net", "radio", "timer", "trigger",
        "world",
    }
    for _, name in ipairs(names) do
        local value = _G[name]
        if type(value) == "table" then
            dumpAPI(name, value, {})
        else
            report("api", name .. " = " .. type(value))
        end
    end
end

---Log every event with all of its fields.
local function watchEvents()
    local names = {}
    for name, id in pairs(world.event) do
        names[id] = name
    end
    local handler = {}
    function handler:onEvent(event)
        local copy = {}
        for key, value in pairs(event) do
            copy[key] = value
        end
        report("event", tostring(names[event.id]) .. " " .. serialize(copy))
        if event.id == world.event.S_EVENT_SHOT and event.weapon then
            probe("weapon.getTypeName", function()
                return event.weapon:getTypeName()
            end)
            probe("weapon.getCategory", function()
                return event.weapon:getCategory()
            end)
            probe("weapon.getCategoryEx", function()
                return event.weapon:getCategoryEx()
            end)
            probe("weapon.getDesc.category", function()
                return event.weapon:getDesc().category
            end)
        end
    end

    world.addEventHandler(handler)
end

---Log parking and runway data for every airbase.
local function checkAirbases()
    for _, airbase in ipairs(world.getAirbases()) do
        local name = airbase:getName()
        report("airbase", name .. " id=" .. tostring(airbase:getID()) .. " categoryEx=" ..
            tostring(airbase:getCategoryEx()) .. " descCategory=" .. tostring(airbase:getDesc().category))
        for _, runway in ipairs(airbase:getRunways() or {}) do
            report("runway", name .. " NameType=" .. type(runway.Name) .. " " .. serialize(runway))
        end
        for _, spot in ipairs(airbase:getParking() or {}) do
            report("parking", name .. " " .. serialize(spot))
        end
    end
end

---Check the warehouse functions. Batumi starts with 101, 102, 103, and 104 tons
---of jet fuel, gasoline, MW50, and diesel.
local function checkWarehouses()
    local warehouse = Airbase.getByName("Batumi"):getWarehouse()
    for liquidType = 0, 4 do
        probe("warehouse.getLiquidAmount(" .. liquidType .. ")", function()
            return warehouse:getLiquidAmount(liquidType)
        end)
    end
    local item = "weapons.missiles.AIM_54C_Mk47"
    ---@param step string
    ---@param callback function
    local function itemStep(step, callback)
        probe("warehouse." .. step, callback)
        probe("warehouse.count after " .. step, function()
            return warehouse:getItemCount(item)
        end)
    end
    itemStep("initial", function() end)
    itemStep("setItem 10", function()
        return warehouse:setItem(item, 10)
    end)
    itemStep("addItem 5", function()
        return warehouse:addItem(item, 5)
    end)
    itemStep("removeItem 3", function()
        return warehouse:removeItem(item, 3)
    end)
    itemStep("removeItem 100", function()
        return warehouse:removeItem(item, 100)
    end)
    probe("warehouse.wsType", function()
        local wsType = Warehouse.getResourceMap()[item]
        warehouse:setItem(wsType, 7)
        return wsType, warehouse:getItemCount(wsType), warehouse:getItemCount(item)
    end)
    probe("warehouse.aircraft", function()
        warehouse:setItem("A-10C", 4)
        return warehouse:getItemCount("A-10C")
    end)
    probe("warehouse.liquid", function()
        warehouse:setLiquidAmount(0, 50000)
        local set = warehouse:getLiquidAmount(0)
        warehouse:addLiquid(0, 1000)
        local added = warehouse:getLiquidAmount(0)
        warehouse:removeLiquid(0, 500)
        return set, added, warehouse:getLiquidAmount(0)
    end)
    probe("warehouse.getInventory limited", function()
        return warehouse:getInventory()
    end)
    probe("warehouse.getInventory unlimited", function()
        return Airbase.getByName("Kobuleti"):getWarehouse():getInventory()
    end)
    probe("warehouse.getOwner", function()
        local owner = warehouse:getOwner()
        return owner, owner:getCategory()
    end)
    probe("Warehouse.getByName Batumi", function()
        return Warehouse.getByName("Batumi")
    end)
    probe("Warehouse.getByName missing", function()
        return Warehouse.getByName("No Such Warehouse")
    end)
    local resourceMap = Warehouse.getResourceMap()
    local names = {}
    for name in pairs(resourceMap) do
        names[#names + 1] = name
    end
    table.sort(names)
    for _, name in ipairs(names) do
        report("resource", name .. " " .. serialize(resourceMap[name]))
    end
end

---Check functions that need cargo and other static objects.
local function checkStatics()
    local cargoTypes = { "uh1h_cargo", "ammo_cargo", "container_cargo", "iso_container", "cds_crate" }
    for index, typeName in ipairs(cargoTypes) do
        local name = "Cargo " .. index
        probe("static.add " .. typeName, function()
            return coalition.addStaticObject(BLUE, {
                name = name,
                type = typeName,
                category = "Cargos",
                canCargo = true,
                mass = 1000 + index,
                -- Farther crates have lower numbers, so the list order shows whether it is sorted
                x = -317000 + (6 - index) * 15,
                y = 634000,
                heading = 0,
            })
        end)
        local crate = StaticObject.getByName(name)
        if crate then
            for _, method in ipairs({
                "getCategory", "getCategoryEx", "getCargoWeight", "getCargoDisplayName", "getLife",
            }) do
                probe("static." .. method .. " " .. typeName, function()
                    return crate[method](crate)
                end)
            end
            probe("static.getDrawArgumentValue " .. typeName, function()
                return crate:getDrawArgumentValue(0), crate:getDrawArgumentValue(9999)
            end)
            probe("Warehouse.getCargoAsWarehouse " .. typeName, function()
                local contents = Warehouse.getCargoAsWarehouse(crate)
                contents:setItem("weapons.bombs.GBU_31", 20)
                return contents:getItemCount("weapons.bombs.GBU_31"), contents:getInventory()
            end)
            probe("Warehouse.getCargoAsWarehouse owner " .. typeName, function()
                return Warehouse.getCargoAsWarehouse(crate):getOwner()
            end)
        end
    end
    probe("StaticObject.getDescByName", function()
        return StaticObject.getDescByName("uh1h_cargo")
    end)
    probe("StaticObject.getDescByName missing", function()
        return StaticObject.getDescByName("no such type")
    end)
    probe("Unit.getDescByName", function()
        return Unit.getDescByName("A-10C")
    end)
    probe("Unit.getDescByName missing", function()
        return Unit.getDescByName("no such type")
    end)
end

---Spawn aircraft that start in the air and fly straight.
---@param typeName string
---@param category integer Group.Category value
---@param name string
---@param position Vec2
---@param count integer
---@param pylons table
---@return Group
local function spawnInAir(typeName, category, name, position, count, pylons)
    local isHelicopter = category == Group.Category.HELICOPTER
    local speed = isHelicopter and 50 or 200
    local altitude = isHelicopter and 1000 or 6000
    local units = {}
    for index = 1, count do
        units[index] = {
            name = name .. " " .. index,
            type = typeName,
            skill = "High",
            x = position.x - (index - 1) * 100,
            y = position.y - (index - 1) * 100,
            alt = altitude,
            alt_type = "BARO",
            speed = speed,
            heading = 0,
            payload = { pylons = pylons, fuel = isHelicopter and 600 or 3200, flare = 60, chaff = 60, gun = 100 },
            callsign = { 1, 1, index, name = "Enfield1" .. index },
        }
    end
    local points = {}
    for index, distance in ipairs({ 0, 100000 }) do
        points[index] = {
            type = "Turning Point",
            action = "Turning Point",
            x = position.x + distance,
            y = position.y,
            alt = altitude,
            alt_type = "BARO",
            speed = speed,
        }
    end
    return coalition.addGroup(BLUE, category, {
        name = name,
        task = isHelicopter and "Transport" or "CAP",
        units = units,
        route = { points = points },
    })
end

-- An air-to-air missile on the wingtip and a targeting pod
local F16_PYLONS = {
    [1] = { CLSID = "{40EF17B7-F508-45de-8566-6FFECC0C1AB8}" },
    [11] = { CLSID = "{A111396E-D3E8-4b9c-8AC9-2432489304D5}" },
}

---Spawn an aircraft on an airfield spot or on a ship, as airbase.md describes.
---@param typeName string
---@param name string
---@param airbase Airbase
---@param spot? ParkingSpot Omit for a ship
---@param uncontrolled boolean Whether the aircraft waits with its engines off
---@return Group
local function spawnParked(typeName, name, airbase, spot, uncontrolled)
    local position = spot and spot.vTerminalPos or airbase:getPoint()
    local point = {
        type = "TakeOffParking",
        action = "From Parking Area",
        x = position.x,
        y = position.z,
        alt = position.y,
        alt_type = "BARO",
        speed = 0,
    }
    if spot then
        point.airdromeId = airbase:getID()
    else
        point.linkUnit = airbase:getID()
        point.helipadId = airbase:getID()
    end
    return coalition.addGroup(BLUE, Group.Category.AIRPLANE, {
        name = name,
        task = "CAP",
        uncontrolled = uncontrolled,
        units = {
            {
                name = name .. " 1",
                type = typeName,
                skill = "High",
                x = position.x,
                y = position.z,
                alt = spot and position.y or nil,
                alt_type = "BARO",
                speed = 0,
                heading = 0,
                parking = spot and spot.Term_Index or nil,
                payload = {
                    pylons = typeName == "F-16C_50" and F16_PYLONS or {},
                    fuel = 3000,
                    flare = 60,
                    chaff = 60,
                    gun = 100,
                },
                callsign = { 1, 1, 1, name = "Enfield11" },
            },
        },
        route = { points = { point } },
    })
end

---Log which spots are free, and where a unit is.
---@param topic string
---@param airbase Airbase
---@param unitName string
local function logParked(topic, airbase, unitName)
    local free = {}
    for _, spot in ipairs(airbase:getParking(true) or {}) do
        free[#free + 1] = spot.Term_Index
    end
    local unit = Unit.getByName(unitName)
    report(topic, "free=" .. serialize(free) .. " " .. unitName .. "=" .. serialize(unit and unit:getPoint()) ..
        " inAir=" .. tostring(unit and unit:inAir()))
end

---Spawn an aircraft on the first open spot of an airfield, by terminal index only.
local function checkParkingSpawn()
    local airbase = assert(Airbase.getByName("Kobuleti"))
    for _, spot in ipairs(airbase:getParking(true)) do
        if spot.Term_Type == 104 then
            report("parkingSpawn.spot", serialize(spot))
            logParked("parkingSpawn.before", airbase, "Parked F-16C 1")
            spawnParked("F-16C_50", "Parked F-16C", airbase, spot, true)
            after(5, "parkingSpawn", function()
                logParked("parkingSpawn.after", airbase, "Parked F-16C 1")
            end)
            return
        end
    end
    report("parkingSpawn.spot", "no free open air spot")
end

---Put a static object on a free ship spot, and log whether the spot still counts as free.
---@param ship Airbase
local function checkShipStatic(ship)
    local spot = ship:getParking(true)[1]
    if not spot then
        report("shipStatic.spot", "no free spot")
        return
    end
    -- Spot positions on a ship are relative to the ship, which points north
    local shipPoint = ship:getPoint()
    local offset = spot.vTerminalPos
    report("shipStatic.spot", serialize(spot))
    coalition.addStaticObject(BLUE, {
        name = "Deck Static",
        type = "FA-18C_hornet",
        category = "Planes",
        x = shipPoint.x + offset.x,
        y = shipPoint.z + offset.z,
        heading = 0,
        linkUnit = ship:getID(),
        linkOffset = true,
        offsets = { x = offset.x, y = offset.z, angle = 0 },
    })
    after(5, "shipStatic", function()
        logParked("shipStatic.after", ship, "Deck Static")
    end)
end

---Spawn carriers, and an aircraft on each deck under different conditions.
local function checkShipSpawn()
    -- Each variant changes one thing from "plain". Only "stocked" has the aircraft in
    -- its warehouse, so only that one should appear.
    local variants = {
        { name = "plain", delay = 5 },
        { name = "stocked", delay = 5, stock = 10 },
        { name = "late", delay = 60 },
        { name = "uncontrolled", delay = 5, uncontrolled = true },
    }
    for index, variant in ipairs(variants) do
        local shipName = "Carrier " .. variant.name
        local x, y = -330000, 560000 - (index - 1) * 15000
        coalition.addGroup(BLUE, Group.Category.SHIP, {
            name = shipName,
            task = "Nothing",
            units = { { name = shipName, type = "Stennis", skill = "High", x = x, y = y, heading = 0 } },
            route = { points = { { type = "Turning Point", action = "Turning Point", x = x, y = y, speed = 0 } } },
        })
        after(variant.delay, "shipSpawn." .. variant.name, function()
            local ship = assert(Airbase.getByName(shipName))
            local topic = "shipSpawn." .. variant.name
            local unitName = "Hornet " .. variant.name .. " 1"
            if index == 1 then
                for _, spot in ipairs(ship:getParking() or {}) do
                    report("shipSpot", serialize(spot))
                end
            end
            probe(topic .. ".ids", function()
                return ship:getID(), Unit.getByName(shipName):getID(), ship:getCategoryEx()
            end)
            if variant.stock then
                ship:getWarehouse():setItem("FA-18C_hornet", variant.stock)
            end
            probe(topic .. ".stock", function()
                local warehouse = ship:getWarehouse()
                return warehouse:getItemCount("FA-18C_hornet"), warehouse:getLiquidAmount(0)
            end)
            logParked(topic .. ".before", ship, unitName)
            probe(topic .. ".group", function()
                local group =
                    spawnParked("FA-18C_hornet", "Hornet " .. variant.name, ship, nil, variant.uncontrolled or false)
                return group:isExist(), group:getSize(), group:getInitialSize()
            end)
            for _, elapsed in ipairs({ 5, 30, 90 }) do
                after(elapsed, topic, function()
                    logParked(topic .. ".after t=" .. elapsed, ship, unitName)
                end)
            end
            if index == 1 then
                after(95, "shipStatic", function()
                    checkShipStatic(ship)
                end)
            end
        end)
    end
end

---Check the Unit methods on aircraft and vehicles.
local function checkUnits()
    spawnInAir("F-16C_50", Group.Category.AIRPLANE, "Air F-16C", { x = -300000, y = 580000 }, 1, F16_PYLONS)
    coalition.addGroup(BLUE, Group.Category.GROUND, {
        name = "Vehicles",
        task = "Ground Nothing",
        units = {
            { name = "Radar", type = "1L13 EWR", skill = "High", x = -317300, y = 634300, heading = 0 },
            { name = "Truck", type = "Ural-375", skill = "High", x = -317400, y = 634400, heading = 0 },
        },
    })
    coalition.addGroup(BLUE, Group.Category.GROUND, {
        name = "Artillery",
        task = "Ground Nothing",
        units = {
            { name = "Grad", type = "Grad-URAL", skill = "High", x = -317200, y = 634200, heading = 0 },
        },
        -- Fires S_EVENT_SHOT with a rocket
        route = {
            points = {
                {
                    type = "Turning Point",
                    action = "Off Road",
                    x = -317200,
                    y = 634200,
                    speed = 0,
                    task = {
                        id = "ComboTask",
                        params = {
                            tasks = {
                                {
                                    number = 1,
                                    auto = false,
                                    enabled = true,
                                    id = "FireAtPoint",
                                    params = {
                                        x = -307000,
                                        y = 634200,
                                        zoneRadius = 100,
                                        expendQty = 2,
                                        expendQtyEnabled = true,
                                        templateId = "",
                                    },
                                },
                            },
                        },
                    },
                },
            },
        },
    })
    coalition.addGroup(BLUE, Group.Category.HELICOPTER, {
        name = "Huey",
        task = "Transport",
        units = {
            {
                name = "Huey",
                type = "UH-1H",
                skill = "High",
                x = -317000,
                y = 634000,
                alt = 20,
                alt_type = "RADIO",
                speed = 0,
                heading = 0,
                payload = { pylons = {}, fuel = 600, flare = 60, chaff = 0, gun = 100 },
                callsign = { 1, 1, 1, name = "Enfield11" },
            },
        },
        route = {
            points = {
                {
                    type = "TakeOffGroundHot",
                    action = "From Ground Area Hot",
                    x = -317000,
                    y = 634000,
                    alt = 20,
                    alt_type = "RADIO",
                    speed = 0,
                },
            },
        },
    })
    after(3, "unitMethods", function()
        for _, name in ipairs({ "Huey", "Air F-16C 1", "Grad", "Radar", "Truck" }) do
            local unit = Unit.getByName(name)
            if not unit then
                report("unit " .. name, "did not spawn")
            else
                for _, method in ipairs({ "getCategoryEx", "getDescentCapacity", "getSensors", "hasSensors" }) do
                    probe("unit." .. method .. " " .. name, function()
                        return unit[method](unit)
                    end)
                end
                probe("unit.getNearestCargos " .. name, function()
                    local cargos = unit:getNearestCargos()
                    if not cargos then
                        return cargos
                    end
                    local list = {}
                    for index, cargo in ipairs(cargos) do
                        list[index] = { cargo = cargo, x = cargo:getPoint().x }
                    end
                    return list, unit:getPoint()
                end)
                for sensor, sensorType in pairs(Unit.SensorType) do
                    probe("unit.hasSensors " .. name .. " " .. sensor, function()
                        return unit:hasSensors(sensorType)
                    end)
                end
                for kind, radarType in pairs(Unit.RadarType) do
                    probe("unit.hasSensors " .. name .. " RADAR " .. kind, function()
                        return unit:hasSensors(Unit.SensorType.RADAR, radarType)
                    end)
                end
                probe("unit.getDrawArgumentValue " .. name, function()
                    return unit:getDrawArgumentValue(43), unit:getDrawArgumentValue(44),
                        unit:getDrawArgumentValue(9999)
                end)
            end
        end
    end)
end

---Log the current fog.
---@param topic string
local function logFog(topic)
    probe(topic, function()
        return {
            thickness = world.weather.getFogThickness(),
            visibility = world.weather.getFogVisibilityDistance(),
        }
    end)
end

---Check the ranges of the fog setters, then sample an animation.
local function checkFog()
    logFog("fog.initial")
    for _, visibility in ipairs({ 1000, 1, 99, 100, 100000, 150000 }) do
        world.weather.setFogThickness(500)
        world.weather.setFogVisibilityDistance(visibility)
        logFog("fog.setVisibility " .. visibility)
    end
    for _, thickness in ipairs({ 1, 99, 100, 5000, 9000 }) do
        world.weather.setFogVisibilityDistance(1000)
        world.weather.setFogThickness(thickness)
        logFog("fog.setThickness " .. thickness)
    end
    world.weather.setFogThickness(0)
    logFog("fog.thickness 0")
    world.weather.setFogThickness(500)
    world.weather.setFogVisibilityDistance(0)
    logFog("fog.visibility 0")

    -- Start from known fog, then reach two keys
    world.weather.setFogThickness(200)
    world.weather.setFogVisibilityDistance(2000)
    probe("fog.setFogAnimation", function()
        return world.weather.setFogAnimation({ { 20, 4000, 400 }, { 40, 1000, 800 } })
    end)
    for second = 0, 50, 5 do
        after(second, "fogSample", function()
            logFog("fog.animation t=" .. second)
        end)
    end
    after(60, "fogKeyAtZero", function()
        world.weather.setFogAnimation({ { 0, 3000, 300 }, { 40, 1000, 700 } })
        logFog("fog.keyAtZero t=0")
        after(10, "fogEmpty", function()
            logFog("fog.keyAtZero t=10")
            world.weather.setFogAnimation({})
            logFog("fog.empty t=0")
        end)
        after(20, "fogEmptyLater", function()
            logFog("fog.empty t=10")
            world.weather.setFogAnimation({ { 40, 1000, 700 } })
        end)
        after(30, "fogCancel", function()
            world.weather.setFogThickness(250)
            logFog("fog.setterDuringAnimation t=0")
        end)
        after(50, "fogCancelLater", function()
            logFog("fog.setterDuringAnimation t=20")
            world.weather.setFogThickness(0)
        end)
    end)
end

-- Helicopter values from docs/scripting/reference/ai/options.md, plus 8, which
-- some missions use for the wedge
local HELICOPTER_FORMATIONS = {
    8, 524288, 589825, 589826, 589827, 590081, 590082, 590083, 655361, 655362, 655617, 655618, 720896,
}
-- WWII bomber element, WWII bomber element height separation, and the unnamed type 17
local AIRPLANE_FORMATIONS = { 786433, 851968, 1114113, 1114114, 1114115 }

---Log each wingman's position relative to the leader: forward, right, and up, in meters.
---@param value integer Formation value
---@param group Group
---@param elapsed number
local function logFormation(value, group, elapsed)
    local units = group:getUnits()
    local leader = units[1]:getPosition()
    local parts = {}
    for index = 2, #units do
        local point = units[index]:getPoint()
        local offset = { x = point.x - leader.p.x, y = point.y - leader.p.y, z = point.z - leader.p.z }
        parts[#parts + 1] = string.format("#%d f=%.0f r=%.0f u=%.0f", index,
            offset.x * leader.x.x + offset.z * leader.x.z,
            offset.x * leader.z.x + offset.z * leader.z.z, offset.y)
    end
    report("formation", string.format("%d t=%d %s", value, elapsed, table.concat(parts, " ")))
end

---Fly one flight in each formation and log the positions.
local function checkFormations()
    ---@param values integer[]
    ---@param typeName string
    ---@param category integer
    ---@param x number
    local function fly(values, typeName, category, x)
        for index, value in ipairs(values) do
            local name = "Formation " .. value
            local group = spawnInAir(typeName, category, name, { x = x, y = 440000 + index * 8000 }, 4, {})
            after(2, name, function()
                group:getController():setOption(AI.Option.Air.id.FORMATION or 5, value)
            end)
            for elapsed = 120, 360, 60 do
                after(elapsed, name, function()
                    logFormation(value, group, elapsed)
                end)
            end
        end
    end
    fly(HELICOPTER_FORMATIONS, "UH-1H", Group.Category.HELICOPTER, -380000)
    fly(AIRPLANE_FORMATIONS, "F-16C_50", Group.Category.AIRPLANE, -400000)
end

---Create, change, and remove a map mark to log the event fields.
local function checkMarks()
    trigger.action.markToAll(9001, "check", { x = -317000, y = 0, z = 634000 })
    after(2, "removeMark", function()
        trigger.action.removeMark(9001)
    end)
end

report("begin", "version 3")
watchEvents()
after(1, "api", checkAPI)
after(2, "airbases", checkAirbases)
after(3, "warehouses", checkWarehouses)
after(4, "statics", checkStatics)
after(5, "marks", checkMarks)
after(6, "units", checkUnits)
after(7, "parkingSpawn", checkParkingSpawn)
after(8, "shipSpawn", checkShipSpawn)
after(10, "fog", checkFog)
after(15, "formations", checkFormations)
after(180, "shortEnd", function()
    report("shortEnd", "done")
    trigger.action.outText("Ship and rocket checks finished. Only the formation checks are still running.", 60)
end)
after(390, "end", function()
    report("end", "done")
    trigger.action.outText("SSE reference check finished. The results are in dcs.log.", 600)
end)
trigger.action.outText("SSE reference check is running. It takes about 7 minutes.", 60)
