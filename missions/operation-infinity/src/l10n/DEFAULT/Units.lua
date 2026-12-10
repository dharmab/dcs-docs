-- Guard against multiple script loads
if _G.UnitsLoaded then
    env.info("[Units] Script already loaded, skipping")
    return
end
_G.UnitsLoaded = true

---Centralized ID generation to prevent collisions across scripts, and lookups of
---groups as placed in the mission file (`env.mission`).
Units = {}
Units.state = {
    groupCounter = 1000,
    unitCounter = 1000,
}

---@return number groupId
function Units:getNextGroupId()
    self.state.groupCounter = self.state.groupCounter + 1
    return self.state.groupCounter
end

---@return number unitId
function Units:getNextUnitId()
    self.state.unitCounter = self.state.unitCounter + 1
    return self.state.unitCounter
end

---Get a table's string keys in sorted order. Iterate with this instead of
---`pairs` wherever the order reaches `math.random` or generated output:
---`pairs` order is unspecified, and LuaJIT changes it between runs, so a
---seeded mission would not repeat.
---@param t table<string, any>
---@return string[]
function Units:sortedKeys(t)
    local keys = {}
    for key in pairs(t) do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    return keys
end

---Find a group table in the mission file. generate_comms.py writes the comm plan
---into the mission file, so scripts read radio and beacon settings from here.
---@param name string Group name
---@return table? groupData
function Units:getMissionGroup(name)
    local MISSION_GROUP_CATEGORIES = { "plane", "helicopter", "vehicle", "ship" }

    for _, side in pairs(env.mission.coalition) do
        for _, countryData in ipairs(side.country or {}) do
            for _, category in ipairs(MISSION_GROUP_CATEGORIES) do
                local groups = countryData[category] and countryData[category].group or {}
                for _, groupData in ipairs(groups) do
                    if groupData.name == name then
                        return groupData
                    end
                end
            end
        end
    end
    return nil
end

---Copy the params of each action on a mission group's first waypoint.
---@param groupData table Group table from the mission file
---@return table<string, table> actions Params keyed by action id
function Units:getWaypointActions(groupData)
    local actions = {}
    for _, task in ipairs(groupData.route.points[1].task.params.tasks) do
        local action = task.params and task.params.action
        if action then
            local params = {}
            for key, value in pairs(action.params or {}) do
                params[key] = value
            end
            actions[action.id] = params
        end
    end
    return actions
end

---Build a ComboTask entry that runs an enroute command or option.
---@param number integer Position in the ComboTask
---@param action table Command or option, such as `{ id = "SetImmortal", params = { value = true } }`
---@return table
function Units:wrappedAction(number, action)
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
function Units:optionTask(number, name, value)
    return self:wrappedAction(number, { id = "Option", params = { name = name, value = value } })
end

---@param modulation number 0 for AM, 1 for FM
---@return string name "AM", "FM", or the number as a string
function Units:getModulationName(modulation)
    local MODULATION_NAMES = { [0] = "AM", [1] = "FM" }

    return MODULATION_NAMES[modulation] or tostring(modulation)
end

---Format the radio frequency (MHz) of a mission group and the ActivateBeacon
---action on its first waypoint, for example "270.5 MHz AM, TACAN 100X".
---@param groupData table Group table from the mission file
---@return string
function Units:getAircraftCommsText(groupData)
    local beacon = self:getWaypointActions(groupData).ActivateBeacon
    local text = string.format("%.1f MHz %s", groupData.frequency, self:getModulationName(groupData.modulation))
    if beacon then
        text = text .. ", TACAN " .. beacon.channel .. beacon.modeChannel
    end
    return text
end

env.info("[Units] Loaded successfully")
