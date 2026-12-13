-- Group, unit, and static names
--
-- Every name the mission scripts give a spawned object is built here, so the
-- naming scheme lives in one place. Names are parts joined by "-". Group names
-- start with the side (ISAF or FRE) and then the system that spawned them, so
-- every label in Tacview reads the same way. AGENTS.md lists the names.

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

local SEPARATOR = "-"
local FRE = Names.Side.FRE
local FRONT = "Front"
local REAR = "Rear"
local ROUTE = "Route"
local IADS_PREFIX = "IADS"
local BASE = "Base"
local INTERCEPT = "Intercept"
local SHORAD = "SHORAD"
-- Every group name ends in a number; a group with no siblings is number 1
local ONLY = 1

---@param ... string|integer Name parts
---@return string name The parts joined by SEPARATOR
local function join(...)
    return table.concat({ ... }, SEPARATOR)
end

---@param side NameSide
---@param position integer Frontline position
---@param platoon integer 1 for the ISAF platoon; the Erusea platoons facing it count from 1
---@return string name Armor platoon at the frontline position
function Names:frontArmor(side, position, platoon)
    return join(side, FRONT, position, "Armor", platoon)
end

---@param position integer Frontline position
---@return string name Invisible SHORAD behind the position
function Names:frontSHORAD(position)
    return join(FRE, FRONT, position, SHORAD, ONLY)
end

---@param groupName string
---@return boolean isFrontline True for groups named by the frontline functions
function Names:isFrontline(groupName)
    local sep = "%" .. SEPARATOR
    return string.find(groupName, "^%u+" .. sep .. FRONT .. sep) ~= nil
end

---@param kind string Target kind, such as "Artillery" or a patrol type
---@param index integer
---@return string name Behind-lines target
function Names:rear(kind, index)
    return join(FRE, REAR, kind, index)
end

---@param waypoint integer Approach route waypoint
---@param kind string Target kind, such as "Convoy" or a patrol type
---@param index integer
---@return string name Approach route target near the waypoint
function Names:route(waypoint, kind, index)
    return join(FRE, ROUTE, "W" .. waypoint, kind, index)
end

---@param siteType string `IADS.siteTypes` key, or "EWR"
---@param index integer
---@return string name SAM site or EWR
function Names:iads(siteType, index)
    return join(FRE, IADS_PREFIX, siteType, index)
end

---@param airbaseName string DCS airbase name; characters other than letters and digits are dropped
---@return string name SHORAD group defending the airbase
function Names:airbaseSHORAD(airbaseName)
    local compact = string.gsub(airbaseName, "[^%w]", "")
    return join(FRE, BASE, compact, SHORAD, ONLY)
end

---@param targetName string Name of the group the SHORAD escorts
---@return string name SHORAD escort of the target
function Names:escort(targetName)
    return join(targetName, SHORAD, ONLY)
end

---@param compoundName string
---@param index integer
---@return string name Decoration static of the compound
function Names:static(compoundName, index)
    return join(compoundName, "Static", index)
end

---@param groupName string
---@param index integer Unit number, within its role when tag is given
---@param tag? string Role tag from `UnitTemplates:getRoleTag`
---@return string name Unit of the group
function Names:unit(groupName, index, tag)
    return join(groupName, (tag or "") .. index)
end

---@param index integer Interceptor flights spawned so far, including this one
---@return string name Interceptor flight
function Names:interceptor(index)
    return join(FRE, INTERCEPT, index)
end

---Get the interceptor flight of a unit. The pattern matches the exact group
---name, so units of "FRE-Intercept-12" are not matched to "FRE-Intercept-1".
---@param unitName string
---@return string? groupName nil if the unit is not an interceptor
function Names:interceptorGroupOf(unitName)
    local sep = "%" .. SEPARATOR
    local pattern = "^(" .. FRE .. sep .. INTERCEPT .. sep .. "%d+)" .. sep .. "%d+$"
    return string.match(unitName, pattern)
end

Logging:create("Names").info("script loaded")
