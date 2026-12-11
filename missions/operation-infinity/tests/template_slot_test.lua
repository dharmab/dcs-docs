-- Players in dynamic spawn template slots are warned and moved to spectators
local h = require("harness")

-- Seconds until the player check loop has run and the kick delay has passed
local KICK_WAIT = 30

---@param env MockEnv
---@param text string Plain text to find
---@return boolean found True if any message contains the text
local function messageContains(env, text)
    for _, m in ipairs(env.messages) do
        if m:find(text, 1, true) then
            return true
        end
    end
    return false
end

---@param name string Template group name in the mission file
---@return number groupId
local function templateGroupId(name)
    local groupData = assert(Units:getMissionGroup(name), "no group " .. name)
    h.ok(groupData.dynSpawnTemplate, name .. " is not a template")
    return groupData.groupId
end

h.test("every template group is found", function()
    h.load()
    local count = 0
    for groupId, name in pairs(OperationInfinity.state.templateGroups) do
        h.eq(templateGroupId(name), groupId)
        count = count + 1
    end
    h.ok(count > 0, "no template groups found")
end)

h.test("a player in a template slot is warned and moved to spectators", function()
    local env = h.load()
    env.addPlayer("Slotter", 0, 0, { groupId = templateGroupId("F-16C Template") })
    env.advance(KICK_WAIT)
    h.ok(messageContains(env, "WRONG SLOT"), "no wrong slot message")
    h.ok(not messageContains(env, "Welcome to Operation Infinity"), "welcome sent to template slot")
    h.eq(#env.players, 0)
    h.eq(OperationInfinity.state.knownPlayers["Slotter"], nil)
end)

h.test("a player who leaves the template slot before the kick is not moved", function()
    local env = h.load()
    local player = env.addPlayer("Slotter", 0, 0, { groupId = templateGroupId("F-16C Template") })
    env.advance(KICK_WAIT / 3)
    h.ok(messageContains(env, "WRONG SLOT"), "no wrong slot message")
    env.removePlayer(player)
    env.addPlayer("Slotter", 0, 0)
    env.advance(KICK_WAIT)
    h.eq(#env.players, 1)
    h.ok(env.logContains("left template slot"), "departure not logged")
end)

h.test("a dynamic spawn player is not moved", function()
    local env = h.load()
    env.addPlayer("Viper", 0, 0)
    env.advance(KICK_WAIT)
    h.eq(#env.players, 1)
    h.ok(not messageContains(env, "WRONG SLOT"), "wrong slot message sent")
    h.ok(messageContains(env, "Welcome to Operation Infinity"), "no welcome message")
end)
