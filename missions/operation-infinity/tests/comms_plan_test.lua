-- generate_comms.py writes the comm plan in comms.json into the mission file
-- and the briefing; `make check-comms` fails if they are stale. This test
-- covers the support asset text, which scripts build at runtime from the
-- mission file.
local h = require("harness")

local TANKERS = { "Texaco", "Arco", "Shell", "Arco 2" }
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

h.test("support asset text lists mission radios, TACANs, and GCI voice", function()
    local env = h.load()
    local text = OperationInfinity:getSupportAssetText()
    for _, name in ipairs(TANKERS) do
        local g = missionGroup(env, name)
        local expected = string.format("%.1f MHz AM, TACAN %s", g.frequency, tacan(g))
        h.ok(text:find(expected, 1, true), name .. ": " .. expected)
    end
    for label, fact in pairs(carrierFacts(env)) do
        h.ok(text:find(fact, 1, true), "carrier " .. label)
    end
    h.ok(text:find("(SkyEye GCI): voice on ", 1, true), "GCI voice line from the briefing")
end)
