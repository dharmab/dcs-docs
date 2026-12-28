local Mock = require("dcs_mock")
local TerrainModel = require("terrain_model")

---Loads the mission scripts into a fresh mock DCS environment, and provides
---a minimal test runner.
local Harness = {}

local testsDir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
local missionDir = testsDir .. "/../src"
local scriptsDir = missionDir .. "/l10n/DEFAULT"

-- Same order as the "Load Mission Scripts" trigger
Harness.scripts = {
    "Logging",
    "Measure",
    "IDs",
    "Names",
    "MissionFile",
    "Tasks",
    "Spatial",
    "Scenarios",
    "BatchScheduler",
    "TerrainData",
    "Terrain",
    "UnitTemplates",
    "Formations",
    "Virtualization",
    "IADS",
    "AirIntercept",
    "BattlefieldGeneration",
    "CarrierOps",
    "OperationInfinity",
}

-- Starts in variants.json, by the scenario each selects in Scenarios.lua, with
-- the name of the mission directory build_variants.py writes for it
local VARIANT_NAMES = {
    Krymsk = "Operation Infinity - Krymsk - Day Partly Cloudy",
    Vaziani = "Operation Infinity - Vaziani - Day Partly Cloudy",
    Batumi = "Operation Infinity - Batumi - Day Partly Cloudy",
}
Harness.starts = { "Krymsk", "Vaziani", "Batumi" }

local variantsDir = testsDir .. "/../build/variants"

---Names of the Lua files in `Harness.scriptsDir`, sorted. run.py sets this,
---because Lua cannot list a directory.
---@type string[]
Harness.scriptFiles = {}

---Get the mission directory of a start, as build_variants.py builds it. run.py
---builds the variants before the tests. The start's scripts are the same files
---as in `Harness.scriptsDir`.
---@param start string Key in VARIANT_NAMES
---@return string dir
function Harness.variantDir(start)
    return variantsDir .. "/" .. VARIANT_NAMES[start]
end

---Load a DCS data file, such as `mission`, that assigns one global table.
---@param path string
---@param name string Global the file assigns
---@return table
function Harness.loadDataFile(path, name)
    local chunk = assert(loadfile(path))
    local sandbox = {}
    setfenv(chunk, sandbox)
    chunk()
    return assert(sandbox[name], "no " .. name .. " table in " .. path)
end

Harness.missionDir = missionDir
Harness.scriptsDir = scriptsDir

-- Built on first use and shared by every test; it is read-only
local terrain

-- Globals that Scripts/MissionScripting.lua sets to nil before mission
-- scripts run (docs/scripting/simulator-scripting-engine.md)
local sanitizedGlobals = { "io", "lfs", "os", "require", "loadlib", "package" }
local sanitized = {}
for _, name in ipairs(sanitizedGlobals) do
    sanitized[name] = true
end

---Create the global table for mission scripts: a copy of _G, which by then
---contains the mock, minus the sanitized globals. Test code keeps the full
---standard library and reads the scripts' globals through _G's __index.
---@return table scriptEnv
local function newScriptEnvironment()
    local scriptEnv = {}
    for k, v in pairs(_G) do
        if not sanitized[k] then
            scriptEnv[k] = v
        end
    end
    scriptEnv._G = scriptEnv
    setmetatable(_G, { __index = scriptEnv })
    return scriptEnv
end

local baselineGlobals = {}
for k in pairs(_G) do
    baselineGlobals[k] = true
end

---Remove every global created since the harness loaded: mock namespaces,
---script modules, and the scripts' "already loaded" guards.
local function resetGlobals()
    local extra = {}
    for k in pairs(_G) do
        if not baselineGlobals[k] then
            extra[#extra + 1] = k
        end
    end
    for _, k in ipairs(extra) do
        _G[k] = nil
    end
end

---Load the mission into a fresh environment and return the mock state.
---
---`options.seed` is the math.randomseed value (default 1). `options.quiet` keeps
---env.info output out of the console (default true). `options.start` is the
---start in variants.json whose mission to load (default "Krymsk"). All options
---are passed to `Mock.install`, with `options.terrain` set to the shared terrain
---model and `options.airports` to the airfields in the `warehouses` file.
---@param options? table
---@return MockEnv env Mock state returned by `Mock.install`
function Harness.load(options)
    options = options or {}
    resetGlobals()
    math.randomseed(options.seed or 1)
    terrain = terrain or TerrainModel.new(dofile(testsDir .. "/mock_terrain.lua"))
    options.terrain = terrain
    local dir = Harness.variantDir(options.start or "Krymsk")
    options.airports = Harness.loadDataFile(dir .. "/warehouses", "warehouses").airports
    local env = Mock.install(options)
    env.mission = env.loadMission(dir .. "/mission")
    local scriptEnv = newScriptEnvironment()
    for _, name in ipairs(Harness.scripts) do
        local chunk = assert(loadfile(scriptsDir .. "/" .. name .. ".lua"))
        setfenv(chunk, scriptEnv)
        chunk()
    end
    return env
end

---Choose difficulty, era, and playtime, optionally forcing the region, and run
---generation to completion.
---@param env table Mock state returned by `Harness.load`
---@param difficulty string
---@param playtime string
---@param regionKey? string Key in `OperationInfinity.config.aerodromeRegions`
---@param era? Era Default "Eighties"
function Harness.generate(env, difficulty, playtime, regionKey, era)
    if regionKey then
        -- Airbase positions were resolved at init, so only region selection
        -- still reads the region list
        local regions = OperationInfinity.config.aerodromeRegions
        OperationInfinity.config.aerodromeRegions = { [regionKey] = regions[regionKey] }
    end
    OperationInfinity:selectDifficulty(difficulty)
    OperationInfinity:selectEra(era or "Eighties")
    OperationInfinity:selectPlaytime(playtime)
    env.advance(600)
end

---List every region and playtime combination offered from every start, sorted
---by region and playtime within a start.
---@return { start: string, region: string, playtime: string }[]
function Harness.regionPlaytimes()
    local combos = {}
    for _, start in ipairs(Harness.starts) do
        Harness.load({ start = start })
        local regionKeys = {}
        for regionKey in pairs(OperationInfinity.config.aerodromeRegions) do
            regionKeys[#regionKeys + 1] = regionKey
        end
        table.sort(regionKeys)
        for _, regionKey in ipairs(regionKeys) do
            for _, playtime in ipairs(OperationInfinity.config.aerodromeRegions[regionKey].playtimes) do
                combos[#combos + 1] = { start = start, region = regionKey, playtime = playtime }
            end
        end
    end
    return combos
end

---@param path string
---@return string content
function Harness.readFile(path)
    local file = assert(io.open(path, "r"))
    local content = file:read("*a")
    file:close()
    return content
end

-- Tests registered by the test file that is running
local tests = {}

---Register a test. `Harness.run` runs it after loading the test file.
---@param name string
---@param fn fun() Fails the test by raising an error
function Harness.test(name, fn)
    tests[#tests + 1] = { name = name, fn = fn }
end

---Format a value for an assertion message. Strings are quoted.
---@param value any
---@return string
local function describe(value)
    if type(value) == "string" then
        return string.format("%q", value)
    end
    return tostring(value)
end

---Raise an error unless `actual == expected`.
---@param actual any
---@param expected any
---@param message? string
function Harness.eq(actual, expected, message)
    if actual ~= expected then
        error(
            (message and (message .. ": ") or "") .. "expected " .. describe(expected) .. ", got " .. describe(actual),
            2
        )
    end
end

---Raise an error unless `actual` is a number within `tolerance` of `expected`.
---@param actual any
---@param expected number
---@param tolerance number
---@param message? string
function Harness.near(actual, expected, tolerance, message)
    if type(actual) ~= "number" or math.abs(actual - expected) > tolerance then
        error(
            (message and (message .. ": ") or "")
            .. "expected "
            .. describe(expected)
            .. " +/- "
            .. tolerance
            .. ", got "
            .. describe(actual),
            2
        )
    end
end

---Raise an error unless `value` is truthy.
---@param value any
---@param message? string
function Harness.ok(value, message)
    if not value then
        error(message or "expected a truthy value", 2)
    end
end

---Get the error message and stack trace of a failed test, without the stack
---frames of the test runner.
---@param err any
---@return string
local function traceback(err)
    local trace = debug.traceback(tostring(err), 2)
    local runnerFrames = trace:find("\n%s*%[C%]: in function 'xpcall'")
    return runnerFrames and trace:sub(1, runnerFrames - 1) or trace
end

---Run the tests in each file and exit non-zero on failure. Prints one line per
---file, then the details of every failed test.
---@param files string[] Test file paths
function Harness.run(files)
    -- Show each file name while its tests run, even when output is piped
    io.stdout:setvbuf("no")

    local passed = 0
    local failures = {}
    local runStart = os.clock()
    for _, path in ipairs(files) do
        local file = path:match("([^/]+)$")
        io.write(string.format("%-28s", file))
        local fileStart = os.clock()
        tests = {}
        dofile(path)

        local fileFailed = 0
        for _, t in ipairs(tests) do
            local ok, err = xpcall(t.fn, traceback)
            if ok then
                passed = passed + 1
            else
                fileFailed = fileFailed + 1
                failures[#failures + 1] = { file = file, name = t.name, err = err }
            end
        end

        local failedText = fileFailed > 0 and string.format(", %d FAILED", fileFailed) or ""
        local seconds = os.clock() - fileStart
        io.write(string.format("%4d passed%s (%.1fs)\n", #tests - fileFailed, failedText, seconds))
    end

    for _, failure in ipairs(failures) do
        io.write("\nFAIL ", failure.file, ": ", failure.name, "\n", failure.err, "\n")
    end

    io.write(string.format("\n%d passed, %d failed (%.1fs)\n", passed, #failures, os.clock() - runStart))
    resetGlobals()
    os.exit(#failures == 0 and 0 or 1)
end

return Harness
