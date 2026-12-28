-- ATIS
--
-- Broadcasts a recording of the home airfield's weather and runway on the ATIS
-- frequency. The weather is the same for the whole mission, so the recording
-- never changes. generate_atis.py records it, and build_variants.py copies the
-- recording of each variant into its mission.
--
-- The broadcast plays in the cockpit radios, not in SRS. Players in Flaming
-- Cliffs aircraft cannot tune their cockpit radios, so they cannot hear it.
--
-- A player who joins after a transmission starts may not hear it, even if it
-- loops. The script therefore starts a new transmission for each repetition,
-- so a new player hears the next one.

-- Guard against multiple script loads
if _G.ATISLoaded then
    Logging:create("ATIS").info("script already loaded")
    return
end
_G.ATISLoaded = true

---Broadcasts the ATIS recording from the home airfield.
ATIS = {}

ATIS.config = {
    recording = "l10n/DEFAULT/ATIS.ogg",
    -- The same as in comms.json
    frequencyMHz = 254.9,
    -- Watts
    power = 100,
    -- Meters above the airfield
    antennaHeight = 20,
    -- Seconds between the starts of two broadcasts. generate_atis.py checks that
    -- every recording is shorter.
    interval = 35,
    transmissionName = "ATIS",
}

local HZ_PER_MHZ = 1000000
-- The modulation parameter of trigger.action.radioTransmission
local MODULATION_AM = 0

local log = Logging:create("ATIS")

---Transmit the recording once.
---@param position Vec3 Position of the transmitter
function ATIS:broadcast(position)
    local cfg = self.config
    trigger.action.radioTransmission(
        cfg.recording,
        position,
        MODULATION_AM,
        false,
        cfg.frequencyMHz * HZ_PER_MHZ,
        cfg.power,
        cfg.transmissionName
    )
end

---Start the broadcasts. Runs once.
function ATIS:init()
    local cfg = self.config
    local airfield = OperationInfinity.config.homeAirbase
    local airbase = Airbase.getByName(airfield)
    if not airbase then
        log.error("ATIS not started", { airfield = airfield, reason = "noAirbase" })
        return
    end
    local position = airbase:getPoint()
    position.y = position.y + cfg.antennaHeight

    timer.scheduleFunction(function(_, time)
        local ok, err = pcall(ATIS.broadcast, ATIS, position)
        if not ok then
            log.error("loop failed", { loop = "broadcast", reason = tostring(err) })
        end
        return time + cfg.interval
    end, nil, timer.getTime() + 1)

    log.info("ATIS started", {
        airfield = airfield,
        frequencyMHz = cfg.frequencyMHz,
        intervalSeconds = cfg.interval,
        position = Logging.position(position),
    })
end

ATIS:init()

log.info("script loaded")
