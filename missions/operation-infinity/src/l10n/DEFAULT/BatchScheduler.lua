-- Guard against multiple script loads
if _G.BatchSchedulerLoaded then
    env.info("[BatchScheduler] Script already loaded, skipping")
    return
end
_G.BatchSchedulerLoaded = true

---Time-budgeted work processing to avoid triggering DCS Antifreeze.
BatchScheduler = {}

BatchScheduler.config = {
    frameBudgetMs = 1, -- Max milliseconds per frame
    minItems = 1, -- Always process at least 1 item
}

local NEXT_FRAME_MS = 1
local NEXT_FRAME_SECONDS = NEXT_FRAME_MS / 1000
local log = Logging:create("BatchScheduler")

---@param fn function
local function scheduleNextFrame(fn)
    timer.scheduleFunction(fn, nil, timer.getTime() + NEXT_FRAME_SECONDS)
end

---Process array items within the frame budget, yielding between frames.
---
---`params.callback` is called for each item. `params.onComplete` is called when
---all items are processed. `params.context` is passed to both.
---@param params { array: any[], callback: fun(item: any, index: integer, context: table), onComplete?: fun(context: table), context?: table }
function BatchScheduler:processArray(params)
    local array = params.array
    local callback = params.callback
    local onComplete = params.onComplete
    local context = params.context or {}
    local index = 1
    local total = #array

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
        local startTime = timer.getTime() * 1000 -- Current time in ms
        local budgetMs = BatchScheduler.config.frameBudgetMs
        local itemsProcessed = 0

        while index <= total do
            callback(array[index], index, context)
            index = index + 1
            itemsProcessed = itemsProcessed + 1

            -- Check time budget (but always process at least minItems)
            local elapsed = (timer.getTime() * 1000) - startTime
            if itemsProcessed >= BatchScheduler.config.minItems and elapsed >= budgetMs then
                break
            end
        end

        if index <= total then
            return timer.getTime() + NEXT_FRAME_SECONDS -- Next frame
        else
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
---`params.onComplete` is called when all steps complete. `params.onError` is called
---when a step passes an error to `done`; without it, the error is logged.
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

        ---Passed to the step. Schedules the next step, or stops the sequence
        ---if err is set.
        ---@param err? any
        local function done(err)
            if err then
                if onError then
                    onError(err, step.name, context)
                else
                    log("Error in step " .. step.name .. ": " .. tostring(err))
                end
                return
            end
            scheduleNextFrame(runNextStep)
        end

        step.fn(context, done)
    end

    scheduleNextFrame(runNextStep)
end

env.info("[BatchScheduler] Loaded successfully")
