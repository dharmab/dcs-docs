-- Group and unit IDs
--
-- DCS requires every group and unit to have a unique ID number. This module
-- assigns an unused ID to each group and unit that the mission scripts spawn.

-- Guard against multiple script loads
if _G.IDs then
    Logging:create("IDs").info("script already loaded")
    return
end

-- Start above Mission Editor IDs so scripted groups and units do not collide.
local INITIAL_ID_COUNTER = 1000

---Centralized ID generation to prevent collisions across scripts.
IDs = {}
IDs.state = {
    groupCounter = INITIAL_ID_COUNTER,
    unitCounter = INITIAL_ID_COUNTER,
}

---Return the next unique group ID.
---@return integer groupID
function IDs:getNextGroupID()
    self.state.groupCounter = self.state.groupCounter + 1
    return self.state.groupCounter
end

---Return the next unique unit ID.
---@return integer unitID
function IDs:getNextUnitID()
    self.state.unitCounter = self.state.unitCounter + 1
    return self.state.unitCounter
end

Logging:create("IDs").info("script loaded")
