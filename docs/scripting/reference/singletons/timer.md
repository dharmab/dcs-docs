# timer

The timer singleton contains functions that return mission time and schedule functions to run later.

## timer.getTime

```lua
number timer.getTime()
```

The `timer.getTime` function returns the mission time in seconds since the mission started. This value pauses when the simulation is paused. The precision is to three decimal places.

The value does not change while a script is running. Every call within one trigger action, event handler, or scheduled function returns the same time, so `timer.getTime` cannot measure how long a script takes.

**Returns:** The mission time as a number in seconds, such as `65.385`.

```lua
if timer.getTime() > 300 then
    startSecondWave()
end
```

## timer.getAbsTime

```lua
number timer.getAbsTime()
```

The `timer.getAbsTime` function returns the time of day as seconds since midnight on the mission date. Unlike `timer.getTime`, this value includes the mission start time offset.

**Returns:** The absolute time as a number in seconds since midnight.

```lua
if timer.getAbsTime() > 43200 then
    env.info("It's afternoon")
end
```

## timer.getTime0

```lua
number timer.getTime0()
```

The `timer.getTime0` function returns the mission's start time as seconds since midnight. This is the start time set in the Mission Editor.

**Returns:** The mission start time as absolute time in seconds since midnight.

```lua
local currentTimeOfDay = timer.getTime0() + timer.getTime()
local hours = math.floor(currentTimeOfDay / 3600) % 24
```

## timer.scheduleFunction

```lua
functionID timer.scheduleFunction(function callback, any argument, number runTime)
```

The `timer.scheduleFunction` function schedules a function to run at a specific mission time. The callback receives the provided argument and the scheduled time as its parameters. If the callback returns a number, the game reschedules it for that mission time. A function scheduled for a past time runs on the next simulation frame.

The game runs every call that is due in a frame, one after another. A callback that reschedules itself 1 ms ahead can run many times in one frame. To spread work across frames, reschedule by more than the length of a frame, such as `0.05` seconds.

**Parameters:**

- `callback` (function): The function to call. The function signature is `function(argument, time)`.
- `argument` (any): The value passed to the callback as its first parameter. Use a table to pass multiple values.
- `runTime` (number): The mission time in seconds when the function should run.

**Returns:** A function ID that can be used with `timer.removeFunction` or `timer.setFunctionTime`.

```lua
local function periodicCheck(_, time)
    local aliveCount = countAliveUnits()
    env.info("Alive units: " .. aliveCount)
    return time + 30
end

timer.scheduleFunction(periodicCheck, nil, timer.getTime() + 30)
```

```lua
local function delayedMessage(data, time)
    trigger.action.outText(data.message, data.duration)
end

timer.scheduleFunction(delayedMessage, {message = "5 minutes elapsed!", duration = 10}, timer.getTime() + 300)
```

## timer.removeFunction

```lua
nil timer.removeFunction(functionID id)
```

The `timer.removeFunction` function removes a scheduled function so it will not run. It has no effect if the function already ran or was removed.

**Parameters:**

- `id` (functionID): The ID returned by `timer.scheduleFunction`.

```lua
local funcID = timer.scheduleFunction(myCallback, nil, timer.getTime() + 60)
timer.removeFunction(funcID)
```

## timer.setFunctionTime

```lua
nil timer.setFunctionTime(functionID id, number newTime)
```

The `timer.setFunctionTime` function changes when a scheduled function will run.

**Parameters:**

- `id` (functionID): The ID returned by `timer.scheduleFunction`.
- `newTime` (number): The new mission time in seconds when the function should run.

```lua
local funcID = timer.scheduleFunction(myCallback, nil, timer.getTime() + 60)
timer.setFunctionTime(funcID, timer.getTime() + 90)
```

## See Also

- [Data Types](../../simulator-scripting-engine.md#data-types) - Time value conventions
- [events](../events/events.md) - Event-driven programming alternative
