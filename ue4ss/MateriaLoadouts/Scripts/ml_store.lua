-- Materia Loadouts: the loadouts kept between sessions, in fixed slots. Pure Lua: text in, text out. The file is read
-- once when the mod loads and written by the native helper on its own thread (never the game thread).
--
-- Slots (owner, 2026-12-02): 4 per character ("c<member>.<1-4>", one-character loadouts) and 6 team slots
-- ("t<1-6>", any number of characters). The page shows 10 rows: the current character's 4, then the 6 team slots.
-- A loadout in a character slot goes on that slot's character, whoever it was saved from or shared by.
--
-- File format, tab-separated, version line first; each loadout is an L line followed by its E lines:
--   materia-loadouts 3
--   L <slot> <name> <battle party when saved: comma-separated members, or -> <form: copies | kinds>
--   E <member> <parts: any of M W A X> <weapon level> <weapon> <weapon skills, 8 comma-separated, or ->
--     <armour> <accessory> <weapon links> <armour links> <weapon sockets> <armour sockets> <summon>
-- A reference is "copy:item" (copies form: the player's own copy) or "~item:level" (kinds form: a pasted share code,
-- matched to the player's copies at each apply); "-" is empty. links: 4 characters, 1 linked / 0 not, per socket
-- pair; sockets: 8 comma-separated references. Names are kept as typed, with tab, newline and backslash escaped.
-- Version 2 files (a plain list) are read and their loadouts put in the first free fitting slots.
local M = {}
local game_lang = require("game_lang")
local function T(name) return require("ml_text").t(name) end

M.VERSION = "materia-loadouts 3"
M.OLD_VERSION = "materia-loadouts 2"
M.CHARACTER_SLOTS = 4
M.TEAM_SLOTS = 6
M.MEMBERS = 7
M.MAX_NAME = 32          -- characters (code points; bytes before 1.0.3, the same for English names)
M.MAX_NAME_BYTES = 128   -- what a share code's name may hold (ml_share decodes up to 4 x 32 bytes)
local PART_LETTER = { materia = "M", weapon = "W", armor = "A", accessory = "X" }

local function escape(s) return (s:gsub("\\", "\\\\"):gsub("\t", "\\t"):gsub("\n", "\\n")) end
local function unescape(s)
    return (s:gsub("\\(.)", function(c) return c == "t" and "\t" or c == "n" and "\n" or c end))
end

local function split(text, sep)
    local out = {}
    for part in (text .. sep):gmatch("(.-)" .. sep) do out[#out + 1] = part end
    return out
end

local function ref_text(ref)
    if not ref then return "-" end
    if ref.copy then return ref.copy .. ":" .. ref.item .. (ref.level and (":" .. ref.level) or "") end
    return "~" .. ref.item .. ":" .. (ref.level or 0)
end
local function ref_parse(s)
    local copy, item, lv = (s or ""):match("^(%-?%d+):(%-?%d+):?(%d*)$")
    if copy then return { copy = tonumber(copy), item = tonumber(item), level = tonumber(lv) } end
    local kind, level = (s or ""):match("^~(%d+):(%d+)$")
    if kind then
        local ref = { item = tonumber(kind) }
        if tonumber(level) > 0 then ref.level = tonumber(level) end
        return ref
    end
    return false
end

local function links_text(links)
    local out = {}
    for k = 0, 3 do out[#out + 1] = (links and links[k]) and "1" or "0" end
    return table.concat(out)
end
local function links_parse(s)
    local out = {}
    for k = 0, 3 do out[k] = (s or ""):sub(k + 1, k + 1) == "1" end
    return out
end

-- At most MAX_NAME whole characters (a Japanese name is cut between characters, never inside one). Control characters
-- and spaces are the ASCII ones: Lua's %c and %s follow the C library's locale, which on Windows can take bytes of
-- 0x80-0x9F (inside Japanese characters' UTF-8) for control characters: "[%c]" broke クラウド in an offline test.
M.CONTROL = "[\0-\31\127]"
function M.clean_name(name)
    name = tostring(name or ""):gsub(M.CONTROL, " "):gsub("^[ \t]+", ""):gsub("[ \t]+$", "")
    if game_lang.len(name) > M.MAX_NAME then name = game_lang.sub(name, 1, M.MAX_NAME) end
    return game_lang.cut_bytes(name, M.MAX_NAME_BYTES)
end

-- Slots ------------------------------------------------------------------------------------------------------------

-- The character a slot belongs to (nil for a team slot), or false when the slot name isn't valid.
function M.slot_member(slot)
    local m, n = tostring(slot):match("^c(%d)%.(%d)$")
    if m then
        m, n = tonumber(m), tonumber(n)
        if m < M.MEMBERS and n >= 1 and n <= M.CHARACTER_SLOTS then return m end
        return false
    end
    n = tonumber(tostring(slot):match("^t(%d)$"))
    if n and n >= 1 and n <= M.TEAM_SLOTS then return nil end
    return false
end
function M.valid_slot(slot) return M.slot_member(slot) ~= false end

function M.character_slot(m, n) return "c" .. m .. "." .. n end
function M.team_slot(n) return "t" .. n end

-- The page's 10 rows for character m: { slot, loadout or false, team = bool }.
function M.view(store, m)
    local rows = {}
    for n = 1, M.CHARACTER_SLOTS do
        local slot = M.character_slot(m, n)
        rows[#rows + 1] = { slot = slot, loadout = store.slots[slot] or false, team = false }
    end
    for n = 1, M.TEAM_SLOTS do
        local slot = M.team_slot(n)
        rows[#rows + 1] = { slot = slot, loadout = store.slots[slot] or false, team = true }
    end
    return rows
end

-- Who each entry goes on when the loadout in this slot is applied (the planner's options.targets).
function M.targets(slot, loadout)
    local m = M.slot_member(slot)
    if m == nil or m == false then return nil end
    return { m }
end

-- The first empty slot that fits a loadout: a character slot of its one character, else a team slot. nil when full.
function M.free_slot(store, loadout)
    if #loadout.entries == 1 then
        local m = loadout.entries[1].member
        for n = 1, M.CHARACTER_SLOTS do
            local slot = M.character_slot(m, n)
            if not store.slots[slot] then return slot end
        end
    end
    for n = 1, M.TEAM_SLOTS do
        local slot = M.team_slot(n)
        if not store.slots[slot] then return slot end
    end
    return nil
end

-- Text ---------------------------------------------------------------------------------------------------------------

local function entry_text(e)
    local parts = {}
    for _, p in ipairs({ "materia", "weapon", "armor", "accessory" }) do
        if e.parts[p] then parts[#parts + 1] = PART_LETTER[p] end
    end
    local w, a = {}, {}
    for slot = 1, 8 do w[slot] = ref_text(e.sockets.weapon[slot]); a[slot] = ref_text(e.sockets.armor[slot]) end
    local skills = "-"
    if e.skills then
        local s = {}
        for slot = 1, 8 do s[slot] = tostring(e.skills[slot] or -1) end
        skills = table.concat(s, ",")
    end
    return table.concat({ "E", e.member, #parts > 0 and table.concat(parts) or "-", e.weapon_level or 0,
                          ref_text(e.weapon), skills, ref_text(e.armor), ref_text(e.accessory),
                          links_text(e.links and e.links.weapon), links_text(e.links and e.links.armor),
                          table.concat(w, ","), table.concat(a, ","), ref_text(e.summon) }, "\t")
end

local function slot_order()
    local out = {}
    for m = 0, M.MEMBERS - 1 do for n = 1, M.CHARACTER_SLOTS do out[#out + 1] = M.character_slot(m, n) end end
    for n = 1, M.TEAM_SLOTS do out[#out + 1] = M.team_slot(n) end
    return out
end
M.SLOTS = slot_order()

function M.new() return { slots = {} } end

function M.encode(store)
    local out = { M.VERSION }
    for _, slot in ipairs(M.SLOTS) do
        local l = store.slots[slot]
        if l then
            out[#out + 1] = table.concat({ "L", slot, escape(l.name),
                l.party and #l.party > 0 and table.concat(l.party, ",") or "-", l.kind == "kinds" and "kinds" or "copies" }, "\t")
            for _, e in ipairs(l.entries) do out[#out + 1] = entry_text(e) end
        end
    end
    return table.concat(out, "\n") .. "\n"
end

-- Returns the store and the lines it couldn't read.
function M.decode(text)
    local store, skipped = M.new(), {}
    if type(text) ~= "string" or text == "" then return store, skipped end
    local lines = split(text:gsub("\r", ""), "\n")
    local old = lines[1] == M.OLD_VERSION
    if lines[1] ~= M.VERSION and not old then
        skipped[#skipped + 1] = "unknown file version: " .. tostring(lines[1])
        return store, skipped
    end
    local list, current = {}, nil
    for i = 2, #lines do
        local line = lines[i]
        local f = split(line, "\t")
        if line == "" then
            -- blank
        elseif f[1] == "L" and not old and #f >= 5 then
            current = nil
            if M.valid_slot(f[2]) then
                local party = {}
                if f[4] ~= "-" then for _, v in ipairs(split(f[4], ",")) do party[#party + 1] = tonumber(v) end end
                current = { slot = f[2], name = M.clean_name(unescape(f[3])), party = party, entries = {},
                            kind = f[5] == "kinds" and "kinds" or "copies" }
                list[#list + 1] = current
            else
                skipped[#skipped + 1] = "line " .. i .. " (slot " .. f[2] .. ")"
            end
        elseif f[1] == "L" and old and #f >= 3 then
            local party = {}
            if f[3] ~= "-" then for _, v in ipairs(split(f[3], ",")) do party[#party + 1] = tonumber(v) end end
            current = { name = M.clean_name(unescape(f[2])), party = party, entries = {}, kind = "copies" }
            list[#list + 1] = current
        elseif f[1] == "E" and current and #f >= 13 then
            local m = tonumber(f[2])
            local w, a = split(f[11], ","), split(f[12], ",")
            if m and m >= 0 and m <= 6 and #w == 8 and #a == 8 then
                local e = { member = m, parts = {}, weapon_level = tonumber(f[4]), weapon = ref_parse(f[5]),
                            skills = false, armor = ref_parse(f[7]), accessory = ref_parse(f[8]),
                            links = { weapon = links_parse(f[9]), armor = links_parse(f[10]) },
                            sockets = { weapon = {}, armor = {} }, summon = ref_parse(f[13]) }
                for p, letter in pairs(PART_LETTER) do e.parts[p] = f[3]:find(letter, 1, true) ~= nil end
                if f[6] ~= "-" then
                    e.skills = {}
                    for slot, v in ipairs(split(f[6], ",")) do e.skills[slot] = tonumber(v) end
                end
                for slot = 1, 8 do e.sockets.weapon[slot] = ref_parse(w[slot]); e.sockets.armor[slot] = ref_parse(a[slot]) end
                current.entries[#current.entries + 1] = e
            else
                skipped[#skipped + 1] = "line " .. i
            end
        else
            skipped[#skipped + 1] = "line " .. i
        end
    end
    for _, l in ipairs(list) do
        -- A loadout whose entries were all unreadable is dropped; a character slot holds one entry.
        local m = l.slot and M.slot_member(l.slot)
        if #l.entries == 0 then
            skipped[#skipped + 1] = "loadout '" .. l.name .. "' (no readable entries)"
        elseif m ~= nil and m ~= false and #l.entries ~= 1 then
            skipped[#skipped + 1] = "loadout '" .. l.name .. "' (more than one character in a character slot)"
        else
            if not l.slot or store.slots[l.slot] then l.slot = M.free_slot(store, l) end
            if l.slot then store.slots[l.slot] = l
            else skipped[#skipped + 1] = "loadout '" .. l.name .. "' (no free slot)" end
        end
    end
    return store, skipped
end

-- Edits. Each returns true or false, why. ---------------------------------------------------------------------------

-- Puts a loadout in a slot (empty or not: the page asks before overwriting).
function M.put(store, slot, loadout)
    local m = M.slot_member(slot)
    if m == false then return false, "no such slot" end
    if m ~= nil and #loadout.entries ~= 1 then return false, "a character slot holds one character" end
    loadout.name = M.clean_name(loadout.name)
    if loadout.name == "" then return false, "empty name" end
    loadout.slot = slot
    loadout.kind = loadout.kind or "copies"
    store.slots[slot] = loadout
    return true
end

-- Replaces a slot's loadout with a new capture, keeping its name.
function M.overwrite(store, slot, loadout)
    local old = store.slots[slot]
    if not old then return false, "empty slot" end
    loadout.name = old.name
    return M.put(store, slot, loadout)
end

function M.get(store, slot) return store.slots[slot] or nil end

function M.rename(store, slot, name)
    local l = store.slots[slot]
    if not l then return false, "empty slot" end
    name = M.clean_name(name)
    if name == "" then return false, "empty name" end
    l.name = name
    return true
end

function M.delete(store, slot)
    if not store.slots[slot] then return false, "empty slot" end
    store.slots[slot] = nil
    return true
end

-- A name not used yet: "<base>", "<base> 2", ...
function M.next_name(store, base)
    base = base or T("loadout")
    local taken = {}
    for _, l in pairs(store.slots) do taken[l.name] = true end
    if not taken[base] then return base end
    for n = 2, 99 do
        local name = base .. " " .. n
        if not taken[name] then return name end
    end
    return base
end

-- A name no slot uses yet: the name itself, else its base with the next free number ("Aerith 3" taken: "Aerith 4").
-- For a pasted code (sockets turn audit 2026-12-06: sharing "Aerith 3" and pasting it gave two slots that name).
function M.unique_name(store, name)
    local taken = {}
    for _, l in pairs(store.slots) do taken[l.name] = true end
    if not taken[name] then return name end
    local base, n = name:match("^(.-) (%d+)$")
    if not base or base == "" then base, n = name, 1 end
    for k = tonumber(n) + 1, 99 do
        local tail = " " .. k
        local candidate = game_lang.sub(base, 1, M.MAX_NAME - #tail) .. tail
        if not taken[candidate] then return candidate end
    end
    return name
end

-- A name from the characters in it: "Cloud", "Cloud, Tifa, Aerith", "Whole party" (in the player's language).
function M.auto_name(store, members, member_name)
    if #members >= 7 then return M.next_name(store, T("whole_party")) end
    local names = {}
    for _, m in ipairs(members) do names[#names + 1] = member_name(m) end
    return M.next_name(store, M.clean_name(table.concat(names, T("names_sep"))))
end

return M
