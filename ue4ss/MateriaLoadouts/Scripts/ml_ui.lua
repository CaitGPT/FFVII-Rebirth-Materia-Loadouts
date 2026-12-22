-- Materia Loadouts: the Loadouts row in Materia & Equipment and its page, drawn by RebirthUI.
--
-- RebirthUI, the shared framework for that screen, is carried by the native helper (native/src/ui_bridge.hpp). It adds
-- the row to the overview list beside any other mod's rows, opens the page in the game's own item list (its
-- transition, scrolling, LT/RT and Back stay the game's) and paints the list's cells, its info panel and its title.
-- This file only says what they show: the rows, texts and answers come from the page controller (ml_page), as before.
--
-- How Lua hears from the framework: native code never calls Lua. Each framework callback queues an event and rings a
-- doorbell: the helper calls the window's own OnMemberListPressedItem with a marker index, and this file's ordinary
-- RegisterHook pre-hook on that function drains the queue (the helper's guard stops the marker call before the game's
-- handler). Everything here therefore runs on the game thread, inside the game's own call, and a callback that needs
-- an answer (Back, a press, the page opening) finds it when the ring returns.
local M = {}
local ml_text = require("ml_text")
local game_lang = require("game_lang")

M.BELL = -0x4D4C4B
M.BELL_HOOK = "/Script/EndGame.EndEquipWindow:OnMemberListPressedItem"
local US, RS = "\31", "\30"
local HANDLED, CLOSE = 1, 2

-- The row names the loadout the character has on, as the other rows name the weapon, armour and accessory (owner,
-- decision 1, 2026-12-03); with none on, a neutral word (decision 10). Long names are cut with "..." at the width the
-- game's own longest item names take in this row: 26 Latin letters, 13 Japanese characters (game_lang.cut, "…").
M.MAX_ROW_CHARS = 26

-- The item list's own key actions that don't belong on the page (turn 13: the game's X toggled its "Deprioritize
-- Equipped Gear" sort there).
M.SWALLOW_KEYS = "Gamepad_FaceButton_Left,G"   -- pad X and its keyboard key (RebirthUI turn 1)

-- Row icons: one image set of the game's item icon. Icon_MateriaIcon's seven images follow EMateriaType (header dump:
-- Magic 0 green, Help 1, Command 2, Independence 3, Summon 4 red, Party 5, None 6). Owner, 2026-12-04: a filled Materia
-- icon on saved slots, green for a character's and red for a team's; a black circle on empty slots. Index 6 is blank
-- (turn 6), so an empty slot borrows the game's own empty socket from RebirthUI (kind 3, its turn 7 socket probe).
M.ICONS = {
    character = { kind = 1, name = "Icon_MateriaIcon", index = 0 },
    team = { kind = 1, name = "Icon_MateriaIcon", index = 4 },
    empty = { kind = 3, name = "materia.empty_socket", index = 0 },
    picked = { kind = 1, name = "Icon_MateriaIcon", index = 0 },
}

local function safe(f, ...)
    local ok, a, b = pcall(f, ...)
    if ok then return a, b end
    return nil
end

local function valid(o) return o ~= nil and safe(function() return o:IsValid() end) == true end

local function param(p)
    if p == nil then return nil end
    return safe(function() return p:get() end)
end

local function log(text) if M.ctx then M.ctx.log(text) end end
local function dev(text) if M.ctx and M.ctx.dev then M.ctx.log(text) end end

-- Game-thread work queued for the next ring (dev probes); a step may return its next part.
M.jobs = {}
function M.on_game_thread(step, delay_s)
    M.jobs[#M.jobs + 1] = { f = step, at = os.clock() + (delay_s or 0) }
end
local function run_step()
    local job = M.jobs[1]
    if not job or os.clock() < job.at then return end
    table.remove(M.jobs, 1)
    local ok, next_part = pcall(job.f)
    if not ok then log("game-thread step failed: " .. tostring(next_part))
    elseif type(next_part) == "function" then table.insert(M.jobs, 1, { f = next_part, at = 0 }) end
end

-- The row ------------------------------------------------------------------------------------------------------------
function M.row_label(name)
    if not name or name == "" then return ml_text.t("row_none") end
    if not name:find("[\128-\255]") then
        if #name > M.MAX_ROW_CHARS then name = name:sub(1, M.MAX_ROW_CHARS - 3):gsub("%s+$", "") .. "..." end
        return name
    end
    -- not plain ASCII: by width, at a whole character
    if game_lang.width(name) <= M.MAX_ROW_CHARS then return name end
    local cut = game_lang.cut(name, M.MAX_ROW_CHARS - 1, "")
    while cut:sub(-1) == " " or cut:sub(-3) == "\227\128\128" do cut = cut:sub(1, cut:sub(-1) == " " and -2 or -4) end
    return cut .. "…"
end

-- What the character wears, as a number (the helper's MateriaLoadoutsNativeMemberPrint: a few dozen reads); nil when
-- the helper isn't there. The row's name is worked out again (a read and parse, 6-9 ms) only when it changed.
M.row_names, M.row_prints = {}, {}
-- RebirthUI's member is the window's place in its member list (UEndEquipWindow +0x7A0), which follows the party order,
-- not the character (game turn 2026-12-05: RT from Cloud showed Yuffie, the page Barret's slots). The character at a
-- place is the one its cell names ("$menu_partyname_<id>_0002"). Places go back to the framework (row texts, stats
-- refresh); characters go to the controller.
function M.character_at(pos)
    local w = M.window
    local list = valid(w) and safe(function() return w.MemberList end)
    local box = valid(list) and safe(function() return list.SelectList end)
    local cell = valid(box) and safe(function() return box:GetChildAt(pos) end)
    local content = valid(cell) and safe(function() return cell.MemberList_CellContent end)
    local title = valid(content) and safe(function() return content.Txt_Title end)
    local key = valid(title) and safe(function() return title:GetText():ToString() end)
    return type(key) == "string" and tonumber(key:match("partyname_(%d+)_")) or nil
end

local function character(pos)
    local id = M.character_at(pos)
    if not id then log("member place " .. tostring(pos) .. ": its character couldn't be read; taken as character " .. tostring(pos)) end
    return id or pos
end

function M.member_print(m)
    if not (MateriaLoadoutsNativeMemberPrint and m) then return nil end
    local ok, v = pcall(MateriaLoadoutsNativeMemberPrint, m)
    return ok and v or nil
end

-- pos: the framework's member (a place in the member list); the row's text is for the character there.
function M.update_row(pos, m)
    if not (M.controller and pos) then return end
    m = m or character(pos)
    local native = M.ctx and M.ctx.native
    local print_now = M.member_print(m)
    local text = M.row_names[m]
    if not (text and print_now and print_now == M.row_prints[m]) then
        local t0 = os.clock()
        local ok, name = pcall(function() return M.controller:equipped(m) end)
        text = M.row_label(ok and name or nil)
        -- a name worked out before the game's tables came in may be wrong: not kept, and drawn again when they're here
        local early = native and native.tables_pending
        M.row_names[m], M.row_prints[m] = text, not early and print_now or nil
        if early then M.row_early = { pos = pos, m = m } end
        M.remember_language()
        local ms = (os.clock() - t0) * 1000
        if ms > 8 or not ok then log(string.format("row: %s for member %d (%.1f ms)%s", text, m, ms, ok and "" or (" failed: " .. tostring(name)))) end
    end
    MateriaLoadoutsNativeUiRowValue(pos, text)
    M.update_chain(pos, text)
end

-- At every ring: the row that was drawn before the game's tables were read, once they are.
function M.redraw_early()
    local early, native = M.row_early, M.ctx and M.ctx.native
    if not (early and native and native.load_tables) then return end
    native.load_tables()
    if native.tables_pending then return end
    M.row_early = nil
    if native.tables_changed > 0 then M.update_row(early.pos, early.m) end
end

-- The loadout's entry on the gear chain, after weapon, armour and accessory (and any outfit another mod adds): the
-- row's name, or "No loadout" (the chain has no title beside it). Sent only when it changes for that place: each send
-- makes the framework repaint the chain.
M.chain_sent = {}
function M.update_chain(pos, text)
    if not (MateriaLoadoutsNativeUiChain and pos) then return end
    if M.ctx and M.ctx.settings and not M.ctx.settings.gear_chain then return end
    local line = (text == ml_text.t("row_none")) and ml_text.t("chain_none") or text
    if M.chain_sent[pos] == line then return end
    local ok, r = pcall(MateriaLoadoutsNativeUiChain, pos, line)
    if ok and r == 0 then
        M.chain_sent[pos] = line
    elseif not M.chain_failed then
        M.chain_failed = true
        log("chain entry not set: " .. tostring(r))
    end
end

-- Who Materia & Equipment lets the player edit now: the characters its member list shows (each cell's title holds
-- "$menu_partyname_<id>_0002"). The mod changes exactly these (owner, 2026-12-03: away and not-yet-joined members are
-- editable in the game's menu; guests aren't). nil when the list can't be read (the story flag decides then).
function M.listed_members()
    local w = M.window
    local list = valid(w) and safe(function() return w.MemberList end)
    local box = valid(list) and safe(function() return list.SelectList end)
    if not valid(box) then return nil end
    local set, n = {}, 0
    for i = 0, 15 do
        local cell = safe(function() return box:GetChildAt(i) end)
        if not valid(cell) then break end
        local content = safe(function() return cell.MemberList_CellContent end)
        local title = valid(content) and safe(function() return content.Txt_Title end)
        local key = valid(title) and safe(function() return title:GetText():ToString() end)
        local id = type(key) == "string" and tonumber(key:match("partyname_(%d+)_"))
        if id then set[id] = true; n = n + 1 end
    end
    return n > 0 and set or nil
end

-- The page -----------------------------------------------------------------------------------------------------------
-- ASCII control characters only: %c follows the C library's locale, which on Windows can take bytes inside Japanese
-- characters (ml_store.clean_name).
local function clean(s) return (tostring(s or ""):gsub("[\0-\31\127]", " ")) end

function M.row_icon(row, level)
    if level == "slots" then
        if not row.filled then return M.ICONS.empty end
        return row.team and M.ICONS.team or M.ICONS.character
    end
    return row.picked and M.ICONS.picked or nil
end

function M.encode_rows(rows, level)
    local out = {}
    for _, row in ipairs(rows) do
        local icon = M.row_icon(row, level) or { kind = 0, name = "", index = 0 }
        out[#out + 1] = table.concat({ clean(row.title), clean(row.value), tostring(icon.kind), icon.name,
                                       tostring(icon.index), "0" }, US)
    end
    return table.concat(out, RS)
end

-- RebirthUI keeps 768 characters of the info text; the controller splits longer texts into rows (ml_page.fits), so
-- this cut, at a whole UTF-8 character, is only a last guard.
M.INFO_MAX_BYTES = 760
function M.cut(s, n)
    if #s <= n then return s end
    -- other languages: characters (RebirthUI keeps 768 of them; a Japanese one is 3 bytes)
    if not ml_text.english() then
        if game_lang.len(s) <= n then return s end
        return game_lang.sub(s, 1, n) .. "…"
    end
    local i = n
    while i > 0 and (s:byte(i + 1) or 0) >= 0x80 and (s:byte(i + 1) or 0) < 0xC0 do i = i - 1 end
    return s:sub(1, i) .. "…"
end

-- The info panel is the game's rich text: an "&" opens an escape that runs to the next ";", and every line break in
-- between is lost (game turn rui2, 2026-12-05: from "Chocobo & Moogle" to "…Buster Sword; the current weapon stays."
-- ran off the panel as one line). After an "&", each ";" becomes ",". An "&" with no ";" after it shows as written.
function M.panel_text(s)
    local at = s:find("&", 1, true)
    if not at then return s end
    local rest = s:sub(at + 1):gsub(";", ",")
    return s:sub(1, at) .. rest
end

-- Texts go to the framework only when they change.
function M.show_info()
    local p = M.page
    if not p then return end
    local t0 = os.clock()
    local info = M.controller:info((p.selected or 0) + 1)
    local title = M.panel_text(info.title or "")
    local text = M.panel_text(M.cut(info.text or "", M.INFO_MAX_BYTES))
    local t1 = os.clock()
    if p.info_title ~= title or p.info_text ~= text then
        p.info_title, p.info_text = title, text
        MateriaLoadoutsNativeUiInfo(title, text)
    end
    -- the info panel's time, ours (the text) and the framework's (the panel), for a slow draw's log line
    p.info_split = string.format("text %.1f, panel %.1f", (t1 - t0) * 1000, (os.clock() - t1) * 1000)
    local header = M.controller:header()
    if p.header ~= header then
        p.header = header
        MateriaLoadoutsNativeUiHeader(header)
    end
end

-- Which list a level shows ("names" serves both Rename and Boss names).
local function list_key(c) return tostring(c.level) .. "\0" .. tostring(c:header()) end

-- The current level's rows into the list. A press that stays on the same level (a toggle) keeps the cursor; Back, and
-- the way back to the slots (after a message's OK), put it on the row the player left from (game turn 2026-12-05:
-- it went to row 1, so a second A picked the wrong row).
function M.render(returning)
    local p = M.page
    if not p then return end
    local c = M.controller
    local t0 = os.clock()
    local rows = c:rows()
    local key = list_key(c)
    local keep = p.key == key and p.count == #rows
    local back_to = (returning or c.level == "slots") and p.left and p.left[key]
    if keep then
        p.selected = p.selected or 0
    else
        p.selected = back_to or 0
    end
    p.selected = math.min(p.selected, math.max(#rows - 1, 0))
    p.level, p.count, p.key = c.level, #rows, key
    local encoded = M.encode_rows(rows, c.level)
    local t1 = os.clock()
    local r = MateriaLoadoutsNativeUiRows(encoded, p.selected)
    if r ~= 0 then log("page rows refused (" .. tostring(r) .. ")") end
    local t2 = os.clock()
    M.show_info()
    -- where a slow draw goes, for the press's log line: our rows, the framework's list, the info panel (ours + its)
    p.draw_split = string.format("rows %.1f, list %.1f, info %.1f (%s)", (t1 - t0) * 1000, (t2 - t1) * 1000,
                                 (os.clock() - t2) * 1000, tostring(p.info_split))
end

-- pos: the framework's member (the place in the member list); the page is for the character there.
function M.open(pos)
    local m = character(pos)
    M.page = { member = m, pos = pos, selected = 0, left = {} }
    M.controller:open(m)
    M.render()
end

-- The row a press or Back leaves from, for the way back.
local function remember(p, index)
    p.left = p.left or {}
    if p.key then p.left[p.key] = index end
end

function M.select(index)
    local p = M.page
    if not p then return end
    p.selected = index
    M.show_info()
    -- the first cursor move on the page reads the equipment, so the action pressed later doesn't have to
    if not M.controller.state then
        local t0 = os.clock()
        local read = M.controller:warm()
        local ms = (os.clock() - t0) * 1000
        if ms > 8 then log(string.format("page: read the equipment (%.1f ms)", ms)) end
        if read then log("sockets: " .. require("ml_page").socket_report(M.controller.state)) end
    end
end

function M.press(index)
    local p = M.page
    if not p then return false end
    p.selected = index
    remember(p, index)
    local t0 = os.clock()
    local what = M.controller:press(index + 1)
    local t1 = os.clock()
    M.render()
    local t2 = os.clock()
    local stats = ""
    if what == "applied" then
        p.applied = true
        -- the Attributes panel and the overview's gear rows show what was worn before: the window's own member select
        -- for the character shown redraws them (the game's own work, as for LT/RT; ~21 ms)
        local r = MateriaLoadoutsNativeUiRefreshStats(p.pos or p.member)
        stats = string.format(", stats %s %.1f ms", r == 0 and "refreshed" or ("refused " .. tostring(r)), (os.clock() - t2) * 1000)
    end
    if (t2 - t0) > 0.008 or (M.ctx and M.ctx.dev) then
        log(string.format("page: %s (press %.1f ms, draw %.1f ms [%s]%s)", tostring(what), (t1 - t0) * 1000,
                          (t2 - t1) * 1000, tostring(p.draw_split), stats))
    end
    return false
end

-- Back: up a level (true), or leave the page from the slots (false: the game's Back closes its list).
function M.back()
    local p = M.page
    if not p then return false end
    remember(p, p.selected or 0)
    if M.controller:back() then M.render(true); return true end
    return false
end

-- LT/RT: the page stays, for the character at the new place.
function M.member(pos)
    local p = M.page
    if not p then return end
    p.pos, p.member = pos, character(pos)
    p.level, p.key, p.left = nil, nil, {}
    M.controller:open(p.member)
    M.render()
end

function M.closed()
    local p = M.page
    M.page = nil
    if not p then return end
    -- an Apply changes what characters wear and a Rename or Delete what their loadouts are called: every row's name
    -- is worked out again, the shown character's now
    M.row_prints = {}
    -- No refresh here: the RefreshStats after each Apply already ran the member select and marked the overview's gear
    -- rows due, and RebirthUI (1.2.5+) redraws them at the first tick back on the overview (RefreshItems, ~4 ms).
    -- A second member select here cost 19-27 ms for nothing (RebirthUI turn 8).
    M.update_row(p.pos or p.member, p.member)
end

-- The row's header goes to RebirthUI once, at start (M.start), before the game can say which language its text is in
-- (UE4SS starts Lua mods off the game thread, early). So it follows the game's option save (the setting the game
-- started with, ml_text.start_language), else the language the game answered last time, kept here in the mod's
-- folder in %LOCALAPPDATA%. The file is written only when the language differs from it (never for an English game
-- without one).
function M.remember_language()
    if M.language_checked or not M.ctx then return end
    local lang = ml_text.known_language()
    if not lang then return end
    M.language_checked = true
    if ml_text.header_for(lang) ~= ml_text.header_for(M.ctx.start_language) then
        log("text language " .. lang .. ", row header in " .. tostring(M.ctx.start_language or "en") ..
            ": the header follows from the next start")
    end
    if lang == (M.ctx.remembered_language or "en") then return end
    if M.ctx.save_language then M.ctx.save_language(lang) end
    log("text language " .. lang .. " remembered (was " .. tostring(M.ctx.remembered_language or "en") .. ")")
end

-- The events since the last ring, oldest first ("seq\31kind\31a\31b", split by \30). Events that come while these
-- are handled (the page's on_close after a close) are taken in the next round.
function M.handle(seq, kind, a)
    if kind == "open" then
        M.open(tonumber(a) or 0)
        MateriaLoadoutsNativeUiAnswer(seq, HANDLED)
    elseif kind == "refresh" then
        M.update_row(tonumber(a))
    elseif kind == "select" then
        M.select(tonumber(a) or 0)
    elseif kind == "press" then
        MateriaLoadoutsNativeUiAnswer(seq, M.press(tonumber(a) or 0) and CLOSE or HANDLED)
    elseif kind == "back" then
        MateriaLoadoutsNativeUiAnswer(seq, M.back() and HANDLED or CLOSE)
    elseif kind == "member" then
        M.member(tonumber(a) or 0)
    elseif kind == "close" then
        M.closed()
    elseif kind == "key" then
        dev("page: key " .. tostring(a))
    elseif kind == "log" then
        log("RebirthUI bridge: " .. tostring(a))
    end
end

function M.drain()
    for _ = 1, 8 do
        local text = MateriaLoadoutsNativeUiEvents()
        if type(text) ~= "string" or text == "" then return end
        for e in (text .. RS):gmatch("(.-)" .. RS) do
            local seq, kind, a, b = e:match("^(%d+)" .. US .. "([^" .. US .. "]*)" .. US .. "([^" .. US .. "]*)" .. US .. "(.*)$")
            if seq then
                local ok, err = pcall(M.handle, tonumber(seq), kind, a, b)
                if not ok then log("event " .. tostring(kind) .. " failed: " .. tostring(err)) end
            end
        end
    end
end

-- Beside reLink the row is added later, at the title menu (native/src/ui_bridge.hpp, JoinRelink): say how once.
function M.joined()
    if not M.joining then return end
    M.joining = nil
    local status, version = MateriaLoadoutsNativeUiStatus()
    log("Loadouts row " .. (status == "ok" and "on" or tostring(status)) .. " (RebirthUI " .. tostring(version) .. ")")
end

function M.start(ctx)
    M.ctx = ctx
    if type(MateriaLoadoutsNativeUiStatus) ~= "function" then
        log("Loadouts row off: the native helper isn't installed")
        return
    end
    if ctx.settings and not ctx.settings.enabled then
        log("Loadouts row off: switched off in the settings")
        return
    end
    local status = MateriaLoadoutsNativeUiStatus()
    if status ~= "not started" then
        log("Loadouts row off: " .. tostring(status))
        return
    end
    if not M.controller then
        log("Loadouts row off: the page can't read the game (" .. tostring(ctx.native and ctx.native.status) .. ")")
        return
    end
    MateriaLoadoutsNativeUiSwallow(M.SWALLOW_KEYS)
    local ok, err = pcall(RegisterHook, M.BELL_HOOK, function(self, a)
        if param(a) ~= M.BELL then return end
        M.joined()
        local window = param(self)
        if valid(window) then M.window = window end
        -- the game calls this on its game thread; the helper checks (the loader's thread state) and records it
        if not M.thread_marked and MateriaLoadoutsNativeMarkGameThread then
            M.thread_marked = MateriaLoadoutsNativeMarkGameThread() == true
            if not M.thread_marked then log("the bell rang off the game thread") end
        end
        M.drain()
        M.redraw_early()
        if ctx.dev_poll then ctx.dev_poll() end
        if M.thread_marked and M.jobs[1] then run_step() end
    end)
    if not ok then
        log("Loadouts row off: hook failed: " .. tostring(err))
        return
    end
    -- the row exists only now that something answers it
    local version
    status, version = MateriaLoadoutsNativeUiStart(ml_text.header_for(ctx.start_language))
    if status == "waiting" then
        M.joining = true       -- logged at the first ring (M.joined)
        log("Loadouts row: waiting for reLink's menu, which runs the screen")
        return
    end
    if status ~= "ok" then log("Loadouts row off: " .. tostring(status)); return end
    log("Loadouts row on (RebirthUI " .. tostring(version) .. ")")
end

return M
