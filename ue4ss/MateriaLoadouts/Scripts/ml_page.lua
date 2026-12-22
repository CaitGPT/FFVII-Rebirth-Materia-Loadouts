-- Materia Loadouts: what the loadouts page shows and offers, as plain data. Pure Lua (no widgets, no game calls):
-- the UI layer (ml_ui) writes these texts into the game's own list cells, info panel and Yes/No window, so the same
-- logic is tested offline (tests/page_test.lua).
--
-- names = { member = fn(index) -> name, item = fn(item key) -> name } (in game: the game's own text lookup).
local store_lib = require("ml_store")
local ml_text = require("ml_text")
local T = ml_text.t
local game_lang = ml_text.lang

local M = {}

M.PART_NAMES = { materia = "Materia", weapon = "Weapon", armor = "Armour", accessory = "Accessory" }
local PART_ORDER = { "materia", "weapon", "armor", "accessory" }

-- The words offered for a name when there's no keyboard (a pad): the characters in it, then build words.
-- Build words: Final Fantasy jobs (owner, 2026-12-03: "use like the jobs from Final Fantasy as the build words"),
-- in the series' usual English spellings, alphabetical so a pad scrolls to one quickly. With a character name the
-- longest is "Cait Sith: Mystic Knight" (24 characters), inside the overview row's 26. Also the game's harder fights
-- (owner, 2026-12-05: "add Brutal, Legendary and Simulator to the word choices for loadout names so Cloud: Legendary
-- is possible"), in the same alphabetical list; with the character's name, 40 suggestions, the list's limit. Other
-- languages: ml_text.job (the usual Japanese job names, the game's words for the fight tiers), in this order.
M.NAME_WORDS = { "Arcanist", "Archer", "Bard", "Beastmaster", "Berserker", "Black Mage", "Blue Mage", "Brutal",
                 "Chemist", "Dancer", "Dark Knight", "Dragoon", "Fighter", "Freelancer", "Geomancer", "Gladiator",
                 "Gunner", "Knight", "Legendary", "Machinist", "Mime", "Monk", "Mystic Knight", "Ninja", "Onion Knight",
                 "Oracle", "Paladin", "Ranger", "Red Mage", "Sage", "Samurai", "Scholar", "Simulator", "Spellblade",
                 "Summoner", "Thief", "Time Mage", "Warrior", "White Mage" }
M.MAX_SUGGESTIONS = 40

-- Boss names for Rename (owner, 2026-12-04: "include in the list of names particular bosses ... to help people organize
-- their loadouts"; chapters dropped by the owner). The story bosses, in story order, from Boss Rematch's list
-- (FFVII-Rebirth-Story-Rematch data/bosses.json), without its places in brackets, each fight once. English as written;
-- other languages get the game's enemy names (ml_text.boss). With a character in front the longest, "Cait Sith:
-- Crimson Mare Mk. II", is 30 characters, inside a name's 32 (Japanese: "ケット・シー：ルーファウス＆ダークネイション", 22).
M.BOSS_NAMES = { "Materia Guardian", "Midgardsormr", "Rude and Elena", "Mythril Golem", "Terror of the Deep", "Roche",
                 "Jenova Emergent", "Grasptropod", "Custom Valkyrie", "Gigatrice", "Dyne", "Anuran Suppressor",
                 "Specimen H1024", "Crimson Mare Mk. II", "Gi Nattak", "Forgotten Specimen", "Galian Beast", "Abzu",
                 "Rufus and Darkstar", "Red Dragon", "Reno and Rude", "Tseng and Elena", "Demon Gate",
                 "Jenova Lifeclinger", "Sephiroth Reborn" }

local function members_text(loadout, names)
    if #loadout.entries >= 7 then return T("everyone") end
    local list = {}
    for _, e in ipairs(loadout.entries) do list[#list + 1] = names.member(e.member) end
    return table.concat(list, T("names_sep"))
end

local function parts_text(loadout)
    local has = {}
    for _, e in ipairs(loadout.entries) do for p, on in pairs(e.parts) do if on then has[p] = true end end end
    local list = {}
    for _, p in ipairs(PART_ORDER) do if has[p] then list[#list + 1] = M.PART_NAMES[p] end end
    return table.concat(list, " · ")
end

-- The 10 rows for character m: { slot, title, value, detail, filled, team, shared }. value: the row's place among its
-- kind ("2/4", "5/6"), at the right of the row, so the list shows how many rows of each kind there are and that it
-- goes on past the rows on screen (owner, 2026-12-04).
function M.rows(store, m, names)
    local out = {}
    local n = { [false] = 0, [true] = 0 }
    local total = { [false] = store_lib.CHARACTER_SLOTS, [true] = store_lib.TEAM_SLOTS }
    for _, row in ipairs(store_lib.view(store, m)) do
        local l = row.loadout
        n[row.team] = n[row.team] + 1
        local r = { slot = row.slot, team = row.team, filled = l and true or false,
                    value = n[row.team] .. "/" .. total[row.team] }
        if l then
            r.title = l.name
            r.shared = l.kind == "kinds"
            r.detail = members_text(l, names) .. " — " .. parts_text(l) .. (r.shared and " (shared code)" or "")
        else
            r.title = row.team and T("empty_team") or T("empty_slot")
            r.detail = row.team and T("team_detail") or T("member_detail", { name = names.member(m) })
        end
        out[#out + 1] = r
    end
    return out
end

-- What each action does, for the info panel while it's selected (ml_text: info_<action>).
M.ACTION_INFO = setmetatable({}, { __index = function(_, id)
    if ml_text.WORDS["info_" .. id] then return T("info_" .. id) end
end })

-- What pressing a row offers, in order: { id, label }. One word each (owner, 2026-12-04: "apply, transfer, share,
-- overwrite, rename, or delete"); the info panel says what each does.
function M.actions(row, names, m)
    if not row.filled then
        return { { id = "save", label = T("save") }, { id = "paste", label = T("paste") } }
    end
    local list = { { id = "apply", label = T("apply") } }
    if not row.team then list[#list + 1] = { id = "apply_to", label = T("transfer") } end
    list[#list + 1] = { id = "share", label = T("share") }
    list[#list + 1] = { id = "overwrite", label = T("overwrite") }
    list[#list + 1] = { id = "rename", label = T("rename") }
    list[#list + 1] = { id = "delete", label = T("delete") }
    return list
end

-- Who a new loadout in this slot is saved from: a character slot holds that character; a team slot offers the
-- choices below (the battle party isn't read from the save yet).
function M.save_choices(slot, state, names)
    local m = store_lib.slot_member(slot)
    if m ~= nil then return { { id = "member", label = names.member(m), members = { m } } } end
    local open = {}
    for i = 0, 6 do if state.members[i] and state.members[i].open then open[#open + 1] = i end end
    return { { id = "everyone", label = T("everyone_available"), members = open },
             { id = "pick", label = T("choose"), members = nil } }
end

-- Name suggestions for a pad: the characters in it, each build word, then numbered (never one already used).
-- m: the character whose page it is. A one-character loadout's words go with that character, not the one it was
-- saved from (owner, 2026-12-04: a loadout applied from Cloud to Yuffie offered only "Cloud: ..." names).
function M.name_suggestions(store, loadout, names, m)
    local list, seen = {}, {}
    local function add(n)
        n = store_lib.clean_name(n)
        if n ~= "" and not seen[n] then seen[n] = true; list[#list + 1] = store_lib.next_name(store, n) end
    end
    local lead = names.member(m or loadout.entries[1].member)
    add(#loadout.entries == 1 and lead or members_text(loadout, names))
    for _, word in ipairs(M.NAME_WORDS) do
        word = ml_text.job(word)
        add(#loadout.entries == 1 and T("name_with", { lead = lead, word = word }) or word)
    end
    -- the characters' own name first, then the jobs; the list scrolls (its cells are made only for the rows shown)
    while #list > M.MAX_SUGGESTIONS do table.remove(list) end
    return list
end

-- The boss names, as name_suggestions: with the character in front for a one-character loadout.
function M.boss_suggestions(store, loadout, names, m)
    local list, seen = {}, {}
    local lead = #loadout.entries == 1 and names.member(m or loadout.entries[1].member) or nil
    for _, boss in ipairs(M.BOSS_NAMES) do
        boss = ml_text.boss(boss)
        local n = store_lib.clean_name(lead and T("name_with", { lead = lead, word = boss }) or boss)
        if not seen[n] then seen[n] = true; list[#list + 1] = store_lib.next_name(store, n) end
    end
    return list
end

-- Pasting a code into a slot: refuses a code with several characters in a character slot.
-- Returns options for model.resolve/plan ({ targets }) or nil, why.
function M.paste_targets(slot, loadout, names)
    local m = store_lib.slot_member(slot)
    if m == false then return nil, "no such slot" end
    if m ~= nil then
        if #loadout.entries ~= 1 then
            return nil, T("code_members", { n = #loadout.entries })
        end
        return { targets = { m } }
    end
    return { targets = nil }
end

-- A Materia's name in a list under a "Materia" heading: without the word "Materia" after each one (owner, 2026-12-03:
-- "we don't need to include the word materia alongside each named item... it would help that section look a little
-- bit less cluttered"). Only the English suffix is taken off; other languages' names are left as the game gives them.
local function materia_name(names, item)
    return (names.item(item):gsub(" Materia$", ""))
end
M.materia_name = materia_name

-- A Materia level in stars, as the game shows it (owner, 2026-12-05: "Magnify 2★", no gap).
M.STAR = "★"
local function stars(level) return level and (tostring(level) .. M.STAR) or "" end
M.stars = stars

local function copy_name(state, id, names)
    if not id or id <= 0 then return T("empty_copy") end
    local c = state.copies[id]
    if not c then return "?" end
    return T("materia_level", { name = materia_name(names, c.item), level = stars(c.level) })
end

-- One gear row's Materia in socket order, a linked pair joined with " + " (owner, 2026-12-05, the game's bar between
-- linked sockets): "Fire 3★ + Elemental 2★, Healing 4★". label(slot) gives a socket's name or nil when it's empty;
-- linked(k) says sockets 2k+1 and 2k+2 are linked and the pair does something (works_together). "none" when the row
-- is empty.
local function row_text(label, linked)
    local parts, slot = {}, 1
    while slot <= 8 do
        local a = label(slot)
        local b = slot % 2 == 1 and label(slot + 1) or nil
        if a and b and linked((slot - 1) // 2) then
            parts[#parts + 1] = T("pair", { a = a, b = b })
            slot = slot + 2
        else
            if a then parts[#parts + 1] = a end
            slot = slot + 1
        end
    end
    return #parts > 0 and table.concat(parts, T("list_sep")) or T("none")
end
M.row_text = row_text
-- " + " only for a pair that does something together (owner, 2026-12-06: "that should only be the case when the
-- linkage provides some effect. For instance, linked magnify and fire grants the fire spell the magnify effect, but HP
-- up linked with fire grants nothing"), from the game's support data (ml_model.pair_effect).
local function works_together(x_item, y_item)
    return x_item ~= nil and y_item ~= nil and require("ml_model").pair_effect(x_item, y_item) ~= nil
end
M.works_together = works_together
local function gear_name(state, part, id, names)
    if not id or id <= 0 then return T("no_gear") end
    local item = part == "weapon" and (state.weapons[id] and state.weapons[id].item) or (state.gear[id] and state.gear[id].item)
    return item and names.item(item) or "?"
end
local ROW_WORD = setmetatable({}, { __index = function(_, row)
    local name = ({ weapon = "weapon", armor = "armour", accessory = "accessory", summon = "summon" })[row]
    return name and T(name)
end })
-- "weapon" or "armour" in a sentence, and "Cloud's weapon".
local function gear_word(row) return T(row == "armor" and "armour_lc" or "weapon_lc") end
M.gear_word = gear_word

-- The preview: what changes, per character, then what's taken, returned, missing or different. Returns
-- { lines = { { text, indent } }, choice = bool (the player must agree to apply only part), confirm = label }.
function M.preview(state, plan, report, names, opts)
    opts = opts or {}
    local lines = {}
    local function add(text, indent) lines[#lines + 1] = { text = text, indent = indent or 0 } end
    report = report or { missing = {}, lower = {}, unplaced = {}, notes = {} }
    if not plan.ok then
        add(T("cant_apply"))
        for _, r in ipairs(plan.refusals) do add(r, 1) end
        add(T("nothing_changed"))
        return { lines = lines, choice = false, confirm = nil }
    end
    -- Per character: gear changes one per line, then the Materia each changed gear row will hold, in socket order with
    -- linked pairs joined (owner, 2026-12-05: "weapon and then the materia in it, and then armor and then the materia
    -- in it"). Grouped in order of the character.
    local by_member, order = {}, {}
    local function slot_of(m)
        if not by_member[m] then by_member[m] = { gear = {}, rows = {} }; order[#order + 1] = m end
        return by_member[m]
    end
    for _, c in ipairs(plan.changes) do
        local b = slot_of(c.member)
        if c.slot == nil then
            b.gear[#b.gear + 1] = T("part_line", { part = ROW_WORD[c.row], text = T("change", {
                old = gear_name(state, c.row, c.old, names), new = gear_name(state, c.row, c.new, names) }) })
        else
            b.rows[c.row] = true
            if c.old and c.old > 0 and not (c.new and c.new > 0) then b.out = (b.out or 0) + 1 end
            if c.new and c.new > 0 then b.incoming = true end
        end
    end
    -- The sockets after the apply.
    local after = {}
    local function sockets_after(m)
        if not after[m] then
            local member = state.members[m]
            local t = { weapon = {}, armor = {}, summon = member.summon or -1 }
            for _, row in ipairs({ "weapon", "armor" }) do
                for slot = 1, 8 do t[row][slot] = member.sockets[row][slot] or -1 end
            end
            for _, w in ipairs(plan.writes.sockets) do if w.member == m then t[w.row][w.slot] = w.copy end end
            for _, w in ipairs(plan.writes.summons) do if w.member == m then t.summon = w.copy end end
            after[m] = t
        end
        return after[m]
    end
    table.sort(order)
    -- A row lists only the sockets the game draws (coordinator 2026-12-06: Cloud's preview showed the game-kept hidden
    -- HP Up as if applied). A Materia the apply leaves in a socket past the drawn count gets one note instead.
    local kept_hidden = {}
    for _, m in ipairs(order) do
        local b = by_member[m]
        add(names.member(m))
        for _, g in ipairs(b.gear) do add(g, 1) end
        -- Someone the loadout only takes from: a count, as before (their rows would repeat "Taken from" below).
        local only_loses = plan.rewritten and not plan.rewritten[m] and not b.incoming
        if only_loses and (b.out or 0) > 0 then add(T("materia_removed", { n = b.out or 0 }), 1) end
        for _, row in ipairs({ "weapon", "armor" }) do
            if b.rows[row] and not only_loses then
                local t = sockets_after(m)[row]
                local layout = plan.layouts and plan.layouts[m] and plan.layouts[m][row]
                local drawn = layout and layout.count or 8
                for slot = drawn + 1, 8 do
                    local id = t[slot]
                    if id and id > 0 then
                        kept_hidden[#kept_hidden + 1] = T("kept_hidden", { materia = copy_name(state, id, names),
                            who = names.member(m), gear = gear_word(row) })
                    end
                end
                add(T("row_materia", { part = ROW_WORD[row], text = row_text(function(slot)
                    local id = t[slot]
                    return slot <= drawn and id and id > 0 and copy_name(state, id, names) or nil
                end, function(k)
                    if not (layout and layout.linked[k] and 2 * k + 2 <= layout.count) then return false end
                    local a, b = state.copies[t[2 * k + 1] or -1], state.copies[t[2 * k + 2] or -1]
                    return works_together(a and a.item, b and b.item)
                end) }), 1)
            end
        end
        -- The Summon slot names what it held as well (audit of rui3: a summon went back to the inventory and no line
        -- said so): "Summon: Ifrit 2★ → none, back to your inventory".
        if b.rows.summon and not only_loses then
            local old, id = state.members[m].summon or -1, sockets_after(m).summon
            local new = id and id > 0 and copy_name(state, id, names) or T("none")
            local line = T("part_line", { part = ROW_WORD.summon,
                text = old > 0 and T("change", { old = copy_name(state, old, names), new = new }) or new })
            if old > 0 and not (id and id > 0) then
                local home = true
                for _, w in ipairs(plan.writes.summons) do if w.copy == old then home = false end end
                for _, w in ipairs(plan.writes.sockets) do if w.copy == old then home = false end end
                if home then line = T("back_home", { line = line }) end
            end
            add(line, 1)
        end
    end
    if #plan.writes.skills > 0 then add(T("skills_set", { n = #plan.writes.skills })) end
    local function section(title, list, f)
        if #list == 0 then return end
        add(title)
        for _, x in ipairs(list) do add(f and f(x) or x, 1) end
    end
    -- What's taken, by whom it's taken from: "Cloud: 16 Materia, Cetran Armlet, Genji Gloves".
    local takes, from_order = {}, {}
    for _, t in ipairs(plan.takes) do
        local m = t.gear and t.member or (t.from and t.from.member)
        if m ~= nil then
            if not takes[m] then takes[m] = { materia = 0, gear = {} }; from_order[#from_order + 1] = m end
            if t.gear then table.insert(takes[m].gear, names.item(t.item)) else takes[m].materia = takes[m].materia + 1 end
        end
    end
    local taken = {}
    for _, m in ipairs(from_order) do
        local parts = {}
        if takes[m].materia > 0 then parts[#parts + 1] = T("materia_count", { n = takes[m].materia }) end
        for _, g in ipairs(takes[m].gear) do parts[#parts + 1] = g end
        taken[#taken + 1] = T("who_list", { who = names.member(m), text = table.concat(parts, T("list_sep")) })
    end
    section(T("sec_taken"), taken)
    -- Named, not only counted (owner, 2026-12-05: "it would be nice to have those returned materia listed").
    local returned = {}
    for _, r in ipairs(plan.returns) do returned[#returned + 1] = copy_name(state, r.copy, names) end
    section(T("sec_back"), returned)
    section(T("sec_missing"), report.missing)
    section(T("sec_lower"), report.lower)
    local function both(x, y)
        local out = {}
        for _, v in ipairs(x or {}) do out[#out + 1] = v end
        for _, v in ipairs(y or {}) do out[#out + 1] = v end
        return out
    end
    local unplaced = both(report.unplaced, plan.unplaced)
    local lost = both(report.lost, plan.lost)
    section(T("sec_unplaced"), unplaced)
    -- Links the gear to come doesn't have where these pairs sit (owner, 2026-12-05: "linked slot does not exist"),
    -- and the question when rearranging keeps more of them.
    section(T("sec_lost"), lost)
    if opts.offer_rearrange then add(T("ask_rearrange")) end
    section(T("sec_crossed"), both(report.crossed, plan.crossed))
    section(T("sec_filled"), both(report.filled, plan.filled))
    if opts.rearranged and (report.moved or plan.moved) then add(T("rearranged")) end
    local away = {}
    for _, m in ipairs(plan.unavailable) do away[#away + 1] = names.member(m) end
    section(T("sec_away"), away)
    section(T("sec_note"), both(plan.notes, kept_hidden))
    section(T("sec_note"), report.notes)
    if plan.nothing then
        add(T("all_match"))
        return { lines = lines, choice = false, confirm = nil }
    end
    local partial = #report.missing > 0 or #unplaced > 0 or #plan.unavailable > 0
    return { lines = lines, choice = partial, confirm = partial and T("apply_rest") or T("apply"), lost = #lost }
end

-- Our own line breaks for the info panel. The game's text box wraps a long line by itself, and its continuation then
-- starts at the left margin, under the character's name (gate audit 2026-12-06, g4-info: "Empowerment 2★" under
-- "Cloud"). So a line longer than M.WRAP characters is broken at a ", " (never inside a "X + Y" pair), or at a space
-- if one piece is still too long, and each continuation is indented two spaces deeper than its line. The panel showed
-- 53 characters of that line at 1080p; 50 leaves room for wide letters.
M.WRAP = 50
local function ulen(s) return utf8.len(s) or #s end
-- Text with full-width (Japanese) characters: widths in columns (a full-width character counts 2, so 25 of them to a
-- line), a list of Materia broken after a "、", and a sentence (no spaces in Japanese) between any two characters
-- (game_lang.wrap). Each continuation is indented two spaces deeper, as for English.
local function wrap_wide(prefix, text)
    local width = game_lang.width
    if width(prefix) + width(text) <= M.WRAP then return prefix .. text end
    local room = math.max(M.WRAP - width(prefix) - 2, 10)
    local units = {}
    local function piece(t, entry)
        if width(t) <= room then units[#units + 1] = { t = t, join = entry }; return end
        for _, l in ipairs(game_lang.wrap(t, room)) do units[#units + 1] = { t = l, join = false } end
    end
    if text:find("★", 1, true) then
        local rest = text
        while true do
            local _, b = rest:find("、", 1, true)
            if not b then piece(rest, true); break end
            piece(rest:sub(1, b), true)
            rest = rest:sub(b + 1)
        end
    else
        piece(text, false)
    end
    local out, line = {}, nil
    for _, u in ipairs(units) do
        if line and u.join and width(line) + width(u.t) <= M.WRAP then
            line = line .. u.t
        else
            if line then out[#out + 1] = line end
            line = (line and (prefix .. "  ") or prefix) .. u.t
        end
    end
    out[#out + 1] = line
    return table.concat(out, "\n")
end
M.wrap_wide = wrap_wide
local function wrap_line(prefix, text)
    if game_lang.width(text) ~= ulen(text) then return wrap_wide(prefix, text) end
    if ulen(prefix) + ulen(text) <= M.WRAP then return prefix .. text end
    local pieces = {}
    local rest = text
    -- a list of Materia ("Healing 4★, Fire 3★") breaks between entries; a sentence breaks between words
    while text:find("★", 1, true) do
        local at = rest:find(", ", 1, true)
        if not at then pieces[#pieces + 1] = rest; break end
        pieces[#pieces + 1] = rest:sub(1, at)          -- keep the comma with its piece
        rest = rest:sub(at + 2)
    end
    if #pieces == 0 then pieces[1] = text end
    local words = {}
    for _, piece in ipairs(pieces) do
        if ulen(prefix) + 2 + ulen(piece) <= M.WRAP then
            words[#words + 1] = piece
        else
            for w in piece:gmatch("%S+") do words[#words + 1] = w end
        end
    end
    local out, line, width = {}, prefix, M.WRAP
    local fresh = true
    for _, w in ipairs(words) do
        if fresh then
            line, fresh = line .. w, false
        elseif ulen(line) + 1 + ulen(w) <= width then
            line = line .. " " .. w
        else
            out[#out + 1] = line
            line = prefix .. "  " .. w
        end
    end
    out[#out + 1] = line
    return table.concat(out, "\n")
end
M.wrap_line = wrap_line

local function lines_text(lines)
    local out = {}
    for _, l in ipairs(lines) do out[#out + 1] = wrap_line(string.rep("  ", l.indent), l.text) end
    return table.concat(out, "\n")
end
M.lines_text = lines_text

-- What the info panel holds without running off the screen (owner, 2026-12-04: a team preview with more than four
-- characters ran off it; RebirthUI keeps at most 768 characters). A longer text is split into list rows instead.
-- English counts bytes, as before; other languages characters (a Japanese character is 3 bytes but one of the 768).
M.INFO_MAX_LINES = 14
M.INFO_MAX_BYTES = 700
function M.fits(text)
    local _, breaks = text:gsub("\n", "")
    local size = ml_text.english() and #text or game_lang.len(text)
    return size <= M.INFO_MAX_BYTES and breaks + 1 <= M.INFO_MAX_LINES
end

-- The preview's lines as blocks: each unindented line with the indented lines under it.
function M.blocks(lines)
    local out = {}
    for _, l in ipairs(lines) do
        if l.indent == 0 or #out == 0 then out[#out + 1] = { title = l.text, lines = { l } }
        else table.insert(out[#out].lines, l) end
    end
    return out
end

-- A loadout's contents for the info panel: per character, gear and Materia by name.
function M.describe(loadout, state, names)
    local lines = {}
    for _, e in ipairs(loadout.entries) do
        lines[#lines + 1] = names.member(e.member)
        local function ref_name(ref)
            if not ref then return nil end
            local item = ref.item
            local level = ref.level or (state and ref.copy and state.copies[ref.copy] and state.copies[ref.copy].level)
            return level and T("materia_level", { name = materia_name(names, item), level = stars(level) })
                or materia_name(names, item)
        end
        local function gear_line(row, item)
            lines[#lines + 1] = "  " .. T("part_line", { part = ROW_WORD[row], text = names.item(item) })
        end
        if e.parts.weapon and e.weapon then gear_line("weapon", e.weapon.item) end
        if e.parts.armor and e.armor then gear_line("armor", e.armor.item) end
        if e.parts.accessory and e.accessory then gear_line("accessory", e.accessory.item) end
        if e.parts.materia then
            -- per gear row, in socket order, linked pairs that do something joined as they were when saved
            local any = false
            for _, row in ipairs({ "weapon", "armor" }) do
                local filled = false
                for slot = 1, 8 do if e.sockets[row][slot] then filled = true end end
                if filled then
                    any = true
                    local links = e.links and e.links[row] or {}
                    lines[#lines + 1] = "  " .. T("row_materia", { part = ROW_WORD[row], text =
                        row_text(function(slot) return ref_name(e.sockets[row][slot]) end,
                                 function(k)
                                     local a, b = e.sockets[row][2 * k + 1], e.sockets[row][2 * k + 2]
                                     return links[k] == true and works_together(a and a.item, b and b.item)
                                 end) })
                end
            end
            local sm = ref_name(e.summon)
            if sm then any = true; lines[#lines + 1] = "  " .. T("part_line", { part = ROW_WORD.summon, text = sm }) end
            if not any then lines[#lines + 1] = "  " .. T("materia_none") end
        end
    end
    for i, l in ipairs(lines) do
        local prefix, body = l:match("^( *)(.*)$")
        lines[i] = wrap_line(prefix, body)
    end
    local text = table.concat(lines, "\n")
    if M.fits(text) then return text end
    -- too long for the panel (a big team): one line per character; the preview shows each one in full
    lines = {}
    for _, e in ipairs(loadout.entries) do
        local parts = {}
        if e.parts.weapon and e.weapon then parts[#parts + 1] = ROW_WORD.weapon end
        if e.parts.armor and e.armor then parts[#parts + 1] = ROW_WORD.armor end
        if e.parts.accessory and e.accessory then parts[#parts + 1] = ROW_WORD.accessory end
        if e.parts.materia then
            local n = e.summon and 1 or 0
            for _, row in ipairs({ "weapon", "armor" }) do for slot = 1, 8 do if e.sockets[row][slot] then n = n + 1 end end end
            parts[#parts + 1] = T("materia_count", { n = n })
        end
        lines[#lines + 1] = T("who_list", { who = names.member(e.member), text = table.concat(parts, T("list_sep")) })
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = T("apply_full")
    return table.concat(lines, "\n")
end

-- The page as a small state machine over one list. env gives it the game:
--   env.store, env.state() -> the current snapshot (read once per slot press), env.apply(state, plan) -> ok, why,
--   env.save_store(), env.copy_text(text) -> status ("copied" or why not), env.paste_text() -> status, text,
--   env.items (known item keys), env.names, env.model, env.share.
-- Levels: slots -> actions -> (confirm | names | targets | who | pick | message). Every press does one bounded piece
-- of work, so nothing waits for a later hook call.
local Page = {}
Page.__index = Page

-- Which loadout a character has on (the owner, decision 1, 2026-12-03: the overview's fourth row names it, as the
-- other rows name the weapon, armour and accessory). A loadout is on when, for every part it holds for that character,
-- what they wear now is the same: weapon, armour and accessory by item (and the weapon's skills, for the player's own
-- saves; shared codes don't apply skills), each socket and the Summon slot by Materia kind (and level, for a shared
-- code, whose levels are what it asks for). Copies aren't compared: two Fire Lv 3 swapped are the same loadout.
local function same_ref(ref, item, level, kinds)
    if not ref then return item == nil end
    if item == nil or ref.item ~= item then return false end
    return not kinds or ref.level == nil or ref.level == level
end

function M.matches(state, entry, kinds)
    local model = require("ml_model")
    local member = state and state.members[entry.member]
    if not member then return false end
    local parts = entry.parts or {}
    if parts.weapon then
        if not same_ref(entry.weapon, model.weapon_item(state, member.weapon)) then return false end
        if entry.skills and not kinds then
            local w = state.weapons[member.weapon]
            for slot = 1, 8 do
                if (entry.skills[slot] or -1) ~= ((w and w.skills[slot]) or -1) then return false end
            end
        end
    end
    if parts.armor and not same_ref(entry.armor, model.gear_item(state, member.armor)) then return false end
    if parts.accessory and not same_ref(entry.accessory, model.gear_item(state, member.accessory)) then return false end
    if parts.materia then
        local function kind_of(copy)
            local c = copy and copy > 0 and state.copies[copy]
            if c then return c.item, c.level end
        end
        for _, row in ipairs(model.ROWS) do
            -- only the sockets the game draws (a Materia it keeps past them is out of sight and out of the loadout)
            for slot = 1, model.socket_count(state, entry.member, row) do
                local item, level = kind_of(member.sockets[row][slot])
                if not same_ref(entry.sockets[row][slot], item, level, kinds) then return false end
            end
        end
        local item, level = kind_of(member.summon)
        if not same_ref(entry.summon, item, level, kinds) then return false end
    end
    return true
end

-- The name of the loadout character m has on, or nil: among the character's own slots and the team slots holding
-- them, the one last applied to them if it still matches, else the first that matches in slot order.
function M.equipped_name(store, state, m, last_slot)
    -- the last applied first; a one-character loadout applied to someone else counts for them
    local last = last_slot and store.slots[last_slot]
    if last then
        for _, e in ipairs(last.entries) do
            local mine = e
            if e.member ~= m and #last.entries == 1 then
                mine = {}
                for k, v in pairs(e) do mine[k] = v end
                mine.member = m
            end
            if mine.member == m and M.matches(state, mine, last.kind == "kinds") then return last.name end
        end
    end
    local found
    for _, row in ipairs(require("ml_store").view(store, m)) do
        local L = row.loadout
        if L then
            for _, e in ipairs(L.entries) do
                if e.member == m and M.matches(state, e, L.kind == "kinds") then
                    found = found or L.name
                end
            end
        end
    end
    return found
end

function M.controller(env)
    return setmetatable({ env = env, level = "slots", m = 0, stack = {} }, Page)
end

-- The overview's fourth row: the loadout character m has on (a fresh read of the game). Returns the name or nil.
function Page:equipped(m)
    local state = self.env.state()
    if not state then return nil end
    self.env.last_applied = self.env.last_applied or {}
    return M.equipped_name(self.env.store, state, m, self.env.last_applied[m])
end

function Page:open(m)
    self.m, self.level, self.stack, self.slot, self.state = m, "slots", {}, nil, nil
    self.info_override = nil
    return self
end

-- The rows of the current level: { title, value, detail, filled, team, picked }. On the slots: an icon for each (the
-- UI: green Materia for a character's loadout, red for a team's, the empty socket for an empty slot; owner,
-- 2026-12-04). Deeper: picked marks a chosen character (the game's font has no check mark: turn 12).
function Page:rows()
    local names = self.env.names
    if self.level == "slots" then return M.rows(self.env.store, self.m, names) end
    local out = {}
    for _, item in ipairs(self.items or {}) do
        out[#out + 1] = { title = item.label, detail = item.detail, picked = item.on == true }
    end
    return out
end

function Page:header()
    if self.level == "slots" then return T("loadouts") end
    return self.heading or T("loadouts")
end

-- The info panel for the selected row: { title, text }.
function Page:info(index)
    local env, names = self.env, self.env.names
    if self.info_override then return self.info_override end
    if self.level == "slots" then
        local row = M.rows(env.store, self.m, names)[index]
        if not row then return { title = T("loadouts"), text = "" } end
        if not row.filled then
            return { title = row.title, text = T("empty_info", { detail = row.detail }) }
        end
        local l = env.store.slots[row.slot]
        return { title = l.name, text = M.describe(l, self.state, names) }
    end
    local item = self.items and self.items[index]
    return { title = item and item.info_title or self.heading or T("loadouts"), text = item and item.info or "" }
end

function Page:go(level, heading, items, info)
    self.stack[#self.stack + 1] = { level = self.level, heading = self.heading, items = self.items, info = self.info_override }
    self.level, self.heading, self.items, self.info_override = level, heading, items, info
end

function Page:message(text, title)
    self:go("message", title or self.heading, { { id = "ok", label = T("ok") } }, { title = title or T("loadouts"), text = text })
end

-- Back: one level up; false when already on the slots (the game's own Back leaves the page).
function Page:back()
    if self.level == "slots" then return false end
    local top = table.remove(self.stack)
    self.level, self.heading, self.items, self.info_override = top.level, top.heading, top.items, top.info
    if self.level == "actions" and self.done then self:to_slots() end
    return true
end

function Page:to_slots()
    self.level, self.heading, self.items, self.info_override, self.stack, self.done = "slots", nil, nil, nil, {}, nil
end

function Page:loadout() return self.slot and self.env.store.slots[self.slot.slot] end

local function store_lib() return require("ml_store") end

-- Plans putting loadout L (from this slot) on the party, then shows the preview to confirm.
-- What a loadout becomes on this save: as saved when every copy it names is still there; otherwise (a code, or a
-- loadout from another save or whose copies moved: decision 11) matched by kind and level, with the report.
function M.prepare(model, state, L, names, opts)
    local report
    if L.kind == "kinds" then
        L, report = model.resolve(state, L, names, opts)
    elseif not model.copies_match(state, L) then
        L, report = model.resolve(state, model.to_kinds(L), names, opts)
        table.insert(report.notes, 1, T("by_kind"))
    end
    return L, report
end

-- The weapons character m can be given on a transfer of loadout L, when L's weapon isn't one m can use: m's own
-- weapons, the one equipped first, each with its socket count at m's weapon level ("Guard Stick (4 sockets)").
-- Empty when there's nothing to pick (no weapon in the loadout, or m can use it).
function M.weapon_choices(model, state, L, m, names)
    local e = L.entries[1]
    if not e or not e.parts.weapon or not e.weapon then return {} end
    if e.weapon.copy and state.weapons[e.weapon.copy] and model.can_use(state, e.weapon.copy, m) then return {} end
    local member = state.members[m]
    local list = {}
    for id, w in pairs(state.weapons) do
        if model.can_use(state, id, m) and not model.weapon_holder(state, id, m) then list[#list + 1] = { id = id, item = w.item } end
    end
    table.sort(list, function(a, b)
        if (a.id == member.weapon) ~= (b.id == member.weapon) then return a.id == member.weapon end
        return a.id < b.id
    end)
    local out = {}
    for _, w in ipairs(list) do
        local layout = model.layout(w.item, member.weapon_level)
        local n = layout and layout.count
        out[#out + 1] = { id = "weapon", label = n and T("weapon_sockets", { weapon = names.item(w.item), n = n }) or names.item(w.item),
                          copy = w.id, m = m }
    end
    return out
end

-- The plan and its preview, as saved or rearranged to keep links.
local function planned(env, state, L, targets, rearrange, weapons)
    local opts = { targets = targets, skip_unavailable = true, rearrange = rearrange, weapons = weapons }
    local report
    local resolved
    resolved, report = M.prepare(env.model, state, L, env.names, opts)
    local plan = env.model.plan(state, resolved, env.names, opts)
    return plan, report, resolved
end
M.planned = planned

function Page:preview(L, targets, extra_items, rearrange, weapons)
    local env, state = self.env, self.state
    local plan, report, resolved = planned(env, state, L, targets, rearrange, weapons)
    -- Links lost as saved: offer to rearrange when that keeps more of them (owner, 2026-12-05: "do you want to
    -- rearrange materia to preserve links? ... if the player selects yes, then the materia ... would be rearranged").
    local offer = false
    if not rearrange and plan.ok then
        local lost = #plan.lost + #((report or {}).lost or {})
        if lost > 0 then
            local alt, alt_report = planned(env, state, L, targets, true, weapons)
            local alt_lost = #alt.lost + #((alt_report or {}).lost or {})
            offer = alt.ok and alt_lost < lost
        end
    end
    local pv = M.preview(state, plan, report, env.names, { offer_rearrange = offer, rearranged = rearrange })
    local items = {}
    local members = {}
    for i, e in ipairs(resolved.entries) do members[#members + 1] = targets and targets[i] or e.member end
    if offer then items[#items + 1] = { id = "rearrange", label = T("rearrange"), source = L, targets = targets,
                                        extra = extra_items, weapons = weapons } end
    if pv.confirm then
        items[#items + 1] = { id = "confirm", label = offer and (pv.choice and T("apply_rest_as_is") or T("apply_as_is"))
                              or pv.confirm, plan = plan, members = members }
    end
    for _, x in ipairs(extra_items or {}) do items[#items + 1] = x end
    items[#items + 1] = { id = "cancel", label = pv.confirm and T("cancel") or T("ok") }
    local text = lines_text(pv.lines)
    if M.fits(text) then
        self:go("confirm", T("preview"), items, { title = T("preview"), text = text })
        return pv
    end
    -- Too long for the panel: a row per character and per section after the buttons, each showing its own lines when
    -- selected (the list scrolls as the game's does); the buttons show what's in the rows and the one-line notes.
    local listed, notes = {}, {}
    local details = {}
    for _, b in ipairs(M.blocks(pv.lines)) do
        if #b.lines == 1 then
            notes[#notes + 1] = b.title
        else
            local title = b.title:gsub(":$", ""):gsub("：$", "")
            listed[#listed + 1] = title
            -- a section too long for the panel itself (24 Materia you don't have) goes in parts: "(1/2)", "(2/2)"
            local parts, part = {}, { b.lines[1] }
            for k = 2, #b.lines do
                part[#part + 1] = b.lines[k]
                if #part > 2 and not M.fits(lines_text(part)) then
                    table.remove(part)
                    parts[#parts + 1] = part
                    part = { b.lines[1], b.lines[k] }
                end
            end
            parts[#parts + 1] = part
            for k, lines in ipairs(parts) do
                local label = #parts > 1 and T("part_title", { title = title, k = k, n = #parts }) or title
                details[#details + 1] = { id = "detail", label = label, info_title = label, info = lines_text(lines) }
            end
        end
    end
    local summary = T("summary", { list = table.concat(listed, T("list_sep")) })
    if #notes > 0 then summary = summary .. "\n\n" .. table.concat(notes, "\n") end
    for _, x in ipairs(items) do x.info = x.info or summary end
    for _, d in ipairs(details) do items[#items + 1] = d end
    self:go("confirm", T("preview"), items, nil)
    return pv
end

-- The equipment read is kept for the whole page: nothing but our own Apply changes equipment while the page shows
-- (leaving the page closes it, and the next opening reads again). A read and parse takes ~6-8 ms, so it happens once,
-- ideally at the player's first cursor move (Page:warm) rather than inside an action's press.
function Page:after_change(equipment_changed)
    if equipment_changed then self.state = nil end
    self.env.save_store()
end

function Page:warm()
    if self.state then return false end
    self.state = self.env.state()
    return self.state ~= nil
end

-- For the log, one line per equipment read: each character's weapon level as read, the socket counts the mod works
-- with, and the highest filled socket. Game turn rui2 (2026-12-05) showed the game drawing 4 sockets on a Buster Sword
-- whose sixth socket holds a Materia, so the next turn compares these numbers with the game's screens.
function M.socket_report(state)
    if not state then return "no equipment read" end
    local model = require("ml_model")
    local out = {}
    for m = 0, model.MEMBERS - 1 do
        local member = state.members[m]
        if member then
            local parts = {}
            for _, row in ipairs(model.ROWS) do
                local high = 0
                for slot, copy in ipairs(member.sockets[row]) do if copy and copy > 0 then high = slot end end
                parts[#parts + 1] = row .. " " .. model.socket_count(state, m, row) .. " (filled to " .. high .. ")"
            end
            local w = model.item_id(model.weapon_item(state, member.weapon)) or "?"
            out[#out + 1] = m .. ": wl " .. tostring(member.weapon_level) .. " " .. w .. " " .. table.concat(parts, ", ")
        end
    end
    return table.concat(out, "; ")
end

-- A press on row `index` of the current level. Returns what happened, for the UI and the tests.
function Page:press(index)
    local env, names, sl = self.env, self.env.names, store_lib()
    if self.level == "slots" then
        local row = M.rows(env.store, self.m, names)[index]
        if not row then return "none" end
        self.slot = row
        local items = {}
        local L = env.store.slots[row.slot]
        for _, a in ipairs(M.actions(row, names, self.m)) do
            local info = M.ACTION_INFO[a.id]
            if a.id == "save" and row.team then info = M.ACTION_INFO.save_team end
            if a.id == "apply" and L then info = M.describe(L, self.state, names) end
            items[#items + 1] = { id = a.id, label = a.label, info = info }
        end
        self:go("actions", row.title, items, nil)
        return "actions"
    end
    local item = self.items and self.items[index]
    if not item then return "none" end
    local id, L = item.id, self:loadout()
    if self.level == "message" then self:to_slots(); return "slots" end
    -- Everything below except rename, delete and moving between levels uses the current equipment.
    local needs = self.level == "actions" and id ~= "rename" and id ~= "delete"
    if needs and not self.state then
        local why
        self.state, why = env.state()
        if not self.state then self:message(T("read_fail", { why = tostring(why) })); return "error" end
    end

    if self.level == "actions" then
        if id == "apply" then
            self:preview(L, sl.targets(self.slot.slot, L))
            self.pending = { kind = "apply" }
            return "preview"
        elseif id == "apply_to" then
            local items = {}
            for m = 0, 6 do
                local member = self.state.members[m]
                if member and member.open and m ~= self.m then items[#items + 1] = { id = "target", label = names.member(m), m = m } end
            end
            self:go("targets", T("transfer"), items, { title = T("transfer"), text = T("transfer_info") })
            return "targets"
        elseif id == "share" then
            local code = env.share.encode(L, self.state)
            local status = env.copy_text(code)
            if status == "copied" or status == "queued" then
                self:message(T("shared_msg", { name = L.name, n = #code }), T("shared"))
            else
                self:message(T("clip_fail", { status = ml_text.reason(status) }), T("share"))
            end
            return "shared"
        elseif id == "overwrite" then
            local members = {}
            for _, e in ipairs(L.entries) do members[#members + 1] = e.member end
            if sl.slot_member(self.slot.slot) then members = { self.m } end
            self.pending = { kind = "overwrite", loadout = env.model.capture(self.state, members, L.name) }
            -- with the current setup, or with a pasted code (owner, 2026-12-05: Paste was missing when overwriting)
            self:go("confirm", T("overwrite"), { { id = "yes", label = T("current_setup") }, { id = "paste_over", label = T("paste_code") },
                    { id = "cancel", label = T("cancel") } },
                    { title = T("overwrite"), text = T("overwrite_info", { name = L.name, members =
                      table.concat((function() local t = {}; for _, mm in ipairs(members) do t[#t + 1] = names.member(mm) end; return t end)(), T("names_sep")) }) })
            return "confirm"
        elseif id == "rename" then
            local items = {}
            for _, n in ipairs(M.name_suggestions(env.store, L, names, self.m)) do items[#items + 1] = { id = "name", label = n, name = n } end
            -- the bosses second, so a pad reaches them without scrolling past the jobs
            table.insert(items, math.min(2, #items + 1), { id = "bosses", label = T("boss_names") })
            self:go("names", T("rename"), items, { title = T("rename"), text = T("rename_info", { name = L.name }) })
            return "names"
        elseif id == "delete" then
            self.pending = { kind = "delete" }
            self:go("confirm", T("delete"), { { id = "yes", label = T("delete") }, { id = "cancel", label = T("cancel") } },
                    { title = T("delete"), text = T("delete_info", { name = L.name }) })
            return "confirm"
        elseif id == "save" then
            local choices = M.save_choices(self.slot.slot, self.state, names)
            if #choices == 1 then return self:save_members(choices[1].members) end
            local items = {}
            for _, c in ipairs(choices) do items[#items + 1] = { id = c.id, label = c.label, members = c.members } end
            self:go("who", T("save"), items, { title = T("save"), text = T("who_info") })
            return "who"
        elseif id == "paste" then
            return self:paste()
        end
    elseif self.level == "targets" then
        -- Weapons belong to one character, so a loadout's weapon can't go to another; the player picks which of the
        -- target's own weapons they use (owner, 2026-12-05), with its socket count, the one equipped first.
        local choices = M.weapon_choices(env.model, self.state, L, item.m, names)
        if #choices > 1 then
            local who = names.member(item.m)
            self:go("weapon", T("weapon_title"), choices, { title = T("weapon_title"), text = T("weapon_info", { who = who,
                    weapon = names.item(L.entries[1].weapon.item) }) })
            return "weapon"
        end
        self.pending = { kind = "apply" }
        self:preview(L, { item.m }, nil, nil, choices[1] and { [item.m] = choices[1].copy } or nil)
        return "preview"
    elseif self.level == "weapon" then
        self.pending = { kind = "apply" }
        self:preview(L, { item.m }, nil, nil, { [item.m] = item.copy })
        return "preview"
    elseif self.level == "who" then
        if item.id == "everyone" then return self:save_members(item.members) end
        local items = {}
        for m = 0, 6 do
            local member = self.state.members[m]
            if member and member.open then items[#items + 1] = { id = "toggle", label = names.member(m), m = m, on = false } end
        end
        items[#items + 1] = { id = "done", label = T("save_these") }
        self:go("pick", T("choose"), items, { title = T("choose"), text = T("pick_info") })
        return "pick"
    elseif self.level == "pick" then
        if item.id == "toggle" then
            item.on = not item.on
            return "toggled"
        end
        local members = {}
        for _, x in ipairs(self.items) do if x.id == "toggle" and x.on then members[#members + 1] = x.m end end
        if #members < 1 then return "none" end
        return self:save_members(members)
    elseif self.level == "names" then
        if item.id == "bosses" then
            local items = {}
            for _, n in ipairs(M.boss_suggestions(env.store, L, names, self.m)) do items[#items + 1] = { id = "name", label = n, name = n } end
            self:go("names", T("boss_names"), items, { title = T("boss_names"), text = T("boss_info", { name = L.name }) })
            return "names"
        end
        sl.rename(env.store, self.slot.slot, item.name)
        self:after_change()
        self:to_slots()
        return "renamed"
    elseif self.level == "confirm" then
        local p = self.pending or {}
        if item.id == "cancel" then self:back(); return "cancelled" end
        if item.id == "rearrange" then
            self:preview(item.source, item.targets, item.extra, true, item.weapons)
            return "preview"
        end
        if p.kind == "overwrite" and item.id == "paste_over" then return self:paste() end
        if p.kind == "overwrite" and item.id == "yes" then
            sl.overwrite(env.store, self.slot.slot, p.loadout); self:after_change(); self:to_slots()
            local dropped = env.model.dropped_texts(p.loadout, names)
            if #dropped > 0 then self:message(table.concat(dropped, "\n"), T("saved")) end
            return "overwritten"
        elseif p.kind == "delete" and item.id == "yes" then
            sl.delete(env.store, self.slot.slot); self:after_change(); self:to_slots(); return "deleted"
        elseif p.kind == "paste" and item.id == "keep" then
            sl.put(env.store, self.slot.slot, p.loadout); self:after_change(); self:to_slots(); return "kept"
        elseif item.id == "confirm" then
            local ok, why = env.apply(self.state, item.plan)
            if not ok then self.state = nil; self:message(T("apply_fail", { why = tostring(why) }), T("apply")); return "refused" end
            if p.kind == "paste" then sl.put(env.store, self.slot.slot, p.loadout) end
            -- the overview's fourth row prefers the loadout last applied to each of these characters
            env.last_applied = env.last_applied or {}
            for _, member in ipairs(item.members or {}) do env.last_applied[member] = self.slot.slot end
            -- The helper read the game back and found it as planned, so the planned state is the game's state: keep it
            -- (a fresh read and parse would cost the next press 6-9 ms; turn 12: a preview right after an apply took
            -- 18 ms). The hash the helper returned names it.
            env.model.simulate(self.state, item.plan)
            if type(ok) == "table" and ok.hash then self.state.hash = ok.hash else self.state = nil end
            self:after_change(false)
            self:to_slots()
            self:message(p.kind == "paste" and T("applied_kept", { name = p.loadout.name }) or T("applied"), T("loadouts"))
            return "applied"
        end
    end
    return "none"
end

-- Paste a code from the clipboard into this slot: an empty slot, or over a filled one from Overwrite (the code's
-- name wins; a code with no name keeps the slot's). Shows the preview; the slot is written on Apply or Keep.
function Page:paste()
    local env, names = self.env, self.env.names
    local status, text = env.paste_text()
    if status ~= "pasted" then
        self:message(T("paste_none", { status = ml_text.reason(status) }), T("paste"))
        return "error"
    end
    local pasted, why = env.share.decode(text, env.items)
    if not pasted then self:message(T("not_code", { why = why }), T("paste")); return "error" end
    local opts, why2 = M.paste_targets(self.slot.slot, pasted, names)
    if not opts then self:message(why2, T("paste")); return "error" end
    local old = self:loadout()
    if pasted.name == "" then pasted.name = old and old.name or M.name_suggestions(env.store, pasted, names)[1]
    elseif not (old and old.name == pasted.name) then pasted.name = store_lib().unique_name(env.store, pasted.name) end
    self.pending = { kind = "paste", loadout = pasted }
    self:preview(pasted, opts.targets, { { id = "keep", label = old and T("replace_keep") or T("keep") } })
    return "preview"
end

function Page:save_members(members)
    local env, names, sl = self.env, self.env.names, store_lib()
    local L = env.model.capture(self.state, members, sl.auto_name(env.store, members, names.member))
    local ok, why = sl.put(env.store, self.slot.slot, L)
    if not ok then self:message(T("not_saved", { why = ml_text.reason(why) }), T("save")); return "error" end
    self:after_change()
    self:to_slots()
    local said = T("saved_as", { name = L.name })
    for _, line in ipairs(env.model.dropped_texts(L, names)) do said = said .. "\n" .. line end
    self:message(said, T("saved"))
    return "saved"
end

return M
