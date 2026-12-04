-- =============================================================================
-- UNIT ID UTILITIES
-- Centralized ID generation to prevent collisions across scripts
-- =============================================================================

-- Guard against multiple script loads
if _G.UnitsLoaded then
    env.info("[Units] Script already loaded, skipping")
    return
end
_G.UnitsLoaded = true

Units = {}
Units.state = {
    groupCounter = 1000,
    unitCounter = 1000,
}

function Units:getNextGroupId()
    self.state.groupCounter = self.state.groupCounter + 1
    return self.state.groupCounter
end

function Units:getNextUnitId()
    self.state.unitCounter = self.state.unitCounter + 1
    return self.state.unitCounter
end

-- =============================================================================
-- MISSION FILE
-- Groups as placed in the mission file (env.mission). generate_comms.py writes
-- the comm plan into it, so scripts read radio and beacon settings from here.
-- =============================================================================

local MISSION_GROUP_CATEGORIES = { "plane", "helicopter", "vehicle", "ship" }
local MODULATION_NAMES = { [0] = "AM", [1] = "FM" }

-- Group table from the mission file, or nil
function Units:getMissionGroup(name)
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

-- Copies of the params of each action on a mission group's first waypoint,
-- keyed by action id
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

function Units:getModulationName(modulation)
    return MODULATION_NAMES[modulation] or tostring(modulation)
end

-- "270.5 MHz AM, TACAN 100X" for a mission group with a radio frequency (MHz)
-- and an ActivateBeacon action on its first waypoint
function Units:getAircraftCommsText(groupData)
    local beacon = self:getWaypointActions(groupData).ActivateBeacon
    local text = string.format("%.1f MHz %s", groupData.frequency, self:getModulationName(groupData.modulation))
    if beacon then
        text = text .. ", TACAN " .. beacon.channel .. beacon.modeChannel
    end
    return text
end

env.info("[Units] Loaded successfully")
