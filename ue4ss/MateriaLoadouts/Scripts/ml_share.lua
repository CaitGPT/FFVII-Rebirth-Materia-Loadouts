-- Materia Loadouts: share codes. A loadout as text another player can paste into their own game. Pure Lua.
--
-- A code holds kinds, not copies: per character the parts, weapon/armour/accessory by item key, weapon skills, the
-- socket links of the sharer's gear, and every socket and the Summon slot as Materia item key plus level. Nothing else
-- from the sharer's save (no copy or stack IDs, no AP). The receiving game matches the kinds to its own copies
-- (ml_model.resolve) and the normal planner and preview run on the result.
--
-- Text: "MLD1-" then Crockford base32 (0-9, A-Z without I L O U; case-insensitive) in groups of five joined by "-".
-- Pasting ignores spaces, line breaks and hyphens, reads O as 0 and I/L as 1, and finds the code inside other text.
--
-- Bytes (numbers are unsigned LEB128 varints):
--   version (1) | name length, UTF-8 name | party count, members | entry count | entries... | CRC-32 (4 bytes, LE)
--   entry: member | flags (bits 0-3 parts M W A X; 4 weapon, 5 armour, 6 accessory, 7 summon present) |
--          weapon item | skill count n (0-8), n skills (each + 1, so -1 is 0) | armour item | accessory item |
--          links (low nibble weapon pairs, high nibble armour pairs) | 16 sockets (weapon 1-8, armour 1-8): item, and
--          level when item > 0 | summon item and level (when flag 7)
local M = {}

M.PREFIX = "MLD1"
M.VERSION = 1
M.MAX_TEXT = 4096
M.MAX_NAME = 32
local ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
local VALUE = {}
for i = 1, #ALPHABET do VALUE[ALPHABET:sub(i, i)] = i - 1 end
VALUE["O"], VALUE["I"], VALUE["L"] = 0, 1, 1

local PARTS = { "materia", "weapon", "armor", "accessory" }

-- CRC-32 (IEEE), the same as the snapshot hash.
local CRC = {}
for i = 0, 255 do
    local c = i
    for _ = 1, 8 do c = (c & 1) ~= 0 and (0xEDB88320 ~ (c >> 1)) or (c >> 1) end
    CRC[i] = c
end
local function crc32(bytes)
    local c = 0xFFFFFFFF
    for i = 1, #bytes do c = CRC[(c ~ bytes[i]) & 0xFF] ~ (c >> 8) end
    return c ~ 0xFFFFFFFF
end

local function varint(out, n)
    assert(math.type(n) == "integer" and n >= 0 and n < 2 ^ 40, "share: bad number")
    repeat
        local b = n & 0x7F
        n = n >> 7
        out[#out + 1] = n > 0 and (b | 0x80) or b
    until n == 0
end

local function base32(bytes)
    local out, acc, bits = {}, 0, 0
    for i = 1, #bytes do
        acc = (acc << 8) | bytes[i]; bits = bits + 8
        while bits >= 5 do
            bits = bits - 5
            local v = (acc >> bits) & 31
            out[#out + 1] = ALPHABET:sub(v + 1, v + 1)
        end
        acc = acc & ((1 << bits) - 1)
    end
    if bits > 0 then local v = (acc << (5 - bits)) & 31; out[#out + 1] = ALPHABET:sub(v + 1, v + 1) end
    local groups = {}
    for i = 1, #out, 5 do groups[#groups + 1] = table.concat(out, "", i, math.min(i + 4, #out)) end
    return table.concat(groups, "-")
end

-- At most MAX_NAME whole characters and MAX_NAME * 4 bytes (1.0.2 and earlier wrote at most 32 bytes and read up to
-- 128, cutting to 32 bytes at a whole character, so a longer Japanese name in a new code still pastes there).
local function clean_name(name)
    local game_lang = require("game_lang")
    -- ASCII control characters and spaces only (ml_store.clean_name: %c can take Japanese bytes on Windows)
    name = tostring(name or ""):gsub("[\0-\31\127]", " "):gsub("^[ \t]+", ""):gsub("[ \t]+$", "")
    if game_lang.len(name) > M.MAX_NAME then name = game_lang.sub(name, 1, M.MAX_NAME) end
    return game_lang.cut_bytes(name, M.MAX_NAME * 4)
end
M.clean_name = clean_name

-- The kind form of a reference: { item, level }. A copy reference is looked up in state (for its level); a kind
-- reference already has it.
local function materia_kind(ref, state)
    if not ref then return nil end
    if ref.level then return ref.item, ref.level end
    local c = state and ref.copy and state.copies[ref.copy]
    if c and c.item == ref.item then return c.item, c.level end
    return ref.item, 1
end

-- Encodes a loadout (copy or kind form). state: the current snapshot, for the levels of copies. Returns the code.
function M.encode(loadout, state)
    local b = { M.VERSION }
    local name = clean_name(loadout.name)
    varint(b, #name)
    for i = 1, #name do b[#b + 1] = name:byte(i) end
    local party = loadout.party or {}
    varint(b, #party)
    for _, m in ipairs(party) do varint(b, m) end
    varint(b, #loadout.entries)
    for _, e in ipairs(loadout.entries) do
        varint(b, e.member)
        local flags = 0
        for i, p in ipairs(PARTS) do if e.parts[p] then flags = flags | (1 << (i - 1)) end end
        if e.weapon then flags = flags | 0x10 end
        if e.armor then flags = flags | 0x20 end
        if e.accessory then flags = flags | 0x40 end
        if e.summon then flags = flags | 0x80 end
        b[#b + 1] = flags
        if e.weapon then
            varint(b, e.weapon.item)
            local skills, n = e.skills or {}, 0
            for slot = 1, 8 do if (skills[slot] or -1) ~= -1 then n = slot end end
            b[#b + 1] = n
            for slot = 1, n do varint(b, (skills[slot] or -1) + 1) end
        end
        if e.armor then varint(b, e.armor.item) end
        if e.accessory then varint(b, e.accessory.item) end
        local links = 0
        for k = 0, 3 do
            if e.links and e.links.weapon and e.links.weapon[k] then links = links | (1 << k) end
            if e.links and e.links.armor and e.links.armor[k] then links = links | (1 << (k + 4)) end
        end
        b[#b + 1] = links
        for _, row in ipairs({ "weapon", "armor" }) do
            for slot = 1, 8 do
                local item, level = materia_kind(e.sockets[row][slot], state)
                varint(b, item or 0)
                if item and item > 0 then b[#b + 1] = level end
            end
        end
        if e.summon then
            local item, level = materia_kind(e.summon, state)
            varint(b, item); b[#b + 1] = level
        end
    end
    local crc = crc32(b)
    for i = 0, 3 do b[#b + 1] = (crc >> (8 * i)) & 0xFF end
    return M.PREFIX .. "-" .. base32(b)
end

-- Decodes pasted text. Returns a loadout in kind form (refs { item, level }; gear refs { item }; kind = "kinds")
-- or nil, why. items: set of known item keys (unknown ones are kept and marked, never guessed).
function M.decode(text, items)
    local T = require("ml_text").t
    if type(text) ~= "string" then return nil, T("paste_nothing") end
    if #text > M.MAX_TEXT then return nil, T("paste_too_long") end
    local at = text:upper():find(M.PREFIX, 1, true)
    if not at then return nil, T("paste_no_code") end
    -- The code is the groups after the prefix; it ends at the first character that can't be in it. Words pasted
    -- after it ("... thanks") are separate groups, so the code is the longest run of groups whose checksum holds.
    local body = text:sub(at + #M.PREFIX):upper():match("^[%s%-0-9A-Z]*")
    local groups = {}
    for group in body:gmatch("[0-9A-Z]+") do
        local ok = true
        for ch in group:gmatch(".") do if not VALUE[ch] then ok = false end end
        if not ok then break end
        groups[#groups + 1] = group
    end
    local function bytes_of(n)
        local bytes, acc, bits = {}, 0, 0
        for g = 1, n do
            for ch in groups[g]:gmatch(".") do
                acc = (acc << 5) | VALUE[ch]; bits = bits + 5
                if bits >= 8 then bits = bits - 8; bytes[#bytes + 1] = (acc >> bits) & 0xFF; acc = acc & ((1 << bits) - 1) end
            end
        end
        if #bytes < 6 then return nil end
        local body_bytes = {}
        for i = 1, #bytes - 4 do body_bytes[i] = bytes[i] end
        local crc = 0
        for i = 0, 3 do crc = crc | (bytes[#bytes - 3 + i] << (8 * i)) end
        if crc32(body_bytes) ~= crc then return nil end
        return body_bytes
    end
    local body_bytes
    for n = #groups, 1, -1 do
        body_bytes = bytes_of(n)
        if body_bytes then break end
    end
    if not body_bytes then return nil, T("paste_damaged") end

    local pos = 1
    local function byte()
        local v = body_bytes[pos]
        if not v then error("short", 0) end
        pos = pos + 1
        return v
    end
    local function num()
        local n, shift = 0, 0
        repeat
            local v = byte()
            n = n | ((v & 0x7F) << shift); shift = shift + 7
            if shift > 35 then error("number", 0) end
        until v < 0x80
        return n
    end
    local function item_ref(key, level)
        local ref = { item = key, level = level }
        if items and not items[key] then ref.unknown = true end
        return ref
    end
    local ok, result = pcall(function()
        local version = byte()
        if version ~= M.VERSION then error("version " .. version, 0) end
        local n = num()
        if n > M.MAX_NAME * 4 then error("name", 0) end
        local chars = {}
        for i = 1, n do chars[i] = string.char(byte()) end
        local loadout = { name = clean_name(table.concat(chars)), party = {}, entries = {}, kind = "kinds" }
        if not utf8.len(loadout.name) then loadout.name = "" end
        local parties = num()
        if parties > 7 then error("party", 0) end
        for i = 1, parties do
            local m = num()
            if m > 6 then error("party member", 0) end
            loadout.party[i] = m
        end
        local count = num()
        if count < 1 or count > 7 then error("entries", 0) end
        local seen = {}
        for _ = 1, count do
            local m = num()
            if m > 6 or seen[m] then error("character", 0) end
            seen[m] = true
            local flags = byte()
            local e = { member = m, parts = {}, skills = false, weapon = false, armor = false, accessory = false,
                        summon = false, sockets = { weapon = {}, armor = {} }, links = { weapon = {}, armor = {} } }
            for i, p in ipairs(PARTS) do e.parts[p] = (flags & (1 << (i - 1))) ~= 0 end
            if flags & 0x10 ~= 0 then
                e.weapon = item_ref(num())
                local skills = byte()
                if skills > 8 then error("skills", 0) end
                e.skills = {}
                for slot = 1, 8 do e.skills[slot] = slot <= skills and (num() - 1) or -1 end
            end
            if flags & 0x20 ~= 0 then e.armor = item_ref(num()) end
            if flags & 0x40 ~= 0 then e.accessory = item_ref(num()) end
            local links = byte()
            for k = 0, 3 do
                e.links.weapon[k] = (links & (1 << k)) ~= 0
                e.links.armor[k] = (links & (1 << (k + 4))) ~= 0
            end
            for _, row in ipairs({ "weapon", "armor" }) do
                for slot = 1, 8 do
                    local key = num()
                    if key > 0 then
                        local level = byte()
                        if level < 1 or level > 9 then error("level", 0) end
                        e.sockets[row][slot] = item_ref(key, level)
                    else
                        e.sockets[row][slot] = false
                    end
                end
            end
            if flags & 0x80 ~= 0 then
                local key, level = num(), byte()
                if key == 0 or level < 1 or level > 9 then error("summon", 0) end
                e.summon = item_ref(key, level)
            end
            loadout.entries[#loadout.entries + 1] = e
        end
        if pos <= #body_bytes then error("trailing", 0) end
        return loadout
    end)
    if not ok then return nil, T("paste_unreadable", { what = tostring(result) }) end
    return result
end

return M
