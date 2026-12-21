-- Materia Loadouts: the game's own tables, as loaded now, over the built-in vanilla copy (ml_data, ml_links).
-- Other mods change socket counts, who can use a weapon, and add gear and Materia (FFVII-Modding issue 903: Zack and
-- Sephiroth Combat Fix gives every piece up to 8 sockets). The native helper reads the loaded tables
-- (native/src/tables.hpp) as text lines; this turns them into the shapes ml_data and ml_links have, following
-- tools/gen_data.py, and writes them into those same tables, so every user sees them. Pure Lua.
--
-- Lines, tab-separated, arrays comma-separated:
--   q row single double modify can_equip    (Equipment)       u row weapon tree_level types values  (WeaponUpgrade)
--   i row unique_id name_label              (Item)            l row type src dest                   (Materia)
--   p row player_type                       (PlayerTable)
local M = {}

M.SLOT_SKILL = 115            -- SkillEffectType "Materia slot" on an upgrade-tree node
-- The one support whose effect changes between weapon and armour: Elemental (tools/gen_data.py DIFFERS_BY_GEAR).
M.DIFFERS_BY_GEAR = { M_SUP_002 = true }

local function fields(line)
    local out, n = {}, 0
    for v in (line .. "\t"):gmatch("([^\t]*)\t") do n = n + 1; out[n] = v end
    return out
end

local function list(csv)
    local out = {}
    if csv == nil or csv == "" then return out end
    for v in (csv .. ","):gmatch("([^,]*),") do out[#out + 1] = v end
    return out
end

local function int(v) return math.tointeger(math.floor(tonumber(v) or 0)) or 0 end

local function parse(text)
    local t = { q = {}, u = {}, i = {}, l = {}, p = {} }
    for line in (text or ""):gmatch("[^\n]+") do
        local f = fields(line)
        local into = t[f[1]]
        if into then into[#into + 1] = f end
    end
    return t
end

-- Per weapon, the level each MateriaSlotModify step opens at: the upgrade tree's "Materia slot" nodes in tree order
-- (row <weapon>_<core>_<node>), each at its core's level (the core's node 0 holds OpenTreeLevel).
local function socket_steps(rows)
    table.sort(rows, function(a, b) return a[2] < b[2] end)
    local core_level, steps = {}, {}
    for _, f in ipairs(rows) do
        local row, weapon = f[2], f[3]
        local core, node = row:match("_(%d+)_(%d+)$")
        if core then
            local key = weapon .. "/" .. tonumber(core)
            if tonumber(node) == 0 then core_level[key] = int(f[4]) end
            local types, values = list(f[5]), list(f[6])
            for k, kind in ipairs(types) do
                if int(kind) == M.SLOT_SKILL then
                    steps[weapon] = steps[weapon] or {}
                    for _ = 1, int(values[k]) do
                        steps[weapon][#steps[weapon] + 1] = core_level[key] or 0
                    end
                end
            end
        end
    end
    return steps
end

local function same_list(a, b)
    a, b = a or {}, b or {}
    if #a ~= #b then return false end
    for i = 1, #a do if a[i] ~= b[i] then return false end end
    return true
end

local function same_gear(a, b)
    return a ~= nil and a.single == b.single and a.double == b.double and same_list(a.modify, b.modify) and
           same_list(a.open, b.open) and same_list(a.users, b.users) and (a.users == nil) == (b.users == nil)
end

-- Writes the loaded tables into data (ml_data) and links (ml_links). A part whose tables didn't come through keeps the
-- built-in copy. Returns a summary: { equipment, items, links = rows read (0: built-in kept), changed = equipment
-- rows that differ from the built-in ones, added = items the built-in copy didn't have }.
function M.apply(data, links, text)
    local t = parse(text)
    local out = { equipment = 0, items = 0, links = 0, changed = 0, added = 0 }

    local kinds = {}
    for _, f in ipairs(t.p) do kinds[f[2]] = int(f[3]) end
    -- Sockets need both tables: a modify list without its opening levels would count wrong.
    if #t.q > 0 and #t.u > 0 and next(kinds) then
        local steps = socket_steps(t.u)
        for _, f in ipairs(t.q) do
            local name = f[2]
            local row = { single = int(f[3]), double = int(f[4]), modify = {} }
            for _, v in ipairs(list(f[5])) do row.modify[#row.modify + 1] = int(v) end
            if name:sub(1, 2) == "W_" and #row.modify > 0 then
                -- a step with no node in the tree never opens (open[step] = nil)
                row.open = {}
                for k = 1, #row.modify do row.open[k] = steps[name] and steps[name][k] or nil end
            end
            local seen, users = {}, {}
            for _, p in ipairs(list(f[6])) do
                local kind = kinds[p]
                if kind and not seen[kind] then seen[kind] = true; users[#users + 1] = kind end
            end
            table.sort(users)
            if #users > 0 then row.users = users end
            if not same_gear(data.equipment[name], row) then out.changed = out.changed + 1 end
            data.equipment[name] = row
            out.equipment = out.equipment + 1
        end
    end

    for _, f in ipairs(t.i) do
        local name, id, label = f[2], int(f[3]), f[4] or ""
        if id ~= 0 then
            if data.items[id] ~= name then out.added = out.added + 1 end
            data.items[id] = name
            data.labels[id] = (label ~= "" and label ~= "$Item_" .. name) and label or nil
            out.items = out.items + 1
        end
    end

    for _, f in ipairs(t.l) do
        local name = f[2]
        local support, src, dest = int(f[3]) == 1, int(f[4]), int(f[5])
        if support or dest ~= 0 then
            links[name] = { support = support, src = src, dest = dest, differs = M.DIFFERS_BY_GEAR[name] == true }
        else
            links[name] = nil
        end
        out.links = out.links + 1
    end
    return out
end

return M
