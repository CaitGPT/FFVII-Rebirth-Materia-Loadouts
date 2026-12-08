-- The mod's words in the game's text language (ml_text, game_lang): English exactly as before when the game answers
-- in English or not at all, Japanese when it answers in Japanese (a fake GetString), and the Japanese-safe cuts,
-- widths and wraps.
local game_lang = require("game_lang")
local ml_text = require("ml_text")
local model = require("ml_model")
local store = require("ml_store")
local share = require("ml_share")
local page = require("ml_page")
local data = require("ml_data")
local ui = require("ml_ui")

local f = assert(io.open(FIXTURES .. "snap-bbbcc974fbab.txt", "rb"))
local text = f:read("a"); f:close()
local function fresh() return assert(model.parse(text)) end

local function valid_utf8(s) return utf8.len(s) ~= nil end

-- English ------------------------------------------------------------------------------------------------------------
-- No game (offline) answers nothing: English, as written.
assert(ml_text.language() == "en" and ml_text.known_language() == nil)
assert(ml_text.t("row_none") == "None" and ml_text.t("loadouts") == "Loadouts")
assert(ml_text.t("weapon_sockets", { weapon = "Guard Stick", n = 1 }) == "Guard Stick (1 socket)")
assert(ml_text.t("weapon_sockets", { weapon = "Guard Stick", n = 4 }) == "Guard Stick (4 sockets)")
assert(ml_text.job("Black Mage") == "Black Mage" and ml_text.boss("Rude and Elena") == "Rude and Elena")
assert(ml_text.reason("too long") == "too long" and ml_text.header_for(nil) == "Loadouts" and ml_text.header_for("en") == "Loadouts")

-- The overview row: as 1.0.2 for every plain-ASCII name (a byte cut at 23, spaces trimmed, "...").
local function old_label(name)
    if not name or name == "" then return "None" end
    if #name > 26 then name = name:sub(1, 23):gsub("%s+$", "") .. "..." end
    return name
end
for _, n in ipairs({ "", "Cloud", "Cait Sith: Mystic Knight", "Cait Sith: Crimson Mare Mk. II", "Aerith: Jenova Lifeclinger 2",
                     "12345678901234567890123 5678" }) do
    assert(ui.row_label(n) == old_label(n), n)
end
assert(ui.row_label(nil) == "None")

-- An English game answers "Yes": still never fetched, the same words.
ml_text.setup({ lookup = function(key) if key == game_lang.PROBE then return "Yes" end return "FETCHED" end })
assert(ml_text.known_language() == "en" and ml_text.t("cancel") == "Cancel" and ml_text.t("ok") == "OK")
assert(ml_text.boss("Roche") == "Roche" and ml_text.job("Brutal") == "Brutal")

-- Names: plain names are cut as before (32 characters, which for ASCII were the 32 bytes).
assert(store.clean_name(string.rep("a", 40)) == string.rep("a", 32))
assert(store.clean_name("  Cloud\tTifa \n") == "Cloud Tifa")

-- Japanese -----------------------------------------------------------------------------------------------------------
local JA = {
    [game_lang.PROBE] = "はい",
    ["$menu_partyname_0000_0000"] = "クラウド", ["$menu_partyname_0001_0000"] = "バレット",
    ["$menu_partyname_0002_0000"] = "ティファ", ["$menu_partyname_0003_0000"] = "エアリス",
    ["$menu_partyname_0004_0000"] = "レッドXIII", ["$menu_partyname_0005_0000"] = "ユフィ",
    ["$menu_partyname_0006_0000"] = "ケット・シー",
    ["$chocobo_customize_empty"] = "なし", ["$menu_mainmenu_0003_0002"] = "武器", ["$menu_mainmenu_0003_0003"] = "防具",
    ["$menu_mainmenu_0003_0004"] = "アクセサリ", ["$menu_DlcMenu_Category_SummonMateria"] = "召喚マテリア",
    ["$minigame_cardgame_deckedit_delete"] = "削除", ["$sys_confirm_window_cancel_button"] = "キャンセル",
    ["$minigame_cardgame_cardbout_cannot_start_yes"] = "ＯＫ", ["$GC_PC_FriendAll"] = "全員",
    ["$menu_Colosseum_group_vr_05"] = "チャレンジ", ["$menu_Colosseum_group_vr_06"] = "レジェンド",
    ["$menu_map_journal_0001_0014"] = "バトルシミュレーター",
    ["$en_Rude_Standard"] = "ルード", ["$en_Elena_Standard"] = "イリーナ", ["$en_Soldier3rd_Locche"] = "ローチェ",
    ["$en_BizarroSephiroth_Standard"] = "リバース＝セフィロス",
    ["$Item_M_MAG_004"] = "ほのお", ["$Item_M_SUP_001"] = "はんいか",
}
local asked = {}
ml_text.setup({ lookup = function(key) asked[key] = true; return JA[key] end })
assert(ml_text.known_language() == "ja" and ml_text.language() == "ja")
local MEMBER = {}
for m = 0, 6 do MEMBER[m] = JA[string.format("$menu_partyname_%04d_0000", m)] end
local names = { member = function(m) return MEMBER[m] end,
                item = function(k)
                    local id = model.item_id(k)
                    return (id and JA["$Item_" .. id]) or ("アイテム" .. (id or k))
                end }

-- Game words by key, our own otherwise; a key the game doesn't answer falls back to our Japanese.
assert(ml_text.t("cancel") == "キャンセル" and ml_text.t("ok") == "ＯＫ" and ml_text.t("delete") == "削除")
assert(ml_text.t("row_none") == "なし" and ml_text.t("weapon") == "武器" and ml_text.t("summon") == "召喚マテリア")
assert(ml_text.t("loadouts") == "装備セット" and ml_text.t("chain_none") == "装備セットなし")
assert(ml_text.t("weapon_sockets", { weapon = "ガードロッド", n = 1 }) == "ガードロッド（マテリア穴1個）")
assert(ml_text.job("Black Mage") == "黒魔道士" and ml_text.job("Brutal") == "チャレンジ")
assert(ml_text.job("Simulator") == "バトルシミュレーター")
assert(ml_text.boss("Rude and Elena") == "ルード＆イリーナ" and ml_text.boss("Roche") == "ローチェ")
assert(ml_text.boss("Abzu") == "アプス", "a boss key the game doesn't answer: our fallback")
assert(ml_text.reason("too long") == "長すぎます" and ml_text.reason("something else") == "something else")
assert(ml_text.header_for("ja") == "装備セット")
-- every word has English, and no Japanese word is wider than the place it goes (titles 63, labels 31 in RebirthUI)
for name, w in pairs(ml_text.WORDS) do
    assert(w.en, name .. " has no English")
    if type(w.ja) == "string" then assert(valid_utf8(w.ja) and game_lang.len(w.ja) <= 200, name) end
end
for en, ja in pairs(ml_text.JOBS) do assert(game_lang.len(ja) <= 12, en) end

-- Names: whole characters (Lua's %c follows the locale: on Windows it can take bytes inside クラウド), 32 characters.
assert(store.clean_name("クラウド") == "クラウド")
assert(store.clean_name("  クラウド：ナイト\t") == "クラウド：ナイト")
local long = string.rep("あ", 40)
assert(store.clean_name(long) == string.rep("あ", 32) and valid_utf8(store.clean_name(long)))
assert(share.clean_name(long) == string.rep("あ", 32))
-- unique names number without splitting a character
local st = store.new()
local s = fresh()
local L = model.capture(s, { 0 }, string.rep("あ", 32))
assert(store.put(st, "c0.1", L))
local u = store.unique_name(st, string.rep("あ", 32))
assert(valid_utf8(u) and game_lang.len(u) <= 32 and u:sub(-2) == " 2", u)

-- A share code keeps a Japanese name.
local code = share.encode(model.capture(s, { 0 }, "クラウド：黒魔道士"), s)
local back = assert(share.decode(code, data.items))
assert(back.name == "クラウド：黒魔道士", back.name)
local why = select(2, share.decode("hello", data.items))
assert(why == "装備セットのコードが見つかりません", why)

-- The overview row: by width (a full-width character is two of the 26), whole characters, "…".
assert(ui.row_label(nil) == "なし")
assert(ui.row_label("クラウド：ナイト") == "クラウド：ナイト")
local cut = ui.row_label("ケット・シー：リバース＝セフィロス")
assert(valid_utf8(cut) and game_lang.width(cut) <= 26 and cut:sub(-3) == "…", cut)

-- The page in Japanese.
local MEMBER_EN = { [0] = "Cloud" }
local live = fresh()
local clipboard
local env = {
    store = store.new(), names = names, model = model, share = share, items = data.items,
    state = function() return live end,
    apply = function(state, plan) model.simulate(live, plan); return { hash = "x" } end,
    save_store = function() end,
    copy_text = function(t) clipboard = t; return "copied" end,
    paste_text = function() if clipboard then return "pasted", clipboard end; return "empty", nil end,
}
local p = page.controller(env):open(0)
assert(p:header() == "装備セット")
assert(p:rows()[1].title == "空きスロット" and p:rows()[5].title == "空きチームスロット")
assert(p:info(1).text == "クラウドの装備セット\n\n現在の装備をここに登録するか、共有されたコードを貼り付けます。")
assert(p:press(1) == "actions" and p:rows()[1].title == "登録" and p:rows()[2].title == "貼り付け")
assert(p:info(1).text:find("このスロットに登録します", 1, true))
assert(p:press(1) == "saved" and p:info(1).text == "「クラウド」として登録しました。名前はスロットから変更できます。")
assert(p:rows()[1].title == "ＯＫ")
assert(p:press(1) == "slots" and p:rows()[1].title == "クラウド")
local info = p:info(1).text
assert(info:find("^クラウド\n  武器：") and info:find("\n  防具：", 1, true) and info:find("武器のマテリア：", 1, true), info)
for line in (info .. "\n"):gmatch("(.-)\n") do assert(game_lang.width(line) <= page.WRAP, line) end
-- the actions, rename with jobs and bosses
assert(p:press(1) == "actions")
local labels = {}
for _, r in ipairs(p:rows()) do labels[#labels + 1] = r.title end
assert(table.concat(labels, "|") == "装備|ほかのキャラに装備|共有|上書き|名前の変更|削除", table.concat(labels, "|"))
assert(p:press(5) == "names" and p:header() == "名前の変更")
local rows = p:rows()
assert(rows[1].title == "クラウド 2" and rows[2].title == "ボスの名前" and rows[3].title == "クラウド：巴術士", rows[3].title)
local found = false
for _, r in ipairs(rows) do if r.title == "クラウド：黒魔道士" then found = true end end
assert(found)
assert(p:press(2) == "names" and p:header() == "ボスの名前" and p:rows()[3].title == "クラウド：ルード＆イリーナ")
p:back(); p:back()
-- delete asks with the game's words
assert(p:press(6) == "confirm" and p:rows()[1].title == "削除" and p:rows()[2].title == "キャンセル")
assert(p:info(1).text == "「クラウド」を削除しますか？　装備は変わりません。")
p:back()
-- share and paste
assert(p:press(3) == "shared" and p:info(1).text:find("^「クラウド」のコードをクリップボードにコピーしました"))
p:press(1)
assert(p:press(2) == "actions" and p:press(2) == "preview" and p:header() == "確認")
for _, r in ipairs(p:rows()) do assert(valid_utf8(r.title)) end

-- A loadout from one save planned on another (the other fixture): Japanese labels, every wrapped line within the
-- width, no broken character.
local g = assert(io.open(FIXTURES .. "snap-0001c97227b5.txt", "rb"))
local other = assert(model.parse(g:read("a"))); g:close()
local opts = { skip_unavailable = true }
local resolved, report = page.prepare(model, other, model.capture(fresh(), { 0 }, "テスト"), names, opts)
local plan = model.plan(other, resolved, names, opts)
local pv = page.preview(other, plan, report, names)
local t = page.lines_text(pv.lines)
assert(t:find("^クラウド\n") or t:find("^この装備セットは装備できません：\n"), t)
assert(not t:find("[A-Za-z][a-z][a-z]"), "no English words: " .. t)
for line in (t .. "\n"):gmatch("(.-)\n") do assert(valid_utf8(line) and game_lang.width(line) <= page.WRAP, line) end
assert(pv.confirm == nil or pv.confirm == "装備" or pv.confirm == "残りを装備", tostring(pv.confirm))
-- the planner's own sentences
local missing = { missing = { "ほのお 3★（クラウド）" }, lower = {}, unplaced = {}, notes = {} }
t = page.lines_text(page.preview(other, plan, missing, names).lines)
assert(t:find("持っていないもの：\n  ほのお 3★（クラウド）", 1, true), t)
assert(model.issue_texts and page.gear_word("armor") == "防具")

-- The wrap: a Materia list breaks after "、", a sentence between characters; continuations two spaces deeper.
local list = {}
for i = 1, 8 do list[#list + 1] = "こうげきバフ " .. i .. "★" end
local wrapped = page.wrap_line("  ", "武器のマテリア：" .. table.concat(list, "、"))
local n = 0
for line in (wrapped .. "\n"):gmatch("(.-)\n") do
    n = n + 1
    assert(game_lang.width(line) <= page.WRAP and valid_utf8(line), line)
    if n > 1 then assert(line:sub(1, 4) == "    " and not line:find("^    、"), line) end
end
assert(n >= 3, wrapped)
wrapped = page.wrap_line("  ", string.rep("マテリアや装備の一部が、登録したときの場所にありません。", 3))
for line in (wrapped .. "\n"):gmatch("(.-)\n") do
    assert(game_lang.width(line) <= page.WRAP and valid_utf8(line), line)
    assert(not line:find("^%s*。"), "no line starts with 。")
end
-- English text still takes the old path, unchanged
assert(page.wrap_line("", "Fire 3★, Ice 2★") == "Fire 3★, Ice 2★")

-- The panel's budget counts characters in Japanese (bytes in English, as before): 300 kana fit, 700 bytes or not.
assert(page.fits(string.rep("あ", 300)))
assert(not page.fits(string.rep("あ", 701)))
assert(ui.cut(string.rep("あ", 300), 760) == string.rep("あ", 300))
local c2 = ui.cut(string.rep("あ", 800), 760)
assert(valid_utf8(c2) and game_lang.len(c2) == 761 and c2:sub(-3) == "…")
-- the row encoding keeps Japanese (%c could take its bytes)
local enc = ui.encode_rows({ { title = "クラウド：ナイト", value = "1/4", filled = true } }, "slots")
assert(enc:find("クラウド：ナイト", 1, true), enc)

-- language.txt: the language the game answered last time, written when it changes (ml_ui.remember_language).
local saved_lang
local logged = {}
ui.ctx = { log = function(l) logged[#logged + 1] = l end, remembered_language = nil,
           save_language = function(lang) saved_lang = lang end }
ui.language_checked = nil
ui.remember_language()
assert(saved_lang == "ja", "Japanese now, English last time: remembered")
saved_lang = nil
ui.language_checked = nil
ui.ctx.remembered_language = "ja"
ui.remember_language()
assert(saved_lang == nil, "the same language: no write")
ml_text.setup({ lookup = function(key) if key == game_lang.PROBE then return "Yes" end end })
ui.language_checked = nil
ui.remember_language()
assert(saved_lang == "en", "back to English: remembered")
saved_lang = nil
ui.language_checked = nil
ui.ctx.remembered_language = nil
ui.remember_language()
assert(saved_lang == nil, "an English game with no file writes none")
-- no answer yet: asked again later, nothing written
ml_text.setup({ lookup = function() return nil end })
ui.language_checked = nil
ui.ctx.remembered_language = "ja"
ui.remember_language()
assert(saved_lang == nil and not ui.language_checked)

-- The header given at start.
local header
ml_text.setup({ lookup = function() return nil end })
MateriaLoadoutsNativeUiStatus = function() return "not started" end
MateriaLoadoutsNativeUiSwallow = function() end
RegisterHook = function() end
MateriaLoadoutsNativeUiStart = function(h) header = h; return "ok", "1.3.1" end
ui.controller = page.controller(env)
ui.start({ log = function() end, start_language = "ja" })
assert(header == "装備セット", tostring(header))
ui.start({ log = function() end, remembered_language = "ja" })   -- start_language already holds the fallback
assert(header == "Loadouts", tostring(header))
ui.start({ log = function() end })
assert(header == "Loadouts", tostring(header))

-- The header's language at start: the option save, else language.txt, else English (main.lua).
local function sl(...) return table.pack(ml_text.start_language(...)) end
local r = sl("ja", "EOS option save", "en")
assert(r[1] == "ja" and r[2] == "EOS option save", "the option save wins over language.txt")
r = sl("en", "Steam option save", "ja")
assert(r[1] == "en", "English in the option save wins over a stale language.txt")
r = sl(nil, "option save language 3", "ja")
assert(r[1] == "ja" and r[2]:find("language.txt", 1, true), "another language byte: language.txt")
r = sl(nil, "no save folder", nil)
assert(r[1] == nil and ml_text.header_for(r[1]) == "Loadouts", "nothing: English")
r = sl(nil, "no native helper", nil)
assert(r[1] == nil, "an older native helper: English")
print("lang: ok")
