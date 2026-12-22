-- The Loadouts row and page through RebirthUI (ml_ui + the ml_page controller), against a fake native bridge: the
-- framework's callbacks become queued events, the bell runs the Lua hook, and what Lua sends back (rows, icons, texts,
-- answers, the row's text, stats refreshes) is recorded. What the framework then draws is the framework's (its own
-- tests, and the game turn); here: that Lua answers every event as the controller says.
local model = require("ml_model")
local store = require("ml_store")
local share = require("ml_share")
local page = require("ml_page")
local data = require("ml_data")

local US, RS = "\31", "\30"
local BELL = -0x4D4C4B
local HANDLED, CLOSE = 1, 2

local f = assert(io.open(FIXTURES .. "snap-bbbcc974fbab.txt", "rb"))
local text = f:read("a"); f:close()
local live = assert(model.parse(text))
local MEMBER = { [0] = "Cloud", "Barret", "Tifa", "Aerith", "Red XIII", "Yuffie", "Cait Sith" }
local names = { member = function(m) return MEMBER[m] end, item = function(k) return model.item_id(k) or ("item " .. k) end }

local applies = 0
local env = {
    store = store.new(), names = names, model = model, share = share, items = data.items,
    state = function() return live end,
    apply = function(state, plan)
        applies = applies + 1
        model.simulate(live, plan)
        return { hash = "after" .. applies }
    end,
    save_store = function() end,
    copy_text = function() return "copied" end,
    paste_text = function() return "empty", nil end,
}

-- the fake bridge
local queue, seq, answers = {}, 0, {}
local sent = { rows = nil, cursor = nil, info = nil, header = nil, values = {}, chain = {}, chains = 0, stats = {}, overview = 0, swallow = nil }
local hooks, started = {}, false
local function push(kind, a, b)
    seq = seq + 1
    queue[#queue + 1] = table.concat({ tostring(seq), kind, a and tostring(a) or "", b and tostring(b) or "" }, US)
    return seq
end
MateriaLoadoutsNativeUiStatus = function() return started and "ok" or "not started", "1.2.1", 0, 0 end
MateriaLoadoutsNativeUiStart = function()
    assert(hooks["/Script/EndGame.EndEquipWindow:OnMemberListPressedItem"], "the row comes only after the bell's hook")
    started = true
    return "ok", "1.2.1 (from caitgpt.materia-loadouts)", 0, 0
end
MateriaLoadoutsNativeUiEvents = function() local t = table.concat(queue, RS); queue = {}; return t end
MateriaLoadoutsNativeUiAnswer = function(s, r) answers[s] = r end
MateriaLoadoutsNativeUiRows = function(encoded, cursor)
    local rows = {}
    if encoded ~= "" then
        for line in (encoded .. RS):gmatch("(.-)" .. RS) do
            local fields = {}
            for x in (line .. US):gmatch("(.-)" .. US) do fields[#fields + 1] = x end
            assert(#fields == 6, "six fields a row")
            rows[#rows + 1] = { title = fields[1], value = fields[2], kind = tonumber(fields[3]), icon = fields[4],
                                index = tonumber(fields[5]), flags = tonumber(fields[6]) }
        end
    end
    sent.rows, sent.cursor = rows, cursor
    return 0
end
MateriaLoadoutsNativeUiInfo = function(t, x) sent.info = { title = t, text = x }; return 0 end
MateriaLoadoutsNativeUiHeader = function(t) sent.header = t; return 0 end
MateriaLoadoutsNativeUiRowValue = function(m, t) sent.values[m] = t; return 0 end
MateriaLoadoutsNativeUiChain = function(m, t) sent.chain[m] = t; sent.chains = sent.chains + 1; return 0 end
MateriaLoadoutsNativeUiRefreshStats = function(m) sent.stats[#sent.stats + 1] = m; return 0 end
MateriaLoadoutsNativeUiRefreshOverview = function() sent.overview = sent.overview + 1; return 0 end
MateriaLoadoutsNativeUiSwallow = function(k) sent.swallow = k; return true end
MateriaLoadoutsNativeMarkGameThread = function() return true end
RegisterHook = function(path, fn) hooks[path] = fn; return 1, 2 end

local function obj(t) t = t or {}; t.IsValid = function() return true end; return t end
local function p(v) return { get = function() return v end } end
-- The member list in party order, as in the game: the framework's member is a place in it, not a character
-- (game turn 2026-12-05: RT from Cloud showed Yuffie and the page Barret's slots).
local ORDER = { [0] = 0, 5, 3, 1, 2, 4, 6 }     -- Cloud, Yuffie, Aerith, Barret, Tifa, Red XIII, Cait Sith
local function text(s) return { ToString = function() return s end } end
local cells = obj({ GetChildAt = function(_, i)
    local id = ORDER[i]
    if not id then return obj({ IsValid = function() return false end }) end
    return obj({ MemberList_CellContent = obj({ Txt_Title = obj({ GetText = function() return text("$menu_partyname_" .. id .. "_0002") end }) }) })
end })
local window = obj({ MemberList = obj({ SelectList = cells }) })

local logs = {}
local ui = require("ml_ui")
ui.controller = page.controller(env)
ui.start({ log = function(l) logs[#logs + 1] = l end, dev = false, native = { status = "ok" } })
assert(started and sent.swallow == "Gamepad_FaceButton_Left,G", "started: " .. table.concat(logs, "; "))
local bell = hooks["/Script/EndGame.EndEquipWindow:OnMemberListPressedItem"]

local function ring() bell(p(window), p(BELL)) end
local function event(kind, a) local s = push(kind, a); ring(); return answers[s] end

-- A real member-list press (not the bell) is the game's: nothing is drained.
push("refresh", 0)
bell(p(window), p(2))
assert(#queue == 1 and sent.values[0] == nil)
ring()
assert(#queue == 0 and sent.values[0] == "None", "the row names no loadout yet")
assert(sent.chain[0] == "No loadout" and sent.chains == 1, "the chain entry says so too")
push("refresh", 0); ring()
assert(sent.chains == 1, "an unchanged chain entry is not sent again")

-- Opening: the ten slots, each with its place and the empty icon; the answer keeps the page.
assert(event("open", 0) == HANDLED)
assert(#sent.rows == 10 and sent.cursor == 0 and sent.header == "Loadouts")
assert(sent.rows[1].title == "Empty slot" and sent.rows[1].value == "1/4" and sent.rows[5].title == "Empty team slot" and sent.rows[5].value == "1/6")
for _, r in ipairs(sent.rows) do assert(r.kind == 3 and r.icon == "materia.empty_socket", "empty slots borrow the game's socket") end
assert(sent.info and sent.info.title == "Empty slot")

-- A cursor move: the info panel follows (and the equipment is read once, ahead of a press).
event("select", 4)
assert(sent.info.title == "Empty team slot")

-- Into a slot and back up: Back is handled on the actions, and closes the page on the slots; the cursor goes back to
-- the slot it left from.
assert(event("press", 5) == HANDLED and sent.cursor == 0)
assert(event("back") == HANDLED and sent.cursor == 5, "back to the slot pressed: " .. tostring(sent.cursor))
assert(event("press", 0) == HANDLED)
assert(sent.rows[1].title == "Save" and sent.rows[2].title == "Paste" and sent.rows[1].kind == 0, "actions have no icon")
assert(event("back") == HANDLED and #sent.rows == 10)
-- Save Cloud's setup in his first slot: a green Materia on that row.
event("press", 0); event("press", 0)
assert(sent.info.title == "Saved")
event("press", 0)    -- the message's OK
assert(sent.rows[1].title ~= "Empty slot" and sent.rows[1].index == 0 and sent.rows[1].kind == 1, "a character's loadout: green")
-- A team slot: Everyone available; a red Materia.
event("press", 4); event("press", 0); event("press", 0)
assert(sent.info.title == "Saved"); event("press", 0)
assert(sent.cursor == 4, "after the OK, the cursor is on the team slot: " .. tostring(sent.cursor))
assert(sent.rows[5].title ~= "Empty team slot" and sent.rows[5].index == 4, "a team loadout: red")

-- Transfer Cloud's loadout to Tifa: the preview, then the window's stats refresh for the character shown (Cloud).
event("press", 0)
assert(sent.rows[1].title == "Apply" and sent.rows[2].title == "Transfer")
event("press", 1)
local tifa
for i, r in ipairs(sent.rows) do if r.title == "Tifa" then tifa = i end end
assert(tifa and sent.header == "Transfer")
event("press", tifa - 1)
assert(sent.header == "Weapon")
event("press", 0)
assert(sent.header == "Preview")
local confirm
for i, r in ipairs(sent.rows) do if not confirm and r.title:find("^Apply") then confirm = i end end
assert(confirm, "the preview has a confirm row")
assert(event("press", confirm - 1) == HANDLED)
assert(applies == 1 and sent.stats[1] == 0, "applied, stats refreshed for Cloud")
assert(sent.info.title == "Loadouts" and sent.info.text:find("Applied"), "the page says it's done")
event("press", 0)    -- OK

-- After the team save's OK, the cursor is on the team slot.
assert(sent.cursor == 0, "the transfer's OK: back on Cloud's slot")
-- LT/RT: place 1 is Yuffie (not Barret), place 4 Tifa; each her own slots, the team's.
event("member", 1)
assert(sent.info.text:find("Loadout for Yuffie", 1, true), sent.info.text)
event("member", 4)
assert(sent.info.text:find("Loadout for Tifa", 1, true), sent.info.text)
assert(#sent.rows == 10 and sent.rows[1].title == "Empty slot" and sent.rows[5].index == 4, "Tifa: her own slots, the team's")
assert(event("back") == CLOSE, "Back on the slots leaves the page")

-- Closing: no second member select (the Apply's RefreshStats already marked the gear rows for RebirthUI's redraw), and
-- the row names what the shown character has on.
event("close")
assert(sent.overview == 0 and #sent.stats == 1, "one member select per Apply: " .. sent.overview .. " overview, " .. #sent.stats .. " stats")
assert(sent.values[4], "Tifa's row, at her place: " .. tostring(sent.values[4]))
push("refresh", 2); ring()
assert(sent.values[2] == ui.row_label(env.store.slots.t1.name), "Aerith (place 2) wears the team loadout: " .. tostring(sent.values[2]))
assert(sent.chain[2] == sent.values[2], "her chain entry names it: " .. tostring(sent.chain[2]))
assert(sent.chain[4] == (sent.values[4] == "None" and "No loadout" or sent.values[4]), "Tifa's chain entry follows her row: " .. tostring(sent.chain[4]))

-- Events after the page closed are ignored; a page event that fails is logged, and the next still runs.
assert(event("press", 0) == HANDLED and event("back") == CLOSE)
local before = #logs
ui.controller.press = function() error("boom") end
event("open", 0)
assert(event("press", 0) == nil and #logs > before, "the failure is logged, no answer (the framework's default)")

-- Texts with control characters can't break the encoding.
assert(ui.encode_rows({ { title = "a\tb\nc", value = "1/4", filled = true } }, "slots"):find("a b c", 1, true))
-- The info panel's rich text: after an "&", a ";" would swallow the line breaks up to it (game turn rui2), so it becomes ",".
assert(ui.panel_text("Chocobo & Moogle Lv 1\nTaken:\n  Cloud\nTifa can't use Buster Sword; the current weapon stays.") ==
       "Chocobo & Moogle Lv 1\nTaken:\n  Cloud\nTifa can't use Buster Sword, the current weapon stays.")
assert(ui.panel_text("a; b & c") == "a; b & c", "a ';' before the '&' stays")
assert(ui.panel_text("no ampersand; here") == "no ampersand; here")

-- Beside reLink the helper adds the row later: start says it waits, and the first ring says how it went, once.
local relink_logs, relink_status = {}, "not started"
MateriaLoadoutsNativeUiStatus = function() return relink_status, relink_status == "ok" and "1.3.2 (from reframework.ui)" or "", 0, 0 end
MateriaLoadoutsNativeUiStart = function() relink_status = "waiting"; return "waiting", "", 0, 0 end
ui.start({ log = function(l) relink_logs[#relink_logs + 1] = l end, dev = false, native = { status = "ok" } })
assert(#relink_logs == 1 and relink_logs[1]:find("waiting for reLink", 1, true), table.concat(relink_logs, "; "))
relink_status = "ok"
push("refresh", 2); ring(); push("refresh", 2); ring()
local on = 0
for _, l in ipairs(relink_logs) do if l:find("Loadouts row on (RebirthUI 1.3.2", 1, true) then on = on + 1 end end
assert(on == 1, table.concat(relink_logs, "; "))
print("bridge_test: ok")
