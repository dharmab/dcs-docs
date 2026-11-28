-- =============================================================================
-- ENEMY FORCE
-- Rolls a tasking's insurgent force from weighted pools, adjusted per
-- scenario. Placement is done by each scenario's spawn.
-- =============================================================================

if _G.EnemyForceLoaded then
    env.info("[EnemyForce] Script already loaded, skipping")
    return
end
_G.EnemyForceLoaded = true

EnemyForce = {}

local log = Logging:create("EnemyForce")

-- Ground AI below "High" is ineffective (Operation Infinity, Formations.lua)
EnemyForce.skills = { "High", "Excellent" }

-- Element roles. Placement and grouping are by role.
EnemyForce.Role = {
    RIFLEMAN = "rifleman",
    RPG = "rpg",
    TECHNICAL = "technical",
    LIGHT_VEHICLE = "lightVehicle",
    ZU23 = "zu23",
    MANPADS = "manpads",
    INDIRECT_FIRE = "indirectFire",
}

-- chance[flightCategory]: probability the element is present (1 = always)
-- key: the JTAC names these in the brief; destroying all of them succeeds
EnemyForce.pool = {
    {
        role = EnemyForce.Role.RIFLEMAN,
        types = { "Infantry AK Ins" },
        chance = { fixed = 1, rotary = 1 },
        count = { min = 6, max = 12 },
        key = false,
    },
    {
        role = EnemyForce.Role.RPG,
        types = { "Soldier RPG" },
        chance = { fixed = 1, rotary = 1 },
        count = { min = 1, max = 3 },
        key = false,
    },
    {
        role = EnemyForce.Role.TECHNICAL,
        types = { "HL_DSHK", "HL_KORD", "tt_DSHK", "tt_KORD" },
        chance = { fixed = 0.7, rotary = 0.7 },
        count = { min = 1, max = 3 },
        key = true,
    },
    {
        role = EnemyForce.Role.LIGHT_VEHICLE,
        types = { "UAZ-469", "VAZ Car" },
        chance = { fixed = 0.5, rotary = 0.5 },
        count = { min = 1, max = 2 },
        key = false,
    },
    {
        role = EnemyForce.Role.ZU23,
        types = { "HL_ZU-23", "tt_ZU-23", "ZU-23 Insurgent" },
        chance = { fixed = 0.25, rotary = 0.15 },
        count = { min = 1, max = 1 },
        key = true,
    },
    {
        -- Not key: the JTAC never names it. It becomes key after it launches.
        role = EnemyForce.Role.MANPADS,
        types = { "Igla manpad INS" },
        chance = { fixed = 0.15, rotary = 0.1 },
        count = { min = 1, max = 1 },
        key = false,
    },
}

-- Per-scenario changes to the pool, keyed by scenario. Scenarios without an
-- entry use the pool as it is.
-- only: roles kept; every other role is dropped
-- exclude: roles dropped
-- always: role -> { min, max } count, present every time
-- countScale: multiplies every count, rounded up
-- key: role -> key flag, replacing the pool's
-- extra: elements added to the pool
local Role = EnemyForce.Role
EnemyForce.adjustments = {
    -- A crowd holding fire, plus the MANPADS roll. A MANPADS launch turns it
    -- into a firefight.
    showOfForce = {
        only = { Role.RIFLEMAN, Role.LIGHT_VEHICLE, Role.MANPADS },
        key = { [Role.RIFLEMAN] = false, [Role.LIGHT_VEHICLE] = false },
    },
    -- The enemy probes the friendlies while they withdraw. The cache is the
    -- key target, so no unit is key.
    cache = {
        countScale = 0.5,
        key = { [Role.TECHNICAL] = false, [Role.ZU23] = false },
    },
    -- The mortar or rocket technical is the only key unit
    mortar = {
        exclude = { Role.ZU23 },
        key = { [Role.TECHNICAL] = false },
        extra = {
            {
                role = Role.INDIRECT_FIRE,
                types = { "2B11 mortar", "HL_B8M1", "tt_B8M1" },
                chance = { fixed = 1, rotary = 1 },
                count = { min = 1, max = 1 },
                key = true,
            },
        },
    },
    -- Vehicles fleeing a fight. Every vehicle is key.
    squirters = {
        only = { Role.TECHNICAL, Role.LIGHT_VEHICLE, Role.MANPADS },
        always = { [Role.TECHNICAL] = { min = 2, max = 4 }, [Role.LIGHT_VEHICLE] = { min = 2, max = 4 } },
        key = { [Role.LIGHT_VEHICLE] = true },
    },
    -- The emplacers are not key until they show hostile intent
    iedEmplacers = {
        only = { Role.RIFLEMAN, Role.LIGHT_VEHICLE },
        always = { [Role.RIFLEMAN] = { min = 2, max = 3 }, [Role.LIGHT_VEHICLE] = { min = 1, max = 1 } },
    },
}

local function pick(list)
    return list[math.random(#list)]
end

local function roleSet(roles)
    local set = {}
    for _, role in ipairs(roles or {}) do
        set[role] = true
    end
    return set
end

-- The pool's elements after a scenario's adjustments, as
-- { role, types, chance, count, key } with chance a number for flightCategory
local function adjustedElements(pool, adjustment, flightCategory)
    adjustment = adjustment or {}
    local only = adjustment.only and roleSet(adjustment.only)
    local exclude = roleSet(adjustment.exclude)
    local always = adjustment.always or {}
    local keyOverrides = adjustment.key or {}
    local scale = adjustment.countScale or 1

    local source = {}
    for _, element in ipairs(pool) do
        source[#source + 1] = element
    end
    for _, element in ipairs(adjustment.extra or {}) do
        source[#source + 1] = element
    end

    local elements = {}
    for _, element in ipairs(source) do
        local isKept = (not only or only[element.role]) and not exclude[element.role]
        if isKept then
            local count = always[element.role] or element.count
            local key = element.key
            if keyOverrides[element.role] ~= nil then
                key = keyOverrides[element.role]
            end
            elements[#elements + 1] = {
                role = element.role,
                types = element.types,
                chance = always[element.role] and 1 or element.chance[flightCategory],
                count = {
                    min = math.max(1, math.ceil(count.min * scale)),
                    max = math.max(1, math.ceil(count.max * scale)),
                },
                key = key,
            }
        end
    end
    return elements
end

-- Roll an enemy force.
-- flightCategory: "fixed" or "rotary"
-- scenario: a key of EnemyForce.adjustments, or nil for the unchanged pool
-- Returns { units = { { role, type, skill, key }, ... }, hasManpads = bool }
function EnemyForce:roll(flightCategory, scenario)
    local units = {}
    local hasManpads = false
    local adjustment = scenario and self.adjustments[scenario]
    for _, element in ipairs(adjustedElements(self.pool, adjustment, flightCategory)) do
        local elementIsPresent = math.random() < element.chance
        if elementIsPresent then
            local count = math.random(element.count.min, element.count.max)
            for _ = 1, count do
                units[#units + 1] = {
                    role = element.role,
                    type = pick(element.types),
                    skill = pick(self.skills),
                    key = element.key,
                }
            end
            if element.role == self.Role.MANPADS then
                hasManpads = true
            end
        end
    end
    log(
        string.format(
            "Rolled %d units for a %s %s tasking, MANPADS %s",
            #units,
            flightCategory,
            scenario or "firefight",
            tostring(hasManpads)
        )
    )
    return { units = units, hasManpads = hasManpads }
end

-- Count units of a role in a rolled force
function EnemyForce:countRole(force, role)
    local count = 0
    for _, unit in ipairs(force.units) do
        if unit.role == role then
            count = count + 1
        end
    end
    return count
end

env.info("[EnemyForce] Loaded successfully")
