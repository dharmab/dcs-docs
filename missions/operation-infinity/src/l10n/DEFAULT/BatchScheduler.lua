-- Batch scheduler
--
-- The simulation waits while a mission script runs, so a long task freezes the
-- game. This module divides long tasks into short calls with time between them:
-- battlefield generation, drawing the F10 map markings, and the periodic
-- check that spawns and despawns ground units near players. This keeps server
-- frame times stable. It also runs functions that repeat for the whole mission.

-- Guard against multiple script loads
if _G.BatchScheduler then
    Logging:create("BatchScheduler").info("script already loaded")
    return
end

---Splits long work into short calls so that it does not freeze the game.
---
---Work is split by item count, not by elapsed time. Mission scripts have no
---clock that advances during a call: timer.getTime() stays the same until the
---call returns, and DCS removes `os`.
BatchScheduler = {}

BatchScheduler.config = {
    -- Seconds of mission time between calls. DCS runs every call that is due in
    -- a frame, so this must be longer than a frame.
    callInterval = 0.05,
    -- Items in each call, unless processArray is given itemsPerCall
    itemsPerCall = 1,
}

local log = Logging:create("BatchScheduler")

---Schedule a function to run after `BatchScheduler.config.callInterval` seconds.
---@param fn function
local function scheduleNextCall(fn)
    timer.scheduleFunction(fn, nil, timer.getTime() + BatchScheduler.config.callInterval)
end

---Process array items a few at a time, with `config.callInterval` seconds
---between calls.
---
---`params.itemsPerCall` is the number of items in each call, by default
---`config.itemsPerCall`. Raise it only for cheap items.
---`params.callback` is called for each item. An error in the callback is
---logged and the remaining items are still processed. `params.onComplete` is
---called when all items are processed. `params.context` is passed to both.
---`params.name` identifies the batch in log lines.
---@param params { name: string, array: any[], callback: fun(item: any, index: integer, context: table), onComplete?: fun(context: table), context?: table, itemsPerCall?: integer }
function BatchScheduler:processArray(params)
    local array = params.array
    local callback = params.callback
    local onComplete = params.onComplete
    local context = params.context or {}
    local name = params.name
    local itemsPerCall = params.itemsPerCall or self.config.itemsPerCall
    local index = 1
    local total = #array
    local failed = 0
    local calls = 0

    if total == 0 then
        if onComplete then
            local ok, err = pcall(onComplete, context)
            if not ok then
                log.error("batch onComplete failed", { batch = name, reason = tostring(err) })
            end
        end
        return
    end

    ---Process the next items. Called by timer.scheduleFunction.
    ---@return number? nextTime Time of the next call, or nil when all items are processed
    local function processBatch()
        calls = calls + 1

        for _ = 1, math.min(itemsPerCall, total - index + 1) do
            local ok, err = pcall(callback, array[index], index, context)
            if not ok then
                failed = failed + 1
                log.error("batch item failed", {
                    batch = name,
                    index = index,
                    total = total,
                    reason = tostring(err),
                })
            end
            index = index + 1
        end

        if index <= total then
            return timer.getTime() + BatchScheduler.config.callInterval
        else
            log.debug("batch completed", {
                batch = name,
                total = total,
                failed = failed,
                calls = calls,
            })
            if onComplete then
                local ok, err = pcall(onComplete, context)
                if not ok then
                    log.error("batch onComplete failed", { batch = name, reason = tostring(err) })
                end
            end
            return nil
        end
    end

    scheduleNextCall(processBatch)
end

---Execute sequential async steps, with `config.callInterval` seconds between
---steps.
---
---Each step calls `done` when it finishes, or `done(err)` to stop the sequence.
---A step that raises an error also stops the sequence. Step failures are always
---logged, and `params.onError` is also called when provided. `params.onComplete`
---is called when all steps complete.
---`params.context` is passed to all steps and callbacks.
---@param params { steps: { name: string, fn: fun(context: table, done: fun(err?: any)) }[], onComplete?: fun(context: table), onError?: fun(err: any, stepName: string, context: table), context?: table }
function BatchScheduler:runSequence(params)
    local steps = params.steps
    local onComplete = params.onComplete
    local onError = params.onError
    local context = params.context or {}

    local stepIndex = 1

    ---Run the next step, or call onComplete if no steps remain. Called by
    ---timer.scheduleFunction.
    ---@return nil
    local function runNextStep()
        if stepIndex > #steps then
            if onComplete then
                local ok, err = pcall(onComplete, context)
                if not ok then
                    log.error("sequence onComplete failed", { reason = tostring(err) })
                end
            end
            return nil
        end

        local step = steps[stepIndex]
        stepIndex = stepIndex + 1
        log.debug("sequence step started", {
            step = step.name,
            index = stepIndex - 1,
            total = #steps,
        })

        local finished = false
        ---Passed to the step. Schedules the next step, or stops the sequence
        ---if err is set. Calls after the first are ignored.
        ---@param err? any
        local function done(err)
            if finished then
                return
            end
            finished = true
            if err then
                log.error("sequence step failed", {
                    step = step.name,
                    reason = tostring(err),
                })
                if onError then
                    local ok, onErr = pcall(onError, err, step.name, context)
                    if not ok then
                        log.error("sequence onError failed", { step = step.name, reason = tostring(onErr) })
                    end
                end
                return
            end
            scheduleNextCall(runNextStep)
        end

        local ok, err = pcall(step.fn, context, done)
        if not ok then
            done(err)
        end
    end

    scheduleNextCall(runNextStep)
end

---Call a function every `params.interval` seconds. An error in the function is
---logged and the loop continues. The loop ends when the function returns false.
---`params.firstDelay` is the number of seconds before the first call, by default
---`params.interval`. `params.name` identifies the loop in log lines, which
---`params.log` writes.
---@param params { name: string, log: Logger, interval: number, firstDelay?: number, fn: fun(): boolean? }
function BatchScheduler:repeatEvery(params)
    local interval = params.interval
    timer.scheduleFunction(function(_, time)
        local ok, result = pcall(params.fn)
        if not ok then
            params.log.error("loop failed", { loop = params.name, reason = tostring(result) })
        elseif result == false then
            return nil
        end
        return time + interval
    end, nil, timer.getTime() + (params.firstDelay or interval))
end

log.info("script loaded")
