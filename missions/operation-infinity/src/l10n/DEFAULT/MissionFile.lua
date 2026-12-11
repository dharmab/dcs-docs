-- Mission file data
--
-- Reads the radio frequencies, TACAN channels, and carrier systems of groups
-- placed in the Mission Editor, for display in F10 Mission Info.

-- Guard against multiple script loads
if _G.MissionFileLoaded then
    env.info("[MissionFile] Script already loaded, skipping")
    return
end
_G.MissionFileLoaded = true

---Lookups of groups as placed in the mission file (`env.mission`).
---generate_comms.py writes the comm plan into the mission file, so scripts
---read radio and beacon settings from here.
MissionFile = {}

---List every group table in the mission file.
---@return table[] groups
function MissionFile:getGroups()
    local MISSION_GROUP_CATEGORIES = { "plane", "helicopter", "vehicle", "ship" }

    local result = {}
    for _, side in pairs(env.mission.coalition) do
        for _, countryData in ipairs(side.country or {}) do
            for _, category in ipairs(MISSION_GROUP_CATEGORIES) do
                local groups = countryData[category] and countryData[category].group or {}
                for _, groupData in ipairs(groups) do
                    result[#result + 1] = groupData
                end
            end
        end
    end
    return result
end

---Find a group table in the mission file.
---@param name string Group name
---@return table? groupData
function MissionFile:getGroup(name)
    for _, groupData in ipairs(self:getGroups()) do
        if groupData.name == name then
            return groupData
        end
    end
    return nil
end

---Copy the params of each action on a mission group's first waypoint.
---@param groupData table Group table from the mission file
---@return table<string, table> actions Params keyed by action id
function MissionFile:getWaypointActions(groupData)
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

---@param modulation number 0 for AM, 1 for FM
---@return string name "AM", "FM", or the number as a string
function MissionFile:getModulationName(modulation)
    local MODULATION_NAMES = { [0] = "AM", [1] = "FM" }

    return MODULATION_NAMES[modulation] or tostring(modulation)
end

---Format the radio frequency (MHz) of a mission group and the ActivateBeacon
---action on its first waypoint, for example "270.5 MHz AM, TACAN 100X".
---@param groupData table Group table from the mission file
---@return string
function MissionFile:getAircraftCommsText(groupData)
    local beacon = self:getWaypointActions(groupData).ActivateBeacon
    local text = string.format("%.1f MHz %s", groupData.frequency, self:getModulationName(groupData.modulation))
    if beacon then
        text = text .. ", TACAN " .. beacon.channel .. beacon.modeChannel
    end
    return text
end

env.info("[MissionFile] Loaded successfully")
