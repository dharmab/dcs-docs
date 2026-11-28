-- =============================================================================
-- GROUND
-- Shared spawning for every scenario: ground groups, the friendly element,
-- the enemy force, statics, the MQ-9 JTAC, routes, and FireAtPoint.
--
-- Every ground group is invisible: WEAPON_HOLD does not stop ground AI from
-- engaging while FireAtPoint runs (Operation Infinity,
-- BattlefieldGeneration.lua), so without invisibility the two sides would
-- kill each other. Players see and attack the enemy normally.
-- =============================================================================

if _G.GroundLoaded then
    env.info("[Ground] Script already loaded, skipping")
    return
end
_G.GroundLoaded = true

Ground = {}

local log = Logging:create("Ground")

-- Unit spread around each side's center. Insurgents fire from dispersed
-- positions along a compound wall, treeline, or ridge.
Ground.FRIENDLY_SPREAD_METERS = 40
Ground.ENEMY_SPREAD_METERS = 150
-- MANPADS distance from the main enemy, so the threat comes from an
-- unexpected direction
local MANPADS_DISTANCE_MIN_METERS = 1000
local MANPADS_DISTANCE_MAX_METERS = 2000
-- Lets the MANPADS step aside when its point is inside a building
local MANPADS_SPREAD_METERS = 20
-- FireAtPoint aim points fall short of the other side by this much
local FIRE_SHORT_METERS = 60
local FIRE_RADIUS_METERS = 50
local FIRE_EXPENDITURE_QUANTITY = 200
local FIRE_WANDER_METERS = 40
local UNIT_PLACEMENT_ATTEMPTS = 20

-- Units in a compound stand within this distance of a building or wall
local COVER_DISTANCE_METERS = 20
-- Distance from any scenery object. Vehicles need more room than dismounts.
-- TODO(dcs): check that units at these clearances stand outside buildings and
-- walls; the search may test object centers rather than their outlines.
local INFANTRY_CLEARANCE_METERS = 4
local VEHICLE_CLEARANCE_METERS = 10

-- MQ-9 orbit (docs/recipes/jtac-setup.md: within 5 km of the targets)
local JTAC_HEIGHT_AGL_METERS = 3000
local JTAC_SPEED_MPS = 60
local JTAC_TYPE = "MQ-9 Reaper"
local WEAPON_TYPE_AUTO = 1073741822

local GROUND_ROE_OPTION = 0 -- AI.Option.Ground.id.ROE
Ground.ROE_OPEN_FIRE = 2 -- AI.Option.Ground.val.ROE.OPEN_FIRE
Ground.ROE_WEAPON_HOLD = 4 -- AI.Option.Ground.val.ROE.WEAPON_HOLD
local AIR_ROE_OPTION = 0 -- AI.Option.Air.id.ROE

-- Friendly patrol, 2010 coalition vehicles
Ground.friendlyVehicleTypes = { "CHAP_MATV", "MaxxPro_MRAP", "M1126 Stryker ICV" }
Ground.friendlyVehicleCount = { min = 2, max = 3 }
Ground.friendlyDismounts = {
    { type = "Soldier M4", count = 4 },
    { type = "Soldier M249", count = 2 },
}
-- Resupplies units within 100 m so they keep firing (ground-firefight.md)
Ground.ammoCarrierType = "M30_CC"

local infantryRoles = {
    [EnemyForce.Role.RIFLEMAN] = true,
    [EnemyForce.Role.RPG] = true,
    [EnemyForce.Role.MANPADS] = true,
}

-- -----------------------------------------------------------------------------
-- Tasks
-- -----------------------------------------------------------------------------

function Ground.wrappedAction(tasks, id, params)
    tasks[#tasks + 1] = {
        enabled = true,
        auto = false,
        id = "WrappedAction",
        number = #tasks + 1,
        params = { action = { id = id, params = params } },
    }
end

-- expendQty defaults to a long fight's worth of rounds
function Ground.fireAtPointTask(target, expendQty, radius)
    return {
        id = "FireAtPoint",
        params = {
            x = target.x,
            y = target.y,
            radius = radius or FIRE_RADIUS_METERS,
            expendQty = expendQty or FIRE_EXPENDITURE_QUANTITY,
            expendQtyEnabled = true,
        },
    }
end

-- A point between `from` and `to`, FIRE_SHORT_METERS short of `to`
function Ground.aimPointShortOf(from, to)
    local distance = Spatial:getDistance2D(from, to)
    local fraction = math.max(0, (distance - FIRE_SHORT_METERS) / distance)
    return {
        x = from.x + (to.x - from.x) * fraction,
        y = from.y + (to.y - from.y) * fraction,
    }
end

local function waypoint(point, action, speed, tasks)
    return {
        x = point.x,
        y = point.y,
        type = "Turning Point",
        action = action,
        speed = speed,
        ETA = 0,
        ETA_locked = false,
        speed_locked = true,
        formation_template = "",
        task = { id = "ComboTask", params = { tasks = tasks or {} } },
    }
end

-- A Mission task that drives through points (map points { x, y }).
-- action: "On Road" or "Off Road"; speed in m/s
function Ground.routeTask(points, action, speed)
    local route = {}
    for _, point in ipairs(points) do
        route[#route + 1] = waypoint(point, action, speed)
    end
    return { id = "Mission", params = { route = { points = route } } }
end

-- Send a living group along a route. Returns true when the group exists.
function Ground.drive(groupName, points, action, speed)
    local group = Group.getByName(groupName)
    if not (group and group:isExist()) then
        return false
    end
    group:getController():setTask(Ground.routeTask(points, action, speed))
    log(string.format("%s driving %s to %d points at %.0f m/s", groupName, action, #points, speed))
    return true
end

function Ground.fireAt(groupName, target, expendQty, radius)
    local group = Group.getByName(groupName)
    if not (group and group:isExist()) then
        return false
    end
    group:getController():setTask(Ground.fireAtPointTask(target, expendQty, radius))
    return true
end

function Ground.setRoe(groupName, value)
    local group = Group.getByName(groupName)
    if group and group:isExist() then
        group:getController():setOption(GROUND_ROE_OPTION, value)
    end
end

-- -----------------------------------------------------------------------------
-- Groups
-- -----------------------------------------------------------------------------

local function isInfantry(spec)
    return spec.infantry or infantryRoles[spec.role] == true
end

-- A point for one unit: next to a building in cover when cover is given,
-- otherwise within spread of center. Clear of scenery when possible, then on
-- valid ground, then the center.
local function placeUnit(center, spread, clearance, cover)
    for _ = 1, UNIT_PLACEMENT_ATTEMPTS do
        local point
        if cover and #cover > 0 then
            point = Spatial:randomPointInRadius(cover[math.random(#cover)], COVER_DISTANCE_METERS)
        else
            point = Spatial:randomPointInRadius(center, spread)
        end
        if Sites:isClear(point, clearance) then
            return point
        end
    end
    for _ = 1, UNIT_PLACEMENT_ATTEMPTS do
        local point = Spatial:randomPointInRadius(center, spread)
        if Sites:isValidPoint(point) then
            return point
        end
    end
    return center
end

-- Build a ground group. specs: array of { type, skill, role, infantry }
-- options: invisible, immortal, holdFire, fireAt (map point), cover (map
-- points of buildings to stand next to)
function Ground.buildGroup(name, center, spread, facing, specs, options)
    local groupId = Units:getNextGroupId()
    local units = {}
    for i, spec in ipairs(specs) do
        local clearance = isInfantry(spec) and INFANTRY_CLEARANCE_METERS or VEHICLE_CLEARANCE_METERS
        local point = placeUnit(center, spread, clearance, options.cover)
        units[#units + 1] = {
            unitId = Units:getNextUnitId(),
            name = name .. "-" .. i,
            type = spec.type,
            skill = spec.skill or "High",
            x = point.x,
            y = point.y,
            heading = facing,
            playerCanDrive = false,
        }
    end

    local tasks = {}
    if options.immortal then
        Ground.wrappedAction(tasks, "SetImmortal", { value = true })
    end
    if options.invisible then
        Ground.wrappedAction(tasks, "SetInvisible", { value = true })
    end
    if options.holdFire then
        Ground.wrappedAction(tasks, "Option", { name = GROUND_ROE_OPTION, value = Ground.ROE_WEAPON_HOLD })
    end
    if options.fireAt then
        local fire = Ground.fireAtPointTask(options.fireAt)
        fire.enabled = true
        fire.auto = false
        fire.number = #tasks + 1
        tasks[#tasks + 1] = fire
    end

    local start = waypoint(center, "Off Road", 0, tasks)
    start.ETA_locked = true
    return {
        groupId = groupId,
        name = name,
        task = "Ground Nothing",
        visible = false,
        hidden = false,
        x = center.x,
        y = center.y,
        units = units,
        route = { points = { start } },
    }
end

function Ground.spawn(countryId, category, data)
    local ok, group = pcall(coalition.addGroup, countryId, category, data)
    if not ok or not group then
        log("Failed to spawn " .. data.name .. ": " .. tostring(group))
        return nil
    end
    log("Spawned " .. data.name .. " with " .. #data.units .. " units")
    return group
end

function Ground.unitNames(data)
    local names = {}
    for _, unit in ipairs(data.units) do
        names[#names + 1] = unit.name
    end
    return names
end

function Ground.friendlySpecs()
    local specs = {}
    local vehicleCount = math.random(Ground.friendlyVehicleCount.min, Ground.friendlyVehicleCount.max)
    for _ = 1, vehicleCount do
        local vehicleType = Ground.friendlyVehicleTypes[math.random(#Ground.friendlyVehicleTypes)]
        specs[#specs + 1] = { type = vehicleType }
    end
    for _, dismount in ipairs(Ground.friendlyDismounts) do
        for _ = 1, dismount.count do
            specs[#specs + 1] = { type = dismount.type, infantry = true }
        end
    end
    specs[#specs + 1] = { type = Ground.ammoCarrierType }
    return specs
end

function Ground.specsForRoles(force, roles)
    local wanted = {}
    for _, role in ipairs(roles) do
        wanted[role] = true
    end
    local specs = {}
    for _, unit in ipairs(force.units) do
        if wanted[unit.role] then
            specs[#specs + 1] = unit
        end
    end
    return specs
end

-- -----------------------------------------------------------------------------
-- Spawned scene
-- -----------------------------------------------------------------------------

-- The table a scenario's spawn returns. Tasking reads these fields.
-- gridPoint: the point the Join Tasking entry gives
function Ground.newResult(fields)
    local result = {
        groupNames = {},
        staticNames = {},
        friendlyUnitNames = {},
        enemyUnitNames = {},
        keyUnitNames = {},
        manpadsUnitName = nil,
        fireGroups = {},
        -- Role group name -> data, for scenarios that move or retask groups
        groups = {},
    }
    for key, value in pairs(fields or {}) do
        result[key] = value
    end
    return result
end

-- Record a spawned group. specs: the EnemyForce units behind data.units, in
-- the same order. Returns the group.
function Ground.track(result, group, data, isEnemy, specs)
    if not group then
        return nil
    end
    result.groupNames[#result.groupNames + 1] = data.name
    for i, name in ipairs(Ground.unitNames(data)) do
        if isEnemy then
            result.enemyUnitNames[#result.enemyUnitNames + 1] = name
            local spec = specs and specs[i]
            if spec and spec.key then
                result.keyUnitNames[#result.keyUnitNames + 1] = name
            end
        else
            result.friendlyUnitNames[#result.friendlyUnitNames + 1] = name
        end
    end
    return group
end

-- Spawn and track a ground group. Returns the group and its data.
function Ground.spawnTracked(result, countryId, data, isEnemy, specs)
    local group = Ground.spawn(countryId, Group.Category.GROUND, data)
    return Ground.track(result, group, data, isEnemy, specs), data
end

-- The friendly patrol: immortal and invisible.
-- options: fireAt, cover, specs (default Ground.friendlySpecs())
function Ground.spawnFriendlies(result, name, center, facing, options)
    options = options or {}
    local specs = options.specs or Ground.friendlySpecs()
    local data = Ground.buildGroup(name, center, Ground.FRIENDLY_SPREAD_METERS, facing, specs, {
        immortal = true,
        invisible = true,
        fireAt = options.fireAt,
        cover = options.cover,
    })
    local group = Ground.spawnTracked(result, OperationOverwatch.config.blueCountryId, data, false)
    if group and options.fireAt then
        result.fireGroups[#result.fireGroups + 1] = { name = data.name, aim = options.fireAt }
    end
    return group, data
end

-- The enemy force at center in three groups (fire, vehicles, AAA) plus the
-- MANPADS 1-2 km away.
-- options: fireAt (map point; the fire group shoots at it), holdFire (the
-- fire group holds fire), cover, facing
-- Returns the group ID of the first enemy group spawned, for the JTAC's FAC
-- task, or nil.
function Ground.spawnEnemy(result, prefix, force, center, options)
    local config = OperationOverwatch.config
    local Role = EnemyForce.Role
    local enemyGroups = {
        {
            suffix = "-Fire",
            roles = { Role.RIFLEMAN, Role.RPG, Role.TECHNICAL },
            options = {
                invisible = true,
                fireAt = options.fireAt,
                holdFire = options.holdFire,
                cover = options.cover,
            },
        },
        {
            suffix = "-Vehicles",
            roles = { Role.LIGHT_VEHICLE },
            options = { invisible = true, holdFire = true, cover = options.cover },
        },
        { suffix = "-AAA", roles = { Role.ZU23 }, options = { invisible = true } },
    }
    local firstGroupId
    for _, spec in ipairs(enemyGroups) do
        local specs = Ground.specsForRoles(force, spec.roles)
        if #specs > 0 then
            local name = prefix .. spec.suffix
            local facing = options.facing or 0
            local data = Ground.buildGroup(name, center, Ground.ENEMY_SPREAD_METERS, facing, specs, spec.options)
            local group = Ground.spawnTracked(result, config.redCountryId, data, true, specs)
            if group then
                result.groups[spec.suffix] = data.name
                firstGroupId = firstGroupId or data.groupId
                if spec.options.fireAt then
                    result.fireGroups[#result.fireGroups + 1] = { name = data.name, aim = spec.options.fireAt }
                end
            end
        end
    end
    Ground.spawnManpads(result, prefix, force, center)
    return firstGroupId
end

function Ground.spawnManpads(result, prefix, force, center)
    local specs = Ground.specsForRoles(force, { EnemyForce.Role.MANPADS })
    if #specs == 0 then
        return
    end
    local manpadsCenter = Sites:pickPointNear(center, MANPADS_DISTANCE_MIN_METERS, MANPADS_DISTANCE_MAX_METERS)
    if not manpadsCenter then
        log(prefix .. ": no valid MANPADS position, skipping it")
        return
    end
    local data =
        Ground.buildGroup(prefix .. "-MANPADS", manpadsCenter, MANPADS_SPREAD_METERS, 0, specs, { invisible = true })
    local group = Ground.spawnTracked(result, OperationOverwatch.config.redCountryId, data, true, specs)
    if group then
        result.manpadsUnitName = data.units[1].name
    end
end

-- A static object. Returns its name, or nil when the spawn failed.
-- data: { type, category, shape_name }
function Ground.spawnStatic(result, countryId, name, point, heading, data)
    local static = {
        name = name,
        type = data.type,
        category = data.category,
        shape_name = data.shape_name,
        x = point.x,
        y = point.y,
        heading = heading,
    }
    local ok, object = pcall(coalition.addStaticObject, countryId, static)
    if not ok or not object then
        log("Failed to spawn static " .. name .. ": " .. tostring(object))
        return nil
    end
    result.staticNames[#result.staticNames + 1] = name
    log("Spawned static " .. name .. " (" .. data.type .. ")")
    return name
end

-- -----------------------------------------------------------------------------
-- JTAC
-- -----------------------------------------------------------------------------

local function buildJtacGroup(name, slot, orbitCenter, targetGroupId)
    local config = OperationOverwatch.config
    local height = land.getHeight({ x = orbitCenter.x, y = orbitCenter.y })
    local altitude = height + JTAC_HEIGHT_AGL_METERS
    local frequencyHz = slot.frequency * 1000000

    local tasks = {}
    Ground.wrappedAction(tasks, "SetCallsign", { callname = slot.callname, number = 1 })
    Ground.wrappedAction(tasks, "SetFrequency", { frequency = frequencyHz, modulation = slot.modulation, power = 10 })
    Ground.wrappedAction(tasks, "SetImmortal", { value = true })
    Ground.wrappedAction(tasks, "SetInvisible", { value = true })
    Ground.wrappedAction(tasks, "Option", { name = AIR_ROE_OPTION, value = Ground.ROE_WEAPON_HOLD })
    tasks[#tasks + 1] = {
        enabled = true,
        auto = false,
        id = "Orbit",
        number = #tasks + 1,
        params = {
            pattern = "Circle",
            point = { x = orbitCenter.x, y = orbitCenter.y },
            speed = JTAC_SPEED_MPS,
            altitude = altitude,
        },
    }
    -- The enemy groups are invisible to AI sensors, so this FAC task may not
    -- find them. The script lasers and smokes key units itself (Tasking.lua).
    if targetGroupId then
        tasks[#tasks + 1] = {
            enabled = true,
            auto = false,
            id = "FAC_EngageGroup",
            number = #tasks + 1,
            params = {
                groupId = targetGroupId,
                weaponType = WEAPON_TYPE_AUTO,
                designation = "Laser",
                datalink = true,
                priority = 0,
            },
        }
    end

    local unitId = Units:getNextUnitId()
    return {
        groupId = Units:getNextGroupId(),
        name = name,
        task = "AFAC",
        communication = true,
        frequency = slot.frequency,
        modulation = slot.modulation,
        uncontrolled = false,
        hidden = false,
        x = orbitCenter.x,
        y = orbitCenter.y,
        units = {
            {
                unitId = unitId,
                name = name .. "-1",
                type = JTAC_TYPE,
                skill = "Excellent",
                x = orbitCenter.x,
                y = orbitCenter.y,
                alt = altitude,
                alt_type = "BARO",
                speed = JTAC_SPEED_MPS,
                heading = 0,
                psi = 0,
                payload = { flare = 0, chaff = 0, fuel = config.jtacFuelKg, gun = 0, pylons = {} },
                -- Numeric as in docs/recipes/jtac-setup.md; SetCallsign names it
                callsign = unitId,
            },
        },
        route = {
            points = {
                {
                    x = orbitCenter.x,
                    y = orbitCenter.y,
                    alt = altitude,
                    alt_type = "BARO",
                    type = "Turning Point",
                    action = "Turning Point",
                    speed = JTAC_SPEED_MPS,
                    speed_locked = true,
                    ETA = 0,
                    ETA_locked = true,
                    task = { id = "ComboTask", params = { tasks = tasks } },
                },
            },
        },
    }
end

-- The MQ-9 JTAC orbiting orbitCenter. targetGroupId may be nil.
function Ground.spawnJtac(result, name, slot, orbitCenter, targetGroupId)
    local data = buildJtacGroup(name, slot, orbitCenter, targetGroupId)
    if Ground.spawn(OperationOverwatch.config.blueCountryId, Group.Category.AIRPLANE, data) then
        result.groupNames[#result.groupNames + 1] = data.name
        result.jtacGroupName = data.name
        result.jtacUnitName = data.units[1].name
    end
end

-- Move each fire group's aim point around its original target so the fire
-- looks less mechanical (Operation Infinity, updateFireTargets)
function Ground.updateFireTargets(spawned)
    for _, fireGroup in ipairs(spawned.fireGroups) do
        local group = Group.getByName(fireGroup.name)
        if group and group:isExist() then
            local aim = Spatial:randomPointInRadius(fireGroup.aim, FIRE_WANDER_METERS)
            group:getController():setTask(Ground.fireAtPointTask(aim))
        end
    end
end

-- Facing in radians from `from` toward `to`, as DCS unit headings use
function Ground.facing(from, to)
    return math.atan2(to.y - from.y, to.x - from.x)
end

env.info("[Ground] Loaded successfully")
