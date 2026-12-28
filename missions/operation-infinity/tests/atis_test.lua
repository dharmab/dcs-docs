-- The ATIS broadcast. generate_atis.py --check covers the recordings.
local h = require("harness")

local HZ_PER_MHZ = 1000000
local MODULATION_AM = 0
-- The last channel that every primary radio has
local ATIS_CHANNEL = 18

h.test("the ATIS repeats from the home airfield", function()
    for _, start in ipairs(h.starts) do
        local env = h.load({ start = start })
        env.advance(5 * ATIS.config.interval)
        h.eq(#env.transmissions, 5, start .. ": broadcasts")
        local home = Airbase.getByName(start):getPoint()
        for i, transmission in ipairs(env.transmissions) do
            h.eq(transmission.position.x, home.x, start .. ": x")
            h.eq(transmission.position.z, home.z, start .. ": z")
            h.ok(transmission.position.y > home.y, start .. ": antenna is above the ground")
            -- A new player only hears transmissions that start after they join
            h.eq(transmission.loop, false, start .. ": loop")
            if i > 1 then
                h.eq(transmission.time - env.transmissions[i - 1].time, ATIS.config.interval, start .. ": interval")
            end
        end
    end
end)

h.test("a failed ATIS broadcast does not stop the next one", function()
    local env = h.load()
    local transmit = trigger.action.radioTransmission
    -- rawset keeps the type checker from reporting a duplicate field
    rawset(trigger.action, "radioTransmission", function()
        error("no radio")
    end)
    env.advance(ATIS.config.interval)
    h.ok(env.logHasEvent("loop failed", "no radio"))
    h.eq(#env.transmissions, 0)
    rawset(trigger.action, "radioTransmission", transmit)
    env.advance(ATIS.config.interval)
    h.eq(#env.transmissions, 1)
end)

h.test("the ATIS is on its preset in every aircraft", function()
    local env = h.load()
    env.advance(ATIS.config.interval)
    local transmission = env.transmissions[1]
    h.eq(transmission.modulation, MODULATION_AM)
    local templates = 0
    for _, group in ipairs(env.groups) do
        local radios = group.data.units[1].Radio
        local isTemplate = group.data.name:find("SELECT DYNAMIC ABOVE", 1, true) == 1
        if isTemplate and radios then
            templates = templates + 1
            local found = false
            for _, preset in ipairs(radios) do
                local mhz = preset.channels[ATIS_CHANNEL]
                found = found or (mhz ~= nil and math.floor(mhz * HZ_PER_MHZ + 0.5) == transmission.frequency)
            end
            h.ok(found, group.data.name .. " has no ATIS preset")
        end
    end
    h.ok(templates > 0, "no templates")
end)

h.test("each mission has a recording", function()
    for _, start in ipairs(h.starts) do
        h.load({ start = start })
        local file = assert(io.open(h.variantDirs[start] .. "/" .. ATIS.config.recording, "rb"))
        h.eq(file:read(4), "OggS", start .. ": recording")
        file:close()
    end
end)
