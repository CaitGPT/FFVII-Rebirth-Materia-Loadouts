-- The settings file (ml_settings.lua), and that reLink's page offers the same keys, defaults and choices.
local settings = require("ml_settings")
local function same(text, enabled, chain, summons)
    local s = settings.parse(text)
    assert(s.enabled == enabled and s.gear_chain == chain and s.summons == summons,
        string.format("%q -> %s %s %s", tostring(text), tostring(s.enabled), tostring(s.gear_chain), s.summons))
end
same(nil, true, true, "Automatic")
same("", true, true, "Automatic")
same("[Loadouts]\r\nEnabled=false\r\nShowOnGearList=0\r\nSummonsInNormalSlots=Never\r\n", false, false, "Never")
same("\239\187\191[loadouts]\n enabled = True ; a note\n SUMMONSINNORMALSLOTS = always", true, true, "Always")
same("[Other]\nEnabled=false\n[Loadouts]\nShowOnGearList=maybe\nSummonsInNormalSlots=Sometimes", true, true, "Automatic")
same("; Enabled=false\n[Loadouts]\n;Enabled=false\n#Enabled=0", true, true, "Automatic")
assert(settings.path("D:\\Games\\FF7\\End\\Binaries\\Win64\\ue4ss\\Mods\\MateriaLoadouts\\") == "D:\\Games\\FF7\\End\\Mods\\MateriaLoadouts\\MateriaLoadouts.ini")
assert(settings.path("D:/FF7/End/Binaries/Win64/Mods/MateriaLoadouts/") == "D:/FF7/End/Mods\\MateriaLoadouts\\MateriaLoadouts.ini")
assert(settings.path(".\\") == nil)
-- the file we ship: every key, at its default (reLink 2.1.0 closes the game at start-up without it)
local ini = assert(io.open(FIXTURES .. "../../relink/MateriaLoadouts/MateriaLoadouts.ini", "rb"))
local shipped = ini:read("a"); ini:close()
same(shipped, true, true, "Automatic")
for _, key in ipairs({ "Enabled=", "ShowOnGearList=", "SummonsInNormalSlots=" }) do assert(shipped:find("\n" .. key, 1, true), key) end
-- the page
local f = assert(io.open(FIXTURES .. "../../relink/MateriaLoadouts/reFramework.json", "rb"))
local page = f:read("a"); f:close()
for _, want in ipairs({ '"file": "MateriaLoadouts.ini", "section": "Loadouts"', '"key": "Enabled"', '"key": "ShowOnGearList"',
    '"key": "SummonsInNormalSlots"', '"choices": ["Automatic", "Always", "Never"], "default": "Automatic"' }) do
    assert(page:find(want, 1, true), want)
end
for key, most in pairs({ name = 28, author = 24, version = 40, description = 128, label = 32, help = 128 }) do
    for text in page:gmatch('"' .. key .. '"%s*:%s*"([^"]*)"') do
        assert(#text > 0 and #text <= most and not text:find("[<$]"), key .. ": " .. text)
    end
end
