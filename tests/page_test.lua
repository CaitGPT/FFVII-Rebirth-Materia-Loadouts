-- The loadouts page's texts and choices (ml_page), on a real save.
local model = require("ml_model")
local store = require("ml_store")
local share = require("ml_share")
local page = require("ml_page")
local data = require("ml_data")

local f = assert(io.open(FIXTURES .. "snap-bbbcc974fbab.txt", "rb"))
local text = f:read("a"); f:close()
local function fresh() return assert(model.parse(text)) end
local MEMBER = { [0] = "Cloud", "Barret", "Tifa", "Aerith", "Red XIII", "Yuffie", "Cait Sith" }
local names = { member = function(m) return MEMBER[m] end,
                item = function(k) return model.item_id(k) or ("item " .. k) end }

-- Rows: 10, the character's four then the team six; filled and empty texts.
local s = fresh()
local st = store.new()
assert(store.put(st, "c0.1", model.capture(s, { 0 }, "Cloud: Magic")))
assert(store.put(st, "t2", model.capture(s, { 0, 2, 3 }, "Boss: Gilgamesh", { materia = true })))
local rows = page.rows(st, 0, names)
assert(#rows == 10)
assert(rows[1].filled and rows[1].title == "Cloud: Magic" and rows[1].detail:find("Materia · Weapon · Armour · Accessory"))
assert(not rows[2].filled and rows[2].title == "Empty slot" and rows[2].detail == "Loadout for Cloud")
assert(rows[6].filled and rows[6].team and rows[6].detail == "Cloud, Tifa, Aerith — Materia", rows[6].detail)
assert(rows[5].detail:find("Team"))
-- each row's place among its kind, at the right (owner, 2026-12-04: how many rows of each kind, and that it scrolls)
assert(rows[1].value == "1/4" and rows[4].value == "4/4" and rows[5].value == "1/6" and rows[10].value == "6/6")
assert(rows[5].title == "Empty team slot" and rows[4].title == "Empty slot")

-- Actions: empty rows save or paste; team rows have no "apply to another character".
local a = page.actions(rows[2], names, 0)
assert(a[1].id == "save" and a[2].id == "paste" and #a == 2)
a = page.actions(rows[1], names, 0)
assert(a[1].id == "apply" and a[2].id == "apply_to" and a[3].id == "share" and a[#a].id == "delete")
a = page.actions(rows[6], names, 0)
for _, x in ipairs(a) do assert(x.id ~= "apply_to") end

-- Save choices: a character slot is that character; a team slot offers everyone available or a pick.
local c = page.save_choices("c2.1", s, names)
assert(#c == 1 and c[1].members[1] == 2)
c = page.save_choices("t1", s, names)
assert(c[1].id == "everyone" and #c[1].members == 7 and c[2].id == "pick")

-- Name suggestions never repeat a used name.
local sug = page.name_suggestions(st, model.capture(s, { 0 }, "x"), names)
assert(sug[1] == "Cloud" and sug[2] == "Cloud: Arcanist", sug[2])
-- every job name with the longest character name fits the overview row (26 characters)
for _, w in ipairs(page.NAME_WORDS) do assert(#("Cait Sith: " .. w) <= 26, w) end
assert(#sug == 1 + #page.NAME_WORDS, #sug)
-- the owner's harder-fight words (2026-12-05), each offered with the character, and nothing cut by the limit
for _, w in ipairs({ "Brutal", "Legendary", "Simulator" }) do
    local found = false
    for _, n in ipairs(sug) do if n == "Cloud: " .. w then found = true end end
    assert(found, "Cloud: " .. w)
end
assert(#sug <= page.MAX_SUGGESTIONS and #sug == 40, #sug)
local sorted = {}
for i, w in ipairs(page.NAME_WORDS) do sorted[i] = w end
table.sort(sorted)
for i, w in ipairs(page.NAME_WORDS) do assert(sorted[i] == w, "alphabetical: " .. w) end

-- Pasting: a three-character code can't go in a character slot; a one-character code goes on the slot's owner.
local trio = share.decode(share.encode(model.capture(s, { 0, 2, 3 }, "trio"), s), data.items)
local opts, why = page.paste_targets("c1.1", trio, names)
assert(not opts and why:find("team slot"))
assert(page.paste_targets("t3", trio, names))
local solo = share.decode(share.encode(model.capture(s, { 0 }, "solo"), s), data.items)
opts = page.paste_targets("c5.2", solo, names)
assert(opts.targets[1] == 5)

-- Preview of a real change: Cloud's Materia stripped, then the code applied.
local empty = model.capture(s, { 0 }, "empty", { materia = true })
for _, row in ipairs(model.ROWS) do for slot = 1, 8 do empty.entries[1].sockets[row][slot] = false end end
empty.entries[1].summon = false
local plan = model.plan(s, empty, names, {})
assert(plan.ok)
local pv = page.preview(s, plan, nil, names)
assert(pv.confirm == "Apply" and not pv.choice)
assert(pv.lines[1].text == "Cloud" and pv.lines[2].text == "Weapon Materia: none", pv.lines[2].text)
-- what goes back to the inventory is listed by name (owner, 2026-12-05), one indented line each
local returned, listed = false, 0
local summon_line
for k, l in ipairs(pv.lines) do
    if l.text == "Back to your inventory:" then
        returned = true
        for j = k + 1, #pv.lines do if pv.lines[j].indent == 1 then listed = listed + 1 else break end end
    end
    if l.text:find("^Summon: ") then summon_line = l.text end
end
assert(returned and listed == #plan.returns and listed > 1, listed)
-- the summon that goes is named (audit of rui3)
assert(summon_line and summon_line:find(" → none, back to your inventory$"), tostring(summon_line))
model.simulate(s, plan)

-- Weapon choices on a transfer: Cloud's loadout to Tifa lists Tifa's own weapons, the equipped one first, each with
-- its socket count at Tifa's weapon level.
do
    local w = fresh()
    local choices = page.weapon_choices(model, w, model.capture(w, { 0 }, "c"), 2, names)
    assert(#choices >= 1 and choices[1].copy == w.members[2].weapon, "equipped first")
    for _, c in ipairs(choices) do
        assert(model.can_use(w, c.copy, 2) and c.label:find("%(%d sockets?%)$"), c.label)
    end
    -- the plan puts the Materia on the picked weapon, and the old "can't use" note is gone
    local pick = choices[#choices].copy
    local p2 = page.planned({ model = model, names = names }, w, model.capture(w, { 0 }, "c"), { 2 }, false, { [2] = pick })
    assert(p2.ok, table.concat(p2.refusals, " | "))
    for _, n in ipairs(p2.notes) do assert(not n:find("can't use")) end
    if pick ~= w.members[2].weapon then
        local changed = false
        for _, g in ipairs(p2.writes.gear) do if g.member == 2 and g.part == "weapon" and g.copy == pick then changed = true end end
        assert(changed, "weapon written")
    end
    -- Cloud's own loadout back on Cloud: nothing to pick
    assert(#page.weapon_choices(model, w, model.capture(w, { 0 }, "c"), 0, names) == 0)
end

-- A Chapter 12 code into this save after the strip: everything comes back, so a plain Apply.
local r, report = model.resolve(s, solo, names)
plan = model.plan(s, r, names, {})
pv = page.preview(s, plan, report, names)
assert(pv.confirm == "Apply" and not pv.choice, pv.confirm)

-- Missing things make it a choice: "Apply the rest".
local early = io.open(FIXTURES .. "snap-0001c97227b5.txt", "rb")
local e = assert(model.parse(early:read("a"))); early:close()
r, report = model.resolve(e, trio, names)
plan = model.plan(e, r, names, { skip_unavailable = true })
pv = page.preview(e, plan, report, names)
assert(pv.choice and pv.confirm == "Apply the rest")
local missing = false
for _, l in ipairs(pv.lines) do if l.text == "You don't have:" then missing = true end end
assert(missing)

-- A refusal says why and offers no confirm; nothing to do says so.
local bad = model.capture(fresh(), { 0 }, "bad", { materia = true })
bad.entries[1].sockets.weapon[1] = { copy = 600000, item = 1 }
pv = page.preview(fresh(), model.plan(fresh(), bad, names, {}), nil, names)
assert(pv.confirm == nil and pv.lines[1].text:find("can't be applied"))
local same = fresh()
pv = page.preview(same, model.plan(same, model.capture(same, { 0 }, "same"), names, {}), nil, names)
assert(pv.confirm == nil and pv.lines[#pv.lines].text:find("already matches"))

-- The overview's fourth row: which loadout a character has on (decision 1, 2026-12-03).
do
    local s0 = fresh()
    local st2 = store.new()
    assert(page.equipped_name(st2, s0, 0) == nil)                         -- no loadout yet
    assert(store.put(st2, "c0.2", model.capture(s0, { 0 }, "Cloud: Magic")))
    assert(store.put(st2, "t1", model.capture(s0, { 0, 2 }, "Pair", { materia = true })))
    assert(page.equipped_name(st2, s0, 0) == "Cloud: Magic")              -- first match in slot order
    assert(page.equipped_name(st2, s0, 0, "t1") == "Pair")                -- the last applied wins
    assert(page.equipped_name(st2, s0, 2) == "Pair")                      -- Tifa only in the team slot
    -- a change by hand: one Materia off Cloud's weapon -> neither matches him
    local s1 = fresh()
    local w = s1.members[0].sockets.weapon
    for slot = 1, model.SOCKETS do if w[slot] and w[slot] > 0 then w[slot] = 0; break end end
    assert(page.equipped_name(st2, s1, 0) == nil)
    assert(page.equipped_name(st2, s1, 2) == "Pair")
    -- a shared code (kinds) matches by kind and level
    local code = share.encode(model.capture(s0, { 0 }, "Shared"), s0)
    local L = assert(share.decode(code, data.items))
    local st3 = store.new()
    assert(store.put(st3, "c0.1", L))
    assert(page.equipped_name(st3, s0, 0) == L.name, tostring(page.equipped_name(st3, s0, 0)))
    -- a one-character loadout applied to someone else counts for them while it matches
    local st4 = store.new()
    assert(store.put(st4, "c0.1", model.capture(s0, { 2 }, "Tifa's", { materia = true })))
    local tifa = model.capture_entry(s0, 2, { materia = true })
    assert(page.matches(s0, tifa, false))
    assert(page.equipped_name(st4, s0, 2, "c0.1") == "Tifa's")
end

-- Materia lists drop the word "Materia" after each name (owner, 2026-12-03)
do
    local nm = { member = names.member, item = function() return "Fire and Ice Materia" end }
    assert(page.materia_name(nm, 1) == "Fire and Ice")
    nm.item = function() return "Feuer und Eis" end
    assert(page.materia_name(nm, 1) == "Feuer und Eis")
    local s0 = fresh()
    local text = page.describe(model.capture(s0, { 0 }, "x"), s0, names)
    local line = text:match("Materia: ([^\n]*)")
    assert(line and not line:find(" Materia"), line)
end

-- Copy choice (owner, 2026-12-03): a character loadout takes the exact level from another character before a free
-- lower copy; in a team, a member never takes a copy a teammate's own entry wants.
do
    local s = fresh()
    local where = model.locate(s)
    -- a Materia above level 1 equipped on someone (B), and a free copy of it one level lower
    local pickid, B
    for id, at in pairs(where) do
        local c = s.copies[id]
        if at.row ~= "summon" and c.level > 1 and at.member ~= 0 and s.members[at.member].open then
            -- no other copy of that kind at that level is free or on Cloud
            local alone = true
            for oid, o in pairs(s.copies) do
                if oid ~= id and o.item == c.item and o.level == c.level then
                    local w = where[oid]
                    if (not w and o.owner == model.NO_OWNER) or (w and w.member == 0) then alone = false end
                end
            end
            if alone then pickid, B = id, at.member; break end
        end
    end
    assert(pickid, "fixture has an equipped Materia above level 1")
    local c = s.copies[pickid]
    local free = 699999
    s.copies[free] = { item = c.item, level = c.level - 1, ap = 0, owner = model.NO_OWNER }
    -- Cloud (A) wants that kind at the exact level, in a socket he has
    local A = 0
    local LA = model.capture(s, { A }, "A")
    local e = LA.entries[1]
    local slot
    for k = 1, model.SOCKETS do if s.members[A].sockets.weapon[k] and s.members[A].sockets.weapon[k] > 0 then slot = k; break end end
    e.sockets.weapon[slot] = { copy = pickid, item = c.item, level = c.level }
    local K = model.to_kinds(LA)
    local r, report = model.resolve(s, K, names, {})
    assert(r.entries[1].sockets.weapon[slot].copy == pickid, "character loadout: exact level taken from " .. MEMBER[B])
    assert(#report.lower == 0)
    local plan = model.plan(s, r, names, {})
    assert(plan.ok and #plan.takes >= 1, table.concat(plan.refusals, " | "))
    -- a team of A and B, where B's own entry keeps that copy: A gets the free lower one instead
    local LT = model.capture(s, { A, B }, "team")
    LT.entries[1].sockets.weapon[slot] = { copy = pickid, item = c.item, level = c.level }
    local KT = model.to_kinds(LT)
    local rt, rep = model.resolve(s, KT, names, {})
    assert(rt.entries[1].sockets.weapon[slot].copy == free, "team: A doesn't take B's copy")
    assert(#rep.lower == 1, #rep.lower)
    local found = false
    for row, list in pairs(rt.entries[2].sockets) do for _, ref in pairs(list) do if ref and ref.copy == pickid then found = true end end end
    if rt.entries[2].summon and rt.entries[2].summon.copy == pickid then found = true end
    assert(found, "team: B keeps its copy")
end

-- The socket report for the log: one entry per character, each with its weapon level, counts and highest filled socket.
do
    local r = page.socket_report(fresh())
    local n = 0
    for _ in r:gmatch("%d: wl %-?%d+ [%w_?]+ weapon %d+ %(filled to %d+%), armor %d+ %(filled to %d+%)") do n = n + 1 end
    assert(n == model.MEMBERS, "socket report: " .. r)
    assert(page.socket_report(nil) == "no equipment read")
end

-- Our own line breaks in the info panel (gate audit 2026-12-06: the game's own wrap put "Empowerment 2★" at the left
-- margin under "Cloud"). A long line breaks at ", " with its continuation two spaces deeper; a "X + Y" pair stays whole;
-- no line is longer than page.WRAP characters; short lines are untouched.
do
    local long = "Weapon Materia: Magnify 2★ + Fire 3★, Healing 4★ + Empowerment 2★"
    local t = page.wrap_line("  ", long)
    local rows = {}
    for r in (t .. "\n"):gmatch("(.-)\n") do rows[#rows + 1] = r end
    assert(#rows == 2, t)
    assert(rows[1] == "  Weapon Materia: Magnify 2★ + Fire 3★,", rows[1])
    assert(rows[2] == "    Healing 4★ + Empowerment 2★", rows[2])
    for _, r in ipairs(rows) do assert(utf8.len(r) <= page.WRAP, r) end
    assert(page.wrap_line("  ", "Armour Materia: Assess 2★") == "  Armour Materia: Assess 2★")
    -- a long note with no commas breaks at spaces, every row within the width and indented
    local note = string.rep("word ", 30)
    local n = page.wrap_line("", note)
    for r in (n .. "\n"):gmatch("(.-)\n") do assert(utf8.len(r) <= page.WRAP, r) end
    assert(n:find("\n  word"), n)
    -- the preview text and the info panel both use it
    local L = { name = "x", entries = { { member = 0, parts = { materia = true }, sockets = { weapon = {
        { item = 1, level = 2 }, { item = 1, level = 3 }, { item = 1, level = 4 }, { item = 1, level = 2 } }, armor = {} },
        links = { weapon = { [0] = true, [1] = true } } } } }
    local d = page.describe(L, nil, { member = function() return "Cloud" end,
                                      item = function() return "Empowerment Materia" end })
    for r in (d .. "\n"):gmatch("(.-)\n") do assert(utf8.len(r) <= page.WRAP, r); assert(r == "Cloud" or r:find("^  "), r) end
    local lt = page.lines_text({ { text = "Cloud", indent = 0 }, { text = long, indent = 1 } })
    assert(lt == "Cloud\n" .. t, lt)
end
