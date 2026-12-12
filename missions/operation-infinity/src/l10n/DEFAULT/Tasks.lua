-- AI tasks
--
-- Builds the commands and options that control spawned AI groups, such as
-- rules of engagement, immortality, and invisibility.

-- Guard against multiple script loads
if _G.TasksLoaded then
    Logging:create("Tasks").info("script already loaded")
    return
end
_G.TasksLoaded = true

---Builders for ComboTask entries in spawned group routes.
Tasks = {}

---Build a ComboTask entry that runs an enroute command or option.
---@param number integer Position in the ComboTask
---@param action table Command or option, such as `{ id = "SetImmortal", params = { value = true } }`
---@return table
function Tasks:wrappedAction(number, action)
    return {
        enabled = true,
        auto = false,
        id = "WrappedAction",
        number = number,
        params = { action = action },
    }
end

---Build a ComboTask entry that sets an AI option.
---@param number integer Position in the ComboTask
---@param name integer AI.Option id value
---@param value integer|boolean
---@return table
function Tasks:optionTask(number, name, value)
    return self:wrappedAction(number, { id = "Option", params = { name = name, value = value } })
end

Logging:create("Tasks").info("script loaded")
