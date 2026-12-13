-- Unit names
--
-- Every group, vehicle, aircraft, and static object the mission spawns is
-- named the same way, so names in Tacview read alike. FRE-AD-SA11-2-LN-3 is
-- the third launcher of the second SA-11 site:
--
-- 1. Side: ISAF, or FRE for the Federal Republic of Erusea.
-- 2. What spawned it: FL frontline, BL behind the lines, AR approach route,
--    AD air defense, AB airbase defense, or IN interceptors.
-- 3. Group type and number: SA11-2.
-- 4. Unit type and number: LN-3. SAM sites have search radars (SR), track
--    radars (TR), combined search and track radars (STR), launchers (LN), and
--    command posts (CP).
--
-- The group's name is the first three parts, FRE-AD-SA11-2.

-- Guard against multiple script loads
if _G.NamesLoaded then
    Logging:create("Names").info("script already loaded")
    return
end
_G.NamesLoaded = true

---Builds the names of spawned groups, units, and statics.
Names = {}

---Side prefixes: ISAF (blue) and the Federal Republic of Erusea (red)
---@enum NameSide
Names.Side = {
    ISAF = "ISAF",
    FRE = "FRE",
}

---Two-letter code of the system that spawned a group
---@enum NameSystem
Names.System = {
    Frontline = "FL",
    BehindLines = "BL",
    ApproachRoute = "AR",
    AirDefense = "AD",
    AirbaseDefense = "AB",
    Interceptors = "IN",
}

Names.state = {
    ---Groups named so far by "<side>-<system>-<group type>"
    ---@type table<string, integer>
    groupCounts = {},
}

local SEPARATOR = "-"
local INTERCEPTOR_GROUP_TYPE = "Flight"
local INTERCEPTOR_UNIT_TYPE = "Fighter"

---@param ... string|integer Name parts
---@return string name The parts joined by SEPARATOR
local function join(...)
    return table.concat({ ... }, SEPARATOR)
end

---Name the next group of a type. Numbers count from 1 for each side, system,
---and group type, so a group with no siblings is number 1.
---@param side NameSide
---@param system NameSystem
---@param groupType string What the group is, such as "Armor", "Convoy", or "SA11"
---@return string name
function Names:group(side, system, groupType)
    local key = join(side, system, groupType)
    local number = (self.state.groupCounts[key] or 0) + 1
    self.state.groupCounts[key] = number
    return join(key, number)
end

---Name a unit or static of a group.
---@param groupName string
---@param unitType string Role tag from `UnitTemplates:getRoleTag`, or "Static"
---@param number integer Counts from 1 for each unit type in the group
---@return string name
function Names:unit(groupName, unitType, number)
    return join(groupName, unitType, number)
end

---@param groupName string
---@return boolean isFrontline True for groups named with `Names.System.Frontline`
function Names:isFrontline(groupName)
    local sep = "%" .. SEPARATOR
    return string.find(groupName, "^%u+" .. sep .. self.System.Frontline .. sep) ~= nil
end

---@return string name Next interceptor flight
function Names:interceptorGroup()
    return self:group(self.Side.FRE, self.System.Interceptors, INTERCEPTOR_GROUP_TYPE)
end

---@param groupName string
---@param number integer Position in the flight
---@return string name
function Names:interceptorUnit(groupName, number)
    return self:unit(groupName, INTERCEPTOR_UNIT_TYPE, number)
end

---Get the interceptor flight of a unit. The pattern matches the exact group
---name, so units of flight 12 are not matched to flight 1.
---@param unitName string
---@return string? groupName nil if the unit is not an interceptor
function Names:interceptorGroupOf(unitName)
    local sep = "%" .. SEPARATOR
    local groupPattern = table.concat({ self.Side.FRE, self.System.Interceptors, INTERCEPTOR_GROUP_TYPE, "%d+" }, sep)
    return string.match(unitName, "^(" .. groupPattern .. ")" .. sep .. INTERCEPTOR_UNIT_TYPE .. sep .. "%d+$")
end

Logging:create("Names").info("script loaded")
