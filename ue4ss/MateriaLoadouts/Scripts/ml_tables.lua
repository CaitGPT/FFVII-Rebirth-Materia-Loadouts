-- Materia Loadouts: the game's own tables, as loaded now, over the built-in vanilla copy (ml_data, ml_links).
-- Other mods change socket counts, who can use a piece, and add gear and Materia (FFVII-Modding issue 903: Zack and
-- Sephiroth Combat Fix's 8 Materia version gives nearly every piece 8 sockets). The native helper reads the loaded
-- tables, joins them and returns the rows that differ from vanilla (native/src/tables.hpp); this writes those into
-- ml_data and ml_links in place, so every user sees them. Pure Lua.
--
-- Lines, tab-separated, lists comma-separated:
--   q row single double modify open users     equipment; open "-": no steps, "?": unknown; users "?": unknown
--   i row unique_id name_label                items
--   l row type src dest                       Materia links
local M = {}

-- The one support whose effect changes between weapon and armour: Elemental (tools/gen_data.py DIFFERS_BY_GEAR).
M.DIFFERS_BY_GEAR = { M_SUP_002 = true }

local function int(v) return math.tointeger(tonumber(v)) or 0 end

local function ints(csv)
    local out = {}
    for v in csv:gmatch("[^,]+") do out[#out + 1] = int(v) end
    return out
end

-- Returns how many rows of each kind were taken: { equipment, items, links }.
function M.apply(data, links, text)
    local out = { equipment = 0, items = 0, links = 0 }
    text = "\n" .. (text or "")
    for name, single, double, modify, open, users in
        text:gmatch("\nq\t([^\t\n]+)\t([^\t\n]*)\t([^\t\n]*)\t([^\t\n]*)\t([^\t\n]*)\t([^\t\n]*)") do
        local old = data.equipment[name]
        local row = { single = int(single), double = int(double), modify = ints(modify) }
        if open == "?" then
            -- the upgrade tree couldn't be read: the built-in levels hold when the steps are the same ones, and with
            -- no levels at all the count is unknown (ml_model.layout), never guessed
            if old and old.open and table.concat(old.modify, ",") == modify then row.open = old.open end
        elseif open ~= "-" then
            row.open = {}
            for k, level in ipairs(ints(open)) do row.open[k] = level >= 0 and level or nil end   -- -1: never opens
        end
        if users == "?" then row.users = old and old.users
        elseif users ~= "" then row.users = ints(users) end
        data.equipment[name] = row
        out.equipment = out.equipment + 1
    end
    for name, id, label in text:gmatch("\ni\t([^\t\n]+)\t([^\t\n]*)\t([^\t\n]*)") do
        id = int(id)
        if id ~= 0 then
            data.items[id] = name
            data.labels[id] = (label ~= "" and label ~= "$Item_" .. name) and label or nil
            out.items = out.items + 1
        end
    end
    for name, kind, src, dest in text:gmatch("\nl\t([^\t\n]+)\t([^\t\n]*)\t([^\t\n]*)\t([^\t\n]*)") do
        local support = int(kind) == 1
        src, dest = int(src), int(dest)
        links[name] = (support or dest ~= 0) and
            { support = support, src = src, dest = dest, differs = M.DIFFERS_BY_GEAR[name] == true } or nil
        out.links = out.links + 1
    end
    return out
end

return M
