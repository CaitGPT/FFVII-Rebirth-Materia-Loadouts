-- Materia Loadouts: the game state, loadouts and the plan that puts one on the party. Pure Lua (no game calls),
-- tested offline against snapshots of real saves (tests/).
--
-- A snapshot is the text MateriaLoadoutsNative reads from the save block (format in tools/sav_snapshot.py).
-- A loadout is a name plus 1-7 entries; an entry is one character's setup with any of four parts: Materia (sockets and
-- Summon slot), weapon (with its weapon skills), armour, accessory. Exact copies are kept by save ID plus item, so a
-- copy that is gone, or an ID that now names something else, is refused rather than guessed.
local data = require("ml_data")

local M = {}
local T = require("ml_text").t

M.NO_OWNER = 16
M.MEMBERS = 7          -- Cloud .. Cait Sith; records 7+ are guests (their Materia is never taken)
M.SOCKETS = 8
M.ROWS = { "weapon", "armor" }
M.PARTS = { "materia", "weapon", "armor", "accessory" }
M.GEAR = { armor = "armour", accessory = "accessory" }

local function ints(csv)
    local out, n = {}, 0
    for v in csv:gmatch("[^,]+") do n = n + 1; out[n] = tonumber(v) end
    return out
end

-- Parses a snapshot. Returns state or nil, why.
function M.parse(text)
    if type(text) ~= "string" then return nil, "no snapshot" end
    -- One pattern per line kind over the whole text (no per-line split tables): the parse runs on the game thread.
    local hash, set = text:match("^ml2\t(%x+)\t(%-?%d+)")
    if not hash then return nil, "unknown snapshot format" end
    local state = { hash = hash, set = tonumber(set), members = {}, copies = {}, weapons = {}, gear = {},
                    guests = {} }
    local tn = tonumber
    for id, item, ap, level, owner in text:gmatch("\nc\t(%-?%d+)\t(%-?%d+)\t(%-?%d+)\t(%-?%d+)\t(%-?%d+)") do
        id = tn(id)
        state.copies[id] = { id = id, item = tn(item), ap = tn(ap), level = tn(level), owner = tn(owner) }
    end
    for id, item, count in text:gmatch("\ng\t(%-?%d+)\t(%-?%d+)\t(%-?%d+)") do
        id = tn(id)
        state.gear[id] = { id = id, item = tn(item), count = tn(count) }
    end
    for id, item, users, skills in text:gmatch("\nw\t(%-?%d+)\t(%-?%d+)\t(%-?%d+)\t([%-%d,]+)") do
        id = tn(id)
        state.weapons[id] = { id = id, item = tn(item), users = tn(users), skills = ints(skills) }
    end
    for m, level, wl, weapon, armor, accessory, summon, open, ws, as in text:gmatch(
        "\nm\t(%d+)\t(%-?%d+)\t(%-?%d+)\t(%-?%d+)\t(%-?%d+)\t(%-?%d+)\t(%-?%d+)\t(%d)\t([%-%d,]+)\t([%-%d,]+)") do
        m = tn(m)
        state.members[m] = {
            index = m, level = tn(level), weapon_level = tn(wl), weapon = tn(weapon), armor = tn(armor),
            accessory = tn(accessory), summon = tn(summon), open = open == "1",
            sockets = { weapon = ints(ws), armor = ints(as) },
        }
    end
    for m, weapon, armor, accessory in text:gmatch("\nn\t(%d+)\t(%-?%d+)\t(%-?%d+)\t(%-?%d+)") do
        state.guests[tn(m)] = { weapon = tn(weapon), armor = tn(armor), accessory = tn(accessory) }
    end
    if state.set ~= 0 then return nil, "set" end
    for m = 0, M.MEMBERS - 1 do
        if not state.members[m] then return nil, "snapshot has no record for character " .. m end
    end
    return state
end

-- Item row ID ("M_MAG_004") for an item key, or nil.
function M.item_id(key) return key and data.items[key] or nil end

function M.is_summon(key)
    local id = M.item_id(key)
    return id ~= nil and id:sub(1, 6) == "M_SUM_"
end

-- Whether a summon materia may be put in a weapon or armour socket. The game's own materia code takes one there, but
-- its menus never offer it, so the mod only does it for a player who can already: a mod that allows it is installed
-- (state.summons_anywhere, set from the helper: OG Summoning Mechanics), or this save already has one in such a socket.
function M.summon_sockets(state)
    if state.summons_never then return false end      -- the player's setting (ml_settings.lua)
    if state.summons_anywhere then return true end
    for m = 0, M.MEMBERS - 1 do
        for _, row in ipairs(M.ROWS) do
            for _, copy in ipairs(state.members[m].sockets[row]) do
                local c = copy > 0 and state.copies[copy]
                if c and M.is_summon(c.item) then return true end
            end
        end
    end
    return false
end

-- The one Materia the vanilla game keeps in a socket it doesn't draw: Cloud's HP Up in Buster Sword socket 6 (2,508
-- library saves). Not worth a line to the player.
local function game_kept(m, row, slot, item, gear_item)
    return m == 0 and row == "weapon" and slot == 6 and M.item_id(item) == "M_IND_001" and
           M.item_id(gear_item) == "W_TSW_0001"
end

function M.weapon_item(state, copy) local w = copy and state.weapons[copy]; return w and w.item or nil end
function M.gear_item(state, stack) local g = stack and state.gear[stack]; return g and g.item or nil end

local function users_have(row, m)
    if not row.users then return true end
    for _, u in ipairs(row.users) do if u == m then return true end end
    return false
end

-- Whether character m can equip weapon copy `copy`: the Equipment table's CanEquip list (the copy's own bit mask at
-- +0x22 is 0 for most characters in some saves, so it isn't used).
function M.can_use(state, copy, m)
    local w = state.weapons[copy]
    local id = w and M.item_id(w.item)
    local row = id and data.equipment[id]
    return row ~= nil and users_have(row, m)
end

-- The same for an armour or accessory item. In the vanilla game everyone can wear all of them; a mod can change that
-- (Zack and Sephiroth Combat Fix turns two bangles into armour only those two can wear). An item the table doesn't
-- have is left to the game.
function M.can_wear(item, m)
    local id = M.item_id(item)
    local row = id and data.equipment[id]
    return row == nil or users_have(row, m)
end
-- Guests (Zack, Sephiroth) wear armour and accessories out of the player's stacks, in every save looked at, and with a
-- mod that puts them in the party, whatever the player gave them. How many of a stack are theirs, and one of them.
function M.guests_wear(state, stack)
    local n, who = 0, nil
    for m = M.MEMBERS, 14 do
        local g = state.guests[m]
        for part in pairs(M.GEAR) do
            if g and g[part] == stack then n = n + 1; who = who or m end
        end
    end
    return n, who
end
-- Who else holds weapon copy `copy` now, or nil. In the vanilla game nobody can (each weapon is one character's); mods
-- let Zack and Sephiroth use Cloud's swords.
function M.weapon_holder(state, copy, m)
    for other = 0, 14 do
        local r = other ~= m and (state.members[other] or state.guests[other])
        if r and r.weapon == copy then return other end
    end
end
local function cant_wear(names, m, part, item)
    return T("cant_wear_keeps", { who = names.member(m), item = names.item(item),
                                  part = T(part == "armor" and "armour_lc" or "accessory_lc") })
end

-- The socket layout of a weapon or armour (by item key) at a weapon level: count, and linked[k] for the pair
-- (2k, 2k+1), k from 0. Linked pairs come first, then singles; then each of the weapon's modifier steps that is open
-- at the weapon level (row.open[step] <= level: the upgrade tree core holding that "Materia slot" node is open) adds a
-- socket (1) or links the first two unlinked sockets that form a pair inside the count (2). The weapon level is the
-- Upgrade Weapons screen's (member record +0xBC). This reproduces every weapon drawn in rui3 on Ch 2 and Ch 12 and fits
-- all 3,412 library saves (research note materia-socket-rule-research-20261205.md). nil when it can't be known: the
-- item isn't in the table, or it's a weapon with steps and no weapon level.
function M.layout(item_key, weapon_level)
    local id = M.item_id(item_key)
    local row = id and data.equipment[id]
    if not row then return nil end
    local count, linked = row.double * 2 + row.single, {}
    for k = 0, row.double - 1 do linked[k] = true end
    if id:sub(1, 2) == "W_" and #row.modify > 0 then
        if not weapon_level or not row.open then return nil end
        for step, change in ipairs(row.modify) do
            if not row.open[step] or row.open[step] > weapon_level then change = 0 end
            if change == 1 then
                count = count + 1
            elseif change == 2 then
                for k = 0, M.SOCKETS // 2 - 1 do
                    if not linked[k] and 2 * k + 1 < count then linked[k] = true; break end
                end
            end
        end
    end
    if count > M.SOCKETS then count = M.SOCKETS end
    return { count = count, linked = linked }
end

-- The layout of the gear (weapon copy or armour stack ID) member m will have in a row. Every socket count goes through
-- here, so the rule lives in one place.
function M.item_layout(state, m, row, item)
    if not item then return nil end
    if row == "weapon" then
        local member = state.members[m]
        return M.layout(item, member and member.weapon_level)
    end
    return M.layout(item)
end
function M.gear_layout(state, m, row, id)
    local item = row == "weapon" and M.weapon_item(state, id) or M.gear_item(state, id)
    return M.item_layout(state, m, row, item), item
end

-- Materia levels as the game shows them, in stars (owner, 2026-12-05: "Magnify 2★", no gap).
M.STAR = "★"
function M.level_text(level) return level and (tostring(level) .. M.STAR) or "" end
-- A Materia's name and level for lists: "Magnify 2★". The English " Materia" suffix is left off (owner, 2026-12-03).
function M.materia_label(names, item, level)
    local n = (names.item(item):gsub(" Materia$", ""))
    return level and T("materia_level", { name = n, level = M.level_text(level) }) or n
end
-- "weapon" or "armour" inside a sentence, in the player's language.
function M.gear_word(row) return T(row == "armor" and "armour_lc" or "weapon_lc") end
local function ref_label(state, names, ref)
    local level = ref.level or (ref.copy and state and state.copies[ref.copy] and state.copies[ref.copy].level)
    return M.materia_label(names, ref.item, level)
end
M.ref_label = ref_label

-- Link effects, from the game's Materia table (ml_links, generated): a support Materia has its own bit (src), and every
-- Materia lists the supports it accepts (dest). A pair in linked sockets does something when one's src is in the
-- other's dest, either way round (Magnify + Fire; AP Up + Magnify). differs: the effect changes between weapon and
-- armour, only Elemental's in the game's text (element on attacks on a weapon, resistance on armour).
local links_data = require("ml_links")
function M.link_info(item)
    local id = M.item_id(item)
    return id and links_data[id] or nil
end
function M.pair_effect(x_item, y_item)
    local lx, ly = M.link_info(x_item), M.link_info(y_item)
    if not lx or not ly then return nil end
    local xy = (lx.src & ly.dest) ~= 0
    local yx = (ly.src & lx.dest) ~= 0
    if not xy and not yx then return nil end
    return { differs = (xy and lx.differs) or (yx and ly.differs) or false }
end

-- Where an entry's Materia go on the gear a character will have. src[row][slot] = ref; links[row][k] says sockets
-- 2k+1 and 2k+2 were linked when the loadout was saved; layouts[row] = { count, linked } of the gear to come (nil: none).
-- Nothing is ever put in a socket the gear doesn't have (rui3: a Materia went into Guard Stick's hidden fifth socket).
-- * As saved (rearrange false): each Materia keeps its socket where the gear has it. One whose socket is gone takes
--   the first free socket of the same row; with none free it's left out. A pair that ends up unlinked is listed as
--   lost.
-- * Rearranged (owner, 2026-12-05: "do you want to rearrange materia to preserve links?"): pairs that do something
--   together are placed first, in their own sockets when those are linked, else in a free linked pair of the same row,
--   else, when their effect is the same on weapon and armour, in a free linked pair of the other row (never Elemental
--   and the like, whose effect changes). Then the rest as above.
-- Returns placed[row][slot] = ref and issues = { lost = { { x, y, row } }, unplaced = { { ref, row } },
--   crossed = { { x, y, from, to } }, moved = bool }.
function M.arrange(src, links, layouts, rearrange)
    local placed, taken = { weapon = {}, armor = {} }, { weapon = {}, armor = {} }
    local issues = { lost = {}, unplaced = {}, crossed = {}, moved = false }
    local function count(row) return layouts[row] and layouts[row].count or 0 end
    local function linked(row, k)
        local l = layouts[row]
        return l and l.linked[k] and 2 * k + 2 <= l.count or false
    end
    local function put(row, slot, ref) placed[row][slot] = ref; taken[row][slot] = true end
    local function pair_free(row, k) return linked(row, k) and not taken[row][2 * k + 1] and not taken[row][2 * k + 2] end
    local function other(row) return row == "weapon" and "armor" or "weapon" end

    -- The pairs that do something together, and every Materia in socket order.
    local pairs_list, all = {}, {}
    for _, row in ipairs(M.ROWS) do
        for k = 0, M.SOCKETS // 2 - 1 do
            local x, y = src[row][2 * k + 1], src[row][2 * k + 2]
            local effect = x and y and links[row] and links[row][k] and M.pair_effect(x.item, y.item)
            if effect then pairs_list[#pairs_list + 1] = { x = x, y = y, row = row, k = k, differs = effect.differs } end
        end
        for slot = 1, M.SOCKETS do
            if src[row][slot] then all[#all + 1] = { ref = src[row][slot], row = row, slot = slot } end
        end
    end
    local done = {}
    if rearrange then
        local function place_pair(p, row, k)
            put(row, 2 * k + 1, p.x); put(row, 2 * k + 2, p.y)
            done[p.x], done[p.y] = true, true
            if row ~= p.row then issues.crossed[#issues.crossed + 1] = { x = p.x, y = p.y, from = p.row, to = row } end
            if row ~= p.row or k ~= p.k then issues.moved = true end
        end
        for _, p in ipairs(pairs_list) do                         -- their own sockets
            if pair_free(p.row, p.k) then place_pair(p, p.row, p.k) end
        end
        for _, p in ipairs(pairs_list) do                         -- another linked pair on the same gear
            if not done[p.x] then
                for k = 0, M.SOCKETS // 2 - 1 do
                    if not done[p.x] and pair_free(p.row, k) then place_pair(p, p.row, k) end
                end
            end
        end
        for _, p in ipairs(pairs_list) do                         -- the other gear, when the effect is the same there
            if not done[p.x] and not p.differs then
                local row = other(p.row)
                for k = 0, M.SOCKETS // 2 - 1 do
                    if not done[p.x] and pair_free(row, k) then place_pair(p, row, k) end
                end
            end
        end
    end
    -- Everything else: its own socket first (when the gear has it and it's free), then the first free one in the row.
    local waiting = {}
    for _, a in ipairs(all) do
        if not done[a.ref] then
            if a.slot <= count(a.row) and not taken[a.row][a.slot] then put(a.row, a.slot, a.ref); done[a.ref] = true
            else waiting[#waiting + 1] = a end
        end
    end
    for _, a in ipairs(waiting) do
        for slot = 1, count(a.row) do
            if not done[a.ref] and not taken[a.row][slot] then put(a.row, slot, a.ref); done[a.ref] = true end
        end
        if done[a.ref] then issues.moved = issues.moved or rearrange
        else issues.unplaced[#issues.unplaced + 1] = { ref = a.ref, row = a.row } end
    end
    -- What's still out goes to the character's other gear (owner, 2026-12-06: "materia should fill empty slots if
    -- possible except where the would change the effect (just elemental i believe)"). Fill order: a leftover pair that
    -- does something together takes a free linked pair there first; then each leftover, weapon row first and in socket
    -- order, takes the first free socket. Never Elemental, nor the Materia it works with: its effect changes between
    -- weapon and armour (the game's text; ml_links.differs, which only Elemental has). Only drawn sockets (count).
    local pinned = {}
    for _, a in ipairs(all) do
        local li = M.link_info(a.ref.item)
        if li and li.differs then pinned[a.ref] = true end
    end
    for _, p in ipairs(pairs_list) do if p.differs then pinned[p.x], pinned[p.y] = true, true end end
    local left, is_left = issues.unplaced, {}
    issues.unplaced, issues.filled = {}, {}
    for _, u in ipairs(left) do is_left[u.ref] = u end
    local function fill(ref, from, to, slot)
        put(to, slot, ref); done[ref] = true
        issues.filled[#issues.filled + 1] = { ref = ref, from = from, to = to }
    end
    for _, p in ipairs(pairs_list) do
        local ux, uy = is_left[p.x], is_left[p.y]
        if ux and uy and ux.row == uy.row and not pinned[p.x] and not pinned[p.y] then
            local row = other(ux.row)
            for k = 0, M.SOCKETS // 2 - 1 do
                if not done[p.x] and pair_free(row, k) then
                    fill(p.x, ux.row, row, 2 * k + 1); fill(p.y, ux.row, row, 2 * k + 2)
                end
            end
        end
    end
    for _, u in ipairs(left) do
        if not done[u.ref] and not pinned[u.ref] then
            local row = other(u.row)
            for slot = 1, count(row) do
                if not done[u.ref] and not taken[row][slot] then fill(u.ref, u.row, row, slot) end
            end
        end
        if not done[u.ref] then issues.unplaced[#issues.unplaced + 1] = u end
    end
    -- Pairs that did something together and aren't in one linked pair now (both placed).
    local at = {}
    for _, row in ipairs(M.ROWS) do
        for slot = 1, M.SOCKETS do if placed[row][slot] then at[placed[row][slot]] = { row = row, slot = slot } end end
    end
    for _, p in ipairs(pairs_list) do
        local a, b = at[p.x], at[p.y]
        if a and b then
            local together = a.row == b.row and (a.slot + 1) // 2 == (b.slot + 1) // 2 and linked(a.row, (a.slot - 1) // 2)
            if not together then issues.lost[#issues.lost + 1] = { x = p.x, y = p.y, row = p.row } end
        end
    end
    return placed, issues
end

-- M.arrange's issues as preview lines for character t, added to into.unplaced / lost / crossed (and into.moved).
function M.issue_texts(state, names, t, issues, into)
    local who = names.member(t)
    local function gear(row) return T("gear_of", { who = who, gear = M.gear_word(row) }) end
    local function label(ref) return ref_label(state, names, ref) end
    local function pair(x, y) return T("pair", { a = label(x), b = label(y) }) end
    for _, u in ipairs(issues.unplaced) do
        table.insert(into.unplaced, T("issue_unplaced", { materia = label(u.ref), gear = gear(u.row) }))
    end
    for _, l in ipairs(issues.lost) do
        table.insert(into.lost, T("issue_lost", { pair = pair(l.x, l.y), gear = gear(l.row) }))
    end
    for _, c in ipairs(issues.crossed) do
        table.insert(into.crossed, T("issue_crossed", { pair = pair(c.x, c.y), gear = gear(c.to) }))
    end
    into.filled = into.filled or {}
    for _, f in ipairs(issues.filled or {}) do
        table.insert(into.filled, T("issue_filled", { materia = label(f.ref), gear = gear(f.to), from = M.gear_word(f.from) }))
    end
    into.moved = into.moved or issues.moved
end

-- How many sockets member m's current weapon or armour (row) has; no armour has none.
function M.socket_count(state, m, row)
    local member = state.members[m]
    local layout, item = M.gear_layout(state, m, row, row == "weapon" and member.weapon or member.armor)
    return layout and layout.count or (item and M.SOCKETS or 0)
end

-- Where each equipped Materia copy sits: where[copy] = { member, row ("weapon", "armor", "summon"), slot (1-8) }.
function M.locate(state)
    local where = {}
    for m = 0, M.MEMBERS - 1 do
        local member = state.members[m]
        for _, row in ipairs(M.ROWS) do
            for slot, copy in ipairs(member.sockets[row]) do
                if copy and copy > 0 then where[copy] = { member = m, row = row, slot = slot } end
            end
        end
        if member.summon and member.summon > 0 then where[member.summon] = { member = m, row = "summon", slot = 1 } end
    end
    return where
end

local function copy_ref(state, copy)
    if not copy or copy <= 0 then return false end
    local c = state.copies[copy]
    return { copy = copy, item = c and c.item or 0, level = c and c.level or nil }
end

local function gear_ref(item, id)
    if not id or id <= 0 then return false end
    return { copy = id, item = item or 0 }
end

-- One character's entry, from what they have equipped now. parts: set of M.PARTS (default all).
function M.capture_entry(state, m, parts)
    local member = state.members[m]
    if not member then return nil, "no such character" end
    parts = parts or { materia = true, weapon = true, armor = true, accessory = true }
    local weapon_item = M.weapon_item(state, member.weapon)
    local entry = { member = m, parts = {}, weapon_level = member.weapon_level,
                    weapon = gear_ref(weapon_item, member.weapon),
                    armor = gear_ref(M.gear_item(state, member.armor), member.armor),
                    accessory = gear_ref(M.gear_item(state, member.accessory), member.accessory),
                    skills = false, sockets = { weapon = {}, armor = {} }, summon = copy_ref(state, member.summon),
                    links = { weapon = {}, armor = {} } }
    for _, p in ipairs(M.PARTS) do entry.parts[p] = parts[p] == true end
    if entry.parts.weapon and member.weapon and state.weapons[member.weapon] then
        entry.skills = {}
        for slot = 1, 8 do entry.skills[slot] = state.weapons[member.weapon].skills[slot] or -1 end
    end
    for _, row in ipairs(M.ROWS) do
        -- Only the sockets the game draws: a Materia the game keeps past them (Cloud's HP Up) isn't part of what the
        -- player sees, and an apply leaves it where it is.
        local layout = M.gear_layout(state, m, row, row == "weapon" and member.weapon or member.armor)
        local count = layout and layout.count or M.SOCKETS
        for slot = 1, M.SOCKETS do
            entry.sockets[row][slot] = slot <= count and copy_ref(state, member.sockets[row][slot]) or false
            -- anything else left out is said, not dropped quietly (issue 903); entry.dropped isn't stored
            local copy = member.sockets[row][slot]
            local c = slot > count and copy and copy > 0 and state.copies[copy]
            if c and entry.parts.materia and
               not game_kept(m, row, slot, c.item, row == "weapon" and weapon_item or M.gear_item(state, member.armor)) then
                entry.dropped = entry.dropped or {}
                table.insert(entry.dropped, { member = m, row = row, slot = slot, item = c.item, level = c.level })
            end
        end
        for k = 0, M.SOCKETS // 2 - 1 do entry.links[row][k] = layout and layout.linked[k] or false end
    end
    return entry
end

-- The preview-style lines for what a capture left out (entry.dropped), one per socket.
function M.dropped_texts(loadout, names)
    local out = {}
    for _, e in ipairs(loadout.entries) do
        for _, d in ipairs(e.dropped or {}) do
            out[#out + 1] = T("socket_dropped", { materia = M.materia_label(names, d.item, d.level), k = d.slot,
                gear = T("gear_of", { who = names.member(d.member), gear = M.gear_word(d.row) }) })
        end
    end
    return out
end

-- Decision 11 (owner, 2026-12-03: "Apply like a shared code"): a loadout of the player's own copies that doesn't find
-- them all (saved on another save, or a copy sold or moved since) is applied by kind and level, as a shared code is:
-- the preview lists what's missing and the player applies the rest. copies_match says whether every copy and gear
-- piece it names is still there with the same item; to_kinds is the same loadout as kinds (weapon skills dropped, as
-- codes don't apply them).
function M.copies_match(state, loadout)
    if loadout.kind == "kinds" then return true end
    for _, e in ipairs(loadout.entries) do
        if e.parts.weapon and e.weapon then
            local w = state.weapons[e.weapon.copy]
            if not w or w.item ~= e.weapon.item then return false end
        end
        for part in pairs(M.GEAR) do
            local g = e[part]
            if e.parts[part] and g then
                local st = state.gear[g.copy]
                if not st or st.item ~= g.item then return false end
            end
        end
        if e.parts.materia then
            local refs = { e.summon }
            for _, row in ipairs(M.ROWS) do for slot = 1, M.SOCKETS do refs[#refs + 1] = e.sockets[row][slot] end end
            for _, ref in pairs(refs) do
                if ref then
                    local c = state.copies[ref.copy]
                    if not c or c.item ~= ref.item then return false end
                end
            end
        end
    end
    return true
end

function M.to_kinds(loadout)
    local out = { name = loadout.name, party = loadout.party, kind = "kinds", entries = {} }
    local function kind(ref) return ref and { item = ref.item, level = ref.level } or false end
    for i, e in ipairs(loadout.entries) do
        local k = { member = e.member, parts = {}, weapon_level = e.weapon_level, weapon = kind(e.weapon),
                    armor = kind(e.armor), accessory = kind(e.accessory), skills = false,
                    sockets = { weapon = {}, armor = {} }, summon = kind(e.summon), links = e.links }
        for p, v in pairs(e.parts) do k.parts[p] = v end
        for _, row in ipairs(M.ROWS) do for slot = 1, M.SOCKETS do k.sockets[row][slot] = kind(e.sockets[row][slot]) end end
        out.entries[i] = k
    end
    return out
end

-- A loadout of the given characters (list of member indices).
function M.capture(state, members, name, parts)
    local loadout = { name = name or T("loadout"), entries = {} }
    for _, m in ipairs(members) do
        local entry, why = M.capture_entry(state, m, parts)
        if not entry then return nil, why end
        loadout.entries[#loadout.entries + 1] = entry
    end
    return loadout
end

local function place_name(where, names)
    if where.row == "summon" then return names.member(where.member) .. "'s Summon slot" end
    return names.member(where.member) .. "'s " .. (where.row == "armor" and "armour" or "weapon") .. " socket " .. where.slot
end

-- Plans putting a loadout on the party.
-- options.targets[i]: the character entry i goes on (default: the one it was saved from).
-- options.skip_unavailable: leave out entries whose character isn't available (the player chose this in the preview).
-- options.take: "ask" (default) lets Materia and gear come from characters outside the loadout, listed for the
--   player to confirm; "never" refuses instead.
-- names = { member = fn(index) -> name, item = fn(item key) -> name } for the texts.
-- Returns plan: { ok, refusals, unavailable, notes, changes, takes, returns, nothing,
--                 writes = { gear, skills, sockets, summons, owners } }
function M.plan(state, loadout, names, options)
    options = options or {}
    local plan = { ok = false, refusals = {}, unavailable = {}, notes = {}, changes = {}, takes = {}, returns = {},
                   unplaced = {}, lost = {}, crossed = {}, filled = {}, moved = false, layouts = {},
                   writes = { gear = {}, skills = {}, sockets = {}, summons = {}, owners = {} } }
    local function refuse(text) plan.refusals[#plan.refusals + 1] = text end
    local function note(text) plan.notes[#plan.notes + 1] = text end

    -- The game's own bookkeeping must agree with the sockets before anything is moved. One disagreement is known and
    -- put right: a copy with no owner in a socket its holder's gear doesn't have (rc9 left these when it took armour
    -- off someone outside the loadout: the game's unequip clears the owner and leaves the socket). Those sockets are
    -- emptied below like any other socket the gear lacks, and the preview says so.
    local where = M.locate(state)
    local strays = {}
    for copy, at in pairs(where) do
        local c = state.copies[copy]
        if not c or c.owner ~= at.member then
            if c and c.owner == M.NO_OWNER and at.row ~= "summon" and at.slot > M.socket_count(state, at.member, at.row) then
                strays[#strays + 1] = { copy = copy, at = at }
            else
                refuse(T("records_mismatch"))
                return plan
            end
        end
    end
    table.sort(strays, function(a, b) return a.copy < b.copy end)
    for _, s in ipairs(strays) do
        note(T("stray", { item = names.item(state.copies[s.copy].item), who = names.member(s.at.member),
                          gear = M.gear_word(s.at.row) }))
    end

    -- Which entry goes on which character.
    local active, targeted = {}, {}
    for i, entry in ipairs(loadout.entries) do
        local t = options.targets and options.targets[i] or entry.member
        local member = state.members[t]
        if not member then
            refuse(T("not_in_save"))
        elseif not member.open then
            plan.unavailable[#plan.unavailable + 1] = t
            if not options.skip_unavailable then
                refuse(T("not_available", { who = names.member(t) }))
            end
        elseif targeted[t] then
            refuse(T("two_setups", { who = names.member(t) }))
        else
            targeted[t] = true
            active[#active + 1] = { entry = entry, t = t }
        end
    end
    if #plan.refusals > 0 then return plan end
    if #active == 0 then refuse(T("none_available")); return plan end

    -- Gear first: the sockets have to fit the gear each character will have.
    local after = {}      -- after[t] = { weapon, armor, accessory } stack/copy IDs
    for _, a in ipairs(active) do
        local e, t, member = a.entry, a.t, state.members[a.t]
        local g = { weapon = member.weapon, armor = member.armor, accessory = member.accessory }
        -- The weapon the player picked for this character on a transfer (owner, 2026-12-05: weapons belong to one
        -- character, so the player chooses which of the target's own weapons they get). Its own skills stay.
        local chosen = options.weapons and options.weapons[t]
        if chosen then
            if not state.weapons[chosen] or not M.can_use(state, chosen, t) or M.weapon_holder(state, chosen, t) then
                refuse(T("cant_use_picked", { who = names.member(t) }))
            else
                g.weapon = chosen
            end
        elseif e.parts.weapon and e.weapon then
            local w = state.weapons[e.weapon.copy]
            if not w or w.item ~= e.weapon.item then
                refuse(T("no_longer_yours", { item = names.item(e.weapon.item) }))
            elseif not M.can_use(state, e.weapon.copy, t) then
                note(T("cant_use_keeps", { who = names.member(t), weapon = names.item(w.item) }))
            elseif M.weapon_holder(state, e.weapon.copy, t) then
                note(T("weapon_held", { item = names.item(w.item), who = names.member(t),
                                        holder = names.member(M.weapon_holder(state, e.weapon.copy, t)) }))
            else
                g.weapon = e.weapon.copy
                if e.skills then
                    for slot = 1, 8 do
                        if (w.skills[slot] or -1) ~= (e.skills[slot] or -1) then
                            plan.writes.skills[#plan.writes.skills + 1] = { weapon = e.weapon.copy, slot = slot,
                                                                            skill = e.skills[slot] or -1 }
                        end
                    end
                end
            end
        end
        for part in pairs(M.GEAR) do
            local want = e[part]
            if e.parts[part] and want then
                local stack = state.gear[want.copy]
                if not stack or stack.item ~= want.item then
                    refuse(T("no_longer_yours", { item = names.item(want.item) }))
                elseif want.copy ~= member[part] and not M.can_wear(want.item, t) then
                    note(cant_wear(names, t, part, want.item))
                else
                    g[part] = want.copy
                end
            elseif e.parts[part] then
                -- saved with none worn: take it off (smoke fuzz 2026-12-03: an armour put on after saving stayed on)
                g[part] = -1
            end
        end
        after[t] = g
    end
    if #plan.refusals > 0 then return plan end

    -- Armour and accessory stacks: everyone wearing one after the change must fit in the count owned. Characters
    -- outside the loadout give theirs up only with the player's permission.
    local worn, taken_gear = {}, {}
    for m = 0, M.MEMBERS - 1 do
        local g = after[m] or state.members[m]
        for part in pairs(M.GEAR) do
            local id = g[part]
            if id and id > 0 then
                worn[id] = worn[id] or {}
                table.insert(worn[id], { member = m, part = part })
            end
        end
    end
    -- Who gives up a shared piece: first whoever the loadout already takes Materia from, then party order (sockets turn
    -- 2026-12-06: restoring Cloud took Tifa's Metal Bracer while his own Materia came back from Cait Sith, who wore
    -- the bracer that went with them).
    local giving = {}
    for _, a in ipairs(active) do
        if a.entry.parts.materia then
            for _, row in ipairs(M.ROWS) do
                for slot = 1, M.SOCKETS do
                    local ref = a.entry.sockets[row][slot]
                    local at = ref and ref.copy and where[ref.copy]
                    if at and at.member ~= a.t then giving[at.member] = (giving[at.member] or 0) + 1 end
                end
            end
        end
    end
    for id, list in pairs(worn) do
        local stack = state.gear[id]
        local count = stack and stack.count or 0
        local theirs, guest = M.guests_wear(state, id)
        local excess = #list - (count - theirs)
        if excess > 0 then
            table.sort(list, function(x, y)
                local gx, gy = giving[x.member] or 0, giving[y.member] or 0
                if gx ~= gy then return gx > gy end
                return x.member < y.member
            end)
            for _, w in ipairs(list) do
                if excess > 0 and not after[w.member] then
                    if not state.members[w.member].open then
                        -- never off someone the player can't equip now (smoke test 2026-12-03, as for Materia)
                        refuse(T("worn_away", { item = names.item(stack.item), who = names.member(w.member) }))
                    elseif options.take == "never" then
                        refuse(T("worn_by", { item = names.item(stack.item), who = names.member(w.member) }))
                    else
                        plan.takes[#plan.takes + 1] = { gear = true, part = w.part, member = w.member, stack = id,
                            item = stack.item, text = names.item(stack.item) .. " from " .. names.member(w.member) }
                        plan.writes.gear[#plan.writes.gear + 1] = { member = w.member, part = w.part, copy = -1 }
                        -- their sockets on it go too (owner test 2026-12-04: Yuffie's armour went to Barret, her
                        -- armour Materia stayed in sockets she no longer had, with no owner, and every plan refused)
                        local mb = state.members[w.member]
                        taken_gear[w.member] = taken_gear[w.member] or
                            { weapon = mb.weapon, armor = mb.armor, accessory = mb.accessory }
                        taken_gear[w.member][w.part] = -1
                    end
                    excess = excess - 1
                end
            end
            if excess > 0 and guest then
                refuse(T("worn_away", { item = names.item(stack and stack.item or 0), who = names.member(guest) }))
            elseif excess > 0 then
                refuse(T("own_too_few", { n = count, item = names.item(stack and stack.item or 0) }))
            end
        end
    end
    if #plan.refusals > 0 then return plan end
    for _, a in ipairs(active) do
        local t, member = a.t, state.members[a.t]
        for _, part in ipairs({ "weapon", "armor", "accessory" }) do
            if (member[part] or -1) ~= (after[t][part] or -1) then
                plan.writes.gear[#plan.writes.gear + 1] = { member = t, part = part, copy = after[t][part] }
                plan.changes[#plan.changes + 1] = { member = t, row = part, old = member[part], new = after[t][part] }
            end
        end
    end

    -- Materia. Characters whose Materia is part of the loadout get their sockets rewritten; everyone else keeps theirs,
    -- minus anything the loadout takes and any socket their new gear doesn't have.
    local rewrite, desired, used = {}, {}, {}
    local function want(t, row, ref)
        if not ref then return -1 end
        local c = state.copies[ref.copy]
        if not c or c.item ~= ref.item then
            refuse(T("not_in_materia", { item = names.item(ref.item) }))
            return -1
        end
        if used[ref.copy] then refuse(T("used_twice", { item = names.item(ref.item) })); return -1 end
        used[ref.copy] = t
        if row == "summon" and not M.is_summon(c.item) then
            refuse(T("wrong_slot", { item = names.item(c.item) }))
            return -1
        end
        if not where[ref.copy] and c.owner ~= M.NO_OWNER then
            refuse(T("held_away", { item = names.item(c.item) }))
        end
        return ref.copy
    end
    for _, a in ipairs(active) do
        local e, t = a.entry, a.t
        if e.parts.materia then
            rewrite[t] = true
            desired[t] = { weapon = {}, armor = {} }
            -- Positions on the gear t will have (a resolved code or copy-matched loadout comes already arranged).
            local sockets = e.sockets
            if not M.summon_sockets(state) then
                local kept = { weapon = {}, armor = {} }
                for _, row in ipairs(M.ROWS) do
                    for slot = 1, M.SOCKETS do
                        local ref = sockets[row][slot]
                        if ref and M.is_summon(ref.item) then
                            note(T("summon_needs_mod", { materia = ref_label(state, names, ref),
                                gear = T("gear_of", { who = names.member(t), gear = M.gear_word(row) }) }))
                        else
                            kept[row][slot] = ref
                        end
                    end
                end
                sockets = kept
            end
            if not e.arranged then
                -- A copy the game keeps past the drawn sockets, saved by a build before the socket fix (sockets turn
                -- 2026-12-06: "Cloud 3" asked for Cloud's HP Up in Buster Sword socket 6 at 4 sockets, and the preview
                -- said "No free socket"). With the same gear it's already where the loadout has it: it isn't asked
                -- for, and the guard below leaves it in place.
                local member, src = state.members[t], { weapon = {}, armor = {} }
                for _, row in ipairs(M.ROWS) do
                    local same = (after[t][row] or -1) == (member[row] or -1)
                    local count = M.socket_count(state, t, row)
                    for slot = 1, M.SOCKETS do
                        local ref = sockets[row][slot]
                        if not (ref and same and slot > count and ref.copy == member.sockets[row][slot]) then
                            src[row][slot] = ref
                        end
                    end
                end
                local issues
                sockets, issues = M.arrange(src, e.links or {}, {
                    weapon = M.gear_layout(state, t, "weapon", after[t].weapon),
                    armor = M.gear_layout(state, t, "armor", after[t].armor) }, options.rearrange)
                M.issue_texts(state, names, t, issues, plan)
            end
            for _, row in ipairs(M.ROWS) do
                for slot = 1, M.SOCKETS do desired[t][row][slot] = want(t, row, sockets[row][slot]) end
            end
            desired[t].summon = want(t, "summon", e.summon)
        end
    end
    if #plan.refusals > 0 then return plan end
    -- A copy used from a socket the game doesn't draw (sockets turn 2026-12-06: Cloud's hidden HP Up went into his
    -- armour, and his HP rose, so it had no effect where it was). The preview says where it came from.
    local hidden = {}
    for copy in pairs(used) do
        local at = where[copy]
        if at and at.row ~= "summon" and at.slot > M.socket_count(state, at.member, at.row) then
            hidden[#hidden + 1] = copy
        end
    end
    table.sort(hidden)
    for _, copy in ipairs(hidden) do
        local at, c = where[copy], state.copies[copy]
        note(T("hidden_from", { materia = M.materia_label(names, c.item, c.level), who = names.member(at.member),
                               gear = M.gear_word(at.row) }))
    end
    -- Everyone else starts from what they have.
    for m = 0, M.MEMBERS - 1 do
        if not rewrite[m] then
            local member = state.members[m]
            desired[m] = { weapon = {}, armor = {}, summon = member.summon or -1 }
            for _, row in ipairs(M.ROWS) do
                for slot = 1, M.SOCKETS do desired[m][row][slot] = member.sockets[row][slot] end
            end
        end
    end
    -- Copies the loadout takes from characters whose sockets aren't rewritten.
    for copy, t in pairs(used) do
        local at = where[copy]
        if at and at.member ~= t and not rewrite[at.member] then
            if not state.members[at.member].open then
                refuse(T("held_away", { item = names.item(state.copies[copy].item) }))
            elseif options.take == "never" then
                refuse(T("equipped_on", { item = names.item(state.copies[copy].item), who = names.member(at.member) }))
            else
                plan.takes[#plan.takes + 1] = { copy = copy, item = state.copies[copy].item, from = at,
                    text = names.item(state.copies[copy].item) .. " from " .. place_name(at, names) }
                if at.row == "summon" then desired[at.member].summon = -1
                else desired[at.member][at.row][at.slot] = -1 end
            end
        end
    end
    if #plan.refusals > 0 then return plan end

    -- Every filled socket must exist on the character's gear after the change. For loadout characters the guard: no
    -- Materia goes into a socket at or past the count the game draws, and a count that can't be read refuses the apply
    -- rather than guess. The one exception is a copy the game itself left past the count (Cloud's HP Up in Buster Sword
    -- socket 6 at 4 sockets, in 2,508 library saves): it stays where it is, untouched, when the gear row doesn't change
    -- and the loadout doesn't use it. For others whose gear the loadout changes, Materia in a socket that goes away
    -- returns to the inventory, as the game's own menu does.
    for m = 0, M.MEMBERS - 1 do
        local g = after[m] or taken_gear[m] or state.members[m]
        local member = state.members[m]
        for _, row in ipairs(M.ROWS) do
            local layout, item = M.gear_layout(state, m, row, row == "weapon" and g.weapon or g.armor)
            local thing = T("gear_of", { who = names.member(m), gear = M.gear_word(row) })
            if rewrite[m] and item and not layout then
                refuse(T("sockets_unknown", { gear = thing }))
                break
            end
            local count = layout and layout.count or (item and M.SOCKETS or 0)
            local same_gear = (row == "weapon" and g.weapon == member.weapon) or
                              (row == "armor" and g.armor == member.armor)
            for slot = 1, M.SOCKETS do
                local copy = desired[m][row][slot]
                local own = member.sockets[row][slot] or -1
                if rewrite[m] and slot > count and copy <= 0 and own > 0 and same_gear and not used[own] and
                   state.copies[own] and state.copies[own].owner == m then
                    desired[m][row][slot] = own
                    copy = own
                end
                local kept = rewrite[m] and copy == own and same_gear
                if copy > 0 and slot > count and not kept then
                    if rewrite[m] then
                        refuse(T("sockets_short", { gear = thing, n = count, k = slot }))
                        break
                    else
                        -- Someone outside the loadout loses a socket only when this apply changes that gear, or for a
                        -- stray copy (no owner, above). A socket the game itself filled stays as it is, even where the
                        -- layout data counts fewer (owner test 2026-12-04: Red XIII's sixth weapon socket after he
                        -- changed weapon by hand; to be checked in the game).
                        local changes = (row == "weapon" and g.weapon ~= member.weapon) or
                                        (row == "armor" and g.armor ~= member.armor)
                        if changes or state.copies[copy].owner == M.NO_OWNER then desired[m][row][slot] = -1 end
                    end
                end
            end
            -- (Links lost on the way are listed by M.arrange; the preview shows the links the gear will have.)
            plan.layouts[m] = plan.layouts[m] or {}
            plan.layouts[m][row] = layout or false
        end
    end
    if #plan.refusals > 0 then return plan end

    -- The writes. Owner bytes follow the final sockets. Every copy in a changed socket (leaving or arriving) gets its
    -- owner written, even when it doesn't change: the game's socket edit clears the owner of a copy that leaves a
    -- socket, so a copy moved between two sockets of one character came out with no owner (smoke turn 28: Cloud's
    -- HP Up after a loadout round trip) and the next plan refused the save.
    local owner_after, moved = {}, {}
    for m = 0, M.MEMBERS - 1 do
        local member = state.members[m]
        for _, row in ipairs(M.ROWS) do
            for slot = 1, M.SOCKETS do
                local old, new = member.sockets[row][slot], desired[m][row][slot]
                if old ~= new then
                    plan.writes.sockets[#plan.writes.sockets + 1] = { member = m, row = row, slot = slot, copy = new }
                    plan.changes[#plan.changes + 1] = { member = m, row = row, slot = slot, old = old, new = new }
                    if old > 0 then moved[old] = true end
                    if new > 0 then moved[new] = true end
                end
                if old > 0 and owner_after[old] == nil then owner_after[old] = M.NO_OWNER end
                if new > 0 then owner_after[new] = m end
            end
        end
        local old, new = member.summon or -1, desired[m].summon or -1
        if old ~= new then
            plan.writes.summons[#plan.writes.summons + 1] = { member = m, copy = new }
            plan.changes[#plan.changes + 1] = { member = m, row = "summon", slot = 1, old = old, new = new }
            if old > 0 then moved[old] = true end
            if new > 0 then moved[new] = true end
        end
        if old > 0 and owner_after[old] == nil then owner_after[old] = M.NO_OWNER end
        if new > 0 then owner_after[new] = m end
    end
    for copy, owner in pairs(owner_after) do
        local changed = state.copies[copy].owner ~= owner
        if changed or moved[copy] then plan.writes.owners[#plan.writes.owners + 1] = { copy = copy, owner = owner } end
        if changed and owner == M.NO_OWNER then
            plan.returns[#plan.returns + 1] = { copy = copy, item = state.copies[copy].item }
        end
    end
    table.sort(plan.writes.owners, function(a, b) return a.copy < b.copy end)
    table.sort(plan.returns, function(a, b) return a.copy < b.copy end)
    plan.rewritten = rewrite
    plan.ok = true
    plan.nothing = #plan.changes == 0 and #plan.writes.skills == 0 and #plan.takes == 0
    return plan
end

-- Matches a loadout in kind form (a pasted share code: refs { item, level }) to this player's own copies, giving a
-- loadout in copy form for M.plan, plus a report of what couldn't be matched exactly. Nothing is silently dropped:
-- everything left out is in the report, and the preview asks before applying the rest.
-- options.targets[i]: the character entry i goes on (default: the one it was shared from).
-- One planning round of M.resolve; also returns the placed socket refs that got no copy.
local function resolve_once(state, loadout, names, options)
    options = options or {}
    local missed = {}     -- socket refs with no copy to give (M.resolve plans again without them)
    local report = { missing = {}, lower = {}, unplaced = {}, notes = {}, lost = {}, crossed = {}, filled = {}, moved = false }
    local function add(list, text) list[#list + 1] = text end
    local where = M.locate(state)
    local resolved = { name = loadout.name, party = loadout.party, entries = {} }
    local targets, rewritten = {}, {}
    for i, e in ipairs(loadout.entries) do
        local t = options.targets and options.targets[i] or e.member
        targets[i] = t
        if e.parts.materia then rewritten[t] = true end
    end
    local used = {}

    -- A copy of Materia kind `item` for character t, wanted at `level` (owner, 2026-12-03):
    -- * a character loadout: the level first (exact, then nearest higher, then nearest lower), wherever the copy is,
    --   taking it from another character if need be (listed as taken); at the same level, one already on t or free first.
    -- * a team loadout: the same, but a copy on another member of the team is last, and never one that member's own
    --   entry wants (members don't take from each other); anyone outside the team can still be taken from.
    -- Never a copy held by someone the player can't edit (not open), a guest, or one already used by this loadout.
    local team = #loadout.entries > 1
    local wants_item = {}         -- wants_item[member][item] = true: what each team member's own entry asks for
    for i, e in ipairs(loadout.entries) do
        local t = targets[i]
        wants_item[t] = wants_item[t] or {}
        local refs = { e.summon }
        for _, row in ipairs(M.ROWS) do for slot = 1, M.SOCKETS do refs[#refs + 1] = e.sockets[row][slot] end end
        for _, ref in pairs(refs) do if ref then wants_item[t][ref.item] = true end end
    end
    local function pick(item, level, t, row, slot)
        local best, best_rank
        for id, c in pairs(state.copies) do
            if c.item == item and not used[id] then
                local at = where[id]
                local src
                if c.owner == M.NO_OWNER and not at then
                    src = 0                                            -- unequipped
                elseif at and at.member == t and state.members[t].open then
                    src = 0                                            -- already on t
                elseif at and at.member < M.MEMBERS and state.members[at.member].open then
                    if rewritten[at.member] and at.member ~= t then
                        if not (wants_item[at.member] and wants_item[at.member][item]) then src = 2 end
                    else
                        src = 1                                        -- outside the loadout: taken
                    end
                end
                if src then
                    local d = c.level - level
                    local lrank = d == 0 and 0 or d > 0 and d or 100 - d
                    local here = at and at.member == t and at.row == row and (row == "summon" or at.slot == slot)
                    local tie = here and 0 or (at and at.member == t) and 1 or 2
                    local rank
                    if team and src == 2 then rank = 1000000 + lrank * 100 + tie
                    else rank = lrank * 100 + src * 10 + tie end
                    if not best_rank or rank < best_rank or (rank == best_rank and id < best) then
                        best, best_rank = id, rank
                    end
                end
            end
        end
        if best then used[best] = true end
        return best
    end

    for i, e in ipairs(loadout.entries) do
        local t = targets[i]
        local member = state.members[t]
        local out = { member = e.member, parts = {}, skills = false, weapon = false, armor = false, accessory = false,
                      summon = false, sockets = { weapon = {}, armor = {} }, links = { weapon = {}, armor = {} } }
        for _, p in ipairs(M.PARTS) do out.parts[p] = e.parts[p] == true end
        resolved.entries[i] = out
        if not member or not member.open then
            -- the planner reports the character as unavailable
        else
            local who = names.member(t)
            -- Gear by item key.
            local weapon_item = M.weapon_item(state, member.weapon)
            local chosen = options.weapons and options.weapons[t]
            if chosen and state.weapons[chosen] then
                -- the weapon picked on a transfer (M.plan checks it); the sockets are placed on it
                out.parts.weapon = true
                out.weapon = { copy = chosen, item = state.weapons[chosen].item }
                weapon_item = state.weapons[chosen].item
            elseif out.parts.weapon and e.weapon then
                local found, owned
                for id, w in pairs(state.weapons) do
                    if w.item == e.weapon.item then
                        owned = true
                        if M.can_use(state, id, t) and not M.weapon_holder(state, id, t) then found = id end
                    end
                end
                if owned and not found then
                    add(report.notes, T("cant_use_keeps", { who = who, weapon = names.item(e.weapon.item) }))
                    out.parts.weapon = false
                elseif found then
                    out.weapon = { copy = found, item = e.weapon.item }
                    weapon_item = e.weapon.item
                    local shared = false
                    for slot = 1, 8 do if e.skills and (e.skills[slot] or -1) ~= -1 then shared = true end end
                    if shared then add(report.notes, T("skills_not_shared", { who = who, weapon = names.item(e.weapon.item) })) end
                else
                    add(report.missing, T("missing_gear", { item = names.item(e.weapon.item),
                                                            gear = T("gear_of", { who = who, gear = T("weapon_lc") }) }))
                    out.parts.weapon = false
                end
            else
                out.parts.weapon = false
            end
            local armor_item = M.gear_item(state, member.armor)
            for part in pairs(M.GEAR) do
                local want = e[part]
                if out.parts[part] and want then
                    local found
                    for id, g in pairs(state.gear) do if g.item == want.item and g.count > M.guests_wear(state, id) then found = id end end
                    if found and found ~= member[part] and not M.can_wear(want.item, t) then
                        add(report.notes, cant_wear(names, t, part, want.item))
                        out.parts[part] = false
                    elseif found then
                        out[part] = { copy = found, item = want.item }
                        if part == "armor" then armor_item = want.item end
                    else
                        add(report.missing, T("missing_gear", { item = names.item(want.item),
                            gear = T("gear_of", { who = who, gear = T(part == "armor" and "armour_lc" or "accessory_lc") }) }))
                        out.parts[part] = false
                    end
                else
                    out.parts[part] = false
                end
            end

            if out.parts.materia then
                -- Positions on the gear t will have (M.arrange: as saved, or rearranged to keep links). Only what's
                -- placed gets a copy below, so nothing is taken for a socket that isn't there.
                local w_layout = M.item_layout(state, t, "weapon", weapon_item)
                local a_layout = M.item_layout(state, t, "armor", armor_item)
                local placed, issues = M.arrange(e.sockets, e.links or {}, { weapon = w_layout, armor = a_layout },
                                                 options.rearrange)
                M.issue_texts(nil, names, t, issues, report)
                for _, row in ipairs(M.ROWS) do
                    local layout = row == "weapon" and w_layout or a_layout
                    for k = 0, M.SOCKETS // 2 - 1 do out.links[row][k] = layout and layout.linked[k] or false end
                    for slot = 1, M.SOCKETS do out.sockets[row][slot] = placed[row][slot] or false end
                end
                out.arranged = true
                out.summon = e.summon or false
            end
        end
    end

    -- Copies, highest wanted level first, so the best copies go where the code asks for the most.
    local wants = {}
    for i, out in ipairs(resolved.entries) do
        if out.parts.materia then
            for _, row in ipairs(M.ROWS) do
                for slot = 1, M.SOCKETS do
                    local ref = out.sockets[row][slot]
                    if ref then wants[#wants + 1] = { i = i, row = row, slot = slot, ref = ref } end
                end
            end
            if out.summon then wants[#wants + 1] = { i = i, row = "summon", ref = out.summon } end
        end
    end
    table.sort(wants, function(a, b)
        local la, lb = a.ref.level or 99, b.ref.level or 99
        if la ~= lb then return la > lb end
        if a.i ~= b.i then return a.i < b.i end
        if a.row ~= b.row then return a.row < b.row end
        return (a.slot or 0) < (b.slot or 0)
    end)
    for _, w in ipairs(wants) do
        local out, t = resolved.entries[w.i], targets[w.i]
        local id = (not w.ref.unknown) and pick(w.ref.item, w.ref.level or 99, t, w.row, w.slot) or nil
        local new = false
        if id then
            new = { copy = id, item = w.ref.item }
            local have = state.copies[id].level
            if w.ref.level and have < w.ref.level then
                add(report.lower, T("lower_level", { materia = M.materia_label(names, w.ref.item, have), level = M.level_text(w.ref.level) }))
            end
        else
            -- owned but no copy free (placed by this loadout, or held by someone away; smoke test T2): say so
            local owned = 0
            for _, c in pairs(state.copies) do if c.item == w.ref.item then owned = owned + 1 end end
            local materia = M.materia_label(names, w.ref.item, w.ref.level)
            add(report.missing, owned > 0 and T("missing_owned", { materia = materia, who = names.member(t), n = owned })
                or T("missing_materia", { materia = materia, who = names.member(t) }))
            if w.row ~= "summon" then missed[#missed + 1] = { ref = w.ref, text = report.missing[#report.missing] } end
        end
        if w.row == "summon" then out.summon = new else out.sockets[w.row][w.slot] = new end
    end
    return resolved, report, missed
end

-- Returns resolved, report = { missing, lower, unplaced, notes } (lists of texts; `missing` also lists unknown items).
-- Sockets go to the Materia the player has (sockets turn 2026-12-06: Aerith's Guard Stick kept socket 1 empty for a
-- Materia she doesn't own while "No free socket" listed two others): when a placed Materia has no copy to give, the
-- loadout is planned again without it, so what didn't fit fills its socket. Each round drops at least one, so the
-- loop ends; what's dropped stays listed under "You don't have".
function M.resolve(state, loadout, names, options)
    local drop, gone = {}, {}
    for _ = 1, 2 * M.SOCKETS + 1 do
        local trimmed = loadout
        if next(drop) then
            trimmed = {}
            for k, v in pairs(loadout) do trimmed[k] = v end
            trimmed.entries = {}
            for i, e in ipairs(loadout.entries) do
                local ne = {}
                for k, v in pairs(e) do ne[k] = v end
                ne.sockets = { weapon = {}, armor = {} }
                for _, row in ipairs(M.ROWS) do
                    for slot = 1, M.SOCKETS do
                        local ref = e.sockets and e.sockets[row] and e.sockets[row][slot]
                        ne.sockets[row][slot] = (ref and not drop[ref]) and ref or nil
                    end
                end
                trimmed.entries[i] = ne
            end
        end
        local resolved, report, missed = resolve_once(state, trimmed, names, options)
        if #missed == 0 then
            for _, text in ipairs(gone) do report.missing[#report.missing + 1] = text end
            return resolved, report
        end
        for _, m in ipairs(missed) do drop[m.ref] = true; gone[#gone + 1] = m.text end
    end
    error("resolve: sockets didn't settle")
end

local FIELD = { weapon = "w", armor = "a", accessory = "x" }

-- The plan as text for MateriaLoadoutsNative.Apply: the snapshot hash it was made on, then the writes.
function M.encode(state, plan)
    local out = { "apply\t" .. state.hash }
    for _, w in ipairs(plan.writes.gear) do out[#out + 1] = table.concat({ "e", w.member, FIELD[w.part], w.copy }, "\t") end
    for _, w in ipairs(plan.writes.skills) do out[#out + 1] = table.concat({ "k", w.weapon, w.slot - 1, w.skill }, "\t") end
    for _, w in ipairs(plan.writes.sockets) do
        out[#out + 1] = table.concat({ "s", w.member, w.row == "weapon" and "w" or "a", w.slot - 1, w.copy }, "\t")
    end
    for _, w in ipairs(plan.writes.summons) do out[#out + 1] = table.concat({ "S", w.member, w.copy }, "\t") end
    for _, w in ipairs(plan.writes.owners) do out[#out + 1] = table.concat({ "o", w.copy, w.owner }, "\t") end
    return table.concat(out, "\n") .. "\n"
end

-- Applies a plan to a parsed state (what the native side does to memory), for tests and the harness check.
function M.simulate(state, plan)
    for _, w in ipairs(plan.writes.gear) do state.members[w.member][w.part] = w.copy end
    for _, w in ipairs(plan.writes.skills) do state.weapons[w.weapon].skills[w.slot] = w.skill end
    for _, w in ipairs(plan.writes.sockets) do state.members[w.member].sockets[w.row][w.slot] = w.copy end
    for _, w in ipairs(plan.writes.summons) do state.members[w.member].summon = w.copy end
    for _, w in ipairs(plan.writes.owners) do state.copies[w.copy].owner = w.owner end
    return state
end

-- The invariants after any apply: each Materia copy in at most one place, owner bytes agree with the sockets, no
-- copy created or lost, no gear stack worn more times than owned, weapons only on characters who can use them, every
-- filled socket on the gear. Returns true or false, why.
function M.check(state, before)
    local seen, worn = {}, {}
    for m = 0, M.MEMBERS - 1 do
        local member = state.members[m]
        local function visit(copy)
            if copy and copy > 0 then
                if seen[copy] then return false, "copy " .. copy .. " in two places" end
                seen[copy] = m
                if not state.copies[copy] then return false, "copy " .. copy .. " has no record" end
                if state.copies[copy].owner ~= m then return false, "copy " .. copy .. " owner mismatch" end
            end
            return true
        end
        for _, row in ipairs(M.ROWS) do
            local count = M.socket_count(state, m, row)     -- no armour: no sockets (owner test 2026-12-04)
            for slot, copy in ipairs(member.sockets[row]) do
                local ok, why = visit(copy)
                if not ok then return false, why end
                -- A copy past the sockets the game draws is allowed only where the game itself left it (2,508 library
                -- saves hold Cloud's HP Up in Buster Sword socket 6 at 4 or 5 sockets): unchanged since `before`, or,
                -- with no `before`, owned by the character. An apply never puts one there.
                local kept = before and before.members[m].sockets[row][slot] == copy
                if not before then kept = state.copies[copy] and state.copies[copy].owner == m end
                if copy > 0 and slot > count and not kept then
                    return false, "character " .. m .. " " .. row .. " socket " .. slot .. " beyond the gear"
                end
            end
        end
        local ok, why = visit(member.summon)
        if not ok then return false, why end
        for part in pairs(M.GEAR) do
            local id = member[part]
            if id and id > 0 then worn[id] = (worn[id] or 0) + 1 end
        end
        if member.weapon and member.weapon > 0 and member.open and not M.can_use(state, member.weapon, m) then
            return false, "character " .. m .. " holds a weapon they can't use"
        end
    end
    for id, n in pairs(worn) do
        if not state.gear[id] or n + M.guests_wear(state, id) > state.gear[id].count then return false, "gear " .. id .. " worn " .. n .. " times" end
    end
    for copy, c in pairs(state.copies) do
        if c.owner < M.MEMBERS and seen[copy] == nil then return false, "copy " .. copy .. " owned but in no socket" end
        if before and not before.copies[copy] then return false, "copy " .. copy .. " appeared" end
    end
    if before then
        for copy in pairs(before.copies) do
            if not state.copies[copy] then return false, "copy " .. copy .. " lost" end
        end
    end
    return true
end

return M
