-- The mock replaces DCS API functions that lua-types/ declares
---@diagnostic disable: duplicate-set-field
---A small stateful stand-in for the DCS mission scripting environment.
---Enum values come from docs/scripting/reference. Behavior is simplified: there
---is no AI, and units only move when a test moves them.
local Mock = {}

local DEFAULT_LIFE = 100
-- DCS assigns IDs when a group or unit omits one; start far above script IDs
local AUTO_ID_START = 1000000

-- Approximate airbase reference points (DCS x, z) and airdrome IDs.
-- Positions are town coordinates from docs/data/terrains/Caucasus/places.csv,
-- except Kutaisi, whose airport is 18 km west of the town.
local AIRBASES = {
    { name = "Krymsk", id = 15, x = -10950, z = 295962 },
    { name = "Maykop-Khanskaya", id = 16, x = -34262, z = 463600 },
    { name = "Sukhumi-Babushara", id = 20, x = -204927, z = 552530 },
    { name = "Gudauta", id = 21, x = -197070, z = 521864 },
    { name = "Batumi", id = 22, x = -355829, z = 617266 },
    { name = "Senaki-Kolkhi", id = 23, x = -276848, z = 646568 },
    { name = "Kobuleti", id = 24, x = -331566, z = 638804 },
    { name = "Kutaisi", id = 25, x = -284977, z = 683978 },
    { name = "Mozdok", id = 28, x = -87449, z = 837905 },
    { name = "Tbilisi-Lochini", id = 29, x = -309472, z = 884649 },
    { name = "Vaziani", id = 31, x = -311545, z = 904352 },
}

local BLUE_COUNTRIES = { [2] = true, [80] = true }

---Create a stub that records reads. Any field read from a namespace that the
---mock does not define is recorded in env.unknown and returns another
---recording stub, so a script never crashes on a missing mock but tests can
---fail on unmocked API use.
---@param env table Mock state
---@param path string Dotted name of the stub, for env.unknown
---@return table stub
local function recordingStub(env, path)
    return setmetatable({}, {
        __index = function(t, k)
            local p = path .. "." .. tostring(k)
            env.unknown[p] = true
            local s = recordingStub(env, p)
            rawset(t, k, s)
            return s
        end,
        __call = function()
            return nil
        end,
    })
end

---Install tbl as the global `name`, recording reads of fields it does not define.
---@param env table Mock state
---@param name string
---@param tbl table
local function namespace(env, name, tbl)
    local stub = recordingStub(env, name)
    _G[name] = setmetatable(tbl, getmetatable(stub))
end

local JSON_ESCAPES = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }

---Encode a value as JSON, like net.lua2json. Object keys are sorted so test
---output is stable. Raises an error on functions and other values JSON
---cannot represent.
---@param value any
---@return string json
local function toJSON(value)
    local kind = type(value)
    if kind == "nil" then
        return "null"
    elseif kind == "boolean" or kind == "number" then
        return tostring(value)
    elseif kind == "string" then
        return '"' .. value:gsub('[%c"\\]', function(c)
            return JSON_ESCAPES[c] or string.format("\\u%04x", c:byte())
        end) .. '"'
    elseif kind ~= "table" then
        error("cannot encode " .. kind .. " as JSON")
    end
    local isArray = #value > 0 or next(value) == nil
    local parts = {}
    if isArray then
        for i = 1, #value do
            parts[i] = toJSON(value[i])
        end
        return "[" .. table.concat(parts, ",") .. "]"
    end
    local keys = {}
    for key in pairs(value) do
        keys[#keys + 1] = tostring(key)
    end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local item = value[key]
        if item == nil then
            item = value[tonumber(key)]
        end
        parts[#parts + 1] = toJSON(key) .. ":" .. toJSON(item)
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

---Install a fresh mock environment into _G and return its state table.
---
---`options.terrain` (required) is a TerrainModel that answers surface, road,
---and coordinate queries. `options.surfaceAt(x, z)` overrides the terrain's
---surface type, and `options.heightAt(x, z)` its height. `options.airports` and `options.shipWarehouses` are the
---`airports` and `warehouses` tables of the `warehouses` file. `options.wind` is the
---`{ x, z }` wind vector (default calm).
---@param options table
---@return MockEnv env
function Mock.install(options)
    options = options or {}
    local terrain = assert(options.terrain, "Mock.install needs options.terrain")
    assert(options.airports, "Mock.install needs options.airports")
    assert(options.shipWarehouses, "Mock.install needs options.shipWarehouses")

    ---Mock state, with test helpers such as `env.advance`.
    ---@class MockEnv
    ---@field now number Mission time in seconds
    ---@field queue table<integer, { fn: function, arg: any, time: number }> Scheduled functions by ID
    ---@field log string[] env.info, env.warning, and env.error lines
    ---@field messages string[] trigger.action.outText* text
    ---@field markers { id: integer, text: string, pos: Vec3 }[]
    ---@field transmissions { file: string, position: Vec3, modulation: integer, loop: boolean, frequency: number, power: number, name: string, time: number }[] trigger.action.radioTransmission calls
    ---@field drawings { kind: string, args: any[] }[]
    ---@field menus table[] F10 menu items, as `{ name, parent, fn, arg, groupID }`
    ---@field flags table<string|integer, any> User flags
    ---@field groups MockGroupRecord[] Group records in spawn order
    ---@field groupsByName table<string, MockGroupRecord> Groups that were not destroyed with `Group.destroy`, including groups whose units are all dead
    ---@field unitsByName table<string, MockUnitRecord> Live units
    ---@field statics { countryID: integer, data: table }[] Static objects from coalition.addStaticObject, in spawn order
    ---@field players MockUnitRecord[]
    ---@field detections table<string, Object[]> Group name to the objects its controller detects
    ---@field eventHandlers table[]
    ---@field unknown table<string, true> Dotted names of unmocked API reads
    ---@field heightAt fun(x: number, z: number): number Ground height in meters
    ---@field mission table? Mission table. Set by Harness.load
    local env = {
        now = 0,
        queue = {},
        nextFunctionID = 0,
        log = {},
        messages = {},
        markers = {},
        transmissions = {},
        drawings = {},
        menus = {},
        flags = {},
        groups = {},
        groupsByName = {},
        unitsByName = {},
        statics = {},
        players = {},
        detections = {},
        eventHandlers = {},
        unknown = {},
        surfaceAt = options.surfaceAt or function(x, z)
            return terrain:surfaceAt(x, z)
        end,
        heightAt = options.heightAt or function(x, z)
            return terrain:heightAt(x, z)
        end,
        wind = options.wind or { x = 0, z = 0 },
        nextObjectID = AUTO_ID_START,
    }

    ---@return integer id
    local function newObjectID()
        env.nextObjectID = env.nextObjectID + 1
        return env.nextObjectID
    end

    -- env and timer

    namespace(env, "env", {
        info = function(message)
            env.log[#env.log + 1] = message
        end,
        warning = function(message)
            env.log[#env.log + 1] = "WARNING " .. message
        end,
        error = function(message)
            env.log[#env.log + 1] = "ERROR " .. message
        end,
    })

    namespace(env, "net", { lua2json = toJSON })

    namespace(env, "timer", {
        getTime = function()
            return env.now
        end,
        getAbsTime = function()
            return env.now
        end,
        getTime0 = function()
            return 0
        end,
        scheduleFunction = function(fn, arg, time)
            env.nextFunctionID = env.nextFunctionID + 1
            env.queue[env.nextFunctionID] = { fn = fn, arg = arg, time = time }
            return env.nextFunctionID
        end,
        removeFunction = function(id)
            env.queue[id] = nil
        end,
        setFunctionTime = function(id, time)
            if env.queue[id] then
                env.queue[id].time = time
            end
        end,
    })

    ---Run scheduled functions in time order until `seconds` from now.
    ---Mission time stays frozen while a function runs, as in DCS.
    ---@param seconds number
    function env.advance(seconds)
        local stop = env.now + seconds
        while true do
            local nextID, nextEntry
            for id, entry in pairs(env.queue) do
                if
                    entry.time <= stop
                    and (not nextEntry or entry.time < nextEntry.time or (entry.time == nextEntry.time and id < nextID))
                then
                    nextID, nextEntry = id, entry
                end
            end
            if not nextEntry then
                break
            end
            env.queue[nextID] = nil
            env.now = math.max(env.now, nextEntry.time)
            local nextTime = nextEntry.fn(nextEntry.arg, env.now)
            if nextTime then
                env.queue[nextID] = { fn = nextEntry.fn, arg = nextEntry.arg, time = math.max(nextTime, env.now) }
            end
        end
        env.now = stop
    end

    -- Enums

    namespace(env, "coalition", {
        side = { NEUTRAL = 0, RED = 1, BLUE = 2 },
    })
    namespace(env, "country", { id = { RUSSIA = 0, USA = 2, CJTF_BLUE = 80, CJTF_RED = 81 } })
    namespace(env, "Group", { Category = { AIRPLANE = 0, HELICOPTER = 1, GROUND = 2, SHIP = 3, TRAIN = 4 } })
    namespace(env, "Unit", {
        Category = { AIRPLANE = 0, HELICOPTER = 1, GROUND_UNIT = 2, SHIP = 3, STRUCTURE = 4 },
    })
    namespace(env, "Object", {
        Category = { UNIT = 1, WEAPON = 2, STATIC = 3, BASE = 4, SCENERY = 5, CARGO = 6 },
    })
    namespace(env, "Weapon", {
        Category = { SHELL = 0, MISSILE = 1, ROCKET = 2, BOMB = 3 },
        flag = { AnyAAM = 264241152 },
        GuidanceType = {
            INS = 1,
            IR = 2,
            RADAR_ACTIVE = 3,
            RADAR_SEMI_ACTIVE = 4,
            RADAR_PASSIVE = 5,
            TV = 6,
            LASER = 7,
            TELE = 8,
        },
    })
    namespace(env, "Controller", { Detection = { VISUAL = 1, OPTIC = 2, RADAR = 4, IRST = 8, RWR = 16, DLINK = 32 } })
    namespace(env, "AI", {
        Option = {
            Air = {
                id = { ROE = 0, REACTION_ON_THREAT = 1, RADAR_USING = 3, RTB_ON_OUT_OF_AMMO = 10, ECM_USING = 13 },
                val = {
                    ROE = {
                        WEAPON_FREE = 0,
                        OPEN_FIRE_WEAPON_FREE = 1,
                        OPEN_FIRE = 2,
                        RETURN_FIRE = 3,
                        WEAPON_HOLD = 4,
                    },
                    RADAR_USING = {
                        NEVER = 0,
                        FOR_ATTACK_ONLY = 1,
                        FOR_SEARCH_IF_REQUIRED = 2,
                        FOR_CONTINUOUS_SEARCH = 3,
                    },
                    ECM_USING = {
                        NEVER_USE = 0,
                        USE_IF_ONLY_LOCK_BY_RADAR = 1,
                        USE_IF_DETECTED_LOCK_BY_RADAR = 2,
                        ALWAYS_USE = 3,
                    },
                },
            },
            Ground = {
                id = { ROE = 0, ALARM_STATE = 9 },
                val = {
                    ROE = { OPEN_FIRE = 2, RETURN_FIRE = 3, WEAPON_HOLD = 4 },
                    ALARM_STATE = { AUTO = 0, GREEN = 1, RED = 2 },
                },
            },
        },
    })

    -- Units and groups

    ---Make every method except the `allowed` ones raise an error after the object
    ---dies, as DCS does. Scripts must check `isExist` before they use an object.
    ---@param object MockUnit|MockGroup
    ---@param label string
    ---@param allowed table<string, true>
    local function failWhenDead(object, label, allowed)
        for name, method in pairs(object) do
            if type(method) == "function" and not allowed[name] then
                object[name] = function(self, ...)
                    if not self:isExist() then
                        error(label .. " doesn't exist: " .. name, 2)
                    end
                    return method(self, ...)
                end
            end
        end
    end

    ---Create a Controller that records tasks and commands on the group record.
    ---@param record MockGroupRecord
    ---@return MockController controller
    local function newController(record)
        ---@class MockController: Controller
        local controller = {}
        function controller:setTask(task)
            record.tasks[#record.tasks + 1] = task
        end

        function controller:pushTask(task)
            record.tasks[#record.tasks + 1] = task
        end

        function controller:resetTask()
            record.tasks = {}
        end

        function controller:hasTask()
            return #record.tasks > 0
        end

        function controller:setCommand(command)
            record.commands[#record.commands + 1] = command
        end

        function controller:setOption(id, value)
            record.options[id] = value
        end

        function controller:setOnOff(on)
            record.on = on
        end

        function controller:knowTarget() end

        function controller:getDetectedTargets()
            local targets = {}
            for _, object in ipairs(env.detections[record.name] or {}) do
                targets[#targets + 1] = { object = object, visible = true, distance = true }
            end
            return targets
        end

        return controller
    end

    ---Create a Unit object backed by a unit record.
    ---@param unitRecord MockUnitRecord
    ---@param groupRecord MockGroupRecord
    ---@return MockUnit unit
    local function newUnit(unitRecord, groupRecord)
        ---@class MockUnit: Unit
        ---@field record MockUnitRecord
        local unit = { record = unitRecord }
        function unit:getName()
            return unitRecord.name
        end

        function unit:getTypeName()
            return unitRecord.type
        end

        function unit:getID()
            return unitRecord.unitID
        end

        function unit:isExist()
            return unitRecord.alive and groupRecord.alive
        end

        function unit:isActive()
            return groupRecord.active
        end

        function unit:getPoint()
            return { x = unitRecord.x, y = unitRecord.alt, z = unitRecord.z }
        end

        function unit:getPosition()
            local h = unitRecord.heading
            return {
                p = self:getPoint(),
                x = { x = math.cos(h), y = 0, z = math.sin(h) },
                y = { x = 0, y = 1, z = 0 },
                z = { x = -math.sin(h), y = 0, z = math.cos(h) },
            }
        end

        function unit:getVelocity()
            return { x = unitRecord.vx, y = 0, z = unitRecord.vz }
        end

        function unit:getGroup()
            return groupRecord.object
        end

        function unit:getCoalition()
            return groupRecord.side
        end

        function unit:getCountry()
            return groupRecord.countryID
        end

        function unit:getLife()
            return unitRecord.life
        end

        function unit:getLife0()
            return DEFAULT_LIFE
        end

        function unit:getPlayerName()
            return unitRecord.playerName
        end

        function unit:inAir()
            return unitRecord.inAir
        end

        function unit:getDesc()
            return { category = groupRecord.unitCategory, typeName = unitRecord.type }
        end

        function unit:getCategory()
            return Object.Category.UNIT
        end

        function unit:getController()
            return groupRecord.controller
        end

        function unit:enableEmission(on)
            unitRecord.emission = on
        end

        function unit:destroy()
            env.killUnit(unitRecord.name)
        end

        -- Death events pass a dead unit, whose name can usually still be read
        failWhenDead(unit, "Unit", { isExist = true, getName = true })
        return unit
    end

    local UNIT_CATEGORY_BY_GROUP = { [0] = 0, [1] = 1, [2] = 2, [3] = 3 }

    ---Create a group from a mission-format group table. Used by
    ---coalition.addGroup and by the mission file loader.
    ---@param countryID number
    ---@param category number Group.Category
    ---@param data table Mission-format group table
    ---@param extra? { lateActivation?: boolean, fromMission?: boolean }
    ---@return MockGroup group
    function env.addGroup(countryID, category, data, extra)
        extra = extra or {}
        ---State of a mock group. Tests read and change it directly.
        ---@class MockGroupRecord
        ---@field controller MockController
        ---@field object MockGroup
        ---@field emission boolean? Set by enableEmission. nil until called
        ---@field on boolean? Set by Controller.setOnOff
        local record = {
            name = data.name,
            groupID = data.groupId or newObjectID(),
            data = data,
            countryID = countryID,
            category = category,
            unitCategory = UNIT_CATEGORY_BY_GROUP[category],
            side = BLUE_COUNTRIES[countryID] and 2 or 1,
            alive = true,
            active = not extra.lateActivation,
            fromMission = extra.fromMission or false,
            spawnTime = env.now,
            emission = nil,
            tasks = {},
            commands = {},
            options = {},
            units = {},
        }
        record.controller = newController(record)

        ---@class MockGroup: Group
        ---@field record MockGroupRecord
        local group = { record = record }
        record.object = group

        local isGround = category == Group.Category.GROUND
        for _, u in ipairs(data.units) do
            ---State of a mock unit. Tests read and change it directly.
            ---@class MockUnitRecord
            ---@field object MockUnit
            ---@field playerName string?
            ---@field emission boolean? Set by enableEmission. nil until called
            local unitRecord = {
                name = u.name,
                type = u.type,
                unitID = u.unitId or newObjectID(),
                x = u.x,
                z = u.y,
                alt = u.alt or isGround and env.heightAt(u.x, u.y) or 0,
                heading = u.heading or 0,
                vx = 0,
                vz = 0,
                life = DEFAULT_LIFE,
                alive = true,
                inAir = false,
                skill = u.skill,
            }
            unitRecord.object = newUnit(unitRecord, record)
            record.units[#record.units + 1] = unitRecord
            env.unitsByName[u.name] = unitRecord
        end

        function group:getName()
            return record.name
        end

        function group:getID()
            return record.groupID
        end

        -- A group stops existing when its last unit dies. A group that spawned
        -- with no units exists until it is destroyed.
        function group:isExist()
            if not record.alive then
                return false
            end
            for _, unitRecord in ipairs(record.units) do
                if unitRecord.alive then
                    return true
                end
            end
            return #record.units == 0
        end

        function group:getCoalition()
            return record.side
        end

        function group:getCategory()
            return record.category
        end

        function group:getController()
            return record.controller
        end

        -- Like DCS, only live units are returned
        function group:getUnits()
            local units = {}
            for _, unitRecord in ipairs(record.units) do
                if unitRecord.alive then
                    units[#units + 1] = unitRecord.object
                end
            end
            return units
        end

        function group:getUnit(index)
            return self:getUnits()[index]
        end

        function group:getSize()
            return #self:getUnits()
        end

        function group:activate()
            record.active = true
        end

        function group:enableEmission(on)
            record.emission = on
        end

        function group:destroy()
            record.alive = false
            env.groupsByName[record.name] = nil
            for _, unitRecord in ipairs(record.units) do
                env.unitsByName[unitRecord.name] = nil
            end
        end

        failWhenDead(group, "Group", { isExist = true })
        env.groups[#env.groups + 1] = record
        env.groupsByName[record.name] = record
        return group
    end

    ---Mark a unit dead. Fires no event.
    ---@param name string
    function env.killUnit(name)
        local unitRecord = env.unitsByName[name]
        assert(unitRecord, "no unit named " .. name)
        unitRecord.alive = false
        unitRecord.life = 0
        env.unitsByName[name] = nil
    end

    ---@param name string
    ---@param life number
    function env.setUnitLife(name, life)
        env.unitsByName[name].life = life
    end

    ---@return MockGroupRecord[] records Groups created by scripts (not loaded from the mission file)
    function env.spawnedGroups()
        local result = {}
        for _, record in ipairs(env.groups) do
            if not record.fromMission then
                result[#result + 1] = record
            end
        end
        return result
    end

    ---Load every group placed in a mission file. Scripts see the mission
    ---table as env.mission, as in DCS.
    ---@param path string Path to the `mission` file
    ---@return table mission
    function env.loadMission(path)
        local chunk = assert(loadfile(path))
        local sandbox = {}
        setfenv(chunk, sandbox)
        chunk()
        local mission = assert(sandbox.mission, "no mission table in " .. path)
        rawset(_G.env, "mission", mission)
        local categories = { plane = 0, helicopter = 1, vehicle = 2, ship = 3 }
        for _, side in pairs(mission.coalition) do
            for _, countryData in ipairs(side.country or {}) do
                for key, category in pairs(categories) do
                    if countryData[key] then
                        for _, groupData in ipairs(countryData[key].group) do
                            env.addGroup(countryData.id, category, groupData, {
                                lateActivation = groupData.lateActivation,
                                fromMission = true,
                            })
                        end
                    end
                end
            end
        end
        return mission
    end

    ---Add a client aircraft at DCS (x, z), in the air unless alt is at or
    ---below terrain height.
    ---@param name string Group, unit, and player name
    ---@param x number
    ---@param z number
    ---@param playerOptions? { countryID?: number, type?: string, alt?: number }
    ---@return MockUnitRecord unitRecord
    function env.addPlayer(name, x, z, playerOptions)
        playerOptions = playerOptions or {}
        local group = env.addGroup(playerOptions.countryID or 80, 0, {
            name = name,
            groupId = newObjectID(),
            units = { { name = name, type = playerOptions.type or "F-16C_50", x = x, y = z } },
        }, { fromMission = true })
        local unitRecord = group.record.units[1]
        unitRecord.alt = playerOptions.alt or 6000
        unitRecord.inAir = unitRecord.alt > env.heightAt(x, z)
        unitRecord.playerName = name
        env.players[#env.players + 1] = unitRecord
        return unitRecord
    end

    ---Remove a player and destroy its group.
    ---@param unitRecord MockUnitRecord Returned by `env.addPlayer`
    function env.removePlayer(unitRecord)
        for i, p in ipairs(env.players) do
            if p == unitRecord then
                table.remove(env.players, i)
                break
            end
        end
        env.groupsByName[unitRecord.name].object:destroy()
    end

    ---Create a weapon in flight. Fire it with env.fireEvent(S_EVENT_SHOT).
    ---@param spec { x: number, z: number, alt?: number, vx?: number, vz?: number, type?: string, guidance?: number, side?: number }
    ---@return MockWeapon weapon
    function env.makeWeapon(spec)
        local w = {
            alive = true,
            x = spec.x,
            z = spec.z,
            alt = spec.alt or 5000,
            vx = spec.vx or 0,
            vz = spec.vz or 0,
        }
        ---@class MockWeapon: Weapon
        ---@field record { alive: boolean, x: number, z: number, alt: number, vx: number, vz: number }
        local weapon = { record = w }
        function weapon:isExist()
            return w.alive
        end

        function weapon:getTypeName()
            return spec.type or "AGM_88"
        end

        function weapon:getDesc()
            return { guidance = spec.guidance, category = Weapon.Category.MISSILE }
        end

        function weapon:getPoint()
            return { x = w.x, y = w.alt, z = w.z }
        end

        function weapon:getVelocity()
            return { x = w.vx, y = 0, z = w.vz }
        end

        function weapon:getCategory()
            return Object.Category.WEAPON
        end

        function weapon:getCoalition()
            return spec.side or coalition.side.BLUE
        end

        return weapon
    end

    ---Pass an event to every handler added with world.addEventHandler.
    ---@param event table
    function env.fireEvent(event)
        event.time = event.time or env.now
        for _, handler in ipairs(env.eventHandlers) do
            handler:onEvent(event)
        end
    end

    ---@param name string
    ---@return MockUnit? unit nil if there is no live unit with the name
    function env.unitObject(name)
        return env.unitsByName[name] and env.unitsByName[name].object
    end

    ---@param name string
    ---@return MockGroup? group nil if there is no live group with the name
    function env.groupObject(name)
        local record = env.groupsByName[name]
        return record and record.object:isExist() and record.object or nil
    end

    ---@param pattern string Lua pattern
    ---@return boolean found True if any env.info, env.warning, or env.error line matches
    function env.logContains(pattern)
        for _, line in ipairs(env.log) do
            if line:find(pattern) then
                return true
            end
        end
        return false
    end

    ---Find log lines from Logging with an event name.
    ---@param event string Event, such as `"target skipped"`
    ---@param text? string Plain text that the line must also contain, such as `"index":4`
    ---@return string[] lines Matching lines, in log order
    function env.logEvents(event, text)
        local eventField = '"event":"' .. event .. '"'
        local matches = {}
        for _, line in ipairs(env.log) do
            local hasEvent = line:find(eventField, 1, true) ~= nil
            local hasText = text == nil or line:find(text, 1, true) ~= nil
            if hasEvent and hasText then
                matches[#matches + 1] = line
            end
        end
        return matches
    end

    ---@param event string Event name
    ---@param text? string Plain text that the line must also contain
    ---@return boolean found True if Logging wrote a line with the event
    function env.logHasEvent(event, text)
        return #env.logEvents(event, text) > 0
    end

    -- Singletons

    coalition.addGroup = function(countryID, category, data)
        return env.addGroup(countryID, category, data)
    end
    coalition.getPlayers = function(side)
        local result = {}
        for _, p in ipairs(env.players) do
            local record = env.groupsByName[p.name]
            if record and record.side == side and p.alive then
                result[#result + 1] = p.object
            end
        end
        return result
    end
    coalition.getGroups = function(side, category)
        local result = {}
        for _, record in ipairs(env.groups) do
            if record.alive and record.side == side and (category == nil or record.category == category) then
                result[#result + 1] = record.object
            end
        end
        return result
    end
    -- Records each static in env.statics as { countryID, data }
    coalition.addStaticObject = function(countryID, data)
        env.statics[#env.statics + 1] = { countryID = countryID, data = data }
        ---@class MockStaticObject: StaticObject
        local static = {}
        function static:getName()
            return data.name
        end

        function static:isExist()
            return true
        end

        return static
    end

    Group.getByName = function(name)
        return env.groupObject(name)
    end
    Unit.getByName = function(name)
        return env.unitObject(name)
    end

    -- Enough of the real map to test stocking and restricting weapons: each
    -- item category, a gun shell, an aircraft, and weapons from every era
    local RESOURCE_MAP = {
        ["F-16C_50"] = { 1, 1, 1, 275 },
        ["weapons.shells.M61_20_HE"] = { 0, 0, 0, 0 },
        ["weapons.adapters.lau-88"] = { 4, 15, 47, 1 },
        ["weapons.containers.LANTIRN"] = { 4, 15, 44, 2 },
        ["weapons.droptanks.F15-PTB"] = { 1, 3, 43, 3 },
        ["weapons.bombs.Mk_82"] = { 4, 5, 9, 4 },
        ["weapons.bombs.GBU_38"] = { 4, 5, 36, 5 },
        ["weapons.nurs.C_8"] = { 4, 7, 33, 6 },
        ["weapons.missiles.AIM-7E"] = { 4, 4, 7, 7 },
        ["weapons.missiles.AIM_9"] = { 4, 4, 7, 8 },
        ["weapons.missiles.AIM_120C"] = { 4, 4, 7, 9 },
        ["weapons.missiles.AGR_20A"] = { 4, 4, 8, 10 },
    }
    namespace(env, "Warehouse", {
        getResourceMap = function()
            return RESOURCE_MAP
        end,
    })

    ---@param entry table Entry of the `warehouses` file
    ---@return MockWarehouse
    local function newWarehouse(entry)
        local UNLIMITED_COUNT = 2 ^ 30
        local counts = {}
        ---@class MockWarehouse: Warehouse
        local warehouse = {}
        function warehouse:getItemCount(item)
            return entry.unlimitedMunitions and UNLIMITED_COUNT or counts[item] or 0
        end

        -- No effect on unlimited munitions
        function warehouse:setItem(item, count)
            counts[item] = count
        end

        return warehouse
    end

    local airbaseObjects = {}
    for _, a in ipairs(AIRBASES) do
        ---@class MockAirbase: Airbase
        local airbase = {}
        local warehouse = newWarehouse(options.airports[a.id] or { unlimitedMunitions = true })
        function airbase:getWarehouse()
            return warehouse
        end

        function airbase:getName()
            return a.name
        end

        function airbase:getID()
            return a.id
        end

        function airbase:getCoalition()
            local airport = options.airports[a.id]
            local side = airport and airport.coalition or "NEUTRAL"
            return coalition.side[side]
        end

        function airbase:getPoint()
            return { x = a.x, y = env.heightAt(a.x, a.z), z = a.z }
        end

        airbaseObjects[#airbaseObjects + 1] = airbase
    end
    local shipAirbases = {}

    ---@param name string Unit name
    ---@return Airbase? airbase nil if the unit is not a ship with a warehouse
    local function shipAirbase(name)
        local ship = env.unitsByName[name]
        local entry = ship and options.shipWarehouses[ship.unitID]
        if entry and not shipAirbases[name] then
            local warehouse = newWarehouse(entry)
            shipAirbases[name] = {
                getName = function()
                    return name
                end,
                getWarehouse = function()
                    return warehouse
                end,
            }
        end
        return shipAirbases[name]
    end
    namespace(env, "Airbase", {
        getByName = function(name)
            for _, airbase in ipairs(airbaseObjects) do
                if airbase:getName() == name then
                    return airbase
                end
            end
            return shipAirbase(name)
        end,
    })

    namespace(env, "land", {
        SurfaceType = { LAND = 1, SHALLOW_WATER = 2, WATER = 3, ROAD = 4, RUNWAY = 5 },
        getHeight = function(p)
            return env.heightAt(p.x, p.y)
        end,
        getSurfaceType = function(p)
            return env.surfaceAt(p.x, p.y)
        end,
        getClosestPointOnRoads = function(roadType, x, y)
            assert(roadType == "roads", "the mock has no " .. tostring(roadType) .. " network")
            local roadX, roadY = terrain:closestRoadPoint(x, y)
            return roadX, roadY
        end,
        isVisible = function()
            return true
        end,
    })

    ---@param x number
    ---@param z number
    ---@return MockBuilding
    local function newBuilding(x, z)
        ---@class MockBuilding: SceneryObject
        local building = {}
        function building:getPoint()
            return { x = x, y = env.heightAt(x, z), z = z }
        end

        function building:getCategory()
            return Object.Category.SCENERY
        end

        return building
    end

    namespace(env, "world", {
        event = {
            S_EVENT_SHOT = 1,
            S_EVENT_HIT = 2,
            S_EVENT_TAKEOFF = 3,
            S_EVENT_LAND = 4,
            S_EVENT_CRASH = 5,
            S_EVENT_EJECTION = 6,
            S_EVENT_DEAD = 8,
            S_EVENT_BIRTH = 15,
            S_EVENT_UNIT_LOST = 30,
        },
        VolumeType = { SEGMENT = 0, BOX = 1, SPHERE = 2, PYRAMID = 3 },
        addEventHandler = function(handler)
            env.eventHandlers[#env.eventHandlers + 1] = handler
        end,
        removeEventHandler = function(handler)
            for i, h in ipairs(env.eventHandlers) do
                if h == handler then
                    table.remove(env.eventHandlers, i)
                    return
                end
            end
        end,
        -- Finds only buildings, in a sphere. Ignores their height.
        searchObjects = function(category, volume, handler)
            assert(category == Object.Category.SCENERY, "the mock only searches for scenery")
            assert(volume.id == world.VolumeType.SPHERE, "the mock only searches spheres")
            local center, radius = volume.params.point, volume.params.radius
            for _, building in ipairs(terrain:buildingsNear(center.x, center.z, radius)) do
                local keepSearching = handler(newBuilding(building.x, building.z))
                if not keepSearching then
                    return
                end
            end
        end,
        getAirbases = function()
            return airbaseObjects
        end,
    })

    namespace(env, "atmosphere", {
        getWind = function()
            return { x = env.wind.x, y = 0, z = env.wind.z }
        end,
    })

    namespace(env, "coord", {
        LOtoLL = function(p)
            local lat, lon = terrain:toLatLon(p.x, p.z)
            return lat, lon, p.y
        end,
        LLtoLO = function(lat, lon, alt)
            local x, z = terrain:fromLatLon(lat, lon)
            return { x = x, y = alt or 0, z = z }
        end,
        LLtoMGRS = function(lat, lon)
            return terrain.toMGRS(lat, lon)
        end,
    })

    ---Record an F10 menu item. The item table is also its path.
    ---@param path table
    ---@return table path
    local function addMenu(path)
        env.menus[#env.menus + 1] = path
        return path
    end

    ---@param path table Returned by addMenu
    local function removeMenu(path)
        for i, m in ipairs(env.menus) do
            if m == path then
                table.remove(env.menus, i)
                return
            end
        end
    end
    namespace(env, "missionCommands", {
        addSubMenuForCoalition = function(_, name, parent)
            return addMenu({ name = name, parent = parent })
        end,
        addCommandForCoalition = function(_, name, parent, fn, arg)
            return addMenu({ name = name, parent = parent, fn = fn, arg = arg })
        end,
        removeItemForCoalition = function(_, path)
            removeMenu(path)
        end,
        addSubMenuForGroup = function(groupID, name, parent)
            return addMenu({ groupID = groupID, name = name, parent = parent })
        end,
        addCommandForGroup = function(groupID, name, parent, fn, arg)
            return addMenu({ groupID = groupID, name = name, parent = parent, fn = fn, arg = arg })
        end,
        removeItemForGroup = function(_, path)
            removeMenu(path)
        end,
    })

    ---Find an F10 menu command by name and run it. Raises an error if there is none.
    ---@param name string
    function env.runMenu(name)
        for _, m in ipairs(env.menus) do
            if m.name == name and m.fn then
                m.fn(m.arg)
                return
            end
        end
        error("no menu command named " .. name)
    end

    ---@param text string
    local function message(text)
        env.messages[#env.messages + 1] = text
    end

    ---Returns a trigger.action drawing function that records its arguments.
    ---@param kind string Drawing kind, such as "circle"
    ---@return fun(...)
    local function draw(kind)
        return function(...)
            env.drawings[#env.drawings + 1] = { kind = kind, args = { ... } }
        end
    end
    namespace(env, "trigger", {
        action = {
            outText = message,
            outTextForCoalition = function(_, text)
                message(text)
            end,
            outTextForGroup = function(_, text)
                message(text)
            end,
            markToAll = function(id, text, pos)
                env.markers[#env.markers + 1] = { id = id, text = text, pos = pos }
            end,
            markToCoalition = function(id, text, pos)
                env.markers[#env.markers + 1] = { id = id, text = text, pos = pos }
            end,
            -- Marks and drawings share one ID space; drawings take the ID second
            removeMark = function(id)
                for i, m in ipairs(env.markers) do
                    if m.id == id then
                        table.remove(env.markers, i)
                        return
                    end
                end
                for i, d in ipairs(env.drawings) do
                    if d.args[2] == id then
                        table.remove(env.drawings, i)
                        return
                    end
                end
            end,
            radioTransmission = function(file, position, modulation, loop, frequency, power, name)
                env.transmissions[#env.transmissions + 1] = {
                    file = file,
                    position = position,
                    modulation = modulation,
                    loop = loop,
                    frequency = frequency,
                    power = power,
                    name = name,
                    time = env.now,
                }
            end,
            circleToAll = draw("circle"),
            lineToAll = draw("line"),
            arrowToAll = draw("arrow"),
            textToAll = draw("text"),
            setUserFlag = function(flag, value)
                env.flags[flag] = value
            end,
        },
        misc = {
            getUserFlag = function(flag)
                return env.flags[flag] or 0
            end,
        },
    })

    return env
end

return Mock
