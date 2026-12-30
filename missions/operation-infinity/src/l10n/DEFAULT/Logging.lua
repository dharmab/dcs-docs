-- Logging
--
-- Writes structured log lines from the mission scripts to dcs.log. Each line
-- is one JSON object after the dcs.log header, so log tools can parse its
-- fields. See the Logging section of AGENTS.md for the rules on what to log.

-- Guard against multiple script loads
if _G.Logging then
    env.info('{"event":"script already loaded","module":"Logging"}')
    return
end

local RUN_ID_DIGITS = 8
local HEX_DIGITS = "0123456789abcdef"

---@alias LogLevel "debug"|"info"|"warning"|"error"

---Fields of a log line. Keys are camelCase. Values are strings, numbers,
---booleans, or tables of them.
---@alias LogFields table<string, any>

---Writes log lines for one module. Each function takes an event, a short plain
---phrase for the kind of line such as `"target skipped"`, and optional fields.
---@class Logger
---@field debug fun(event: string, fields?: LogFields) Per-item detail inside batches, and lines before frequent attempts
---@field info fun(event: string, fields?: LogFields) Decisions, batch summaries, and lines before rare attempts
---@field warning fun(event: string, fields?: LogFields) A fallback that degrades the mission
---@field error fun(event: string, fields?: LogFields) Something the mission meant to do did not happen
---@field with fun(fields: LogFields): Logger Create a logger that adds `fields` to every line, such as the group a flow acts on

---Structured logging for the mission scripts.
Logging = {}

---Lines below `level` are not written.
---@type { level: LogLevel }
Logging.config = { level = "debug" }

---@type table<LogLevel, integer>
local LEVEL_RANK = { debug = 1, info = 2, warning = 3, error = 4 }

---DCS has no debug level for mission scripts, so debug lines are written with
---env.info. The JSON `level` field records the real level.
---@type table<LogLevel, fun(line: string)>
local WRITERS = {
    debug = function(line)
        env.info(line)
    end,
    info = function(line)
        env.info(line)
    end,
    warning = function(line)
        env.warning(line)
    end,
    error = function(line)
        env.error(line)
    end,
}

---Random hex ID for this mission load. It separates mission restarts on the
---same server in the logs. DCS seeds math.random differently on each load.
---@return string
local function newRunID()
    local digits = {}
    for i = 1, RUN_ID_DIGITS do
        local index = math.random(#HEX_DIGITS)
        digits[i] = HEX_DIGITS:sub(index, index)
    end
    return table.concat(digits)
end

---ID of this mission load, written in every line as `run`.
Logging.runID = newRunID()

---Encode fields as JSON. If encoding fails, for example on a function value,
---the line keeps the standard fields and records the failure.
---@param fields LogFields
---@return string json
local function encode(fields)
    local ok, json = pcall(net.lua2json, fields)
    local encoded = ok and type(json) == "string"
    if encoded then
        return json
    end
    local fallbackOk, fallbackJson = pcall(net.lua2json, {
        event = tostring(fields.event),
        level = tostring(fields.level),
        module = tostring(fields.module),
        run = tostring(fields.run),
        encodeFailure = tostring(json),
    })
    if fallbackOk and type(fallbackJson) == "string" then
        return fallbackJson
    end
    return '{"event":"log encode failed","level":"error","module":"Logging"}'
end

---Copy the fields of each table into a new table. Later tables replace
---earlier keys.
---@param ... LogFields?
---@return LogFields
local function merge(...)
    local merged = {}
    for i = 1, select("#", ...) do
        for key, value in pairs(select(i, ...) or {}) do
            merged[key] = value
        end
    end
    return merged
end

---Format and emit one structured log line if its level meets `Logging.config.level`.
---@param module string
---@param level LogLevel
---@param event string
---@param boundFields LogFields
---@param fields? LogFields
local function write(module, level, event, boundFields, fields)
    local belowThreshold = LEVEL_RANK[level] < LEVEL_RANK[Logging.config.level]
    if belowThreshold then
        return
    end
    local record = merge(boundFields, fields)
    record.module = module
    record.event = event
    record.level = level
    record.run = Logging.runID
    WRITERS[level](encode(record))
end

---Create a logger for a module.
---
---```lua
---local log = Logging:create("IADS")
---log.info("SAM fired", { site = siteName })
----- {"event":"SAM fired","level":"info","module":"IADS","run":"3f9a0c1d","site":"SA-6-1"}
---```
---
---`logger.with` creates a logger that adds fields to every line, so one
---query on the field returns an entity's whole history:
---
---```lua
---local groupLog = log.with({ group = groupName })
---groupLog.info("interceptors spawned")
---```
---@param module string Script name, written as the `module` field
---@param boundFields? LogFields Fields added to every line
---@return Logger
function Logging:create(module, boundFields)
    boundFields = boundFields or {}
    ---@param level LogLevel
    ---@return fun(event: string, fields?: LogFields)
    local function writer(level)
        return function(event, fields)
            write(module, level, event, boundFields, fields)
        end
    end
    ---@type Logger
    return {
        debug = writer("debug"),
        info = writer("info"),
        warning = writer("warning"),
        error = writer("error"),
        with = function(fields)
            return Logging:create(module, merge(boundFields, fields))
        end,
    }
end

---Round a position to whole meters for log fields.
---@param pos Vec2|Vec3
---@return { x: integer, y: integer }
function Logging.position(pos)
    local north = pos.z or pos.y
    return { x = math.floor(pos.x + 0.5), y = math.floor(north + 0.5) }
end

Logging:create("Logging").info("script loaded")
