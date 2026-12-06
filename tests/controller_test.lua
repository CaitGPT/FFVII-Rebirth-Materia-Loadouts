-- The page controller (ml_page.controller): every flow a player can take, on a real save, with a fake clipboard and
-- applies done by model.simulate (what the native helper does to memory).
local model = require("ml_model")
local store = require("ml_store")
local share = require("ml_share")
local page = require("ml_page")
local data = require("ml_data")

local f = assert(io.open(FIXTURES .. "snap-bbbcc974fbab.txt", "rb"))
local text = f:read("a"); f:close()
local live = assert(model.parse(text))
local MEMBER = { [0] = "Cloud", "Barret", "Tifa", "Aerith", "Red XIII", "Yuffie", "Cait Sith" }
local names = { member = function(m) return MEMBER[m] end, item = function(k) return model.item_id(k) or ("item " .. k) end }

local clipboard, saves, reads = nil, 0, 0
local env = {
    store = store.new(), names = names, model = model, share = share, items = data.items,
    state = function()
        reads = reads + 1
        -- a fresh copy of the live state, as the helper reads it
        local copy = assert(model.parse(text))
        for k, v in pairs(live) do copy[k] = v end
        return live
    end,
    -- as the helper: change the game (here: the live state, which env.state hands out) and answer the new hash
    apply = function(state, plan)
        applies = (applies or 0) + 1
        model.simulate(live, plan)
        local ok, why = model.check(live)
        if not ok then return false, why end
        return { hash = "after" .. applies }
    end,
    save_store = function() saves = saves + 1 end,
    copy_text = function(t) clipboard = t; return "copied" end,
    paste_text = function() if clipboard then return "pasted", clipboard end; return "empty", nil end,
}
local p = page.controller(env):open(0)

local function find(label)
    for i, r in ipairs(p:rows()) do if r.title == label or r.title:find(label, 1, true) == 1 then return i end end
    error("no row '" .. label .. "' in " .. p.level)
end

-- Slots: ten rows, all empty.
assert(p.level == "slots" and #p:rows() == 10 and p:header() == "Loadouts")
assert(p:info(1).text:find("paste a code"))

-- Save Cloud's current setup into his first slot.
assert(p:press(1) == "actions" and reads == 0, "a slot press reads nothing")
assert(p:rows()[1].title == "Save")
assert(p:info(1).text:find("Saves this character") and p:info(2).text:find("clipboard"), "each action says what it does")
assert(p:press(1) == "saved" and saves == 1 and reads == 1, "the save action reads once")
local reads_after_save = reads
assert(p.level == "message" and p:info(1).text:find("Saved as 'Cloud'"))
assert(p:press(1) == "slots")
assert(env.store.slots["c0.1"].name == "Cloud" and p:rows()[1].title == "Cloud")
assert(p:info(1).text:find("Weapon: ") and p:info(1).text:find("Materia: "))

-- Back goes up one level; on the slots it's the game's (false).
p:press(1)
assert(p.level == "actions" and p:back() and p.level == "slots" and p:back() == false)

-- Share it: the code lands on the clipboard; the equipment read is reused (one read per page opening).
p:press(1)
assert(p:press(find("Share")) == "shared" and clipboard and clipboard:find("^MLD1%-"))
assert(reads == reads_after_save, "no second read")
p:press(1)

-- Strip Cloud (as if by hand), then paste the code into an empty slot and apply it: the same kinds come back.
local function kinds(m)
    local out = {}
    for _, row in ipairs(model.ROWS) do
        for slot = 1, 8 do
            local c = live.members[m].sockets[row][slot]
            out[#out + 1] = c > 0 and (live.copies[c].item .. "/" .. live.copies[c].level) or "-"
        end
    end
    return table.concat(out, " ")
end
local want = kinds(0)
local strip = model.capture(live, { 0 }, "strip", { materia = true })
for _, row in ipairs(model.ROWS) do for slot = 1, 8 do strip.entries[1].sockets[row][slot] = false end end
strip.entries[1].summon = false
model.simulate(live, model.plan(live, strip, names, {}))
assert(kinds(0) ~= want)

assert(p:press(2) == "actions")
assert(p:press(find("Paste")) == "preview" and p.level == "confirm")
assert(p:rows()[1].title == "Apply" and p:rows()[2].title == "Keep without applying" and p:rows()[3].title == "Cancel")
assert(p:info(1).text:find("^Cloud"), p:info(1).text)
local reads_before = reads
assert(p:press(1) == "applied")
assert(kinds(0) == want, "same Materia kinds and levels back")
assert(p.state and p.state.hash == "after1" and reads == reads_before, "after an apply the page keeps its state, no re-read")
assert(env.store.slots["c0.2"] and env.store.slots["c0.2"].kind == "kinds")
assert(p.level == "message" and p:info(1).text:find("Applied and kept"))
p:press(1)

-- A three-character code can't go in a character slot; it can in a team slot (keep without applying).
clipboard = share.encode(model.capture(live, { 0, 2, 3 }, "Boss"), live)
p:press(3); assert(p:press(find("Paste")) == "error" and p:info(1).text:find("team slot"))
p:press(1)
p:press(5)                                   -- t1
assert(p:press(find("Paste")) == "preview")
assert(p:info(1).text:find("Everything already matches"), p:info(1).text)
assert(p:press(find("Keep")) == "kept" and env.store.slots.t1.name == "Boss")

-- Rename, overwrite, delete; each saves the file.
local before = saves
p:press(1); assert(p:press(find("Rename")) == "names")
assert(p:rows()[2].title == "Boss names", "the bosses second")
assert(p:press(3) == "renamed" and env.store.slots["c0.1"].name == "Cloud: Arcanist", env.store.slots["c0.1"].name)
-- Boss names (owner, 2026-12-04): a list of its own, the character in front for a one-character loadout, Back returns
p:press(1); p:press(find("Rename")); assert(p:press(2) == "names" and p:header() == "Boss names")
assert(#p:rows() == #page.BOSS_NAMES and p:rows()[1].title == "Cloud: Materia Guardian")
for _, r in ipairs(p:rows()) do assert(#r.title <= store.MAX_NAME and not r.title:find("%("), r.title) end
assert(p:back() and p:header() == "Rename")
p:press(2); assert(p:press(find("Cloud: Sephiroth Reborn")) == "renamed" and env.store.slots["c0.1"].name == "Cloud: Sephiroth Reborn")
-- a team loadout's boss names have no character in front
assert(page.boss_suggestions(env.store, env.store.slots.t1, names, 0)[2] == "Midgardsormr")
p:press(1); p:press(find("Rename")); p:press(3)
assert(env.store.slots["c0.1"].name == "Cloud: Arcanist")
p:press(1); assert(p:press(find("Overwrite")) == "confirm")
assert(p:rows()[1].title == "Current setup" and p:rows()[2].title == "Paste a code")
assert(p:press(1) == "overwritten" and env.store.slots["c0.1"].name == "Cloud: Arcanist")
-- Overwrite with a pasted code (owner, 2026-12-05): the preview, then Replace without applying; the code's name wins
clipboard = share.encode(model.capture(live, { 0 }, "Pasted over"), live)
p:press(1); p:press(find("Overwrite")); assert(p:press(2) == "preview")
assert(p:press(find("Replace without applying")) == "kept" and env.store.slots["c0.1"].name == "Pasted over")
require("ml_store").rename(env.store, "c0.1", "Cloud: Arcanist")
-- a code whose name another slot has gets the next number (sockets turn audit: two slots named "Aerith 3")
clipboard = share.encode(model.capture(live, { 0 }, "Cloud: Arcanist"), live)
p:press(2); p:press(find("Overwrite")); assert(p:press(2) == "preview")
assert(p:press(find("Replace without applying")) == "kept" and env.store.slots["c0.2"].name == "Cloud: Arcanist 2",
       env.store.slots["c0.2"].name)
assert(store.unique_name(env.store, "Cloud: Arcanist 2") == "Cloud: Arcanist 3")
assert(store.unique_name(env.store, "Cloud: Brand new") == "Cloud: Brand new")
p:press(1); assert(p:press(find("Delete")) == "confirm")
assert(p:press(2) == "cancelled" and p.level == "actions" and env.store.slots["c0.1"])
assert(p:press(find("Delete")) == "confirm" and p:press(1) == "deleted" and not env.store.slots["c0.1"])
assert(saves == before + 7)   -- three renames, an overwrite, two pastes over, a delete

-- Apply to another character (from Cloud's slot 2): the targets list leaves Cloud out.
p:press(2); assert(p:press(find("Transfer")) == "targets")
for _, r in ipairs(p:rows()) do assert(r.title ~= "Cloud") end
-- Tifa can't use Cloud's weapon: pick one of hers (owner, 2026-12-05), then the preview
assert(p:press(find("Tifa")) == "weapon")
assert(p:info(1).text:find("Tifa can't use"), p:info(1).text)
assert(p:press(1) == "preview")
assert(p:info(1).text:find("Tifa"), p:info(1).text)
assert(p:back() and p.level == "weapon" and p:back() and p.level == "targets")

-- A team slot save: everyone available, or a pick.
p:to_slots()
p:press(6); assert(p:press(find("Save")) == "who")
assert(p:press(2) == "pick")
assert(p:press(1) == "toggled" and p:rows()[1].title == "Cloud" and p:rows()[1].picked, "picked: the Materia icon")
p:press(3)
assert(p:press(#p:rows()) == "saved" and #env.store.slots.t2.entries == 2)

-- An empty clipboard says so and changes nothing.
clipboard = nil
p:press(1)
p:to_slots(); p:press(7); assert(p:press(find("Paste")) == "error" and p:info(1).text:find("Nothing to paste"))

-- A big team's preview doesn't fit the info panel (owner, 2026-12-04: it ran off the screen with more than four
-- characters): a row per character and section after the buttons, each with its own lines; every text fits.
p:to_slots()
local all = {}
for m = 0, 6 do if live.members[m] and live.members[m].open then all[#all + 1] = m end end
local team = model.capture(live, all, "Everyone")
local rotated = {}
for i = 1, #all do rotated[i] = all[(i % #all) + 1] end
p.state = live
p:preview(team, rotated)
assert(p.level == "confirm" and p.items[1].id == "confirm" and p.items[2].id == "cancel", "buttons first")
local details = 0
for i, it in ipairs(p.items) do
    local info = p:info(i)
    assert(page.fits(info.text), "row " .. i .. " fits: " .. #info.text)
    if it.id == "detail" then details = details + 1; assert(info.title == it.label) end
end
assert(details >= #all, "a row per character: " .. details)
assert(p:info(1).text:find("one row each below", 1, true) and p:info(1).text:find(names.member(all[1]), 1, true))
assert(p:press(3) == "none" and p.level == "confirm", "a detail row does nothing when pressed")
-- the team's description on its slot: one line per character when the full one doesn't fit
local d = page.describe(team, live, names)
assert(page.fits(d) and d:find("Apply shows", 1, true), d)

-- A Chapter 12 team code previewed on a Chapter 6 save: 24 Materia it doesn't have. A section too long for the panel
-- comes in numbered parts; every row's text fits.
do
    local ef = assert(io.open(FIXTURES .. "snap-0001c97227b5.txt", "rb"))
    local early = assert(model.parse(ef:read("a"))); ef:close()
    local code = share.decode(share.encode(model.capture(live, { 0, 2, 3 }, "trio"), live), data.items)
    local q = page.controller(env):open(0)
    q.state = early
    q:preview(code, nil)
    local parts = 0
    for i, it in ipairs(q.items) do
        assert(page.fits(q:info(i).text), "row " .. i .. " (" .. tostring(it.label) .. ") fits: " .. #q:info(i).text)
        if it.label and it.label:find("^You don't have %(%d+/%d+%)$") then parts = parts + 1 end
    end
    assert(#q.items > 2, "split into rows")
    print("cross-save preview rows: " .. #q.items .. ", 'You don't have' parts: " .. parts)
end

-- Links (owner, 2026-12-05): a transfer to gear that links other sockets says which links are lost, offers to
-- rearrange, and the rearranged preview keeps more of them. Tifa's weapon is made to link only sockets 5-6.
do
    local real = model.item_layout
    local tifa_weapon = model.weapon_item(live, live.members[2].weapon)
    model.item_layout = function(state, m, row, item)
        if m == 2 and row == "weapon" and item == tifa_weapon then return { count = 6, linked = { [2] = true } } end
        if m == 2 and row == "armor" then return { count = 3, linked = {} } end
        return real(state, m, row, item)
    end
    -- Cloud's weapon as saved: which pairs do something together
    local L = model.capture(live, { 0 }, "Links")
    local meaningful = 0
    for k = 0, 3 do
        local x, y = L.entries[1].sockets.weapon[2 * k + 1], L.entries[1].sockets.weapon[2 * k + 2]
        if x and y and L.entries[1].links.weapon[k] and model.pair_effect(x.item, y.item) then meaningful = meaningful + 1 end
    end
    local q = page.controller(env):open(0)
    q.state = env.state()
    q.slot = { slot = "c0.4" }
    env.store.slots["c0.4"] = L
    q:preview(L, { 2 })
    local text = q:info(1).text
    if meaningful >= 2 then
        assert(text:find("Links lost", 1, true) and text:find("Rearrange the Materia to keep these links?", 1, true), text)
        local r
        for i, it in ipairs(q.items) do if it.id == "rearrange" then r = i end end
        assert(r and q.items[r].label == "Rearrange", "the Rearrange row")
        assert(q:press(r) == "preview")
        local t2 = q:info(1).text
        assert(t2:find("Materia rearranged to keep links.", 1, true), t2)
        assert(not t2:find("Rearrange the Materia", 1, true), "asked once")
        print("links: " .. meaningful .. " pairs; as saved\n" .. text .. "\nrearranged\n" .. t2)
    else
        print("links: the fixture has " .. meaningful .. " linked pairs that work; rearrange flow not exercised")
    end
    model.item_layout = real
    env.store.slots["c0.4"] = nil
end
