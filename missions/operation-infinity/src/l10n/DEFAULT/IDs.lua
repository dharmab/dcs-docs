-- Group and unit IDs
--
-- DCS requires every group and unit to have a unique ID number. This module
-- assigns an unused ID to each group and unit that the mission scripts spawn.

-- Guard against multiple script loads
if _G.IDsLoaded then
    env.info("[IDs] Script already loaded, skipping")
    return
end
_G.IDsLoaded = true

---Centralized ID generation to prevent collisions across scripts.
IDs = {}
IDs.state = {
    groupCounter = 1000,
    unitCounter = 1000,
}

---@return number groupId
function IDs:getNextGroupId()
    self.state.groupCounter = self.state.groupCounter + 1
    return self.state.groupCounter
end

---@return number unitId
function IDs:getNextUnitId()
    self.state.unitCounter = self.state.unitCounter + 1
    return self.state.unitCounter
end

env.info("[IDs] Loaded successfully")
