-- Logs simulator data that mission scripts cannot read: the formation names that
-- go with each formation value, and the parking stands of the loaded map.
-- Install in Saved Games\DCS\Scripts\Hooks. See the README for how to run it.

-- The stubs in lua-types cover mission scripts, not the hook environment
---@diagnostic disable: undefined-global

local PREFIX = "SSECHECK "

---Write one result line to dcs.log.
---@param topic string
---@param text string
local function report(topic, text)
    log.write("SSEREFERENCECHECK", log.INFO, PREFIX .. topic .. " | " .. text)
end

---Log the number, name, and variants of each formation.
local function dumpFormations()
    local database = require("me_db_api")
    for groupType, formations in pairs(database.db.Formations) do
        report("hook.formationDefault", groupType .. " " .. tostring(formations.default))
        for index, formation in pairs(formations.list) do
            local variants = {}
            for variantIndex, variant in pairs(formation.variants or {}) do
                variants[#variants + 1] = tostring(variantIndex) .. "=" .. tostring(variant.name)
            end
            table.sort(variants)
            report("hook.formation", string.format("%s index=%s WorldID=%s name=%s zInverse=%s variants={%s}",
                groupType, tostring(index), tostring(formation.WorldID), tostring(formation.Name),
                tostring(formation.zInverse), table.concat(variants, ", ")))
        end
    end
end

---Log the size and type of each parking stand on the loaded map.
local function dumpStands()
    local terrain = require("terrain")
    local fields = { "SHELTER", "FOR_HELICOPTERS", "FOR_AIRPLANES", "WIDTH", "LENGTH", "HEIGHT" }
    for airdromeID, airdrome in pairs(terrain.GetTerrainConfig("Airdromes")) do
        if airdrome.roadnet then
            for _, stand in pairs(terrain.getStandList(airdrome.roadnet, fields)) do
                local parts = {}
                for _, field in ipairs(fields) do
                    parts[#parts + 1] = field .. "=" .. tostring(stand.params and stand.params[field])
                end
                report("hook.stand", string.format("airdrome=%s index=%s name=%s x=%.1f y=%.1f %s",
                    tostring(airdromeID), tostring(stand.crossroad_index), tostring(stand.name),
                    stand.x, stand.y, table.concat(parts, " ")))
            end
        end
    end
end

local callbacks = {}

function callbacks.onSimulationStart()
    for name, callback in pairs({ formations = dumpFormations, stands = dumpStands }) do
        local ok, err = pcall(callback)
        if not ok then
            report("hook." .. name, "ERROR " .. tostring(err))
        end
    end
end

Sim.setUserCallbacks(callbacks)
