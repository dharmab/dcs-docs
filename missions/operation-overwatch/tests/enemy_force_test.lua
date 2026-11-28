local h = require("harness")

local ROLLS = 500

local function rollMany(category)
    local forces = {}
    for i = 1, ROLLS do
        h.load({ seed = i })
        forces[i] = EnemyForce:roll(category)
    end
    return forces
end

h.test("every force has 6-12 riflemen and 1-3 RPG gunners", function()
    for _, force in ipairs(rollMany("fixed")) do
        local riflemen = EnemyForce:countRole(force, EnemyForce.Role.RIFLEMAN)
        local rpgs = EnemyForce:countRole(force, EnemyForce.Role.RPG)
        h.ok(riflemen >= 6 and riflemen <= 12, "riflemen " .. riflemen)
        h.ok(rpgs >= 1 and rpgs <= 3, "RPGs " .. rpgs)
    end
end)

h.test("technicals and ZU-23s are key units, MANPADS is not", function()
    for _, force in ipairs(rollMany("fixed")) do
        for _, unit in ipairs(force.units) do
            local Role = EnemyForce.Role
            local shouldBeKey = unit.role == Role.TECHNICAL or unit.role == Role.ZU23
            h.eq(unit.key, shouldBeKey, unit.role)
        end
    end
end)

h.test("skills are High or Excellent", function()
    for _, force in ipairs(rollMany("rotary")) do
        for _, unit in ipairs(force.units) do
            local isUpperTier = unit.skill == "High" or unit.skill == "Excellent"
            h.ok(isUpperTier, unit.skill)
        end
    end
end)

h.test("rotary flights see fewer ZU-23s than fixed-wing flights", function()
    local function zuRate(category)
        local count = 0
        for _, force in ipairs(rollMany(category)) do
            if EnemyForce:countRole(force, EnemyForce.Role.ZU23) > 0 then
                count = count + 1
            end
        end
        return count / ROLLS
    end
    local fixed = zuRate("fixed")
    local rotary = zuRate("rotary")
    h.ok(fixed > rotary, string.format("fixed %.2f, rotary %.2f", fixed, rotary))
end)

local function rollScenario(category, scenario)
    local forces = {}
    for i = 1, 100 do
        h.load({ seed = i })
        forces[i] = EnemyForce:roll(category, scenario)
    end
    return forces
end

local function roles(force)
    local found = {}
    for _, unit in ipairs(force.units) do
        found[unit.role] = true
    end
    return found
end

h.test("mortar teams have one key mortar or rocket technical and no ZU-23", function()
    local Role = EnemyForce.Role
    for _, force in ipairs(rollScenario("fixed", "mortar")) do
        h.eq(EnemyForce:countRole(force, Role.INDIRECT_FIRE), 1, "indirect fire")
        h.eq(EnemyForce:countRole(force, Role.ZU23), 0, "ZU-23")
        for _, unit in ipairs(force.units) do
            h.eq(unit.key, unit.role == Role.INDIRECT_FIRE, unit.role)
        end
    end
end)

h.test("squirters are 2-4 technicals and 2-4 vehicles, all key", function()
    local Role = EnemyForce.Role
    for _, force in ipairs(rollScenario("fixed", "squirters")) do
        local technicals = EnemyForce:countRole(force, Role.TECHNICAL)
        local vehicles = EnemyForce:countRole(force, Role.LIGHT_VEHICLE)
        h.ok(technicals >= 2 and technicals <= 4, "technicals " .. technicals)
        h.ok(vehicles >= 2 and vehicles <= 4, "vehicles " .. vehicles)
        local found = roles(force)
        h.ok(not (found[Role.RIFLEMAN] or found[Role.RPG] or found[Role.ZU23]), "no dismounts or ZU-23")
        for _, unit in ipairs(force.units) do
            h.eq(unit.key, unit.role ~= Role.MANPADS, unit.role)
        end
    end
end)

h.test("IED emplacers are 2-3 riflemen and one vehicle", function()
    local Role = EnemyForce.Role
    for _, force in ipairs(rollScenario("rotary", "iedEmplacers")) do
        local riflemen = EnemyForce:countRole(force, Role.RIFLEMAN)
        h.ok(riflemen >= 2 and riflemen <= 3, "riflemen " .. riflemen)
        h.eq(EnemyForce:countRole(force, Role.LIGHT_VEHICLE), 1, "vehicle")
        h.eq(#force.units, riflemen + 1, "nothing else")
        h.ok(not force.hasManpads, "MANPADS")
    end
end)

h.test("show of force crowds are riflemen and vehicles, none key", function()
    local Role = EnemyForce.Role
    for _, force in ipairs(rollScenario("fixed", "showOfForce")) do
        for _, unit in ipairs(force.units) do
            local allowed = unit.role == Role.RIFLEMAN or unit.role == Role.LIGHT_VEHICLE or unit.role == Role.MANPADS
            h.ok(allowed, unit.role)
            h.eq(unit.key, false, unit.role)
        end
    end
end)

h.test("cache forces are half size with no key units", function()
    for _, force in ipairs(rollScenario("fixed", "cache")) do
        local riflemen = EnemyForce:countRole(force, EnemyForce.Role.RIFLEMAN)
        h.ok(riflemen >= 3 and riflemen <= 6, "riflemen " .. riflemen)
        for _, unit in ipairs(force.units) do
            h.eq(unit.key, false, unit.role)
        end
    end
end)
