-- Materia Loadouts: save and switch each character's Materia from the Materia & Equipment screen.
--
-- Performance rules this mod is built to (perf-standards, 2026-12-01):
--   * nothing runs while the Materia & Equipment screen is closed: no loop, no polling, no game-thread call;
--   * RebirthUI (the shared framework the native helper carries) draws the row and page and wakes the Lua side through
--     one hooked UFunction only when the player uses them (ml_ui.lua);
--   * no FindAllOf/FindFirstOf and no repeated StaticFindObject: objects come from the hook's context;
--   * file I/O only on a player's action, on the native helper's own thread.
local MOD_NAME = "MateriaLoadouts"

local function script_dir()
    local source = debug.getinfo(1, "S").source:gsub("^@", "")
    return (source:match("^(.*[/\\])") or "./")
end
-- UE4SS puts the mod's Scripts folder on package.path (its case varies); the source path is the fallback.
local MOD_DIR = package.path:match("([^;]*[\\/]MateriaLoadouts[\\/])[Ss]cripts[\\/]%?%.lua")
local SCRIPTS = MOD_DIR and (MOD_DIR .. "Scripts\\") or script_dir()
MOD_DIR = MOD_DIR or SCRIPTS:match("^(.*[\\/])[Ss]cripts[\\/]$") or SCRIPTS
package.path = SCRIPTS .. "?.lua;" .. package.path

local function exists(path)
    local f = io.open(path, "rb")
    if f then f:close(); return true end
    return false
end

local DEV = exists(MOD_DIR .. "dev.txt")

local function log(line) print("[" .. MOD_NAME .. "] " .. tostring(line) .. "\n") end

-- The mod's words in the game's text language (ml_text, game_lang); the log line says which language the game answered.
local ml_text = require("ml_text")
ml_text.setup({ log = function(line) log("text " .. line) end })

local model = require("ml_model")
local store_lib = require("ml_store")
local data = require("ml_data")
local share = require("ml_share")
local tables_lib = require("ml_tables")
local links = require("ml_links")

local settings_lib = require("ml_settings")
local settings = (function()
    local path = settings_lib.path(MOD_DIR)
    local f = path and io.open(path, "rb")
    local text = f and f:read(65536)
    if f then f:close() end
    local s = settings_lib.parse(text)
    log(string.format("settings (%s): Loadouts %s, on the gear list %s, summons in normal slots %s", text and "file" or "defaults",
        s.enabled and "on" or "off", s.gear_chain and "yes" or "no", s.summons))
    return s
end)()

-- The native helper -------------------------------------------------------------------------------------------------
local native = {
    present = type(MateriaLoadoutsNativeStatus) == "function",
}
if native.present then
    local status, build = MateriaLoadoutsNativeStatus()
    native.status, native.build = status, build
    log("native helper: " .. tostring(status) .. " (" .. tostring(build) .. ")")
else
    native.status = "MateriaLoadoutsNative isn't installed"
    log(native.status)
end

local FLAGS = (function()
    local out = {}
    for m = 0, 6 do out[#out + 1] = tostring(data.members[m] and data.members[m].materia_flag or "") end
    return table.concat(out, ",")
end)()

-- Socket counts, who can use what, and the items and Materia there are come from the tables the game has loaded, so
-- other mods' changes count (issue 903). Read once, at the first look at the party (a hook in Materia & Equipment); the
-- built-in vanilla copy stays for whatever can't be read.
-- They're read on the helper's own thread (tens of ms the first time); until they are, native.tables_pending is true and
-- the built-in data answers. native.tables_changed counts the reads that changed anything, so a row can be drawn again.
local table_tries = 0
native.tables_pending, native.tables_changed = false, 0
local function load_tables()
    if table_tries >= 3 or type(MateriaLoadoutsNativeTables) ~= "function" then return end
    local ok, status, text, notes, complete = pcall(MateriaLoadoutsNativeTables)
    native.tables_pending = ok and status == "pending"
    if native.tables_pending then return end
    table_tries = table_tries + 1
    if not ok or status ~= "read" then
        log("tables: not read, using the built-in vanilla data: " .. tostring(ok and notes or status))
        return
    end
    local start = os.clock()
    local applied, taken = pcall(tables_lib.apply, data, links, text)
    if complete then table_tries = 3 end      -- done; otherwise the next look tries again
    if text ~= "" then native.tables_changed = native.tables_changed + 1 end
    log(string.format("tables: %s; %s; Lua %.1f ms", tostring(notes),
        applied and string.format("took %d equipment, %d item, %d Materia rows", taken.equipment, taken.items, taken.links)
        or ("not used: " .. tostring(taken)), (os.clock() - start) * 1000))
end
native.load_tables = load_tables

local function parse(text)
    local state, problem = model.parse(text)
    if state and settings.summons ~= "Automatic" then
        state.summons_anywhere, state.summons_never = settings.summons == "Always", settings.summons == "Never"
    elseif state and type(MateriaLoadoutsNativeSummonsAnywhere) == "function" then
        state.summons_anywhere = MateriaLoadoutsNativeSummonsAnywhere() == true
    end
    return state, problem
end

function native.read()
    if native.status ~= "ok" then return nil, native.status end
    load_tables()
    local text, why = MateriaLoadoutsNativeRead(FLAGS)
    if not text then return nil, why end
    return parse(text)
end

function native.raw()
    if native.status ~= "ok" then return nil, native.status end
    return MateriaLoadoutsNativeRead(FLAGS)
end

-- Only from a game-thread step (ui.on_game_thread). whole: also return the new state, parsed (a few ms more); otherwise
-- the answer is { hash = the new state's hash } and the caller reads the state again at a later step when it needs it.
function native.apply(state, plan, whole)
    if native.status ~= "ok" then return false, native.status end
    local result, detail = MateriaLoadoutsNativeApply(FLAGS, model.encode(state, plan), whole == true)
    -- "partly": the game took the change but the read-back differs from the plan; the new state comes back to show it.
    if result == "partly" then return false, "the game changed something other than planned", parse(detail) end
    if result ~= "ok" then return false, detail end
    if whole then return true, parse(detail) end
    return true, { hash = detail:match("^ml2\t(%x+)") }
end

-- Share codes through the clipboard: the helper copies or pastes on its own thread; the result is picked up at a
-- later hook call with native.clipboard_result() -> status, text ("pending" until it's done).
function native.copy_text(text)
    if not native.present then return false end
    return MateriaLoadoutsNativeClipboardCopy(text) == true
end
function native.request_paste()
    if not native.present then return false end
    return MateriaLoadoutsNativeClipboardPaste() == true
end
function native.clipboard_result()
    if not native.present then return "failed", nil end
    return MateriaLoadoutsNativeClipboardResult()
end

-- The loadouts file -------------------------------------------------------------------------------------------------
local LOCAL = os.getenv("LOCALAPPDATA") or "."
local STORE_PATH = LOCAL .. "\\MateriaLoadouts\\loadouts.txt"
local store = (function()
    local f = io.open(STORE_PATH, "rb")          -- once, while the mod loads (not the game thread)
    local text = f and f:read("a") or ""
    if f then f:close() end
    local s, skipped = store_lib.decode(text)
    if #skipped > 0 then log("loadouts file: skipped " .. table.concat(skipped, ", ")) end
    return s
end)()

local function save_store()
    if not native.present then return false end
    return MateriaLoadoutsNativeSaveFile(STORE_PATH, store_lib.encode(store)) == true
end

-- The text language the game answered last time (ml_ui.remember_language): the Loadouts row's header is given to
-- RebirthUI at start, before the game can answer, in the language of the game's option save (read by the native
-- helper), else this one (ml_text.start_language).
local LANGUAGE_PATH = LOCAL .. "\\MateriaLoadouts\\language.txt"
local remembered_language = (function()
    local f = io.open(LANGUAGE_PATH, "rb")
    local text = f and f:read("a") or ""
    if f then f:close() end
    return text:match("^%s*(%l%l)%s*$")
end)()
local function save_language(lang)
    if not native.present then return false end
    return MateriaLoadoutsNativeSaveFile(LANGUAGE_PATH, lang .. "\n") == true
end

local start_language, start_from
do
    local saved, why = nil, "no native helper"
    if native.present and type(MateriaLoadoutsNativeGameLanguage) == "function" then
        local ok, a, b = pcall(MateriaLoadoutsNativeGameLanguage)
        if ok then saved, why = a, b else why = tostring(a) end
    end
    start_language, start_from = ml_text.start_language(saved, why, remembered_language)
    log("row header language " .. tostring(start_language or "en") .. " from " .. tostring(start_from))
end

-- Shared with the UI and the dev probe.
local ctx = { log = log, settings = settings, dev = DEV, native = native, model = model, store = store, store_lib = store_lib,
              share = share, data = data,
              save_store = save_store, mod_dir = MOD_DIR, start_language = start_language,
              remembered_language = remembered_language, save_language = save_language }

-- Names as the game shows them, in the player's language: the game's own text lookup (EndMenuAPI.GetString) on the
-- Item table's name labels (ItemNameLabel, usually "$Item_<row ID>") and the party names; found once, at the first use (a button press in
-- the page), and cached. English fallbacks if the lookup isn't there.
local text_api
local function game_text(key)
    if text_api == nil then
        text_api = StaticFindObject("/Script/EndGame.Default__EndMenuAPI") or false
    end
    if not text_api then return nil end
    local ok, v = pcall(function() return text_api:GetString(key) end)
    if not ok then return nil end
    if type(v) == "userdata" then
        local ok2, s = pcall(function() return v:ToString() end)
        v = ok2 and s or nil
    end
    if type(v) ~= "string" or v == "" or v == key then return nil end
    return v
end
local MEMBER_EN = { [0] = "Cloud", "Barret", "Tifa", "Aerith", "Red XIII", "Yuffie", "Cait Sith", "Zack", "Sephiroth" }
local name_cache = {}
local names = {
    member = function(m)
        local k = "m" .. tostring(m)
        if name_cache[k] == nil then
            name_cache[k] = game_text(string.format("$menu_partyname_%04d_0000", m)) or MEMBER_EN[m] or ("character " .. tostring(m))
        end
        return name_cache[k]
    end,
    item = function(key)
        if name_cache[key] == nil then
            local id = data.items[key]
            -- the game's own name label: for 63 rows (mostly armour) it is another row's text, not "$Item_<row>"
            local label = data.labels and data.labels[key] or (id and ("$Item_" .. id))
            -- another mod may put the words themselves there instead of a "$" key (Zack and Sephiroth Combat Fix)
            local words = label and label:sub(1, 1) ~= "$" and label or nil
            name_cache[key] = (label and game_text(label)) or words or id or ("item " .. tostring(key))
        end
        return name_cache[key]
    end,
}
ctx.names = names

local page_lib = require("ml_page")
local page_env = {
    store = store, names = names, model = model, share = share, items = data.items,
    -- The game state, with "available" set to exactly the characters Materia & Equipment's member list lets the player
    -- edit now (owner, 2026-12-03: the game lets you edit members who are away or haven't joined yet, never guests).
    -- The story flag is the fallback only when the list can't be read.
    state = function()
        local s, why = native.read()
        local ui = ctx.ui      -- set below once ml_ui loads (a bare `ui` here would be an undefined global)
        local listed = s and ui and ui.listed_members and ui.listed_members()
        if listed then
            for m = 0, model.MEMBERS - 1 do
                if s.members[m] then s.members[m].open = listed[m] == true end
            end
        end
        return s, why
    end,
    -- true answer: { hash = the new state's hash } (the page keeps its planned state under that hash)
    apply = function(state, plan)
        local ok, result = native.apply(state, plan)
        if ok then return result or true end
        return false, result
    end,
    save_store = save_store,
    -- the copy goes on the helper's thread (a copy takes ~8 ms: over a hook call's budget); the page says it's done
    copy_text = function(text) return native.copy_text(text) and "queued" or "failed" end,
    -- a paste is one try at once (0.04 ms), because the page has no later call to pick a result up from
    paste_text = function()
        if not (native.present and MateriaLoadoutsNativeClipboardPasteNow) then return "failed", nil end
        return MateriaLoadoutsNativeClipboardPasteNow()
    end,
}

local ok_ui, ui = pcall(require, "ml_ui")
if ok_ui then
    ctx.ui = ui
    if native.status == "ok" then
        ui.controller = page_lib.controller(page_env)
        ui.member_names = names.member
    end
    ui.start(ctx)
else
    log("UI not loaded: " .. tostring(ui))
end

-- Dev only (dev.txt beside Scripts, never in a release): run dev-eval.lua when a file dev-run.txt appears. The check
-- and the run happen at the Loadouts row's events (ui.on_game_thread), so a probe runs on the game thread when the
-- row is drawn or its page is used. A probe may return a function: its next part, run at a later hook
-- call. Results go to dev-out.txt. Without dev.txt none of this exists.
if DEV then
    ctx.dev_out = function(text)
        local f = io.open(MOD_DIR .. "dev-out.txt", "ab")
        if f then f:write(text .. "\n"); f:close() end
    end
    local function finish(why, started, ok, out)
        local line = "dev-eval (" .. why .. "): " .. tostring(ok) .. " " .. tostring(out) ..
                     string.format(" [%.1f ms cpu]", (os.clock() - started) * 1000)
        log(line)
        ctx.dev_out(os.date("!%H:%M:%S ") .. line)
    end
    local function part(why, f)
        return function()
            local started = os.clock()
            local ok, out = pcall(f)
            if ok and type(out) == "function" then
                ctx.dev_out(os.date("!%H:%M:%S ") .. string.format("dev-eval (%s): part done [%.1f ms cpu]", why,
                    (os.clock() - started) * 1000))
                return part(why, out)
            end
            finish(why, started, ok, out)
        end
    end
    ctx.dev_poll = function()
        if not exists(MOD_DIR .. "dev-run.txt") then return end
        os.remove(MOD_DIR .. "dev-run.txt")
        local chunk, err = loadfile(MOD_DIR .. "dev-eval.lua")
        if not chunk then log("dev-eval: " .. tostring(err)); return end
        if ctx.ui then ctx.ui.on_game_thread(part("file", function() return chunk(ctx) end)) end
    end
    log("dev mode: dev-run.txt runs dev-eval.lua at the next Materia & Equipment hook")
end

log("loaded" .. (DEV and (" (dev) from " .. MOD_DIR) or ""))
