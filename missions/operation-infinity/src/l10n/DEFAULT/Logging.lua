-- Logging
--
-- Writes diagnostic messages from the mission scripts to dcs.log.

-- Guard against multiple script loads
if _G.LoggingLoaded then
    env.info("[Logging] Script already loaded, skipping")
    return
end
_G.LoggingLoaded = true

---Shared logging factory for consistent debug output across scripts.
Logging = {}
Logging.config = { debug = true }

---Create a logger function with a specific prefix.
---
---```lua
---local log = Logging:create("MyModule")
---log("Something happened") -- [MyModule] Something happened
---```
---@param prefix string Name written in brackets before each message
---@return fun(message: string) log Writes the message to dcs.log when debug logging is on
function Logging:create(prefix)
    return function(message)
        if Logging.config.debug then
            env.info("[" .. prefix .. "] " .. message)
        end
    end
end

---Create an error logger function with a specific prefix. Errors are written
---with `env.error` whether or not debug logging is on.
---@param prefix string Name written in brackets before each message
---@return fun(message: string) logError Writes the message to dcs.log as an error
function Logging:createError(prefix)
    return function(message)
        env.error("[" .. prefix .. "] " .. message)
    end
end

env.info("[Logging] Loaded successfully")
