-- =============================================================================
-- FIREFIGHT
-- Spawns the troops-in-contact scenario: a friendly patrol, the enemy force,
-- and an MQ-9 JTAC. Shared spawning lives in Ground.lua.
--
-- Each side fights from a compound when one is nearby, or from the fields.
-- Units in a compound stand next to its buildings and walls, and every unit
-- keeps clear of scenery objects so none spawns inside one.
--
-- The two sides fire at points near each other (docs/recipes/ground-firefight.md)
-- so the fight lasts until players break it.
-- =============================================================================

if _G.FirefightLoaded then
    env.info("[Firefight] Script already loaded, skipping")
    return
end
_G.FirefightLoaded = true

Firefight = {}

local log = Logging:create("Firefight")

-- Enemy distance from the friendly patrol. Afghanistan firefights were long
-- range: about half of engagements were beyond 300 m, and insurgents often
-- fired from 500 m or more, where troops could not see the shooters
-- (Ehrhart, "Taking Back the Infantry Half-Kilometer", 2009).
Firefight.CONTACT_DISTANCE_MIN_METERS = 400
Firefight.CONTACT_DISTANCE_MAX_METERS = 900

-- Chance the friendly patrol holds a compound instead of crossing the fields,
-- when the site has a compound within FRIENDLY_COMPOUND_DISTANCE_METERS
Firefight.friendlyCompoundChance = 0.5
local FRIENDLY_COMPOUND_DISTANCE_METERS = 250
-- Radius around each side's center searched for the buildings it uses as cover
local FRIENDLY_COMPOUND_RADIUS_METERS = 60
local ENEMY_COMPOUND_RADIUS_METERS = Ground.ENEMY_SPREAD_METERS

-- The friendly position near a site: a compound within 250 m when the roll
-- says so and one exists, otherwise the site itself in the fields.
-- chance: compound chance, default Firefight.friendlyCompoundChance
-- Returns center, cover (scenery points, or nil in the fields)
function Firefight:friendlyPosition(site, chance)
    if math.random() < (chance or Firefight.friendlyCompoundChance) then
        local compound =
            Sites:pickCompoundNear(site, 0, FRIENDLY_COMPOUND_DISTANCE_METERS, FRIENDLY_COMPOUND_RADIUS_METERS)
        if compound then
            return compound.center, compound.buildings
        end
    end
    return site, nil
end

-- The enemy position between minDistance and maxDistance from origin: the
-- densest compound in range, or open ground. Returns center, cover, or nil.
function Firefight:enemyPosition(origin, minDistance, maxDistance)
    local compound = Sites:pickCompoundNear(origin, minDistance, maxDistance, ENEMY_COMPOUND_RADIUS_METERS)
    if compound then
        return compound.center, compound.buildings
    end
    return Sites:pickPointNear(origin, minDistance, maxDistance), nil
end

-- Spawn the scenario for a tasking.
-- tasking: { id, slot, center, force }
-- Returns a table of spawned group and unit names, or nil on failure.
function Firefight:spawn(tasking)
    local prefix = "OW-T" .. tasking.id
    local friendlyCenter, friendlyCover = self:friendlyPosition(tasking.center)
    local enemyCenter, enemyCover =
        self:enemyPosition(friendlyCenter, self.CONTACT_DISTANCE_MIN_METERS, self.CONTACT_DISTANCE_MAX_METERS)
    if not enemyCenter then
        log(prefix .. ": no valid enemy position")
        return nil
    end
    log(
        string.format(
            "%s: friendlies %s, enemy %s",
            prefix,
            friendlyCover and ("in a compound of " .. #friendlyCover .. " objects") or "in the fields",
            enemyCover and ("in a compound of " .. #enemyCover .. " objects") or "in the fields"
        )
    )

    local result = Ground.newResult({
        friendlyCenter = friendlyCenter,
        enemyCenter = enemyCenter,
        gridPoint = friendlyCenter,
        friendlyInCompound = friendlyCover ~= nil,
        enemyInCompound = enemyCover ~= nil,
    })
    local towardEnemy = Ground.facing(friendlyCenter, enemyCenter)
    Ground.spawnFriendlies(result, prefix .. "-Friendly", friendlyCenter, towardEnemy, {
        fireAt = Ground.aimPointShortOf(friendlyCenter, enemyCenter),
        cover = friendlyCover,
    })
    local fireGroupId = Ground.spawnEnemy(result, prefix .. "-Enemy", tasking.force, enemyCenter, {
        fireAt = Ground.aimPointShortOf(enemyCenter, friendlyCenter),
        cover = enemyCover,
        facing = towardEnemy + math.pi,
    })
    if fireGroupId then
        Ground.spawnJtac(result, prefix .. "-JTAC", tasking.slot, enemyCenter, fireGroupId)
    end

    log(
        string.format(
            "%s: %d friendly, %d enemy (%d key) units",
            prefix,
            #result.friendlyUnitNames,
            #result.enemyUnitNames,
            #result.keyUnitNames
        )
    )
    return result
end

function Firefight:updateFireTargets(spawned)
    Ground.updateFireTargets(spawned)
end

env.info("[Firefight] Loaded successfully")
