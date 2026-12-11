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
---@return string slotID Slot ID of the group's first unit
local function templateSlotID(name)
    local groupData = assert(MissionFile:getGroup(name), "no group " .. name)
    h.ok(groupData.dynSpawnTemplate, name .. " is not a template")
    return tostring(groupData.units[1].unitId)
end

h.test("every template unit is found", function()
    h.load()
    local count = 0
    for unitID, template in pairs(OperationInfinity.state.templateSlots) do
        h.eq(templateSlotID(template.groupName), tostring(unitID))
        count = count + 1
    end
    h.ok(count > 0, "no template slots found")
end)

h.test("back seat slot IDs match their template", function()
    h.load()
    local slotID = templateSlotID("F-14B Template")
    h.eq(OperationInfinity:getTemplateSlot(slotID .. "_2").groupName, "F-14B Template")
    h.eq(OperationInfinity:getTemplateSlot(""), nil)
end)

h.test("a player in a template slot is warned and moved to spectators", function()
    local env = h.load()
    local netPlayer = env.connectPlayer("Slotter", templateSlotID("F-16C Template"))
    env.advance(KICK_WAIT)
    h.ok(messageContains(env, "WRONG SLOT"), "no wrong slot message")
    h.eq(#env.chat, 1)
    h.eq(env.chat[1].playerID, netPlayer.id)
    h.eq(netPlayer.slot, "")
end)

h.test("a player who leaves the template slot before the kick is not moved", function()
    local env = h.load()
    local netPlayer = env.connectPlayer("Slotter", templateSlotID("F-16C Template"))
    env.advance(KICK_WAIT / 3)
    h.ok(messageContains(env, "WRONG SLOT"), "no wrong slot message")
    netPlayer.slot = "dynamic"
    env.advance(KICK_WAIT)
    h.eq(netPlayer.slot, "dynamic")
    h.ok(env.logContains("left template slot"), "departure not logged")
end)

h.test("a player in an aircraft is not moved", function()
    local env = h.load()
    local player = env.addPlayer("Viper", 0, 0)
    env.advance(KICK_WAIT)
    h.ok(player.netPlayer.slot ~= "", "player moved to spectators")
    h.ok(not messageContains(env, "WRONG SLOT"), "wrong slot message sent")
    h.ok(messageContains(env, "Welcome to Operation Infinity"), "no welcome message")
end)
