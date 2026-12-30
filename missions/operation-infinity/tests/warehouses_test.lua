-- Weapon stock at the player bases, and the era weapon restriction
local h = require("harness")

local CARRIER = "CVN-74 John C. Stennis"

---@param base string
---@param weapon string Name without the "weapons." prefix
---@return boolean
local function isInStock(base, weapon)
    return Airbase.getByName(base):getWarehouse():getItemCount("weapons." .. weapon) > 0
end

h.test("every weapon and accessory is in stock when the mission starts", function()
    for _, start in ipairs(h.starts) do
        h.load({ start = start })
        local bases = { start }
        if CarrierOps:hasCarrier() then
            bases[2] = CARRIER
        end
        for _, base in ipairs(bases) do
            for name in pairs(Warehouse.getResourceMap()) do
                local weapon = name:match("^weapons%.(.+)")
                if weapon and not weapon:find("^shells") then
                    h.ok(isInStock(base, weapon), base .. " has no " .. weapon)
                end
            end
        end
    end
end)

h.test("every weapon stays in stock by default", function()
    local env = h.load()
    h.generate(env, "Normal", "45", "northwest", "Seventies")
    h.ok(isInStock("Krymsk", "missiles.AIM_120C"))
    h.ok(isInStock("Krymsk", "missiles.AGR_20A"))
end)

h.test("the restriction removes only weapons newer than the era", function()
    local WEAPONS = {
        "bombs.Mk_82",
        "missiles.AIM-7E",
        "nurs.C_8",
        "missiles.AIM_9",
        "bombs.GBU_38",
        "missiles.AIM_120C",
        "missiles.AGR_20A",
    }
    -- How many of WEAPONS, from the start of the list, each era has
    local AVAILABLE_COUNT = { Seventies = 2, Eighties = 4, PostColdWar = 7 }

    for era, availableCount in pairs(AVAILABLE_COUNT) do
        local env = h.load()
        env.runMenu("Era Approximate Weapons")
        h.generate(env, "Normal", "45", "northwest", era)
        for _, base in ipairs({ "Krymsk", CARRIER }) do
            for i, weapon in ipairs(WEAPONS) do
                h.eq(isInStock(base, weapon), i <= availableCount, era .. " " .. base .. " " .. weapon)
            end
        end
    end
end)

h.test("the restriction can be turned off before generation", function()
    local env = h.load()
    env.runMenu("Era Approximate Weapons")
    env.runMenu("All Weapons")
    h.generate(env, "Normal", "45", "northwest", "Seventies")
    h.ok(isInStock("Krymsk", "missiles.AIM_120C"))
end)

h.test("a restricted weapon that returns to stock is removed again", function()
    local env = h.load()
    env.runMenu("Era Approximate Weapons")
    h.generate(env, "Normal", "45", "northwest", "Eighties")
    Airbase.getByName("Krymsk"):getWarehouse():setItem("weapons.missiles.AIM_120C", 2)
    env.advance(60)
    h.ok(not isInStock("Krymsk", "missiles.AIM_120C"))
end)

h.test("no weapon is listed twice", function()
    h.load()
    local firstEras = {}
    for era, names in pairs(Warehouses.WeaponsByFirstEra) do
        for _, name in ipairs(names) do
            h.eq(firstEras[name], nil, name .. " is also in " .. era)
            firstEras[name] = era
        end
    end
end)

h.test("weapon removal continues after a single item raises an error", function()
    local env = h.load()
    local warehouse = Airbase.getByName("Krymsk"):getWarehouse()
    local originalGetItemCount = warehouse.getItemCount
    warehouse.getItemCount = function(self, name)
        if name == "weapons.missiles.AIM_120" then
            error("simulated lookup failure")
        end
        return originalGetItemCount(self, name)
    end

    Warehouses:removeWeapons({ "weapons.missiles.AIM_120", "weapons.missiles.AIM_120C" })
    h.ok(not isInStock("Krymsk", "missiles.AIM_120C"), "remaining restricted weapon was not removed")
    h.ok(env.logHasEvent("weapon count unreadable"), "lookup failure was not logged")
end)

h.test("missing warehouse error is logged once across repeated checks", function()
    local env = h.load()
    local originalGetByName = Airbase.getByName
    ---@diagnostic disable-next-line: duplicate-set-field
    Airbase.getByName = function(name)
        if name == CARRIER then
            return nil
        end
        return originalGetByName(name)
    end
    Warehouses:getPlayerWarehouses()
    Warehouses:getPlayerWarehouses()
    h.eq(#env.logEvents("warehouse not found"), 1, "missing warehouse should only log once")
end)
