-- =============================================================================
-- JSON
-- Minimal JSON decoder for test data files. Objects become tables with string
-- keys, arrays become sequences, null becomes nil. Rejects malformed input.
-- =============================================================================

local Json = {}

local ESCAPES = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

local function fail(pos, message)
    error(string.format("JSON: %s at offset %d", message, pos), 0)
end

local function skipSpace(text, pos)
    return text:find("[^ \t\r\n]", pos) or #text + 1
end

local parseValue

local function parseString(text, pos)
    local parts = {}
    local i = pos + 1
    while true do
        local c = text:sub(i, i)
        if c == "" then
            fail(pos, "unterminated string")
        elseif c == '"' then
            return table.concat(parts), i + 1
        elseif c == "\\" then
            local e = text:sub(i + 1, i + 1)
            if not ESCAPES[e] then
                fail(i, "unsupported escape")
            end
            parts[#parts + 1] = ESCAPES[e]
            i = i + 2
        else
            parts[#parts + 1] = c
            i = i + 1
        end
    end
end

local function parseNumber(text, pos)
    local literal = text:match("^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
    local value = literal and tonumber(literal)
    if not value then
        fail(pos, "bad number")
    end
    return value, pos + #literal
end

local function parseArray(text, pos)
    local result = {}
    pos = skipSpace(text, pos + 1)
    if text:sub(pos, pos) == "]" then
        return result, pos + 1
    end
    while true do
        result[#result + 1], pos = parseValue(text, pos)
        pos = skipSpace(text, pos)
        local c = text:sub(pos, pos)
        if c == "]" then
            return result, pos + 1
        elseif c ~= "," then
            fail(pos, "expected , or ]")
        end
        pos = skipSpace(text, pos + 1)
    end
end

local function parseObject(text, pos)
    local result = {}
    pos = skipSpace(text, pos + 1)
    if text:sub(pos, pos) == "}" then
        return result, pos + 1
    end
    while true do
        if text:sub(pos, pos) ~= '"' then
            fail(pos, "expected key")
        end
        local key
        key, pos = parseString(text, pos)
        pos = skipSpace(text, pos)
        if text:sub(pos, pos) ~= ":" then
            fail(pos, "expected :")
        end
        result[key], pos = parseValue(text, skipSpace(text, pos + 1))
        pos = skipSpace(text, pos)
        local c = text:sub(pos, pos)
        if c == "}" then
            return result, pos + 1
        elseif c ~= "," then
            fail(pos, "expected , or }")
        end
        pos = skipSpace(text, pos + 1)
    end
end

local LITERALS = { ["true"] = true, ["false"] = false, ["null"] = Json }

parseValue = function(text, pos)
    local c = text:sub(pos, pos)
    if c == "{" then
        return parseObject(text, pos)
    elseif c == "[" then
        return parseArray(text, pos)
    elseif c == '"' then
        return parseString(text, pos)
    elseif c == "-" or c:match("%d") then
        return parseNumber(text, pos)
    end
    for word, value in pairs(LITERALS) do
        if text:sub(pos, pos + #word - 1) == word then
            if value == Json then
                value = nil
            end
            return value, pos + #word
        end
    end
    fail(pos, "unexpected character")
end

function Json.decode(text)
    local value, pos = parseValue(text, skipSpace(text, 1))
    if skipSpace(text, pos) <= #text then
        fail(pos, "trailing data")
    end
    return value
end

return Json
