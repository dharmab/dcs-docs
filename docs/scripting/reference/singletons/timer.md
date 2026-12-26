# timer

The timer singleton contains functions that return mission time and schedule functions to run later.

## timer.getTime

```lua
number timer.getTime()
```

The `timer.getTime` function returns the mission time in seconds since the mission started. This value pauses when the simulation is paused. The precision is to three decimal places.

Mission time does not advance while a script runs. If a trigger action, event handler, or scheduled function calls `timer.getTime` several times, every call returns the same value. For this reason, `timer.getTime` cannot measure how long a script takes to run.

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

In each simulation frame, the game runs every scheduled function whose time has passed. At 60 frames per second (FPS), a frame lasts about 0.017 seconds, so a callback that reschedules itself 0.001 seconds ahead can run about 16 times in one frame. To spread work across frames, reschedule the callback by more than the length of a frame.

The length of a frame is 1 divided by the frame rate. Assume 60 FPS unless you know the frame rate your mission runs at:

| Frame Rate | Frame Length        | Example Delay |
| ---------- | ------------------- | ------------- |
| 60 FPS     | About 0.017 seconds | `0.02`        |
| 180 FPS    | About 0.006 seconds | `0.01`        |
| 24 FPS     | About 0.042 seconds | `0.05`        |

A delay that is long enough at 24 FPS is also long enough at higher frame rates. At 60 FPS, a delay of `0.05` seconds is about 3 frames. At 180 FPS, it is about 9 frames.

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
