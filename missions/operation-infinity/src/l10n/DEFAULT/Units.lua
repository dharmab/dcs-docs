-- Unit identifiers
--
-- DCS requires every group and unit to have a unique ID number. This module
-- assigns an unused ID to each group and unit that the mission scripts spawn.

-- Guard against multiple script loads
if _G.UnitsLoaded then
    env.info("[Units] Script already loaded, skipping")
    return
end
_G.UnitsLoaded = true

---Centralized ID generation to prevent collisions across scripts.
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

env.info("[Units] Loaded successfully")
