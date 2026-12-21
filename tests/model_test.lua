-- Planner and store tests on snapshots of real saves (tests/fixtures, made by tools/sav_snapshot.py).
local model = require("ml_model")
local store = require("ml_store")
local data = require("ml_data")

local function read(name)
    local f = assert(io.open(FIXTURES .. name, "rb"))
    local text = f:read("a"); f:close()
    return text
end

local MEMBER = { [0] = "Cloud", "Barret", "Tifa", "Aerith", "Red XIII", "Yuffie", "Cait Sith" }
local names = {
    member = function(m) return MEMBER[m] or ("character " .. m) end,
    item = function(key) return model.item_id(key) or ("item " .. tostring(key)) end,
}
local LATE = "snap-bbbcc974fbab.txt"     -- Chapter 12, level 70, 291 Materia copies
local EARLY = "snap-0001c97227b5.txt"    -- Chapter 6, level 50

local function fresh(name)
    local state, why = model.parse(read(name))
    assert(state, why)
    return state
end

local function count(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n end

local function free_copies(state, want_summon)
    local out = {}
    for id, c in pairs(state.copies) do
        if c.owner == model.NO_OWNER and model.is_summon(c.item) == want_summon and model.item_id(c.item) then
            out[#out + 1] = id
        end
    end
    table.sort(out)
    return out
end

local function sockets_equal(a, b, m)
    for _, row in ipairs(model.ROWS) do
        for slot = 1, 8 do
            if a.members[m].sockets[row][slot] ~= b.members[m].sockets[row][slot] then return false end
        end
    end
    return a.members[m].summon == b.members[m].summon
end

local function apply(state, loadout, options, before)
    local plan = model.plan(state, loadout, names, options or {})
    assert(plan.ok, table.concat(plan.refusals, " | "))
    model.simulate(state, plan)
    local ok, why = model.check(state, before)
    assert(ok, why)
    return plan
end

-- 1. Real saves are consistent as read.
for _, name in ipairs({ EARLY, LATE }) do
    local s = fresh(name)
    assert(model.check(s))
end

-- 2. Two one-character loadouts applied in sequence, socket by socket, with the inventory delta (issue 689's harness
--    acceptance, offline).
do
    local s, before = fresh(LATE), fresh(LATE)
    local A = model.capture(s, { 0 }, "Now", { materia = true })
    local free = free_copies(s, false)
    local B = model.capture(s, { 0 }, "Other", { materia = true })
    local e = B.entries[1]
    for slot = 1, 8 do e.sockets.weapon[slot] = false; e.sockets.armor[slot] = false end
    local tifa_copy = s.members[2].sockets.weapon[1]
    e.sockets.weapon[1] = { copy = free[1], item = s.copies[free[1]].item }
    e.sockets.weapon[2] = { copy = free[2], item = s.copies[free[2]].item }
    e.sockets.weapon[3] = { copy = tifa_copy, item = s.copies[tifa_copy].item }

    local plan = apply(s, B, {}, before)
    assert(#plan.takes == 1 and plan.takes[1].copy == tifa_copy and plan.takes[1].text:find("Tifa"))
    assert(s.members[0].sockets.weapon[3] == tifa_copy and s.members[2].sockets.weapon[1] == -1)
    for slot = 1, 8 do assert(s.members[0].sockets.armor[slot] == -1) end
    local returned = {}
    for _, r in ipairs(plan.returns) do returned[r.copy] = true end
    for _, row in ipairs(model.ROWS) do
        for _, copy in ipairs(before.members[0].sockets[row]) do
            if copy > 0 and copy ~= tifa_copy then
                assert(returned[copy] and s.copies[copy].owner == model.NO_OWNER, "copy " .. copy .. " returned")
            end
        end
    end
    assert(count(s.copies) == count(before.copies))

    apply(s, A, {}, before)
    assert(sockets_equal(s, before, 0))
    assert(s.copies[free[1]].owner == model.NO_OWNER and s.copies[tifa_copy].owner == model.NO_OWNER)
    local again = model.plan(s, A, names, {})
    assert(again.ok and again.nothing)

    local text = model.encode(before, plan)
    assert(text:match("^apply\t" .. before.hash .. "\n"))
    assert(text:find("\ns\t2\tw\t0\t%-1\n"), "Tifa's socket 0 emptied")
end

-- 3. A whole-party loadout swapped with another, then back: every character as captured, nothing lost.
do
    local s, before = fresh(LATE), fresh(LATE)
    local all = { 0, 1, 2, 3, 4, 5, 6 }
    local party = model.capture(s, all, "Whole party")
    -- Shuffle: Cloud and Tifa trade Materia, via a loadout built from their swapped entries.
    local swapped = model.capture(s, { 0, 2 }, "Swap", { materia = true })
    swapped.entries[1].member, swapped.entries[2].member = 2, 0
    local plan = model.plan(s, swapped, names, {})
    -- Cloud's armour has 8 sockets and Tifa's 3: what fits goes on, the rest is listed as having no free socket, and
    -- nothing is written to a socket the gear doesn't have (rui3: never a hidden socket).
    assert(plan.ok, plan.refusals[1])
    local listed = false
    for _, u in ipairs(plan.unplaced) do if u:find("no free socket on Tifa's armour", 1, true) then listed = true end end
    assert(listed, "Tifa's extra armour Materia listed")
    for _, w in ipairs(plan.writes.sockets) do
        local layout = plan.layouts[w.member] and plan.layouts[w.member][w.row]
        assert(w.copy <= 0 or not layout or w.slot <= layout.count, "hidden socket written")
    end
    -- The whole-party loadout puts everyone back.
    apply(s, party, {}, before)
    for m = 0, 6 do assert(sockets_equal(s, before, m), "character " .. m) end
end

-- 4. Gear: a one-character loadout with weapon, skills, armour and accessory.
do
    local s, before = fresh(LATE), fresh(LATE)
    local A = model.capture(s, { 0 }, "Cloud full")
    assert(A.entries[1].skills and A.entries[1].skills[1] == s.weapons[s.members[0].weapon].skills[1])
    -- Another of Cloud's weapons, with fewer sockets.
    local other
    for id, w in pairs(s.weapons) do
        if id ~= s.members[0].weapon and model.can_use(s, id, 0) then other = id; break end
    end
    assert(other, "Cloud owns another weapon")
    s.members[0].weapon = other                      -- as if the player changed weapon in the menu ...
    for slot = 1, 8 do                               -- ... and the game took the Materia off the extra sockets
        local layout = model.layout(s.weapons[other].item, s.members[0].weapon_level)
        if slot > layout.count and s.members[0].sockets.weapon[slot] > 0 then
            s.copies[s.members[0].sockets.weapon[slot]].owner = model.NO_OWNER
            s.members[0].sockets.weapon[slot] = -1
        end
    end
    s.weapons[before.members[0].weapon].skills[1] = -1   -- and a skill came out of the old weapon
    local plan = apply(s, A, {}, before)
    assert(s.members[0].weapon == before.members[0].weapon, "weapon back")
    assert(s.weapons[before.members[0].weapon].skills[1] == before.weapons[before.members[0].weapon].skills[1])
    assert(sockets_equal(s, before, 0), "sockets back on the bigger weapon")
    local gear_writes = 0
    for _, w in ipairs(plan.writes.gear) do if w.member == 0 and w.part == "weapon" then gear_writes = gear_writes + 1 end end
    assert(gear_writes == 1 and #plan.writes.skills == 1)
end

-- 5. Applied to another character: Materia, armour and accessory carry over; the weapon doesn't (Cloud's sword).
do
    local s, before = fresh(LATE), fresh(LATE)
    local cloud = model.capture(s, { 0 }, "Cloud")
    local plan = model.plan(s, cloud, names, { targets = { [1] = 5 } })   -- on Yuffie
    assert(plan.ok, table.concat(plan.refusals, " | "))
    assert(plan.notes[1]:find("Yuffie can't use"), "weapon note")
    assert(#plan.takes >= 17, "Cloud's Materia is listed as taken from Cloud")
    model.simulate(s, plan)
    assert(model.check(s, before))
    assert(s.members[5].weapon == before.members[5].weapon, "Yuffie keeps her weapon")
    assert(s.members[5].armor == before.members[0].armor)
    assert(s.copies[before.members[0].sockets.armor[1]].owner == 5)
    for slot = 1, 8 do assert(s.members[0].sockets.armor[slot] == -1, "Cloud's armour emptied") end
end

-- 6. Gear stacks: wearing more than owned takes from someone outside the loadout, or refuses.
do
    local s = fresh(LATE)
    -- Find an accessory stack with count 1 worn by someone, and give it to another character.
    local stack, wearer
    for m = 0, 6 do
        local id = s.members[m].accessory
        if id > 0 and s.gear[id].count == 1 then stack, wearer = id, m; break end
    end
    assert(stack, "fixture has a single accessory")
    local other = wearer == 0 and 1 or 0
    local l = model.capture(s, { other }, "x", { accessory = true })
    l.entries[1].accessory = { copy = stack, item = s.gear[stack].item }
    local plan = model.plan(s, l, names, {})
    assert(plan.ok, table.concat(plan.refusals, " | "))
    assert(#plan.takes == 1 and plan.takes[1].gear and plan.takes[1].member == wearer)
    local never = model.plan(s, l, names, { take = "never" })
    assert(not never.ok and never.refusals[1]:find(names.member(wearer)))
    model.simulate(s, plan)
    assert(model.check(s))
end

-- 7. Refusals change nothing and say why; unavailable characters need the player's choice.
do
    local s = fresh(LATE)
    local bad = model.capture(s, { 0 }, "bad", { materia = true })
    bad.entries[1].sockets.weapon[1] = { copy = bad.entries[1].sockets.weapon[1].copy, item = 999999 }
    local p = model.plan(s, bad, names, {})
    assert(not p.ok and p.refusals[1]:find("no longer"))
    assert(#p.writes.sockets == 0 and #p.writes.owners == 0)

    local guest
    for id, c in pairs(s.copies) do if c.owner == 7 and not model.is_summon(c.item) then guest = id; break end end
    local g = model.capture(s, { 0 }, "guest", { materia = true })
    g.entries[1].sockets.weapon[1] = { copy = guest, item = s.copies[guest].item }
    p = model.plan(s, g, names, {})
    assert(not p.ok and p.refusals[1]:find("isn't available"))

    local summon = free_copies(s, true)[1]
    if summon then
        local w = model.capture(s, { 0 }, "summon", { materia = true })
        w.entries[1].sockets.weapon[1] = { copy = summon, item = s.copies[summon].item }
        -- no mod allows it and the save has none in a weapon or armour socket: left out, and the preview says why
        p = model.plan(s, w, names, {})
        local said = false
        for _, n in ipairs(p.notes) do if n:find("only a mod", 1, true) then said = true end end
        assert(p.ok and said, table.concat(p.notes, " | "))
        for _, wr in ipairs(p.writes.sockets) do assert(wr.copy ~= summon) end
    end

    local layout = model.layout(s.weapons[s.members[0].weapon].item, s.members[0].weapon_level)
    assert(layout.count == 6, "Buster Sword sockets " .. layout.count)
    local wide = model.capture(s, { 0 }, "wide", { materia = true })
    local free = free_copies(s, false)
    wide.entries[1].sockets.weapon[8] = { copy = free[1], item = s.copies[free[1]].item }
    p = model.plan(s, wide, names, {})
    -- socket 8 isn't there: the Materia goes to a free socket of the weapon, or is listed; never into socket 8
    assert(p.ok, p.refusals[1])
    for _, w in ipairs(p.writes.sockets) do assert(not (w.member == 0 and w.row == "weapon" and w.slot > 6)) end
    local free_left = 0
    for slot = 1, 6 do if (s.members[0].sockets.weapon[slot] or -1) <= 0 then free_left = free_left + 1 end end
    assert((free_left > 0) == (#p.unplaced == 0), "placed when a socket was free, listed otherwise")

    -- A party loadout with one character away: refused until the player chooses to apply to the others.
    local trio = model.capture(s, { 0, 2, 3 }, "trio")
    s.members[3].open = false
    p = model.plan(s, trio, names, {})
    assert(not p.ok and p.unavailable[1] == 3 and p.refusals[1]:find("isn't available"))
    p = model.plan(s, trio, names, { skip_unavailable = true })
    assert(p.ok and p.nothing, table.concat(p.refusals, " | "))

    local t = fresh(LATE)
    t.copies[t.members[0].sockets.weapon[1]].owner = 2
    p = model.plan(t, model.capture(t, { 0 }, "A"), names, {})
    assert(not p.ok and p.refusals[1]:find("don't match"))
end

-- 8. Layouts: linked pairs first, then the steps open at the weapon level (the Upgrade Weapons screen's, +0xBC). The
-- expectations are what the game drew in rui3 (research note materia-socket-rule-research-20261205.md).
do
    local keys = {}
    for k, id in pairs(data.items) do keys[id] = k end
    local function shape(id, level)
        local l = model.layout(keys[id], level)
        if not l then return nil end
        local pairs_ = {}
        for k = 0, 3 do if l.linked[k] and 2 * k + 2 <= l.count then pairs_[#pairs_ + 1] = tostring(k) end end
        return l.count .. ":" .. table.concat(pairs_, ",")
    end
    local cases = {
        -- Ch 2 save, everyone at weapon level 6
        { "W_TSW_0001", 6, "4:0,1" }, { "W_GUN_0001", 6, "5:0" }, { "W_GLV_0001", 6, "4:0,1" },
        { "W_ROD_0001", 6, "4:0,1" }, { "W_CLR_0001", 6, "4:0,1" }, { "W_SHR_0001", 6, "4:0,1" },
        { "W_MGP_0001", 6, "4:0,1" }, { "W_ROD_0102", 6, "4:0,1" }, { "W_ROD_0106", 6, "6:0,1" },
        -- Ch 12 save: levels 8 and 10
        { "W_TSW_0001", 10, "6:0,1,2" }, { "W_GUN_0104", 8, "6:0,1" }, { "W_GLV_0102", 8, "6:0,1" },
        { "W_ROD_0105", 8, "6:0,1" }, { "W_ROD_0001", 8, "6:0,1" }, { "W_CLR_0104", 10, "6:0,1,2" },
        { "W_SHR_0104", 10, "6:0,1,2" }, { "W_MGP_0106", 10, "6:0,1,2" },
        -- a weapon with no sockets until its first step (level 4)
        { "W_TSW_0104", 3, "0:" }, { "W_TSW_0104", 4, "1:" },
    }
    for _, c in ipairs(cases) do
        local got = shape(c[1], c[2])
        assert(got == c[3], c[1] .. " at level " .. c[2] .. ": " .. tostring(got) .. ", the game draws " .. c[3])
    end
    assert(model.layout(keys["W_TSW_0001"], nil) == nil, "no weapon level: unknown, not guessed")
    -- the snapshot reads the level the game shows (6 on the Ch 2 save; 10, 8, 8, 8, 10, 10, 10 on Ch 12)
    local e, l = fresh(EARLY), fresh(LATE)
    for m = 0, 6 do assert(e.members[m].weapon_level == 6) end
    assert(l.members[0].weapon_level == 10 and l.members[1].weapon_level == 8 and l.members[3].weapon_level == 8)
end

-- 8b. A Materia the game keeps past the drawn sockets (the Ch 2 save: Cloud's HP Up in Buster Sword socket 6 at 4
-- sockets) is not captured, not moved and not counted against the loadout; nothing goes past the count; and a socket
-- count that can't be read refuses the apply.
do
    local s = fresh(EARLY)
    local hidden = s.members[0].sockets.weapon[6]
    assert(hidden > 0 and model.socket_count(s, 0, "weapon") == 4, "fixture: hidden Materia in socket 6 of 4")
    local own = model.capture(s, { 0 }, "Cloud")
    assert(not own.entries[1].sockets.weapon[6], "not captured")
    assert(require("ml_page").matches(s, own.entries[1]), "the loadout is on")
    local p = model.plan(s, own, names, {})
    assert(p.ok and p.nothing, "applying it back changes nothing")
    -- a loadout saved before the socket fix lists that copy in socket 6: it's satisfied where it is, with no
    -- "No free socket" line (sockets turn 2026-12-06, "Cloud 3")
    local old = model.capture(s, { 0 }, "Cloud 3")
    local c = s.copies[hidden]
    old.entries[1].sockets.weapon[6] = { copy = hidden, item = c.item, level = c.level }
    p = model.plan(s, old, names, {})
    assert(p.ok and p.nothing and #p.unplaced == 0, table.concat(p.unplaced, ", "))
    -- that copy used elsewhere (in his armour): the preview says where it came from
    local moved = model.capture(s, { 0 }, "armour", { materia = true })
    assert(model.socket_count(s, 0, "armor") >= 1, "fixture: an armour socket")
    do
        moved.entries[1].sockets.armor[1] = { copy = hidden, item = c.item, level = c.level }
        p = model.plan(s, moved, names, {})
        local said = false
        for _, n in ipairs(p.notes) do if n:find("doesn't show", 1, true) then said = true end end
        assert(p.ok and said, "hidden source named: " .. table.concat(p.notes, " | "))
    end
    -- an empty loadout: the four drawn sockets empty, socket 6 untouched
    local before = fresh(EARLY)
    local empty = model.capture(s, { 0 }, "empty", { materia = true })
    for _, row in ipairs(model.ROWS) do for slot = 1, 8 do empty.entries[1].sockets[row][slot] = false end end
    -- its preview lists only the drawn sockets: the kept copy isn't on the weapon line (it would read as applied), and
    -- one note says it stays (coordinator 2026-12-06)
    do
        local page = require("ml_page")
        local e = fresh(EARLY)
        local pv = page.preview(e, model.plan(e, empty, names, {}), nil, names)
        local text = page.lines_text(pv.lines)
        assert(text:match("Weapon Materia: ([^\n]*)") == "none", text)
        local notes = 0
        for _, l in ipairs(pv.lines) do
            if l.text:find("stays in a socket Cloud's weapon doesn't show.", 1, true) then notes = notes + 1 end
        end
        assert(notes == 1, text)
    end
    p = apply(s, empty, {}, before)
    for _, w in ipairs(p.writes.sockets) do assert(not (w.member == 0 and w.slot == 6 and w.row == "weapon")) end
    assert(s.members[0].sockets.weapon[6] == hidden and s.copies[hidden].owner == 0, "left where the game keeps it")
    -- no weapon level: refused, nothing guessed
    local u = fresh(EARLY)
    u.members[0].weapon_level = nil
    p = model.plan(u, model.capture(fresh(EARLY), { 0 }, "x", { materia = true }), names, {})
    assert(not p.ok and p.refusals[1]:find("Can't tell how many sockets"), tostring(p.refusals[1]))
end

-- 9. The store: fixed slots (4 per character, 6 team), kept across a write and read; version 2 files migrate.
do
    local s = fresh(EARLY)
    local st = store.new()
    local one = model.capture(s, { 0 }, "Magic\tset\\one")
    assert(store.put(st, "c0.1", one))
    local party = model.capture(s, { 0, 1, 2 }, store.auto_name(st, { 0, 1, 2 }, names.member))
    party.party = { 0, 1, 2 }
    assert(not store.put(st, "c0.2", party), "a character slot holds one character")
    assert(not store.put(st, "c7.1", one) and not store.put(st, "t7", party) and not store.put(st, "c0.5", one))
    assert(store.put(st, "t1", party))
    assert(st.slots.t1.name == "Cloud, Barret, Tifa", st.slots.t1.name)
    assert(store.rename(st, "t1", "  Boss: Gilgamesh  ") and st.slots.t1.name == "Boss: Gilgamesh")
    local text = store.encode(st)
    local back, skipped = store.decode(text)
    assert(#skipped == 0, table.concat(skipped, ","))
    assert(back.slots["c0.1"].name == "Magic set\\one", back.slots["c0.1"].name)
    assert(store.encode(back) == text, "round trip")
    assert(#back.slots.t1.entries == 3 and back.slots.t1.party[3] == 2)
    assert(back.slots["c0.1"].entries[1].parts.weapon and back.slots["c0.1"].entries[1].skills[1] == one.entries[1].skills[1])

    -- The page's rows: the character's 4 slots, then the 6 team slots, the same for everyone.
    local rows = store.view(back, 0)
    assert(#rows == 10 and rows[1].slot == "c0.1" and rows[1].loadout and not rows[2].loadout)
    assert(rows[5].slot == "t1" and rows[5].team and rows[5].loadout.name == "Boss: Gilgamesh")
    rows = store.view(back, 3)
    assert(rows[1].slot == "c3.1" and not rows[1].loadout and rows[5].loadout)
    -- A character slot's loadout goes on that character.
    assert(store.targets("c2.1", one)[1] == 2 and store.targets("t1", party) == nil)

    -- Full character slots spill into team slots.
    for n = 2, 4 do assert(store.put(back, "c0." .. n, model.capture(s, { 0 }, "Cloud " .. n))) end
    assert(store.free_slot(back, model.capture(s, { 0 }, "x")) == "t2")
    assert(store.delete(back, "c0.2") and store.free_slot(back, model.capture(s, { 0 }, "x")) == "c0.2")
    assert(store.overwrite(back, "c0.3", model.capture(s, { 0 }, "new name")) and back.slots["c0.3"].name == "Cloud 3")

    -- A version 2 file (a plain list) lands in the first fitting slots.
    local e_line = text:match("\n(E\t0\t[^\n]*)\n")
    local v2 = "materia-loadouts 2\nL\tOld one\t-\n" .. e_line .. "\nL\tOld party\t0\n" .. e_line .. "\n" ..
               e_line:gsub("^E\t0", "E\t1") .. "\n"
    local migrated, mskip = store.decode(v2)
    assert(#mskip == 0 and migrated.slots["c0.1"].name == "Old one" and migrated.slots.t1.name == "Old party",
           table.concat(mskip, ","))
    local _, bad = store.decode("something else\n")
    assert(#bad == 1)
end

local share = require("ml_share")

local function materia_kinds(state, m)
    local out = {}
    for _, row in ipairs(model.ROWS) do
        for slot = 1, 8 do
            local copy = state.members[m].sockets[row][slot]
            out[#out + 1] = copy > 0 and (state.copies[copy].item .. "/" .. state.copies[copy].level) or "-"
        end
    end
    local sm = state.members[m].summon
    out[#out + 1] = (sm and sm > 0) and (state.copies[sm].item .. "/" .. state.copies[sm].level) or "-"
    return table.concat(out, " ")
end

-- 10. Share codes: what goes in comes out, pasted text is forgiving, damage is refused.
do
    local s = fresh(LATE)
    local party = model.capture(s, { 0, 2, 3 }, "Boss: Gilgamesh")
    party.party = { 0, 2, 3 }
    local code = share.encode(party, s)
    assert(code:match("^MLD1%-[0-9A-HJKMNP-TV-Z%-]+$"), code)
    local one_code = share.encode(model.capture(s, { 0 }, "Cloud"), s)
    print(string.format("share code length: one character %d, three %d", #one_code, #code))
    assert(#one_code < 220 and #code < 600)

    local l, why = share.decode(code, data.items)
    assert(l, why)
    assert(l.kind == "kinds" and l.name == "Boss: Gilgamesh" and l.party[2] == 2 and #l.entries == 3)
    for i, m in ipairs({ 0, 2, 3 }) do
        local e, member = l.entries[i], s.members[m]
        assert(e.member == m and e.parts.materia and e.parts.weapon and e.parts.armor and e.parts.accessory)
        assert(e.weapon.item == s.weapons[member.weapon].item and e.weapon.copy == nil)
        assert(e.armor.item == s.gear[member.armor].item)
        for slot = 1, 8 do assert(e.skills[slot] == s.weapons[member.weapon].skills[slot]) end
        for _, row in ipairs(model.ROWS) do
            for slot = 1, 8 do
                local copy, ref = member.sockets[row][slot], e.sockets[row][slot]
                if copy > 0 then
                    assert(ref and ref.item == s.copies[copy].item and ref.level == s.copies[copy].level and not ref.unknown)
                else
                    assert(ref == false)
                end
            end
            for k = 0, 3 do assert(e.links[row][k] == party.entries[i].links[row][k]) end
        end
    end

    -- Pasted in lower case, wrapped over lines with spaces instead of hyphens, inside a message.
    local messy = "Beat him with this: " .. code:lower():gsub("%-", " "):gsub("(.......................)", "%1\n") ..
                  " , good luck!"
    local again, why2 = share.decode(messy, data.items)
    assert(again, why2)
    assert(share.encode(again) == code, "re-encoding a pasted code gives the same code")
    -- O for 0 and I/L for 1 are read as such.
    local look = "MLD1-" .. code:sub(6):gsub("0", "O"):gsub("1", "l")
    assert(share.decode(look, data.items))

    -- Damaged or cut short: refused, nothing guessed.
    local pos = #code - 20
    local swap = code:sub(pos, pos) == "A" and "B" or "A"
    local damaged = code:sub(1, pos - 1) .. swap .. code:sub(pos + 1)
    local d, dwhy = share.decode(damaged, data.items)
    assert(not d and dwhy:find("damaged"), dwhy)
    assert(not share.decode(code:sub(1, #code - 7), data.items))
    assert(not share.decode("hello", data.items))
    assert(not share.decode(code .. string.rep("A", 5000), data.items), "too long")
    assert(not share.decode("MLD1-0000", data.items))

    -- Unknown item keys (a newer game version, a hand-made code) are marked, never matched.
    local odd = model.capture(s, { 0 }, "odd", { materia = true })
    odd.entries[1].sockets.weapon[1] = { item = 16383, level = 2 }
    local o = share.decode(share.encode(odd, s), data.items)
    assert(o.entries[1].sockets.weapon[1].unknown)
end

-- 11. Matching a code to the player's own copies, then the normal planner.
do
    -- a. On the save it came from, unchanged: the same copies, nothing to do, nothing to report.
    local s = fresh(LATE)
    local l = share.decode(share.encode(model.capture(s, { 0, 2, 3 }, "trio"), s), data.items)
    local r, report = model.resolve(s, l, names)
    assert(#report.missing == 0 and #report.lower == 0 and #report.unplaced == 0, table.concat(report.missing, ","))
    local p = model.plan(s, r, names, {})
    assert(p.ok and p.nothing, table.concat(p.refusals, " | "))

    -- b. After the player stripped those three: the code puts the same kinds and levels back.
    local before = fresh(LATE)
    local want = { [0] = materia_kinds(s, 0), [2] = materia_kinds(s, 2), [3] = materia_kinds(s, 3) }
    local empty = model.capture(s, { 0, 2, 3 }, "empty", { materia = true })
    for _, e in ipairs(empty.entries) do
        for _, row in ipairs(model.ROWS) do for slot = 1, 8 do e.sockets[row][slot] = false end end
        e.summon = false
    end
    apply(s, empty, {}, before)
    r, report = model.resolve(s, l, names)
    assert(#report.missing == 0 and #report.lower == 0, table.concat(report.missing, ","))
    apply(s, r, {}, before)
    for m, kinds in pairs(want) do assert(materia_kinds(s, m) == kinds, "character " .. m) end

    -- c. Into another player's game (an earlier save): what they have is matched, the rest is listed, and the
    --    result is still a valid apply.
    local early, early_before = fresh(EARLY), fresh(EARLY)
    r, report = model.resolve(early, l, names)
    assert(#report.missing > 0, "the Chapter 12 build has things a Chapter 6 save doesn't")
    p = model.plan(early, r, names, { skip_unavailable = true })
    assert(p.ok, table.concat(p.refusals, " | "))
    model.simulate(early, p)
    assert(model.check(early, early_before))
    print(string.format("Chapter 12 trio into a Chapter 6 save: %d missing, %d lower level, %d no socket, %d notes",
        #report.missing, #report.lower, #report.unplaced, #report.notes))

    -- d. A Cloud code put in Tifa's slot: Tifa keeps her weapon (said so), Materia and armour carry over.
    local t = fresh(LATE)
    local cloud = share.decode(share.encode(model.capture(t, { 0 }, "Cloud"), t), data.items)
    r, report = model.resolve(t, cloud, names, { targets = { 2 } })
    local said = false
    for _, n in ipairs(report.notes) do if n:find("Tifa can't use") then said = true end end
    assert(said, "weapon note")
    p = model.plan(t, r, names, { targets = { 2 } })
    assert(p.ok, table.concat(p.refusals, " | "))
    local tb = fresh(LATE)
    model.simulate(t, p)
    assert(model.check(t, tb))
    assert(t.members[2].weapon == tb.members[2].weapon)

    -- e. Prefers a free copy at the right level over taking one from a character outside the loadout.
    local u = fresh(LATE)
    local m0 = u.members[0].sockets.weapon[1]
    local item, level = u.copies[m0].item, u.copies[m0].level
    local solo = { name = "x", entries = { { member = 1, parts = { materia = true }, sockets = { weapon = {}, armor = {} },
                   links = { weapon = {}, armor = {} }, summon = false } } }
    for slot = 1, 8 do solo.entries[1].sockets.weapon[slot] = false; solo.entries[1].sockets.armor[slot] = false end
    solo.entries[1].sockets.armor[1] = { item = item, level = level }
    r = model.resolve(u, solo, names)
    local got = r.entries[1].sockets.armor[1]
    local free_same = false
    for id, c in pairs(u.copies) do
        if c.item == item and c.level == level and c.owner == model.NO_OWNER then free_same = true end
    end
    if free_same then assert(got and got.copy ~= m0 and u.copies[got.copy].owner == model.NO_OWNER, "free copy chosen") end
end

-- 11g. A shared armour comes back from the character the loadout takes its Materia from (sockets turn 2026-12-06:
--      restoring Cloud took Tifa's Metal Bracer while his Materia came back from Cait Sith, who wore his bracer).
do
    local s = fresh(LATE)
    local cloud = model.capture(s, { 0 }, "Cloud")
    local before = fresh(LATE)
    apply(s, cloud, { targets = { 6 } }, before)                  -- Cloud's setup onto Cait Sith
    local id = cloud.entries[1].armor.copy
    assert(s.members[6].armor == id, "Cait Sith wears Cloud's armour")
    s.members[0].armor = -1
    s.members[1].armor = id                                       -- Barret, earlier in the party, wears one too
    local wearers = 0
    for m = 0, 6 do if s.members[m].armor == id then wearers = wearers + 1 end end
    s.gear[id].count = wearers
    local p = model.plan(s, cloud, names, {})
    assert(p.ok, table.concat(p.refusals, " | "))
    local from
    for _, t in ipairs(p.takes) do if t.gear and t.stack == id then from = t.member end end
    assert(from == 6, "taken from " .. tostring(from))
end

-- 11f. A Materia the player doesn't have doesn't hold its socket (sockets turn 2026-12-06: Aerith's Guard Stick kept
--      socket 1 empty for it while "No free socket" listed two others). What didn't fit takes the socket; the missing
--      one is still listed.
do
    local s = fresh(LATE)
    local m = 3
    local n = model.socket_count(s, m, "weapon")
    assert(n and n >= 2 and n < 8, "Aerith's weapon has " .. tostring(n) .. " sockets")
    local e = { member = m, parts = { materia = true }, sockets = { weapon = {}, armor = {} },
                links = { weapon = {}, armor = {} }, summon = false }
    for slot = 1, 8 do e.sockets.weapon[slot] = false; e.sockets.armor[slot] = false end
    e.sockets.weapon[1] = { item = 99999, level = 1, unknown = true }
    local free = free_copies(s, false)
    for slot = 2, n + 1 do                              -- one more than the weapon has sockets
        local c = s.copies[free[slot]]
        e.sockets.weapon[slot] = { item = c.item, level = c.level }
    end
    local r, report = model.resolve(s, { name = "short", entries = { e } }, names)
    for slot = 1, n do assert(r.entries[1].sockets.weapon[slot], "socket " .. slot .. " filled") end
    assert(#report.unplaced == 0, "nothing left without a socket: " .. table.concat(report.unplaced, ", "))
    assert(#report.missing == 1 and report.missing[1]:find("item 99999", 1, true), table.concat(report.missing, ", "))
    local before = fresh(LATE)
    local p = model.plan(s, r, names, {})
    assert(p.ok, table.concat(p.refusals, " | "))
    model.simulate(s, p)
    assert(model.check(s, before))
end

-- A copy moved between two sockets of one character keeps its owner, but the game's socket edit clears the owner of
-- a copy leaving a socket, so the plan must still write it (smoke turn 28: Cloud's HP Up came out ownerless after a
-- loadout round trip and every later plan refused the save).
do
    local s = fresh(LATE)
    local L = model.capture(s, { 0 }, "swap", { materia = true })
    local e = L.entries[1]
    local a, b
    for _, row in ipairs(model.ROWS) do
        for slot = 1, model.SOCKETS do
            if e.sockets[row][slot] then if not a then a = { row, slot } elseif not b then b = { row, slot } end end
        end
    end
    assert(a and b, "Cloud has two filled sockets")
    e.sockets[a[1]][a[2]], e.sockets[b[1]][b[2]] = e.sockets[b[1]][b[2]], e.sockets[a[1]][a[2]]
    local p = model.plan(s, L, names, {})
    assert(p.ok, table.concat(p.refusals, " | "))
    local written = {}
    for _, w in ipairs(p.writes.owners) do written[w.copy] = w.owner end
    for _, c in pairs({ e.sockets[a[1]][a[2]], e.sockets[b[1]][b[2]] }) do
        assert(written[c.copy] == 0, "moved copy " .. c.copy .. " gets its owner written")
    end
    assert(#p.returns == 0, "nothing goes back to the inventory")
end

-- Armour taken off someone outside the loadout takes their armour sockets with it (owner test 2026-12-04: Yuffie's
-- only armour went to another character; her armour Materia stayed in sockets she no longer had, with no owner, and
-- every later plan refused the save). The giver's armour Materia goes back to the inventory, owner bytes written.
local function armour_giver(s)
    for g = 0, 6 do
        local mb = s.members[g]
        local stack = mb.armor and s.gear[mb.armor]
        if mb.open and stack and stack.count == 1 then
            for slot = 1, model.SOCKETS do if mb.sockets.armor[slot] > 0 then return g end end
        end
    end
end
do
    local s, before = fresh(LATE), fresh(LATE)
    local g = armour_giver(s)
    assert(g, "someone wears a single armour with Materia in it")
    local t = g == 0 and 1 or 0
    local L = model.capture(s, { g }, "armour", { armor = true })
    local kept = {}
    for slot = 1, model.SOCKETS do kept[slot] = s.members[g].sockets.armor[slot] end
    local p = model.plan(s, L, names, { targets = { t } })
    assert(p.ok, table.concat(p.refusals, " | "))
    model.simulate(s, p)
    assert(s.members[g].armor == -1 and s.members[t].armor == before.members[g].armor, "the armour moved")
    for slot = 1, model.SOCKETS do
        assert(s.members[g].sockets.armor[slot] == -1, "the giver's armour socket " .. slot .. " is empty")
        if kept[slot] > 0 then assert(s.copies[kept[slot]].owner == model.NO_OWNER, "returned copy has no owner") end
    end
    local ok, why = model.check(s, before)
    assert(ok, why)
    local again = model.plan(s, model.capture(s, { t }, "again"), names, {})
    assert(again.ok, table.concat(again.refusals, " | "))
end

-- A save rc9 already left that way is put right by the next plan: the stray copies come out of the missing sockets
-- (with a note), and the result passes the checks.
do
    local s = fresh(LATE)
    local g = armour_giver(s)
    local strays = 0
    s.members[g].armor = -1
    for slot = 1, model.SOCKETS do
        local c = s.members[g].sockets.armor[slot]
        if c > 0 then s.copies[c].owner = model.NO_OWNER; strays = strays + 1 end
    end
    assert(not model.check(s), "the broken state fails the check")
    local other = g == 0 and 1 or 0
    local p = model.plan(s, model.capture(s, { other }, "other"), names, {})
    assert(p.ok, table.concat(p.refusals, " | "))
    local notes = 0
    for _, n in ipairs(p.notes) do if n:find("goes back to your Materia") then notes = notes + 1 end end
    assert(notes == strays, "one note per stray copy: " .. notes .. "/" .. strays)
    model.simulate(s, p)
    local ok, why = model.check(s)
    assert(ok, why)
    -- a Materia record disagreeing any other way still refuses
    local t = fresh(LATE)
    local c = t.members[0].sockets.weapon[1]
    t.copies[c].owner = 3
    assert(not model.plan(t, model.capture(t, { 0 }, "x"), names, {}).ok, "other mismatches still refuse")
end

-- 10. Arranging Materia on the gear to come (owner, 2026-12-05; rui3 L8 reverse).
do
    local HEALING, FIRE, ICE, MAGNIFY, ELEMENTAL = 10001, 10004, 10005, 11001, 11002
    local function ref(item, level) return { item = item, level = level or 1 } end
    local function rows(weapon, armor) return { weapon = weapon or {}, armor = armor or {} } end
    local function layout(count, ...)
        local l = { count = count, linked = {} }
        for _, k in ipairs({ ... }) do l.linked[k] = true end
        return l
    end
    local function find(placed, r)
        for _, row in ipairs(model.ROWS) do for slot = 1, 8 do if placed[row][slot] == r then return row, slot end end end
    end
    assert(model.pair_effect(MAGNIFY, HEALING) and not model.pair_effect(MAGNIFY, HEALING).differs)
    assert(model.pair_effect(ELEMENTAL, FIRE).differs, "Elemental + Fire changes with the gear")
    assert(not model.pair_effect(FIRE, ICE), "two magic Materia do nothing together")
    assert(not model.pair_effect(ELEMENTAL, HEALING), "Elemental doesn't take Healing")

    -- The owner's example: 4 sockets; sockets 1-2 hold two Materia that do nothing together, 3-4 a linked pair that
    -- does. The new weapon links 1-2 only.
    local a, b, x, y = ref(ICE), ref(HEALING), ref(MAGNIFY, 2), ref(FIRE, 3)
    local src = rows({ a, b, x, y })
    local links = { weapon = { [0] = false, [1] = true }, armor = {} }
    local to = { weapon = layout(4, 0), armor = layout(2) }
    local placed, issues = model.arrange(src, links, to, false)
    assert(placed.weapon[3] == x and placed.weapon[4] == y and #issues.lost == 1, "as saved: the link is lost")
    placed, issues = model.arrange(src, links, to, true)
    assert(placed.weapon[1] == x and placed.weapon[2] == y, "rearranged: the pair takes the linked sockets")
    assert(#issues.lost == 0 and issues.moved and find(placed, a) == "weapon" and find(placed, b) == "weapon")

    -- No linked pair left on the weapon, a free one on the armour: Magnify + Healing moves; Elemental + Fire doesn't.
    to = { weapon = layout(4), armor = layout(2, 0) }
    local m, h = ref(MAGNIFY), ref(HEALING)
    placed, issues = model.arrange(rows({ nil, nil, m, h }), { weapon = { [1] = true }, armor = {} }, to, true)
    assert(placed.armor[1] == m and placed.armor[2] == h and #issues.crossed == 1 and #issues.lost == 0)
    local e, f = ref(ELEMENTAL), ref(FIRE)
    placed, issues = model.arrange(rows({ nil, nil, e, f }), { weapon = { [1] = true }, armor = {} }, to, true)
    assert(find(placed, e) == "weapon" and find(placed, f) == "weapon" and #issues.crossed == 0 and #issues.lost == 1)

    -- Fewer sockets (rui3: Guard Stick drawn with 4): never a socket past the count; an empty socket is used first.
    local six = { ref(HEALING), ref(FIRE), ref(ICE), ref(HEALING, 2), ref(FIRE, 2), ref(ICE, 2) }
    six[1] = nil
    placed, issues = model.arrange(rows(six), { weapon = {}, armor = {} }, { weapon = layout(4) }, false)
    for slot = 5, 8 do assert(not placed.weapon[slot], "socket " .. slot .. " isn't there") end
    assert(placed.weapon[1] ~= nil, "the empty first socket is used")
    assert(#issues.unplaced == 1, "one is left out: " .. #issues.unplaced)
end

-- 11. Leftovers fill the other gear's empty sockets; Elemental never crosses; " + " only for a pair that works
-- (owner, 2026-12-06: "materia should fill empty slots if possible except where the would change the effect (just
-- elemental i believe)" and "+ ... only ... when the linkage provides some effect").
do
    local HEALING, FIRE, ICE, MAGNIFY, ELEMENTAL, HPUP = 10001, 10004, 10005, 11001, 11002, 13001
    local function ref(item, level) return { item = item, level = level or 1 } end
    local function layout(count, ...)
        local l = { count = count, linked = {} }
        for _, k in ipairs({ ... }) do l.linked[k] = true end
        return l
    end
    local function find(placed, r)
        for _, row in ipairs(model.ROWS) do for slot = 1, 8 do if placed[row][slot] == r then return row, slot end end end
    end
    -- Aerith's case: armour saved with 4, the armour to come has 1 socket, the weapon 4 with sockets 3-4 empty.
    local w1, w2 = ref(HEALING, 4), ref(FIRE, 3)
    local a1, a2, a3, a4 = ref(ICE), ref(HPUP), ref(HEALING, 2), ref(FIRE, 2)
    local src = { weapon = { w1, w2 }, armor = { a1, a2, a3, a4 } }
    local placed, issues = model.arrange(src, { weapon = {}, armor = {} }, { weapon = layout(4), armor = layout(1) }, false)
    assert(placed.armor[1] == a1, "the armour keeps its own first socket")
    assert(placed.weapon[1] == w1 and placed.weapon[2] == w2, "the weapon's own Materia stay")
    assert(placed.weapon[3] == a2 and placed.weapon[4] == a3, "leftovers fill the weapon's free sockets in socket order")
    assert(#issues.filled == 2 and issues.filled[1].from == "armor" and issues.filled[1].to == "weapon")
    assert(#issues.unplaced == 1 and issues.unplaced[1].ref == a4, "what doesn't fit anywhere is listed")
    for slot = 5, 8 do assert(not placed.weapon[slot], "never past the drawn count") end

    -- Elemental and the Materia it works with never cross; a lone Elemental doesn't either.
    local e, f, h = ref(ELEMENTAL, 2), ref(FIRE, 3), ref(HEALING)
    src = { weapon = {}, armor = { nil, nil, e, f, h } }
    placed, issues = model.arrange(src, { weapon = {}, armor = { [1] = true } }, { weapon = layout(4), armor = layout(1) }, false)
    assert(find(placed, e) == "armor", "Elemental takes its own armour's free socket")
    assert(find(placed, f) ~= "weapon", "its Fire never crosses to the weapon")
    assert(find(placed, h) == "weapon", "Healing, with no gear-dependent effect, fills the weapon")
    local lone = ref(ELEMENTAL)
    placed, issues = model.arrange({ weapon = {}, armor = { nil, lone } }, { weapon = {}, armor = {} },
                                   { weapon = layout(2), armor = layout(1) }, false)
    assert(not find(placed, lone) or find(placed, lone) == "armor", "a lone Elemental never moves to the weapon")

    -- A leftover pair that works together takes a free linked pair on the other gear, and isn't lost.
    local m, fi = ref(MAGNIFY, 2), ref(FIRE, 3)
    src = { weapon = { ref(HEALING) }, armor = { nil, nil, m, fi } }
    placed, issues = model.arrange(src, { weapon = {}, armor = { [1] = true } },
                                   { weapon = layout(4, 1), armor = layout(0) }, false)
    assert(placed.weapon[3] == m and placed.weapon[4] == fi, "Magnify + Fire go into the weapon's linked 3-4")
    assert(#issues.lost == 0 and #issues.unplaced == 0, "kept linked")

    -- A linked pair that does nothing (HP Up + Fire) isn't a link to keep: no Links lost when it splits.
    local hp, fr = ref(HPUP), ref(FIRE)
    placed, issues = model.arrange({ weapon = { hp, fr }, armor = {} }, { weapon = { [0] = true }, armor = {} },
                                   { weapon = layout(2), armor = layout(0) }, true)
    assert(#issues.lost == 0 and not issues.moved, "nothing to keep")

    -- " + " in the text only for a pair that works: Magnify + Fire joined, HP Up and Fire listed apart.
    local page = require("ml_page")
    assert(page.works_together(MAGNIFY, FIRE) and not page.works_together(HPUP, FIRE))
    local labels = { [1] = "HP Up", [2] = "Fire", [3] = "Magnify", [4] = "Fire" }
    local items = { HPUP, FIRE, MAGNIFY, FIRE }
    local text = page.row_text(function(slot) return labels[slot] end,
                               function(k) return page.works_together(items[2 * k + 1], items[2 * k + 2]) end)
    assert(text == "HP Up, Fire, Magnify + Fire", text)
end
