-- Compatibility with mods that change equipment (issue 903) and with summon materia in weapon and armour slots
-- (OG Summoning Mechanics): the loaded tables over the built-in data, and the planner on the result.
local model = require("ml_model")
local data = require("ml_data")
local links = require("ml_links")
local tables = require("ml_tables")

local MEMBER = { [0] = "Cloud", "Barret", "Tifa", "Aerith", "Red XIII", "Yuffie", "Cait Sith" }
local names = {
    member = function(m) return MEMBER[m] or ("character " .. m) end,
    item = function(key) return model.item_id(key) or ("item " .. tostring(key)) end,
}
local function fresh(name)
    local f = assert(io.open(FIXTURES .. (name or "snap-bbbcc974fbab.txt"), "rb"))
    local text = f:read("a"); f:close()
    return assert(model.parse(text))
end
local function key(id)
    for k, v in pairs(data.items) do if v == id then return k end end
end
local function said(list, part)
    for _, n in ipairs(list) do if n:find(part, 1, true) then return true end end
    return false
end
local function free(state, summon)
    local out = {}
    for id, c in pairs(state.copies) do
        if c.owner == model.NO_OWNER and model.item_id(c.item) and model.is_summon(c.item) == summon then out[#out + 1] = id end
    end
    table.sort(out)
    return out
end
local function apply(state, loadout, before)
    local plan = model.plan(state, loadout, names, {})
    assert(plan.ok, table.concat(plan.refusals, " | "))
    model.simulate(state, plan)
    local ok, why = model.check(state, before)
    assert(ok, why)
    return plan
end

-- 1. Vanilla first: the built-in data knows the Cetran Armband as having no sockets.
assert(model.layout(key("E_ARM_20130")).count == 0)

-- 2. Loaded tables: an 8-socket armband, a weapon with more sockets and a CanEquip for Barret, a new weapon and a new
-- Materia the built-in data has never seen.
do
    local lines = {
        "p\tPC0000_00_Cloud_Standard\t0", "p\tPC0001_00_Barret_Standard\t1",
        "q\tE_ARM_20130\t4\t2\t\t",
        -- Buster Sword: 8 sockets from the start, no upgrade steps
        "q\tW_TSW_0001\t2\t3\t\tPC0000_00_Cloud_Standard,PC0001_00_Barret_Standard",
        "q\tW_TSW_7777\t1\t0\t1,2,1\tPC0000_00_Cloud_Standard",
        "u\tW_TSW_7777_00_0000\tW_TSW_7777\t1\t\t",
        "u\tW_TSW_7777_03_0000\tW_TSW_7777\t3\t\t",
        "u\tW_TSW_7777_03_0002\tW_TSW_7777\t0\t7,115\t4,2",     -- two steps at level 3; the third has no node
        "i\tW_TSW_7777\t991001\t$Item_W_TSW_7777",
        "i\tM_MAG_777\t991002\tSomething",
        "l\tM_MAG_777\t0\t0\t8",
    }
    local s = tables.apply(data, links, table.concat(lines, "\n") .. "\n")
    assert(s.equipment == 3 and s.items == 2 and s.added == 2 and s.changed == 3, s.changed .. " changed")
    assert(model.layout(key("E_ARM_20130")).count == 8)
    local sword = model.layout(key("W_TSW_0001"), 1)
    assert(sword.count == 8 and sword.linked[0] and sword.linked[2] and not sword.linked[3])
    local new = model.layout(991001, 3)
    assert(new.count == 2 and new.linked[0], "add then link: " .. new.count)
    assert(model.layout(991001, 2).count == 1 and model.layout(991001, 10).count == 2, "a step with no node stays shut")
    assert(data.labels[991002] == "Something" and data.labels[991001] == nil and links.M_MAG_777.dest == 8)
    assert(data.equipment.W_TSW_0001.users[2] == 1)
end

-- 3. Capture and apply keep all 8 on the armband and the weapon.
do
    local s = fresh()
    local band
    for id, g in pairs(s.gear) do if g.item == key("E_ARM_20130") and g.count > 0 then band = id end end
    if not band then                                                  -- the fixture doesn't own one: give it one
        band = 100000 + 4000
        s.gear[band] = { id = band, item = key("E_ARM_20130"), count = 1 }
    end
    local member = s.members[0]
    for slot = 1, 8 do
        local old = member.sockets.armor[slot]
        if old > 0 then s.copies[old].owner = model.NO_OWNER end
        member.sockets.armor[slot] = -1
    end
    member.armor = band
    local spare = free(s, false)
    local function fill(row)
        for slot = 1, 8 do
            if member.sockets[row][slot] <= 0 then
                local copy = table.remove(spare)
                member.sockets[row][slot] = copy
                s.copies[copy].owner = 0
            end
        end
    end
    fill("armor"); fill("weapon")
    assert(model.check(s))
    local L = model.capture(s, { 0 }, "eight")
    for _, row in ipairs(model.ROWS) do
        for slot = 1, 8 do assert(L.entries[1].sockets[row][slot], row .. " " .. slot .. " not captured") end
    end
    assert(not L.entries[1].dropped)
    local after = model.to_kinds(L)
    assert(after.entries[1].sockets.armor[8])
    local empty = model.capture(s, { 0 }, "empty", { materia = true })
    for _, row in ipairs(model.ROWS) do for slot = 1, 8 do empty.entries[1].sockets[row][slot] = false end end
    apply(s, empty)
    local plan = apply(s, L)
    assert(#plan.unplaced == 0)
    for _, row in ipairs(model.ROWS) do
        for slot = 1, 8 do assert(member.sockets[row][slot] == L.entries[1].sockets[row][slot].copy) end
    end

    -- 4. The same party seen with vanilla counts would drop them: now it says which.
    data.equipment.E_ARM_20130 = { single = 0, double = 0, modify = {} }
    local short = model.capture(s, { 0 }, "short")
    assert(#short.entries[1].dropped == 8)
    local texts = model.dropped_texts(short, names)
    assert(#texts == 8 and texts[1]:find("Cloud's armour socket 1 wasn't saved", 1, true), texts[1])
end

-- 5. Summon materia in weapon and armour sockets.
do
    local s = fresh()
    local summon = free(s, true)
    assert(#summon >= 1, "fixture: a free summon")
    local x = summon[1]
    local L = model.capture(s, { 0 }, "summons", { materia = true })
    L.entries[1].sockets.weapon[1] = { copy = x, item = s.copies[x].item }
    assert(not model.summon_sockets(s))
    local p = model.plan(s, L, names, {})
    assert(p.ok and said(p.notes, "only a mod"), "left out without a mod")

    s.summons_anywhere = true
    local before = fresh()
    apply(s, L, before)
    assert(s.members[0].sockets.weapon[1] == x and s.copies[x].owner == 0)
    -- it is captured and re-applied; without the mod flag the save itself shows one, so it stays
    s.summons_anywhere = false
    assert(model.summon_sockets(s))
    local again = model.capture(s, { 0 }, "again")
    assert(again.entries[1].sockets.weapon[1].copy == x)
    p = model.plan(s, again, names, {})
    assert(p.ok and p.nothing, table.concat(p.refusals, " | "))

    -- swapped with the Summon slot: the one in the slot goes to the socket and the other way round
    s.summons_anywhere = true
    local y = summon[2]
    if y then
        local had = s.members[0].summon
        if had > 0 then s.copies[had].owner = model.NO_OWNER end
        s.members[0].summon = y; s.copies[y].owner = 0
        local swap = model.capture(s, { 0 }, "swap", { materia = true })
        swap.entries[1].sockets.weapon[1] = { copy = y, item = s.copies[y].item }
        swap.entries[1].summon = { copy = x, item = s.copies[x].item }
        apply(s, swap)
        assert(s.members[0].sockets.weapon[1] == y and s.members[0].summon == x)
    end

    -- a share code with a summon in a socket resolves to the player's copy
    local share = require("ml_share")
    local code = share.encode(model.capture(s, { 0 }, "code", { materia = true }), s)
    local pasted = assert(share.decode(code, data.items))
    local resolved = model.resolve(s, pasted, names, {})
    local got = resolved.entries[1].sockets.weapon[1]
    assert(got and model.is_summon(got.item))

    -- the Summon slot still takes only a summon
    local wrong = model.capture(s, { 0 }, "wrong", { materia = true })
    local plain = free(s, false)[1]
    wrong.entries[1].summon = { copy = plain, item = s.copies[plain].item }
    p = model.plan(s, wrong, names, {})
    assert(not p.ok and p.refusals[1]:find("can't go"))
end
