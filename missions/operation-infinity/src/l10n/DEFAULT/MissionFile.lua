-- Mission file data
--
-- Reads the radio frequencies, TACAN channels, and carrier systems of groups
-- placed in the Mission Editor.

-- Guard against multiple script loads
if _G.MissionFile then
    Logging:create("MissionFile").info("script already loaded")
    return
end

---Lookups of groups as placed in the mission file (`env.mission`).
---generate_comms.py writes the comm plan into the mission file, so scripts
---read radio and beacon settings from here.
MissionFile = {}

---Find a group table in the mission file.
---@param name string Group name
---@return table? groupData
function MissionFile:getGroup(name)
    local MISSION_GROUP_CATEGORIES = { "plane", "helicopter", "vehicle", "ship" }

    if not (env.mission and env.mission.coalition) then
        return nil
    end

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
function MissionFile:getWaypointActions(groupData)
    local actions = {}
    local firstPoint = groupData.route and groupData.route.points and groupData.route.points[1]
    local tasks = firstPoint and firstPoint.task and firstPoint.task.params and firstPoint.task.params.tasks
    if not tasks then
        return actions
    end
    for _, task in ipairs(tasks) do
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

---Convert a DCS radio modulation number to its display name.
---@param modulation number 0 for AM, 1 for FM
---@return string name "AM", "FM", or the number as a string
function MissionFile:getModulationName(modulation)
    local MODULATION_NAMES = { [0] = "AM", [1] = "FM" }

    return MODULATION_NAMES[modulation] or tostring(modulation)
end

Logging:create("MissionFile").info("script loaded")
