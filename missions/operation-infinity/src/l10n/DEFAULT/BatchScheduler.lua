-- Frame budget scheduler
--
-- DCS halts a mission script that exceeds its time limit within a single
-- simulation frame. This module divides long tasks across many frames:
-- battlefield generation, drawing the F10 map markings, and the periodic
-- check that spawns and despawns ground units near players. This prevents
-- script termination and keeps server frame times stable.

-- Guard against multiple script loads
if _G.BatchSchedulerLoaded then
    Logging:create("BatchScheduler").info("script already loaded")
    return
end
_G.BatchSchedulerLoaded = true

---Time-budgeted work processing to avoid triggering DCS Antifreeze.
BatchScheduler = {}

BatchScheduler.config = {
    frameBudgetMs = 1, -- Max milliseconds per frame
    minItems = 1, -- Always process at least 1 item
}

local MS_PER_SECOND = 1000
local NEXT_FRAME_MS = 1
local NEXT_FRAME_SECONDS = NEXT_FRAME_MS / MS_PER_SECOND
local log = Logging:create("BatchScheduler")

---@param fn function
local function scheduleNextFrame(fn)
    timer.scheduleFunction(fn, nil, timer.getTime() + NEXT_FRAME_SECONDS)
end

---Process array items within the frame budget, yielding between frames.
---
---`params.callback` is called for each item. An error in the callback is
---logged and the remaining items are still processed. `params.onComplete` is
---called when all items are processed. `params.context` is passed to both.
---`params.name` identifies the batch in log lines.
---@param params { name: string, array: any[], callback: fun(item: any, index: integer, context: table), onComplete?: fun(context: table), context?: table }
function BatchScheduler:processArray(params)
    local array = params.array
    local callback = params.callback
    local onComplete = params.onComplete
    local context = params.context or {}
    local name = params.name
    local index = 1
    local total = #array
    local failed = 0
    local frames = 0

    if total == 0 then
        if onComplete then
            onComplete(context)
        end
        return
    end

    ---Process items until the frame budget is spent. Called by
    ---timer.scheduleFunction.
    ---@return number? nextTime Next frame, or nil when all items are processed
    local function processBatch()
        local startTime = timer.getTime() * MS_PER_SECOND
        local budgetMs = BatchScheduler.config.frameBudgetMs
        local itemsProcessed = 0
        frames = frames + 1

        while index <= total do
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
            itemsProcessed = itemsProcessed + 1

            -- Check time budget (but always process at least minItems)
            local elapsed = (timer.getTime() * MS_PER_SECOND) - startTime
            if itemsProcessed >= BatchScheduler.config.minItems and elapsed >= budgetMs then
                break
            end
        end

        if index <= total then
            return timer.getTime() + NEXT_FRAME_SECONDS -- Next frame
        else
            log.debug("batch completed", {
                batch = name,
                total = total,
                failed = failed,
                frames = frames,
            })
            if onComplete then
                onComplete(context)
            end
            return nil
        end
    end

    timer.scheduleFunction(processBatch, nil, timer.getTime() + NEXT_FRAME_SECONDS)
end

---Execute sequential async steps, one step per frame.
---
---Each step calls `done` when it finishes, or `done(err)` to stop the sequence.
---A step that raises an error also stops the sequence. `params.onComplete` is
---called when all steps complete. `params.onError` is called when a step fails;
---without it, the error is logged.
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
    local function runNextStep()
        if stepIndex > #steps then
            if onComplete then
                onComplete(context)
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
                    onError(err, step.name, context)
                end
                return
            end
            scheduleNextFrame(runNextStep)
        end

        local ok, err = pcall(step.fn, context, done)
        if not ok then
            done(err)
        end
    end

    scheduleNextFrame(runNextStep)
end

log.info("script loaded")
