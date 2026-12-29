-- generate_comms.py writes the comm plan in comms.json into the mission file;
-- `make check-comms` fails if it is stale. This test
-- covers the carrier systems text, which scripts build at runtime from the
-- mission file.
local h = require("harness")

local CARRIER_GROUP = "CVN-74 Stennis"
local HZ_PER_MHZ = 1000000

local function missionGroup(env, name)
    local g = env.groupsByName[name]
    h.ok(g, "no mission group " .. name)
    return g.data
end

local function actions(groupData)
    local result = {}
    for _, task in ipairs(groupData.route.points[1].task.params.tasks) do
        local action = task.params and task.params.action
        if action then
            result[action.id] = action.params
        end
    end
    return result
end

local function tacan(groupData)
    local beacon = actions(groupData).ActivateBeacon
    return beacon.channel .. beacon.modeChannel
end

-- Strings that must appear wherever the carrier's systems are listed
local function carrierFacts(env)
    local stennis = missionGroup(env, CARRIER_GROUP)
    local a = actions(stennis)
    return {
        TACAN = tacan(stennis),
        ICLS = "ICLS " .. a.ActivateICLS.channel,
        ["Link 4"] = string.format("%.1f", a.ActivateLink4.frequency / HZ_PER_MHZ),
        radio = string.format("%.1f", stennis.units[1].frequency / HZ_PER_MHZ),
    }
end

h.test("carrier systems text lists the mission radio, TACAN, ICLS, and Link 4", function()
    local env = h.load()
    local text = CarrierOps:getSystemsText()
    for label, fact in pairs(carrierFacts(env)) do
        h.ok(text:find(fact, 1, true), "carrier " .. label)
    end
end)
