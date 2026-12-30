-- Frontline firefight: ISAF platoons are scenery and the Erusea platoons are
-- left for players to destroy
local h = require("harness")

local SEEDS = { 1, 2, 3 }

local function frontlineGroups(prefix)
    local result = {}
    for _, vGroup in ipairs(Virtualization.state.virtualGroups) do
        if vGroup.name:find("^" .. prefix) then
            result[#result + 1] = vGroup
        end
    end
    return result
end

local function killGroup(env, vGroup)
    local live = env.groupsByName[vGroup.spawnedGroupName]
    for _, u in ipairs(live.units) do
        local unit = env.unitObject(u.name)
        env.fireEvent({ id = world.event.S_EVENT_DEAD, initiator = unit })
        env.killUnit(u.name)
    end
end

h.test("ISAF platoons are scenery and Erusea frontline groups cannot be targeted by AI", function()
    for _, seed in ipairs(SEEDS) do
        local env = h.load({ seed = seed })
        h.generate(env, "Normal", "180", "northeast")
        local isaf = frontlineGroups("ISAF%-FL%-Armor%-%d+$")
        h.ok(#isaf > 0, "no ISAF platoons (seed " .. seed .. ")")
        for _, vGroup in ipairs(isaf) do
            h.ok(vGroup.options.invisible and vGroup.options.immortal, vGroup.name .. " is not immortal and invisible")
            h.eq(
                vGroup.options.fireAtPoint ~= nil,
                #vGroup.fireTargets > 0,
                vGroup.name .. " fires only when it has Erusea platoons"
            )
        end
        local erusea = frontlineGroups("FRE%-FL%-Armor%-%d+$")
        for _, vGroup in ipairs(frontlineGroups("FRE%-FL%-SHORAD%-%d+$")) do
            erusea[#erusea + 1] = vGroup
        end
        h.ok(#erusea > 0, "no Erusea frontline groups (seed " .. seed .. ")")
        for _, vGroup in ipairs(erusea) do
            h.ok(vGroup.options.invisible, vGroup.name .. " is visible to the ISAF platoons")
            h.ok(not vGroup.options.immortal, vGroup.name .. " is immortal")
        end
    end
end)

h.test("frontline is generated over several calls, with at most one position in each", function()
    -- Shorter than BatchScheduler.config.callInterval, so each step runs at
    -- most one batch call
    local STEP_SECONDS = 0.025
    local GENERATION_SECONDS = 600

    for _, seed in ipairs(SEEDS) do
        local env = h.load({ seed = seed })
        OperationInfinity:selectDifficulty("Normal")
        OperationInfinity:selectEra("Eighties")
        OperationInfinity:selectRegion("northeast")

        local stepLimit = GENERATION_SECONDS / STEP_SECONDS
        local steps, platoons, shorad = 0, 0, 0
        while not env.logHasEvent("battlefield generated") and steps < stepLimit do
            env.advance(STEP_SECONDS)
            steps = steps + 1
            local platoonsNow = #frontlineGroups("ISAF%-FL%-Armor%-%d+$")
            local shoradNow = #frontlineGroups("FRE%-FL%-SHORAD%-%d+$")
            local added = platoonsNow - platoons + shoradNow - shorad
            h.ok(added <= 1, added .. " frontline positions generated in one call (seed " .. seed .. ")")
            platoons, shorad = platoonsNow, shoradNow
        end
        h.ok(env.logHasEvent("battlefield generated"), "generation did not finish (seed " .. seed .. ")")
        h.ok(platoons > 1, "fewer than two ISAF platoons (seed " .. seed .. ")")
        h.ok(shorad > 0, "no frontline SHORAD (seed " .. seed .. ")")
    end
end)

h.test("ISAF platoon ceases fire once its Erusea platoons are destroyed", function()
    local env = h.load()
    h.generate(env, "Normal", "180", "northeast")
    local isafGroup
    for _, vGroup in ipairs(frontlineGroups("ISAF%-FL%-Armor%-%d+$")) do
        local hasFireTargets = #vGroup.fireTargets > 0
        if hasFireTargets then
            isafGroup = vGroup
            break
        end
    end
    h.ok(isafGroup ~= nil, "no ISAF platoon with Erusea platoons")

    env.addPlayer("Spawner", isafGroup.center.x, isafGroup.center.y)
    env.advance(120)
    h.ok(isafGroup.isSpawned, isafGroup.name .. " did not spawn")
    local controllerRecord = env.groupsByName[isafGroup.spawnedGroupName]

    for i, target in ipairs(isafGroup.fireTargets) do
        h.ok(target.isSpawned, target.name .. " did not spawn")
        killGroup(env, target)
        env.advance(OperationInfinity.config.frontline.fireTargetWanderInterval * 2)
        if i < #isafGroup.fireTargets then
            h.ok(isafGroup.options.fireAtPoint ~= nil, "ceased fire with Erusea platoons left")
        end
    end

    h.eq(isafGroup.options.fireAtPoint, nil, "fireAtPoint not cleared")
    h.eq(#controllerRecord.tasks, 0, "FireAtPoint task not reset")
    h.ok(env.logHasEvent("cease fire", '"group":"' .. isafGroup.name .. '"'), "cease fire not logged")
end)

local function markedConcentrations()
    local result = {}
    for _, concentration in ipairs(OperationInfinity.state.battlefield.frontline.enemyConcentrations) do
        if concentration.center then
            result[#result + 1] = concentration
        end
    end
    return result
end

local function countMarks(env, text)
    local count = 0
    for _, m in ipairs(env.markers) do
        if m.text == text then
            count = count + 1
        end
    end
    return count
end

h.test("frontline buildups of Erusea platoons get circles that contain them", function()
    local cfg = OperationInfinity.config.enemyConcentrations
    for _, seed in ipairs(SEEDS) do
        local env = h.load({ seed = seed })
        h.generate(env, "Normal", "180", "northeast")
        local concentrations = OperationInfinity.state.battlefield.frontline.enemyConcentrations
        h.ok(#concentrations > 0, "no enemy concentrations (seed " .. seed .. ")")
        local expected = 0
        for _, concentration in ipairs(concentrations) do
            local dense = #concentration.groups >= cfg.minPlatoons
            h.eq(concentration.center ~= nil, dense, "only buildups of minPlatoons are marked")
            if dense then
                expected = expected + 1
                for _, vGroup in ipairs(concentration.groups) do
                    local isPlatoon = vGroup.name:find("^FRE%-FL%-Armor%-%d+$") ~= nil
                    h.ok(isPlatoon, vGroup.name .. " is not a frontline platoon")
                    for _, u in ipairs(vGroup.units) do
                        local dx, dy = u.x - concentration.center.x, u.y - concentration.center.y
                        h.ok(
                            math.sqrt(dx * dx + dy * dy) <= concentration.radius,
                            vGroup.name .. " unit outside its concentration circle"
                        )
                    end
                end
            end
        end
        h.eq(countMarks(env, cfg.label), expected, "one mark per marked buildup (seed " .. seed .. ")")
    end
end)

h.test("concentration marker is removed once all of its platoons are destroyed", function()
    local cfg = OperationInfinity.config.enemyConcentrations
    local env = h.load()
    h.generate(env, "Normal", "180", "northeast")
    local concentration = markedConcentrations()[1]
    h.ok(concentration ~= nil, "no marked enemy concentration")
    local markCount = countMarks(env, cfg.label)
    local circleCount = #env.drawings

    local first = concentration.groups[1]
    env.addPlayer("Spawner", first.center.x, first.center.y)
    env.advance(120)
    for i, vGroup in ipairs(concentration.groups) do
        h.ok(vGroup.isSpawned, vGroup.name .. " did not spawn")
        killGroup(env, vGroup)
        h.ok(vGroup.destroyed, vGroup.name .. " not marked destroyed")
        if i < #concentration.groups then
            h.eq(countMarks(env, cfg.label), markCount, "marker removed with platoons left")
        end
    end

    h.eq(countMarks(env, cfg.label), markCount - 1, "concentration mark not removed")
    h.eq(#env.drawings, circleCount - 1, "concentration circle not removed")
end)

-- Every frontline platoon has an ammo truck near every unit
local function checkPlatoonAmmoTrucks(battlefieldName)
    local maxTruckDistance = 100
    local truckTypes = {
        [UnitTemplates.ISAFAmmoTruck.Eighties] = true,
        [UnitTemplates.AmmoTruck] = true,
    }
    local platoons = frontlineGroups("ISAF%-FL%-Armor%-%d+$")
    for _, vGroup in ipairs(frontlineGroups("FRE%-FL%-Armor%-%d+$")) do
        platoons[#platoons + 1] = vGroup
    end
    for _, platoon in ipairs(platoons) do
        local label = platoon.name .. " in " .. battlefieldName
        local served, trucks = {}, {}
        for _, unit in ipairs(platoon.units) do
            if truckTypes[unit.type] then
                trucks[#trucks + 1] = unit
            else
                served[#served + 1] = unit
            end
        end
        h.ok(#trucks > 0, label .. " has no ammo truck")
        for _, unit in ipairs(served) do
            local nearest = math.huge
            for _, truck in ipairs(trucks) do
                nearest = math.min(nearest, Spatial:getDistance2D(unit, truck))
            end
            h.ok(
                nearest <= maxTruckDistance,
                label .. " " .. unit.type .. " is " .. math.floor(nearest) .. " m from an ammo truck"
            )
        end
    end
end

h.test("distance behind the frontline is measured from its curve toward the enemy", function()
    h.load()
    local frontline = OperationInfinity.state.battlefield.frontline
    -- The enemy is to the east. 1000 m along the axis, the line bulges 500 m
    -- toward the enemy.
    frontline.center = { x = 1000, y = 2000 }
    frontline.approachDir = { x = 0, y = 1 }
    frontline.axis = { x = -1, y = 0 }
    frontline.curve = { { amplitude = 500, wavelength = 4000, phase = 0 } }
    h.near(BattlefieldGeneration:distanceBehindFrontline({ x = 1000, y = 5000 }), 3000, 1e-6, "enemy side")
    h.near(BattlefieldGeneration:distanceBehindFrontline({ x = 1000, y = -1000 }), -3000, 1e-6, "ISAF side")
    h.near(BattlefieldGeneration:distanceBehindFrontline({ x = 0, y = 5000 }), 2500, 1e-6, "behind the bulge")
end)

h.test("frontline position is not recorded when platoon layout fails", function()
    local env = h.load()
    local findValidLayout = Terrain.findValidLayout
    Terrain.findValidLayout = function()
        return nil
    end

    h.generate(env, "Normal", "180", "northeast")
    Terrain.findValidLayout = findValidLayout

    h.eq(#OperationInfinity.state.battlefield.frontline.isafPositions, 0, "failed platoon left an ISAF position")
    h.ok(
        not env.logHasEvent("target placed", '"kind":"frontlinePosition"'),
        "failed platoon logged frontlinePosition as placed"
    )
end)

h.test("frontline platoons rejected by the unit budget are recorded as overBudget", function()
    local env = h.load()
    OperationInfinity.config.maxSpawnedUnits = OperationInfinity.config.airDefenseUnitReserve
    h.generate(env, "Normal", "180", "northeast")

    h.ok(
        not env.logHasEvent("target placed", '"kind":"eruseaPlatoon"'),
        "over-budget Erusea platoon logged as placed"
    )
    h.ok(
        not env.logHasEvent("target placed", '"kind":"frontlinePlatoon"'),
        "over-budget ISAF platoon logged as placed"
    )
    h.ok(
        env.logHasEvent("target skipped", '"kind":"eruseaPlatoon"'),
        "over-budget Erusea platoon not logged as skipped"
    )
    h.ok(
        env.logHasEvent("target skipped", '"kind":"frontlinePlatoon"'),
        "over-budget ISAF platoon not logged as skipped"
    )
end)

h.test("frontline SHORAD records placed and skipped outcomes", function()
    local env = h.load()
    h.generate(env, "Normal", "180", "northeast")
    h.ok(
        env.logHasEvent("target placed", '"kind":"frontlineSHORAD"'),
        "frontlineSHORAD placement not logged"
    )

    local skippedEnv = h.load()
    local findValidLayout = Terrain.findValidLayout
    ---@diagnostic disable-next-line: duplicate-set-field
    Terrain.findValidLayout = function(self, center, radius, buildUnits, options, maxAttempts)
        if options and options.maxUnitSlope == math.rad(10) then
            return nil
        end
        return findValidLayout(self, center, radius, buildUnits, options, maxAttempts)
    end
    h.generate(skippedEnv, "Normal", "180", "northeast")
    Terrain.findValidLayout = findValidLayout
    h.ok(
        skippedEnv.logHasEvent("target skipped", '"kind":"frontlineSHORAD"'),
        "skipped frontlineSHORAD not logged"
    )
end)

local function checkCompoundsBehindFrontline(battlefieldName)
    local config = OperationInfinity.config.behindLines
    -- Minimum meters behind the front for each compound name prefix
    local minBehindByPrefix = {
        ["FRE%-BL%-Depot%-%d+$"] = config.depotRearOffset[1],
        ["FRE%-BL%-Encampment%-%d+$"] = config.depotRearOffset[1],
        ["FRE%-BL%-RepairPoint%-%d+$"] = config.artilleryMinBehindFrontline,
    }
    local frontline = OperationInfinity.state.battlefield.frontline
    if #frontline.isafPositions > 0 then
        h.ok(#frontlineGroups("FRE%-BL%-Depot%-%d+$") > 0, "no depots in " .. battlefieldName)
        for prefix, minBehind in pairs(minBehindByPrefix) do
            for _, compound in ipairs(frontlineGroups(prefix)) do
                local behind = BattlefieldGeneration:distanceBehindFrontline(compound.center)
                h.ok(
                    behind >= minBehind,
                    compound.name .. " is " .. math.floor(behind) .. " m behind the front in " .. battlefieldName
                )
            end
        end
    end
end

-- The UnitTemplates.ArtilleryBatteries entry whose guns a battery has
local function batteryTemplate(vGroup)
    for _, unit in ipairs(vGroup.units) do
        for _, template in ipairs(UnitTemplates.ArtilleryBatteries) do
            if template.guns[1].type == unit.type then
                return template
            end
        end
    end
    return nil
end

-- Batteries sit behind the frontline platoon they shell, inside their range
local function checkArtilleryPlacement(battlefieldName)
    local minBehind = OperationInfinity.config.behindLines.artilleryMinBehindFrontline
    if #OperationInfinity.state.battlefield.frontline.isafPositions > 0 then
        for _, battery in ipairs(frontlineGroups("FRE%-BL%-Artillery%-")) do
            local label = battery.name .. " in " .. battlefieldName
            local behind = BattlefieldGeneration:distanceBehindFrontline(battery.center)
            h.ok(behind >= minBehind, label .. " is " .. math.floor(behind) .. " m behind the front")
            local target = battery.options.fireAtPoint
            h.ok(target ~= nil, label .. " has no fire target")
            local template = batteryTemplate(battery)
            h.ok(template ~= nil, label .. " has no known guns")
            if target and template then
                local distance = Spatial:getDistance2D(battery.center, target)
                local distanceText = math.floor(distance) .. " m"
                local message = label .. " (" .. template.name .. ") is " .. distanceText .. " from its target"
                local inRange = distance >= template.range[1] and distance <= template.range[2]
                h.ok(inRange, message)
            end
        end
    end
end

-- Every artillery battery has an ammo truck near every gun
local function checkArtilleryAmmoTrucks(battlefieldName)
    local maxTruckDistance = 100
    for _, battery in ipairs(frontlineGroups("FRE%-BL%-Artillery%-")) do
        local guns, trucks = {}, {}
        for _, unit in ipairs(battery.units) do
            if unit.type == UnitTemplates.AmmoTruck then
                trucks[#trucks + 1] = unit
            elseif unit.type ~= "BRDM-2" then
                guns[#guns + 1] = unit
            end
        end
        local label = battery.name .. " in " .. battlefieldName
        h.ok(#guns > 0, label .. " has no guns")
        local trucksNeeded = math.ceil(#guns / UnitTemplates.GunsPerAmmoTruck)
        h.ok(#trucks >= trucksNeeded, label .. " has " .. #trucks .. " ammo trucks for " .. #guns .. " guns")
        for _, gun in ipairs(guns) do
            local nearest = math.huge
            for _, truck in ipairs(trucks) do
                nearest = math.min(nearest, Spatial:getDistance2D(gun, truck))
            end
            h.ok(
                nearest <= maxTruckDistance,
                label .. " gun is " .. math.floor(nearest) .. " m from an ammo truck"
            )
        end
    end
end

-- Generation is slow, so these checks share each battlefield
for _, combo in ipairs(h.regionPlaytimes()) do
    local comboName = string.format("%s to %s %s min", combo.start, combo.region, combo.playtime)
    h.test(comboName .. " places platoons, compounds, and artillery correctly", function()
        for _, seed in ipairs(SEEDS) do
            local env = h.load({ seed = seed, start = combo.start })
            h.generate(env, "Normal", combo.playtime, combo.region)
            local battlefieldName = comboName .. " seed " .. seed
            checkPlatoonAmmoTrucks(battlefieldName)
            checkCompoundsBehindFrontline(battlefieldName)
            checkArtilleryPlacement(battlefieldName)
            checkArtilleryAmmoTrucks(battlefieldName)
        end
    end)
end
