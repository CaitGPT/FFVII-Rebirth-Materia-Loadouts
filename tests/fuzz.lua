-- Smoke fuzz over many real saves (tools/fuzz.py runs it; not part of run_tests.py: it needs save snapshots that
-- don't belong in the repo). SNAPS = list of snapshot texts, SEED, ROUNDS. Every apply is planned, simulated, then
-- checked: the model's invariants (each copy in one place, owners agree, nothing created or lost, stacks within
-- their counts, sockets on the gear), plus the scenario's own expectation. Prints one line per failure and a tally.
local model = require("ml_model")
local store = require("ml_store")
local share = require("ml_share")
local page = require("ml_page")
local data = require("ml_data")

math.randomseed(SEED or 1)
local MEMBER = { [0] = "Cloud", "Barret", "Tifa", "Aerith", "Red XIII", "Yuffie", "Cait Sith" }
local names = { member = function(m) return MEMBER[m] or tostring(m) end,
                item = function(k) return model.item_id(k) or ("item " .. tostring(k)) end }

local tally, failures = {}, {}
local function count(k) tally[k] = (tally[k] or 0) + 1 end
local function fail(save, what, why)
    failures[#failures + 1] = save .. ": " .. what .. ": " .. tostring(why)
    count("FAIL " .. what)
end

local function deepcopy(t)
    if type(t) ~= "table" then return t end
    local o = {}
    for k, v in pairs(t) do o[k] = deepcopy(v) end
    return o
end

local function open_members(s)
    local list = {}
    for m = 0, model.MEMBERS - 1 do if s.members[m] and s.members[m].open then list[#list + 1] = m end end
    return list
end

-- What a member wears, as text (gear, sockets, summon, weapon skills), to compare states exactly. Only the sockets the
-- game draws: a Materia it keeps past them (Cloud's HP Up in Buster Sword socket 6 at 4 sockets) isn't in any loadout,
-- so a round trip through a loadout that takes it may leave it in the inventory.
local function wear(s, m)
    local mb = s.members[m]
    local parts = { mb.weapon, mb.armor or -1, mb.accessory or -1, mb.summon or -1 }
    for _, row in ipairs(model.ROWS) do
        local n = model.socket_count(s, m, row)
        for slot = 1, model.SOCKETS do parts[#parts + 1] = slot <= n and (mb.sockets[row][slot] or 0) or "." end
    end
    local w = s.weapons[mb.weapon]
    for slot = 1, 8 do parts[#parts + 1] = w and w.skills[slot] or -1 end
    return table.concat(parts, ",")
end

-- Every Materia copy's record (item, level), to prove nothing was created, lost or changed kind.
local function inventory(s)
    local list = {}
    for id, c in pairs(s.copies) do list[#list + 1] = id .. ":" .. c.item .. ":" .. c.level end
    table.sort(list)
    return table.concat(list, ";")
end

-- The writes as the game's socket edit does them (smoke turn 28): each socket write clears the owner of the copy that
-- leaves and sets the arriving copy's owner, in write order; then the helper puts the plan's owner bytes right.
local function game_like_simulate(s, plan)
    local function put(m, old, new)
        if old and old > 0 and s.copies[old] then s.copies[old].owner = model.NO_OWNER end
        if new and new > 0 and s.copies[new] then s.copies[new].owner = m end
    end
    for _, w in ipairs(plan.writes.gear) do
        s.members[w.member][w.part] = w.copy
        -- the game's unequip/equip clears the owner of a copy in a socket the new gear doesn't have and leaves it in
        -- the socket (owner test 2026-12-04, live memory: Yuffie with no armour, five Materia in armour sockets, owner 16)
        if w.part ~= "accessory" then
            local row = w.part == "weapon" and "weapon" or "armor"
            local count = model.socket_count(s, w.member, row)
            for slot = count + 1, model.SOCKETS do
                local c = s.members[w.member].sockets[row][slot]
                if c and c > 0 and s.copies[c] then s.copies[c].owner = model.NO_OWNER end
            end
        end
    end
    for _, w in ipairs(plan.writes.skills) do s.weapons[w.weapon].skills[w.slot] = w.skill end
    for _, w in ipairs(plan.writes.sockets) do
        put(w.member, s.members[w.member].sockets[w.row][w.slot], w.copy)
        s.members[w.member].sockets[w.row][w.slot] = w.copy
    end
    for _, w in ipairs(plan.writes.summons) do
        put(w.member, s.members[w.member].summon, w.copy)
        s.members[w.member].summon = w.copy
    end
    for _, w in ipairs(plan.writes.owners) do s.copies[w.copy].owner = w.owner end
    return s
end

-- Plan and simulate one loadout on s (in place). Returns plan, or nil and why (refused).
local function apply(s, L, opts, what, save)
    opts = opts or {}
    if opts.rearrange == nil then opts.rearrange = math.random(2) == 1 end
    local plan = model.plan(s, L, names, opts)
    if not plan.ok then return nil, table.concat(plan.refusals, " | ") end
    -- never a socket the gear doesn't have (rui3: Guard Stick's hidden fifth)
    for _, w in ipairs(plan.writes.sockets) do
        local layout = plan.layouts[w.member] and plan.layouts[w.member][w.row]
        if w.copy > 0 and layout and w.slot > layout.count then
            return nil, "hidden socket: " .. w.member .. " " .. w.row .. " " .. w.slot .. " of " .. layout.count
        end
    end
    local inv = inventory(s)
    local before = deepcopy(s)
    game_like_simulate(s, plan)
    -- nobody unavailable is touched (not joined, or away)
    for m = 0, model.MEMBERS - 1 do
        if before.members[m] and not before.members[m].open and wear(s, m) ~= wear(before, m) then
            fail(save, what .. " touched an unavailable character", tostring(m))
        end
    end
    local ok, why = model.check(s, before)
    if not ok then fail(save, what .. " invariants", why) end
    if inventory(s) ~= inv then fail(save, what .. " inventory", "Materia records changed") end
    return plan
end

-- Free summon materia into random drawn sockets, empty or not (what was there goes back to the inventory).
local function summons_in_sockets(s)
    s.summons_anywhere = true
    local spare = {}
    for id, c in pairs(s.copies) do if c.owner == model.NO_OWNER and model.is_summon(c.item) then spare[#spare + 1] = id end end
    table.sort(spare)
    for _, m in ipairs(open_members(s)) do
        for _, row in ipairs(model.ROWS) do
            local n = model.socket_count(s, m, row)
            if n > 0 and #spare > 0 and math.random(2) == 1 then
                local slot, sockets = math.random(n), s.members[m].sockets[row]
                if sockets[slot] > 0 then s.copies[sockets[slot]].owner = model.NO_OWNER end
                sockets[slot] = table.remove(spare)
                s.copies[sockets[slot]].owner = m
                count("summon put in a socket")
            end
        end
    end
end

local saves = {}
for name, text in pairs(SNAPS) do
    local s, why = model.parse(text)
    if s and SUMMONS then summons_in_sockets(s) end
    if s then saves[#saves + 1] = { name = name, s = s } else fail(name, "parse", why) end
end
table.sort(saves, function(a, b) return a.name < b.name end)
count("saves " .. #saves)

for _, sv in ipairs(saves) do
    local S0 = sv.s
    local ok0, why0 = model.check(S0, S0)
    if not ok0 then count("save not clean to start: " .. why0); goto continue end
    local members = open_members(S0)
    if #members == 0 then count("save with no open members"); goto continue end

    -- 1. Same save: every character's own loadout, and a team of everyone, survive an A -> B -> A round trip.
    local st = store.new()
    local own = {}
    for _, m in ipairs(members) do own[m] = model.capture(S0, { m }, names.member(m)) end
    local team = model.capture(S0, members, "Everyone")
    for round = 1, ROUNDS do
        local donor = saves[math.random(#saves)]
        local s = deepcopy(S0)
        -- B: a build from another save, through a share code (kinds), matched to this save's own copies
        local code = share.encode(model.capture(donor.s, open_members(donor.s), "B"), donor.s)
        local B = share.decode(code, data.items)
        if not B then fail(sv.name, "decode own code", "nil") else
            local resolved = model.resolve(s, B, names, { skip_unavailable = true, rearrange = math.random(2) == 1 })
            local p, why = apply(s, resolved, { skip_unavailable = true, rearrange = math.random(2) == 1 }, "B from " .. donor.name, sv.name)
            count(p and "B applied" or "B refused")
            if not p and why and not why:find("isn't available") and not why:find("No one") then count("B refused: " .. why:sub(1, 60)) end
            -- A again: everyone back exactly as saved
            local pa, whya = apply(s, team, { skip_unavailable = true, rearrange = math.random(2) == 1 }, "A after B", sv.name)
            if not pa then fail(sv.name, "A after B refused", whya)
            else
                for _, m in ipairs(members) do
                    if wear(s, m) ~= wear(S0, m) then fail(sv.name, "A after B leftovers", names.member(m) .. " from " .. donor.name .. "\n      was " .. wear(S0, m) .. "\n      now " .. wear(s, m) .. "\n      notes " .. table.concat(pa.notes, " | ")); break end
                end
                count("A->B->A exact")
                -- the overview's name: everyone wears the team loadout again
                assert(store.put(st, "t1", team))
                local n = page.equipped_name(st, s, members[1], "t1")
                if n ~= "Everyone" then fail(sv.name, "equipped name after A", tostring(n)) end
                store.delete(st, "t1")
            end
        end
    end

    -- 1b. Long sequences: random characters' own loadouts and random team subsets, applied in random order, then
    -- the whole team: exact again; and the overview's name is never a loadout that isn't on.
    do
        local s = deepcopy(S0)
        local st2 = store.new()
        for step = 1, 8 do
            local pick = math.random(3)
            local L
            if pick == 1 then
                local donor = saves[math.random(#saves)]
                local B = share.decode(share.encode(model.capture(donor.s, open_members(donor.s), "D"), donor.s), data.items)
                L = B and model.resolve(s, B, names, { skip_unavailable = true, rearrange = math.random(2) == 1 }) or nil
            elseif pick == 2 then
                L = own[members[math.random(#members)]]
            else
                local sub = {}
                for _, m in ipairs(members) do if math.random(2) == 1 then sub[#sub + 1] = m end end
                if #sub > 0 then L = model.capture(S0, sub, "sub") end
            end
            if L then
                local p = apply(s, L, { skip_unavailable = true, rearrange = math.random(2) == 1 }, "sequence step " .. step, sv.name)
                count(p and "sequence step applied" or "sequence step refused")
            end
            -- name check: a loadout reported as on must match what's worn
            assert(store.put(st2, "t2", team))
            for _, m in ipairs(members) do
                local n = page.equipped_name(st2, s, m)
                if n == "Everyone" and wear(s, m) ~= wear(S0, m) then
                    -- on by its own parts? only if every part of the entry matches
                    local e
                    for _, x in ipairs(team.entries) do if x.member == m then e = x end end
                    if not page.matches(s, e, false) then fail(sv.name, "equipped name wrong", names.member(m)) end
                end
            end
            store.delete(st2, "t2")
        end
        local pa = apply(s, team, { skip_unavailable = true, rearrange = math.random(2) == 1 }, "team after sequence", sv.name)
        if pa then
            for _, m in ipairs(members) do
                if wear(s, m) ~= wear(S0, m) then fail(sv.name, "team after sequence leftovers", names.member(m) .. "\n      was " .. wear(S0, m) .. "\n      now " .. wear(s, m)); break end
            end
            count("sequence then team exact")
        else count("team after sequence refused") end
        -- pasting into a filled slot is refused by the store
        assert(store.put(st2, "c0.1", own[members[1]]))
        local okp = store.put(st2, "c0.1", team)
        if okp then fail(sv.name, "put into a filled slot", "accepted") else count("put into filled slot refused") end
    end

    -- 1c. Away characters (P2): mark one or two joined characters away, then apply the team and other saves' codes.
    do
        local s = deepcopy(S0)
        local away = {}
        for _, m in ipairs(members) do if m ~= 0 and math.random(3) == 1 then s.members[m].open = false; away[#away + 1] = m end end
        if #away > 0 then
            local p = apply(s, team, { skip_unavailable = true, rearrange = math.random(2) == 1 }, "team with away members", sv.name)
            count(p and "team with away applied" or "team with away refused")
            local donor = saves[math.random(#saves)]
            local B = share.decode(share.encode(model.capture(donor.s, open_members(donor.s), "B"), donor.s), data.items)
            if B then
                local r = model.resolve(s, B, names, { skip_unavailable = true, rearrange = math.random(2) == 1 })
                local pb = apply(s, r, { skip_unavailable = true, rearrange = math.random(2) == 1 }, "code with away members", sv.name)
                count(pb and "code with away applied" or "code with away refused")
            end
        end
    end

    -- 2. One character's loadout onto another (Apply to another character).
    if #members >= 2 then
        local a, b = members[math.random(#members)], members[math.random(#members)]
        if a ~= b then
            local s = deepcopy(S0)
            local p, why = apply(s, own[a], { targets = { b } }, "apply to another", sv.name)
            count(p and "to-another applied" or "to-another refused")
        end
    end

    -- 3. A loadout saved on another save (copies form) applied here through the page's path (decision 11: matched by
    -- kind and level when its copies aren't here): applied or applied in part, never refused wholesale for that.
    for _ = 1, 3 do
        local donor = saves[math.random(#saves)]
        if donor ~= sv then
            local foreign = model.capture(donor.s, open_members(donor.s), "foreign")
            -- round trip through the store's text, as a saved loadout is
            local st3 = store.new(); assert(store.put(st3, "t3", foreign))
            foreign = store.decode(store.encode(st3)).slots.t3
            local s = deepcopy(S0)
            local opts = { skip_unavailable = true, rearrange = math.random(2) == 1 }
            local L, report = page.prepare(model, s, foreign, names, opts)
            local p, why = apply(s, L, opts, "foreign loadout", sv.name)
            if p then count(model.copies_match(S0, foreign) and "foreign loadout applied as saved" or "foreign loadout applied by kind")
            else
                count("foreign loadout refused")
                if not (why:find("needs more") or why:find("isn't available") or why:find("No one")) then
                    fail(sv.name, "foreign loadout refused", why)
                end
            end
        end
    end

    -- 4. Damaged codes: never an error, never a wrong loadout.
    do
        local code = share.encode(team, S0)
        local okd, res = pcall(share.decode, code, data.items)
        if not okd or not res then fail(sv.name, "decode intact", res) end
        for _ = 1, 5 do
            local i = math.random(6, #code)
            local c = code:sub(i, i)
            local repl = c == "A" and "B" or "A"
            local bad = code:sub(1, i - 1) .. repl .. code:sub(i + 1)
            local okb, r = pcall(share.decode, bad, data.items)
            if not okb then fail(sv.name, "decode damaged raised", r)
            elseif r then count("damaged code accepted (shorter valid prefix?)") else count("damaged code refused") end
        end
        local okt, rt = pcall(share.decode, code:sub(1, math.floor(#code / 2)), data.items)
        if not okt then fail(sv.name, "decode truncated raised", rt)
        elseif rt then count("truncated code accepted") else count("truncated code refused") end
    end
    ::continue::
end

local keys = {}
for k in pairs(tally) do keys[#keys + 1] = k end
table.sort(keys)
for _, k in ipairs(keys) do print(string.format("%5d  %s", tally[k], k)) end
for i = 1, math.min(#failures, 60) do print("  " .. failures[i]) end
FAILURES = #failures
