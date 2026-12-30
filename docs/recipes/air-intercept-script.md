# Dynamic Air Intercept Script

This recipe builds a script that spawns red interceptors from red airfields when blue aircraft enter a defense zone. The script scales the response to the number of intruders and supports configurable interceptor types, loadouts, and spawn limits.

For static pre-placed AI fighters configured in the mission file (CAP, Fighter Sweep, Escort), see [AI Air-to-Air Fighter Configuration](air-to-air-setup.md). This recipe spawns interceptors at runtime in response to player actions.

[`AirIntercept.lua`](../../missions/operation-infinity/src/l10n/DEFAULT/AirIntercept.lua) in Operation Infinity is a larger script for the same purpose. It also launches from rear airfields, responds to inbound groups of players before they reach the zone, and removes interceptors that get stuck while taxiing. It uses other scripts in that mission, so you cannot copy it into another mission on its own.

## Overview

The script has these features:

| Feature                   | Behavior                                                                              |
| ------------------------- | ------------------------------------------------------------------------------------- |
| Zone-based detection      | The script watches a circular defense zone around each red airfield                   |
| Scaled response           | The number of interceptors grows with the number of intruders, rounded toward fewer   |
| Customizable interceptors | Each airfield sets its aircraft type, loadout, and skill level                        |
| Spawn control             | Each airfield allows unlimited respawns with an airborne limit, or a finite pool      |
| Cooldown                  | A configurable delay between spawns keeps an airfield from spawning a wave every scan |

## Design Philosophy

Most DCS players are not experts at air combat. Even skilled pilots can be overwhelmed by several bandits, especially when flying multirole aircraft on ground attack sorties. The script errs on the easier side:

- 1-2 intruders spawn 1 interceptor
- 3 intruders spawn 2 interceptors
- 4 intruders spawn 3 interceptors
- 5+ intruders spawn 4 interceptors (maximum per wave)

Players face a real air threat without being outnumbered.

## Script Components

The script has five parts:

| Part                | Purpose                                                       |
| ------------------- | ------------------------------------------------------------- |
| Configuration table | Defines airfields, zones, interceptor types, and limits       |
| State tracking      | Records airborne interceptors and total spawns                |
| Detection loop      | Scans the defense zones for blue aircraft at a fixed interval |
| Spawn function      | Creates interceptor groups and assigns their tasks            |
| Event handlers      | Count losses and landings so the airborne count stays correct |

## Complete Script

```lua
---Airfield intercept system. Spawns interceptors when players enter an
---airfield defense zone.
AirfieldIntercept = {}

---An airfield that launches interceptors, with its spawn limits and state.
---@class InterceptAirfield
---@field name string
---@field zoneCenter Vec2 Defense zone center
---@field zoneRadius number Defense zone radius in meters
---@field spawnPoint Vec2 Interceptor spawn point, near the runway
---@field countryID integer Country of the spawned aircraft
---@field interceptor table Aircraft type, skill, payload, and properties
---@field maxAirborne integer Maximum interceptors in the air at once
---@field maxTotal integer? Interceptors available in total. nil is unlimited
---@field airborne integer Set by the script
---@field totalSpawned integer Set by the script
---@field lastSpawnTime number Set by the script
---@field airborneUnits table<string, true> Names of the interceptors that airborne counts. Set by the script

---Settings and airfield definitions.
AirfieldIntercept.config = {
    -- How often to check for intruders (seconds)
    checkInterval = 30,
    
    -- Minimum time between spawns from the same airfield (seconds)
    spawnCooldown = 120,
    
    -- Debug logging
    debug = true,
    
    ---@type InterceptAirfield[]
    airfields = {
        -- Example: Sukhumi-Babushara
        {
            name = "Sukhumi-Babushara",
            -- Defense zone center (Vec2, map coordinates)
            zoneCenter = {x = -220000, y = 565000},
            -- Defense zone radius (meters) - typically 40-60 km
            zoneRadius = 50000,
            -- Spawn point for interceptors (should be near runway)
            spawnPoint = {x = -220500, y = 563000},
            -- Country ID for spawned aircraft
            countryID = country.id.CJTF_RED,
            -- Interceptor configuration
            interceptor = {
                type = "MiG-29A",
                skill = "Good",
                -- Payload configuration
                payload = {
                    pylons = {
                        [1] = {CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}"}, -- R-73
                        [2] = {CLSID = "{9B25D316-0434-4954-868F-D51DB1A38DF0}"}, -- R-27R
                        [3] = {CLSID = "{2BEC576B-CDF5-4B7F-961F-B0FA4312B841}"}, -- Fuel tank
                        [4] = {CLSID = "{2BEC576B-CDF5-4B7F-961F-B0FA4312B841}"}, -- Fuel tank
                        [5] = {CLSID = "{9B25D316-0434-4954-868F-D51DB1A38DF0}"}, -- R-27R
                        [6] = {CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}"}, -- R-73
                    },
                    fuel = 3376,
                    flare = 30,
                    chaff = 30,
                    gun = 100,
                },
                -- Aircraft-specific properties (optional)
                AddPropAircraft = {},
            },
            -- Spawn limits
            maxAirborne = 4,      -- Maximum interceptors in the air at once
            maxTotal = nil,       -- nil = infinite, or set a number for finite pool
            -- Current state (managed by script)
            airborne = 0,
            totalSpawned = 0,
            lastSpawnTime = 0,
            airborneUnits = {},
        },
        
        -- Example: Kutaisi with Su-27s
        {
            name = "Kutaisi",
            zoneCenter = {x = -285000, y = 683000},
            zoneRadius = 45000,
            spawnPoint = {x = -284600, y = 685000},
            countryID = country.id.CJTF_RED,
            interceptor = {
                type = "Su-27",
                skill = "Average",
                payload = {
                    pylons = {
                        [1] = {CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}"},  -- R-73
                        [2] = {CLSID = "{E8ACB3A8-B328-45AB-BD18-015FB6B05C3B}"},  -- R-73
                        [3] = {CLSID = "{9B25D316-0434-4954-868F-D51DB1A38DF0}"},  -- R-27R
                        [4] = {CLSID = "{E8069896-8435-4B90-95C0-01A03AE6E400}"},  -- R-27ER
                        [5] = {CLSID = "{B79C379A-9E87-4E50-A1EE-7F7E29C2E87A}"},  -- R-27ET
                        [6] = {CLSID = "{B79C379A-9E87-4E50-A1EE-7F7E29C2E87A}"},  -- R-27ET
                        [7] = {CLSID = "{E8069896-8435-4B90-95C0-01A03AE6E400}"},  -- R-27ER
                        [8] = {CLSID = "{9B25D316-0434-4954-868F-D51DB1A38DF0}"},  -- R-27R
                        [9] = {CLSID = "{E8ACB3A8-B328-45AB-BD18-015FB6B05C3B}"},  -- R-73
                        [10] = {CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}"}, -- R-73
                    },
                    fuel = 9400,
                    flare = 96,
                    chaff = 96,
                    gun = 100,
                },
            },
            maxAirborne = 2,
            maxTotal = 8,  -- Only 8 interceptors available, then airfield is "dry"
            airborne = 0,
            totalSpawned = 0,
            lastSpawnTime = 0,
            airborneUnits = {},
        },
    },
}

---Counters for spawned group and unit IDs.
AirfieldIntercept.state = {
    groupCounter = 1000,  -- Starting group ID for spawned interceptors
    unitCounter = 1000,   -- Starting unit ID
    initialized = false,
}

---Writes a message to dcs.log when debug logging is on.
---@param message string
function AirfieldIntercept:log(message)
    if self.config.debug then
        env.info("[AirfieldIntercept] " .. message)
    end
end

---Returns the horizontal distance between two points. Each point is a Vec2 or
---a Vec3.
---@param pos1 Vec2|Vec3
---@param pos2 Vec2|Vec3
---@return number distance Meters
function AirfieldIntercept:getDistance2D(pos1, pos2)
    local dx = pos1.x - pos2.x
    local dy = (pos1.y or pos1.z) - (pos2.y or pos2.z)
    return math.sqrt(dx * dx + dy * dy)
end

---@return integer groupID
function AirfieldIntercept:getNextGroupID()
    self.state.groupCounter = self.state.groupCounter + 1
    return self.state.groupCounter
end

---@return integer unitID
function AirfieldIntercept:getNextUnitID()
    self.state.unitCounter = self.state.unitCounter + 1
    return self.state.unitCounter
end

---Returns the airborne blue players inside an airfield's defense zone.
---@param airfield InterceptAirfield
---@return Unit[] intruders
function AirfieldIntercept:countIntrudersInZone(airfield)
    local intruders = {}
    local zoneCenter = airfield.zoneCenter
    local zoneRadius = airfield.zoneRadius
    
    -- Get all airborne blue players (human-controlled aircraft)
    local bluePlayers = coalition.getPlayers(coalition.side.BLUE)
    
    for _, player in ipairs(bluePlayers) do
        if player and player:isExist() and player:inAir() then
            local pos = player:getPoint()
            local pos2d = {x = pos.x, y = pos.z}
            local distance = self:getDistance2D(pos2d, zoneCenter)
            
            if distance <= zoneRadius then
                intruders[#intruders + 1] = player
            end
        end
    end
    
    return intruders
end

---Returns the number of interceptors to launch against a number of intruders.
---The response is smaller than the intruder count.
---@param intruderCount integer
---@return integer flightSize 0 to 4
function AirfieldIntercept:calculateResponseSize(intruderCount)
    if intruderCount <= 0 then
        return 0
    elseif intruderCount <= 2 then
        return 1  -- 1-2 intruders: 1 interceptor
    elseif intruderCount == 3 then
        return 2  -- 3 intruders: 2 interceptors
    elseif intruderCount == 4 then
        return 3  -- 4 intruders: 3 interceptors
    else
        return 4  -- 5+ intruders: 4 interceptors (max per wave)
    end
end

---Returns a random three-digit numeric callsign in the Russian style.
---@return integer callsign
function AirfieldIntercept:generateCallsign()
    return math.random(100, 999)
end

---Builds the group table for coalition.addGroup. The route starts hot at
---parking on the airfield's reference point (placing waypoint 1 off the
---airdrome reference point or omitting airdromeId causes DCS to air-start the
---group) and flies to the target's current position.
---@param airfield InterceptAirfield
---@param flightSize integer
---@param targetUnit Unit
---@return table? groupData nil if the airbase is not found
function AirfieldIntercept:createInterceptorGroup(airfield, flightSize, targetUnit)
    local airbase = Airbase.getByName(airfield.name)
    if not airbase then
        self:log(airfield.name .. ": Airbase not found!")
        return nil
    end
    local abPos = airbase:getPoint()
    local airdromeID = airbase:getID()

    local groupID = self:getNextGroupID()
    local groupName = airfield.name .. " Interceptor " .. groupID
    local config = airfield.interceptor
    
    -- Build units array
    local units = {}
    for i = 1, flightSize do
        local unitID = self:getNextUnitID()
        local callsign = self:generateCallsign()
        
        units[i] = {
            unitId = unitID,
            name = groupName .. "-" .. i,
            type = config.type,
            skill = config.skill,
            x = abPos.x,
            y = abPos.z,
            alt = abPos.y,
            alt_type = "BARO",
            speed = 200,  -- Initial speed (m/s)
            heading = 0,
            psi = 0,
            payload = config.payload,
            callsign = callsign,
            onboard_num = string.format("%03d", callsign),
            AddPropAircraft = config.AddPropAircraft or {},
        }
    end
    
    -- Build route with intercept tasking and AI options on waypoint 1
    local targetPos = targetUnit:getPoint()
    
    local route = {
        points = {
            -- Hot parking start (in MP, DCS converts runway starts to hot parking)
            [1] = {
                alt = abPos.y,
                alt_type = "BARO",
                type = "TakeOffParkingHot",
                action = "From Parking Area Hot",
                airdromeId = airdromeID,
                x = abPos.x,
                y = abPos.z,
                speed = 200,
                speed_locked = true,
                ETA = 0,
                ETA_locked = true,
                formation_template = "",
                task = {
                    id = "ComboTask",
                    params = {
                        tasks = {
                            -- En-route task: Engage air targets
                            [1] = {
                                id = "EngageTargets",
                                enabled = true,
                                auto = false,
                                number = 1,
                                params = {
                                    targetTypes = {"Air"},
                                    priority = 0,
                                },
                            },
                            [2] = {
                                id = "WrappedAction",
                                enabled = true,
                                auto = false,
                                number = 2,
                                params = {
                                    action = {
                                        id = "Option",
                                        params = {
                                            name = AI.Option.Air.id.ROE,
                                            value = AI.Option.Air.val.ROE.WEAPON_FREE,
                                        },
                                    },
                                },
                            },
                            [3] = {
                                id = "WrappedAction",
                                enabled = true,
                                auto = false,
                                number = 3,
                                params = {
                                    action = {
                                        id = "Option",
                                        params = {
                                            name = AI.Option.Air.id.RADAR_USING,
                                            value = AI.Option.Air.val.RADAR_USING.FOR_ATTACK_ONLY,
                                        },
                                    },
                                },
                            },
                            -- Not ALWAYS_USE, because some missiles home on a jammer
                            [4] = {
                                id = "WrappedAction",
                                enabled = true,
                                auto = false,
                                number = 4,
                                params = {
                                    action = {
                                        id = "Option",
                                        params = {
                                            name = AI.Option.Air.id.ECM_USING,
                                            value = AI.Option.Air.val.ECM_USING.USE_IF_ONLY_LOCK_BY_RADAR,
                                        },
                                    },
                                },
                            },
                            -- RTB when out of air-to-air missiles instead of staying to attack with guns
                            [5] = {
                                id = "WrappedAction",
                                enabled = true,
                                auto = false,
                                number = 5,
                                params = {
                                    action = {
                                        id = "Option",
                                        params = {
                                            name = AI.Option.Air.id.RTB_ON_OUT_OF_AMMO,
                                            value = Weapon.flag.AnyAAM,
                                        },
                                    },
                                },
                            },
                        },
                    },
                },
            },
            -- Intercept point (toward the intruder)
            [2] = {
                alt = 6000,
                alt_type = "BARO",
                type = "Turning Point",
                action = "Turning Point",
                x = targetPos.x,
                y = targetPos.z,
                speed = 250,
                speed_locked = true,
                ETA = 0,
                ETA_locked = false,
                formation_template = "",
                task = {
                    id = "ComboTask",
                    params = {
                        tasks = {},
                    },
                },
            },
        },
    }
    
    -- Complete group data
    local groupData = {
        groupId = groupID,
        name = groupName,
        task = "CAP",
        modulation = 0,
        communication = true,
        frequency = 251,
        start_time = 0,
        uncontrolled = false,
        hidden = false,
        x = abPos.x,
        y = abPos.z,
        units = units,
        route = route,
    }
    
    return groupData
end

---Spawns interceptors from an airfield. The flight size is reduced to fit the
---airborne and total limits.
---@param airfield InterceptAirfield
---@param flightSize integer Requested number of aircraft
---@param targetUnit Unit
---@return Group? group nil if the airfield is on cooldown, at a limit, or the
---spawn failed
function AirfieldIntercept:spawnInterceptors(airfield, flightSize, targetUnit)
    local currentTime = timer.getTime()
    
    -- Check cooldown
    if currentTime - airfield.lastSpawnTime < self.config.spawnCooldown then
        self:log(airfield.name .. ": Spawn on cooldown")
        return nil
    end
    
    -- Check airborne limit
    if airfield.airborne >= airfield.maxAirborne then
        self:log(airfield.name .. ": Max airborne limit reached (" .. airfield.airborne .. "/" .. airfield.maxAirborne .. ")")
        return nil
    end
    
    -- Check total spawn limit (if set)
    if airfield.maxTotal and airfield.totalSpawned >= airfield.maxTotal then
        self:log(airfield.name .. ": Airfield exhausted (no more interceptors available)")
        return nil
    end
    
    -- Adjust flight size based on available capacity
    local availableSlots = airfield.maxAirborne - airfield.airborne
    if airfield.maxTotal then
        local remainingTotal = airfield.maxTotal - airfield.totalSpawned
        availableSlots = math.min(availableSlots, remainingTotal)
    end
    flightSize = math.min(flightSize, availableSlots)
    
    if flightSize <= 0 then
        return nil
    end
    
    -- Create and spawn the group
    local groupData = self:createInterceptorGroup(airfield, flightSize, targetUnit)
    if not groupData then
        return nil
    end
    local group = coalition.addGroup(airfield.countryID, Group.Category.AIRPLANE, groupData)
    
    if group then
        -- Update state
        airfield.airborne = airfield.airborne + flightSize
        airfield.totalSpawned = airfield.totalSpawned + flightSize
        airfield.lastSpawnTime = currentTime
        
        -- Track the spawned units, so the event handler can count their losses
        -- and landings
        for _, unit in ipairs(groupData.units) do
            airfield.airborneUnits[unit.name] = true
        end
        
        self:log(airfield.name .. ": Spawned " .. flightSize .. " interceptor(s) - " .. groupData.name)
        self:log("  Airborne: " .. airfield.airborne .. "/" .. airfield.maxAirborne)
        if airfield.maxTotal then
            self:log("  Total spawned: " .. airfield.totalSpawned .. "/" .. airfield.maxTotal)
        end
        
        return group
    else
        self:log(airfield.name .. ": Failed to spawn interceptors!")
        return nil
    end
end

AirfieldIntercept.eventHandler = {}

---Decrements an airfield's airborne count when one of its interceptors is lost
---or lands.
---@param event table
function AirfieldIntercept.eventHandler:onEvent(event)
    if event.id == world.event.S_EVENT_DEAD or 
       event.id == world.event.S_EVENT_CRASH or
       event.id == world.event.S_EVENT_UNIT_LOST or
       event.id == world.event.S_EVENT_LAND then
        
        local unit = event.initiator
        if unit then
            local unitName = unit:getName()
            
            -- Check if this is one of our interceptors
            for _, airfield in ipairs(AirfieldIntercept.config.airfields) do
                if airfield.airborneUnits[unitName] then
                    -- DCS can raise several of these events for one aircraft.
                    -- Removing the name counts the loss only once.
                    airfield.airborneUnits[unitName] = nil
                    airfield.airborne = airfield.airborne - 1
                    AirfieldIntercept:log(airfield.name .. ": Interceptor lost or landed (" .. unitName .. ") - Airborne: " .. airfield.airborne)
                    -- Despawn landed interceptors after 60 s so they do not clog parking spots
                    if event.id == world.event.S_EVENT_LAND then
                        timer.scheduleFunction(function()
                            local landed = Unit.getByName(unitName)
                            if landed and landed:isExist() then
                                landed:destroy()
                            end
                        end, nil, timer.getTime() + 60)
                    end
                    return
                end
            end
        end
    end
end

---Checks each airfield's defense zone and spawns interceptors against
---intruders.
---@return number nextTime Model time of the next check
function AirfieldIntercept:checkAirfields()
    for _, airfield in ipairs(self.config.airfields) do
        -- DCS runs Lua 5.1, which has no goto, so exhausted airfields are
        -- skipped with an if block.
        local isExhausted = airfield.maxTotal and airfield.totalSpawned >= airfield.maxTotal
        if not isExhausted then
            local intruders = self:countIntrudersInZone(airfield)
            local intruderCount = #intruders
            
            if intruderCount > 0 then
                self:log(airfield.name .. ": " .. intruderCount .. " intruder(s) detected in zone")
                
                local responseSize = self:calculateResponseSize(intruderCount)
                
                -- Pick a target (first intruder)
                local targetUnit = intruders[1]
                
                self:spawnInterceptors(airfield, responseSize, targetUnit)
            end
        end
    end
    
    -- Schedule next check
    return timer.getTime() + self.config.checkInterval
end

---Registers the event handler and starts the check loop. Later calls do
---nothing.
function AirfieldIntercept:init()
    if self.state.initialized then
        self:log("Already initialized!")
        return
    end
    
    self:log("Initializing Airfield Intercept System...")
    
    -- Register event handler
    world.addEventHandler(self.eventHandler)
    
    -- Start the main check loop
    timer.scheduleFunction(function(_, time)
        return AirfieldIntercept:checkAirfields()
    end, nil, timer.getTime() + self.config.checkInterval)
    
    self.state.initialized = true
    self:log("Initialization complete. Monitoring " .. #self.config.airfields .. " airfield(s)")
    
    -- Log configured airfields
    for _, airfield in ipairs(self.config.airfields) do
        self:log("  - " .. airfield.name .. " (" .. airfield.interceptor.type .. ")")
        self:log("    Zone radius: " .. (airfield.zoneRadius / 1000) .. " km")
        self:log("    Max airborne: " .. airfield.maxAirborne)
        if airfield.maxTotal then
            self:log("    Max total: " .. airfield.maxTotal)
        else
            self:log("    Max total: Unlimited")
        end
    end
end

---Returns the spawn counts and limits of each airfield.
---@return table[] status
function AirfieldIntercept:getStatus()
    local status = {}
    for _, airfield in ipairs(self.config.airfields) do
        table.insert(status, {
            name = airfield.name,
            airborne = airfield.airborne,
            maxAirborne = airfield.maxAirborne,
            totalSpawned = airfield.totalSpawned,
            maxTotal = airfield.maxTotal,
            exhausted = airfield.maxTotal and airfield.totalSpawned >= airfield.maxTotal,
        })
    end
    return status
end

---Reduces an airfield's total spawn count, for example after a resupply
---mission.
---@param airfieldName string
---@param amount integer? Interceptors to return. nil resets the count to 0
---@return boolean found
function AirfieldIntercept:resupplyAirfield(airfieldName, amount)
    for _, airfield in ipairs(self.config.airfields) do
        if airfield.name == airfieldName then
            if airfield.maxTotal then
                local oldTotal = airfield.totalSpawned
                airfield.totalSpawned = math.max(0, airfield.totalSpawned - (amount or airfield.totalSpawned))
                self:log(airfieldName .. ": Resupplied. Total spawned reset from " .. oldTotal .. " to " .. airfield.totalSpawned)
            end
            return true
        end
    end
    return false
end

---Spawns interceptors from an airfield against a target.
---@param airfieldName string
---@param flightSize integer? Defaults to 2
---@param targetUnit Unit
---@return Group? group
function AirfieldIntercept:scramble(airfieldName, flightSize, targetUnit)
    for _, airfield in ipairs(self.config.airfields) do
        if airfield.name == airfieldName then
            return self:spawnInterceptors(airfield, flightSize or 2, targetUnit)
        end
    end
    self:log("Airfield not found: " .. airfieldName)
    return nil
end

AirfieldIntercept:init()
```

## Configuration Reference

### Airfield Configuration

| Field         | Type          | Description                                                   |
| ------------- | ------------- | ------------------------------------------------------------- |
| `name`        | string        | Airfield identifier (used for logging and API calls)          |
| `zoneCenter`  | Vec2          | Defense zone center coordinates `{x, y}`                      |
| `zoneRadius`  | number        | Defense zone radius in meters                                 |
| `spawnPoint`  | Vec2          | Aircraft spawn location near runway                           |
| `countryID`   | number        | Country ID for spawned aircraft (e.g., `country.id.CJTF_RED`) |
| `interceptor` | table         | Aircraft configuration (see below)                            |
| `maxAirborne` | number        | Maximum interceptors in the air simultaneously                |
| `maxTotal`    | number or nil | Maximum total spawns (`nil` for unlimited)                    |

### Interceptor Configuration

| Field     | Type   | Description                                                     |
| --------- | ------ | --------------------------------------------------------------- |
| `type`    | string | Aircraft type string (e.g., `"MiG-29A"`, `"Su-27"`)             |
| `skill`   | string | AI skill level (`"Average"`, `"Good"`, `"High"`, `"Excellent"`) |
| `payload` | table  | Weapons and fuel configuration                                  |

### Payload Configuration

| Field    | Type   | Description                           |
| -------- | ------ | ------------------------------------- |
| `pylons` | table  | Weapon stations with CLSID references |
| `fuel`   | number | Internal fuel in kg                   |
| `flare`  | number | Flare count                           |
| `chaff`  | number | Chaff count                           |
| `gun`    | number | Gun ammunition percentage (0-100)     |

## Common Interceptor Loadouts

### MiG-29A Light CAP

```lua
payload = {
    pylons = {
        [1] = {CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}"}, -- R-73
        [2] = {CLSID = "{9B25D316-0434-4954-868F-D51DB1A38DF0}"}, -- R-27R
        [3] = {CLSID = "{2BEC576B-CDF5-4B7F-961F-B0FA4312B841}"}, -- Fuel tank
        [4] = {CLSID = "{2BEC576B-CDF5-4B7F-961F-B0FA4312B841}"}, -- Fuel tank
        [5] = {CLSID = "{9B25D316-0434-4954-868F-D51DB1A38DF0}"}, -- R-27R
        [6] = {CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}"}, -- R-73
    },
    fuel = 3376,
    flare = 30,
    chaff = 30,
    gun = 100,
},
```

### Su-27 Heavy Interceptor

```lua
payload = {
    pylons = {
        [1] = {CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}"},  -- R-73
        [2] = {CLSID = "{E8ACB3A8-B328-45AB-BD18-015FB6B05C3B}"},  -- R-73
        [3] = {CLSID = "{9B25D316-0434-4954-868F-D51DB1A38DF0}"},  -- R-27R
        [4] = {CLSID = "{E8069896-8435-4B90-95C0-01A03AE6E400}"},  -- R-27ER
        [5] = {CLSID = "{B79C379A-9E87-4E50-A1EE-7F7E29C2E87A}"},  -- R-27ET
        [6] = {CLSID = "{B79C379A-9E87-4E50-A1EE-7F7E29C2E87A}"},  -- R-27ET
        [7] = {CLSID = "{E8069896-8435-4B90-95C0-01A03AE6E400}"},  -- R-27ER
        [8] = {CLSID = "{9B25D316-0434-4954-868F-D51DB1A38DF0}"},  -- R-27R
        [9] = {CLSID = "{E8ACB3A8-B328-45AB-BD18-015FB6B05C3B}"},  -- R-73
        [10] = {CLSID = "{FBC29BFE-3D24-4C64-B81D-941239D12249}"}, -- R-73
    },
    fuel = 9400,
    flare = 96,
    chaff = 96,
    gun = 100,
},
```

### MiG-31 Long-Range Interceptor

```lua
payload = {
    pylons = {
        [1] = {CLSID = "{5F26DBC2-FB43-4153-92DE-6BBCE26CB0FF}"}, -- R-33
        [2] = {CLSID = "{5F26DBC2-FB43-4153-92DE-6BBCE26CB0FF}"}, -- R-33
        [3] = {CLSID = "{5F26DBC2-FB43-4153-92DE-6BBCE26CB0FF}"}, -- R-33
        [4] = {CLSID = "{5F26DBC2-FB43-4153-92DE-6BBCE26CB0FF}"}, -- R-33
    },
    fuel = 15500,
    flare = 0,
    chaff = 0,
    gun = 100,
},
```

## Usage Examples

### Basic Setup with Two Airfields

```lua
AirfieldIntercept.config.airfields = {
    {
        name = "Mozdok",
        zoneCenter = {x = -83000, y = 835000},
        zoneRadius = 50000,
        spawnPoint = {x = -83500, y = 834000},
        countryID = country.id.CJTF_RED,
        interceptor = {
            type = "MiG-29A",
            skill = "Good",
            payload = { --[[ ... ]] },
        },
        maxAirborne = 4,
        maxTotal = nil,  -- Infinite respawns
        airborne = 0,
        totalSpawned = 0,
        lastSpawnTime = 0,
        airborneUnits = {},
    },
    {
        name = "Nalchik",
        zoneCenter = {x = -125000, y = 759000},
        zoneRadius = 40000,
        spawnPoint = {x = -125500, y = 760000},
        countryID = country.id.CJTF_RED,
        interceptor = {
            type = "Su-27",
            skill = "Average",
            payload = { --[[ ... ]] },
        },
        maxAirborne = 2,
        maxTotal = 6,  -- Only 6 available, then depleted
        airborne = 0,
        totalSpawned = 0,
        lastSpawnTime = 0,
        airborneUnits = {},
    },
}

AirfieldIntercept:init()
```

### Triggering a Manual Scramble

```lua
-- Find a target
local bluePlayers = coalition.getPlayers(coalition.side.BLUE)
local target = bluePlayers[1]

-- Scramble 2 interceptors from Mozdok
if target then
    AirfieldIntercept:scramble("Mozdok", 2, target)
end
```

### Checking Airfield Status

```lua
local status = AirfieldIntercept:getStatus()
for _, af in ipairs(status) do
    env.info(af.name .. ": " .. af.airborne .. "/" .. af.maxAirborne .. " airborne")
    if af.maxTotal then
        env.info("  Spawned: " .. af.totalSpawned .. "/" .. af.maxTotal)
        if af.exhausted then
            env.info("  EXHAUSTED - No more interceptors available")
        end
    end
end
```

### Resupplying an Airfield

```lua
-- Reset Nalchik's spawn counter (simulating resupply convoy arrival)
AirfieldIntercept:resupplyAirfield("Nalchik", 4)  -- Add 4 interceptors back

-- Or fully resupply
AirfieldIntercept:resupplyAirfield("Nalchik")  -- Reset to full capacity
```

## Tuning Difficulty

### Making It Easier

- Increase `spawnCooldown` (e.g., 180-300 seconds)
- Decrease `maxAirborne` (1-2 per airfield)
- Use lower skill levels (`"Average"`, `"Good"`)
- Use lighter loadouts (fewer missiles)
- Increase `zoneRadius` to give more warning time

### Making It Harder

- Decrease `spawnCooldown` (60-90 seconds)
- Increase `maxAirborne` (4-6 per airfield)
- Use higher skill levels (`"High"`, `"Excellent"`)
- Use heavy interceptors (Su-27, MiG-31) with full loadouts
- Modify `calculateResponseSize()` to spawn more aircraft per intruder

### Custom Response Scaling

Override the response calculation for different behavior:

```lua
function AirfieldIntercept:calculateResponseSize(intruderCount)
    -- More aggressive scaling: match intruder count 1:1
    if intruderCount <= 0 then
        return 0
    else
        return math.min(6, intruderCount)  -- Match intruder count up to 6
    end
end
```

## Checklist

- [ ] Coordinates are in map coordinate system (Vec2: `{x, y}`)
- [ ] `zoneRadius` is appropriate for airfield defense (40-60 km typical)
- [ ] `spawnPoint` is near a runway for realistic takeoffs
- [ ] `countryID` matches the coalition (e.g., Russia for RED)
- [ ] Payload CLSIDs match the aircraft type
- [ ] `maxAirborne` prevents overwhelming players
- [ ] `maxTotal` set appropriately (or `nil` for infinite)
- [ ] State fields initialized (`airborne = 0`, `totalSpawned = 0`, etc.)
- [ ] Script placed in mission initialization trigger or DO SCRIPT FILE

## Troubleshooting

### Interceptors Not Spawning

- Verify coordinates are correct for your map
- Check that `countryID` is valid and belongs to RED coalition
- Check that `maxAirborne` and `maxTotal` allow spawning
- Verify `spawnCooldown` has elapsed since last spawn
- Check `dcs.log` for error messages

### Interceptors Not Engaging

- Verify EngageTargets task includes `"Air"` in targetTypes
- Check that AI options are set on waypoint 1 (`ROE = WEAPON_FREE`)
- Check that interceptors spawn with weapons (check payload)

### Interceptors Start at Parking Instead of the Runway

In multiplayer, DCS turns every AI runway start at an airfield into a hot parking start. See [Spawn Known Issues](player-slots.md#spawn-known-issues). The interceptors taxi before takeoff, sometimes for several minutes. Expect a longer response time on a server than in singleplayer, and do not remove a flight for missing a fixed takeoff time while it is still taxiing.

### Airborne Count Not Updating

- Verify event handler is registered with `world.addEventHandler`
- Check that `airborneUnits` contains the names of the spawned units
- Dead and crash events may not fire for every way an aircraft is destroyed

## See Also

- [AI Air-to-Air Fighter Configuration](air-to-air-setup.md) - CAP, sweep, and escort fighters placed in the mission file
- [coalition](../scripting/reference/singletons/coalition.md) - Dynamic group spawning
- [timer](../scripting/reference/singletons/timer.md) - Scheduled function execution
- [events](../scripting/reference/events/events.md) - Event handling for death tracking
- [AI Options](../scripting/reference/ai/options.md) - AI behavior configuration
- [AI Tasks](../scripting/reference/ai/tasks.md) - Task definitions for intercept behavior
