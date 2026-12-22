-- The mod's settings: End\Mods\MateriaLoadouts\MateriaLoadouts.ini, read once when the mod loads. The file is optional,
-- and any key can be left out. reLink (Options > Mods) shows them from the reFramework.json beside it and writes the file.
local M = {}

M.DEFAULTS = { enabled = true, gear_chain = true, summons = "Automatic" }

local function on_off(value, default)
    value = value:lower()
    if value == "true" or value == "1" or value == "on" or value == "yes" then return true end
    if value == "false" or value == "0" or value == "off" or value == "no" then return false end
    return default
end

local CHOICES = { automatic = "Automatic", always = "Always", never = "Never" }

-- text: the file's contents, or nil. Anything it doesn't say, or says wrongly, keeps its default.
function M.parse(text)
    local out = {}
    for k, v in pairs(M.DEFAULTS) do out[k] = v end
    local section
    for line in ((text or ""):gsub("^\239\187\191", "") .. "\n"):gmatch("(.-)\r?\n") do
        local head = line:match("^%s*%[(.-)%]")
        local key, value = line:match("^%s*([%w_]+)%s*=%s*([^;#]-)%s*$")
        if not key then key, value = line:match("^%s*([%w_]+)%s*=%s*([^;#]-)%s*[;#]") end
        if head then
            section = head:lower()
        elseif key and section == "loadouts" then
            key = key:lower()
            if key == "enabled" then out.enabled = on_off(value, out.enabled)
            elseif key == "showongearlist" then out.gear_chain = on_off(value, out.gear_chain)
            elseif key == "summonsinnormalslots" then out.summons = CHOICES[value:lower()] or out.summons end
        end
    end
    return out
end

-- The End folder's Mods\MateriaLoadouts folder, from where UE4SS loaded the mod (End\Binaries\Win64\...).
function M.path(mod_dir)
    local root = mod_dir:match("^(.*[/\\])[Bb]inaries[/\\]")
    return root and (root .. "Mods\\MateriaLoadouts\\MateriaLoadouts.ini") or nil
end

return M
