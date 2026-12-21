-- Materia Loadouts: every word the mod shows, in the game's text language (game_lang.lua). English is shown exactly as
-- written here, as before 1.0.3. Other languages get the game's own word for `key` where the game has one, else `ja`,
-- else English. Lines marked "-- ours" are our own Japanese, for a native speaker to check; the rest are the game's.
-- Call T() from game-thread code only (the game's GetString answers there): the page and the row run on it.
local game_lang = require("game_lang")

local M = {}
M.lang = game_lang

-- Keys of the game's words (Resident table, always loaded).
local K = {
    none = "$chocobo_customize_empty",                         -- なし
    weapon = "$menu_mainmenu_0003_0002",                       -- 武器
    armour = "$menu_mainmenu_0003_0003",                       -- 防具
    accessory = "$menu_mainmenu_0003_0004",                    -- アクセサリ
    summon = "$menu_DlcMenu_Category_SummonMateria",           -- 召喚マテリア
    delete = "$minigame_cardgame_deckedit_delete",             -- 削除
    cancel = "$sys_confirm_window_cancel_button",              -- キャンセル
    ok = "$minigame_cardgame_cardbout_cannot_start_yes",       -- ＯＫ
    everyone = "$GC_PC_FriendAll",                             -- 全員
}
M.KEYS = K

M.WORDS = {
    -- The overview's fourth row, its gear-chain entry and its header (the header goes to the native helper at start).
    row_none = { en = "None", key = K.none, ja = "なし" },
    chain_none = { en = "No loadout", ja = "装備セットなし" },                                          -- ours
    row_header = { en = "Loadouts", ja = "装備セット" },                                                -- ours

    -- Page titles and message titles.
    loadouts = { en = "Loadouts", ja = "装備セット" },                                                  -- ours
    preview = { en = "Preview", ja = "確認" },                                                          -- ours
    transfer = { en = "Transfer", ja = "ほかのキャラに装備" },                                          -- ours
    overwrite = { en = "Overwrite", ja = "上書き" },                                                    -- ours
    rename = { en = "Rename", ja = "名前の変更" },                                                      -- ours
    delete = { en = "Delete", key = K.delete, ja = "削除" },
    save = { en = "Save", ja = "登録" },                                                                -- ours
    weapon_title = { en = "Weapon", key = K.weapon, ja = "武器" },
    choose = { en = "Choose characters", ja = "キャラクターを選ぶ" },                                  -- ours
    boss_names = { en = "Boss names", ja = "ボスの名前" },                                              -- ours
    shared = { en = "Shared", ja = "共有" },                                                            -- ours
    share = { en = "Share", ja = "共有" },                                                              -- ours
    saved = { en = "Saved", ja = "登録" },                                                              -- ours
    apply = { en = "Apply", ja = "装備" },                                                              -- ours
    paste = { en = "Paste", ja = "貼り付け" },                                                          -- ours

    -- The slot list.
    empty_team = { en = "Empty team slot", ja = "空きチームスロット" },                                  -- ours
    empty_slot = { en = "Empty slot", ja = "空きスロット" },                                            -- ours
    team_detail = { en = "Team loadout: two or more characters", ja = "チーム用の装備セット（2人以上）" }, -- ours
    member_detail = { en = "Loadout for {name}", ja = "{name}の装備セット" },                           -- ours
    empty_info = { en = "{detail}\n\nSave the current setup here, or paste a code someone shared.",
                   ja = "{detail}\n\n現在の装備をここに登録するか、共有されたコードを貼り付けます。" },     -- ours

    -- Rows deeper in the page.
    everyone_available = { en = "Everyone available", ja = "参加できる全員" },                          -- ours
    save_these = { en = "Save these characters", ja = "このメンバーで登録" },                          -- ours
    current_setup = { en = "Current setup", ja = "現在の装備" },                                        -- ours
    paste_code = { en = "Paste a code", ja = "コードを貼り付け" },                                      -- ours
    cancel = { en = "Cancel", key = K.cancel, ja = "キャンセル" },
    ok = { en = "OK", key = K.ok, ja = "ＯＫ" },
    rearrange = { en = "Rearrange", ja = "並べ替える" },                                                -- ours
    apply_rest_as_is = { en = "Apply the rest as is", ja = "残りをそのまま装備" },                      -- ours
    apply_as_is = { en = "Apply as is", ja = "そのまま装備" },                                          -- ours
    apply_rest = { en = "Apply the rest", ja = "残りを装備" },                                          -- ours
    replace_keep = { en = "Replace without applying", ja = "装備せずに置き換え" },                      -- ours
    keep = { en = "Keep without applying", ja = "装備せずに登録" },                                    -- ours
    weapon_sockets = { en = function(v)
                           return v.weapon .. " (" .. v.n .. (v.n == 1 and " socket)" or " sockets)")
                       end,
                       ja = "{weapon}（マテリア穴{n}個）" },                                            -- ours
    part_title = { en = "{title} ({k}/{n})", ja = "{title}（{k}/{n}）" },                                -- ours

    -- What each action does (info panel).
    info_save = { en = "Saves this character's Materia, weapon (with its weapon skills), armour and accessory in this slot.",
                  ja = "このキャラクターのマテリア、武器（武器スキルを含む）、防具、アクセサリをこのスロットに登録します。" }, -- ours
    info_save_team = { en = "Saves the setup of everyone available, or of the characters you choose, in this team slot.",
                       ja = "参加できる全員、または選んだキャラクターの装備を、このチームスロットに登録します。" }, -- ours
    info_paste = { en = "Reads a loadout code from the clipboard and shows what it would change before anything happens.",
                   ja = "クリップボードの装備セットのコードを読み込み、変更する前に内容を表示します。" },   -- ours
    info_apply_to = { en = "Puts this loadout on another character. Materia, armour and accessory carry over; a weapon only to " ..
                           "someone who can use it.",
                      ja = "この装備セットをほかのキャラクターに装備します。マテリア、防具、アクセサリは引き継がれ、武器は装備できるキャラクターにのみ引き継がれます。" }, -- ours
    info_share = { en = "Copies a code for this loadout to the clipboard. Anyone with this mod can paste it into a slot.",
                   ja = "この装備セットのコードをクリップボードにコピーします。このMODを入れていれば、だれでもスロットに貼り付けられます。" }, -- ours
    info_overwrite = { en = "Replaces this loadout with the current setup, keeping its name.",
                       ja = "名前はそのままで、この装備セットを現在の装備に置き換えます。" },             -- ours
    info_rename = { en = "Picks a new name for this loadout.", ja = "この装備セットの名前を選びます。" }, -- ours
    info_delete = { en = "Deletes this loadout. Your equipment doesn't change.",
                    ja = "この装備セットを削除します。装備は変わりません。" },                         -- ours

    -- Questions and messages (info panel).
    transfer_info = { en = "Who gets this loadout? Materia, armour and accessory carry over; you pick which of their own weapons they use.",
                      ja = "だれに装備しますか？　マテリア、防具、アクセサリは引き継がれます。武器はそのキャラクター自身の武器から選びます。" }, -- ours
    overwrite_info = { en = "Replace '{name}' with the current setup of {members}, or with a loadout code from the clipboard?",
                       ja = "「{name}」を{members}の現在の装備で置き換えますか？　それともクリップボードのコードで置き換えますか？" }, -- ours
    rename_info = { en = "Pick a name for '{name}', or Boss names to name it after a fight.",
                    ja = "「{name}」の名前を選んでください。「ボスの名前」からバトルにちなんだ名前も選べます。" }, -- ours
    delete_info = { en = "Delete '{name}'? Your equipment doesn't change.",
                    ja = "「{name}」を削除しますか？　装備は変わりません。" },                         -- ours
    who_info = { en = "Whose setup goes in this team slot?", ja = "だれの装備をこのチームスロットに登録しますか？" }, -- ours
    weapon_info = { en = "{who} can't use {weapon}. Pick the weapon {who} should use with this loadout. The Materia go in its sockets; its weapon skills stay as they are.",
                    ja = "{who}は{weapon}を装備できません。この装備セットで{who}が使う武器を選んでください。マテリアはその武器のマテリア穴にセットされ、武器スキルはそのままです。" }, -- ours
    pick_info = { en = "Press a character to add or remove them, then save.",
                  ja = "キャラクターを選んで加えたり外したりしてから、登録してください。" },             -- ours
    boss_info = { en = "Pick a name for '{name}'.", ja = "「{name}」の名前を選んでください。" },         -- ours
    summary = { en = "What changes, one row each below: {list}.", ja = "変更内容は下の項目ごとに表示します：{list}。" }, -- ours
    list_sep = { en = ", ", ja = "、" },                                                                -- ours
    read_fail = { en = "Your equipment can't be read right now ({why}).", ja = "今は装備を読み込めません（{why}）。" }, -- ours
    shared_msg = { en = "The code for '{name}' is on the clipboard ({n} characters). Paste it anywhere to share it; anyone with this mod can paste it into a slot.",
                   ja = "「{name}」のコードをクリップボードにコピーしました（{n}文字）。どこにでも貼り付けて共有できます。このMODを入れていれば、だれでもスロットに貼り付けられます。" }, -- ours
    clip_fail = { en = "The clipboard couldn't be used ({status}). Nothing was copied.",
                  ja = "クリップボードを使えませんでした（{status}）。何もコピーしていません。" },     -- ours
    apply_fail = { en = "Nothing was changed: {why}.", ja = "何も変更していません：{why}。" },          -- ours
    applied = { en = "Applied.", ja = "装備しました。" },                                               -- ours
    applied_kept = { en = "Applied and kept as '{name}'.", ja = "装備して「{name}」として登録しました。" }, -- ours
    paste_none = { en = "Nothing to paste ({status}). Copy a loadout code first.",
                   ja = "貼り付けるものがありません（{status}）。先に装備セットのコードをコピーしてください。" }, -- ours
    not_code = { en = "That isn't a loadout code: {why}.", ja = "装備セットのコードではありません：{why}。" }, -- ours
    code_members = { en = "This code has {n} characters. Paste it into a team slot.",
                     ja = "このコードには{n}人のキャラクターが入っています。チームスロットに貼り付けてください。" }, -- ours
    not_saved = { en = "Not saved: {why}.", ja = "登録できませんでした：{why}。" },                     -- ours
    saved_as = { en = "Saved as '{name}'. Rename it from its slot.",
                 ja = "「{name}」として登録しました。名前はスロットから変更できます。" },               -- ours

    -- A loadout's contents and the preview.
    weapon = { en = "Weapon", key = K.weapon, ja = "武器" },
    armour = { en = "Armour", key = K.armour, ja = "防具" },
    accessory = { en = "Accessory", key = K.accessory, ja = "アクセサリ" },
    summon = { en = "Summon", key = K.summon, ja = "召喚マテリア" },
    weapon_lc = { en = "weapon", key = K.weapon, ja = "武器" },
    armour_lc = { en = "armour", key = K.armour, ja = "防具" },
    accessory_lc = { en = "accessory", key = K.accessory, ja = "アクセサリ" },
    none = { en = "none", key = K.none, ja = "なし" },
    part_line = { en = "{part}: {text}", ja = "{part}：{text}" },                                      -- ours
    change = { en = "{old} → {new}" },
    row_materia = { en = "{part} Materia: {text}", ja = "{part}のマテリア：{text}" },                  -- ours
    materia_none = { en = "Materia: none", ja = "マテリア：なし" },                                    -- ours
    who_list = { en = "{who}: {text}", ja = "{who}：{text}" },                                          -- ours
    materia_count = { en = "{n} Materia", ja = "マテリア{n}個" },                                       -- ours
    apply_full = { en = "Apply shows each character's changes in full.",
                   ja = "装備するときに、キャラクターごとの変更をすべて表示します。" },                -- ours
    materia_level = { en = "{name} {level}" },
    pair = { en = "{a} + {b}" },
    empty_copy = { en = "(empty)", ja = "（空き）" },                                                  -- ours
    no_gear = { en = "(none)", ja = "（なし）" },                                                      -- ours
    cant_apply = { en = "This loadout can't be applied:", ja = "この装備セットは装備できません：" },   -- ours
    nothing_changed = { en = "Nothing was changed.", ja = "何も変更していません。" },                  -- ours
    materia_removed = { en = "Materia: {n} removed", ja = "マテリア：{n}個を外します" },               -- ours
    kept_hidden = { en = "{materia} stays in a socket {who}'s {gear} doesn't show.",
                    ja = "{materia}は{who}の{gear}の表示されないマテリア穴に残ります。" },             -- ours
    back_home = { en = "{line}, back to your inventory", ja = "{line}（所持品に戻ります）" },           -- ours
    skills_set = { en = "Weapon skills set as saved ({n}).", ja = "武器スキルを登録時のとおりにセットします（{n}）。" }, -- ours
    sec_taken = { en = "Taken from other characters:", ja = "ほかのキャラクターから外すもの：" },     -- ours
    sec_back = { en = "Back to your inventory:", ja = "所持品に戻るもの：" },                           -- ours
    sec_missing = { en = "You don't have:", ja = "持っていないもの：" },                               -- ours
    sec_lower = { en = "At a lower level:", ja = "レベルが低いもの：" },                               -- ours
    sec_unplaced = { en = "No free socket:", ja = "空きマテリア穴がないもの：" },                       -- ours
    sec_lost = { en = "Links lost:", ja = "連結が外れるもの：" },                                       -- ours
    ask_rearrange = { en = "Rearrange the Materia to keep these links?",
                      ja = "連結を保つようにマテリアを並べ替えますか？" },                               -- ours
    sec_crossed = { en = "Moved to stay linked:", ja = "連結を保つために移すもの：" },                 -- ours
    sec_filled = { en = "Moved to the other gear:", ja = "もう一方の装備に移すもの：" },               -- ours
    rearranged = { en = "Materia rearranged to keep links.", ja = "連結を保つようにマテリアを並べ替えました。" }, -- ours
    sec_away = { en = "Not available now (left out):", ja = "今は参加できないキャラクター（対象外）：" }, -- ours
    sec_note = { en = "Note:", ja = "補足：" },                                                         -- ours
    all_match = { en = "Everything already matches this loadout.", ja = "すでにこの装備セットのとおりです。" }, -- ours
    by_kind = { en = "Some of this loadout's Materia or gear isn't where it was saved (another save, or" ..
                     " moved since), so it's matched by kind and level, like a shared code.",
                ja = "この装備セットのマテリアや装備の一部が、登録したときの場所にありません（別のセーブデータか、その後に動かしたため）。共有コードと同じように、種類とレベルで探します。" }, -- ours

    -- The planner's texts (ml_model).
    gear_of = { en = "{who}'s {gear}", ja = "{who}の{gear}" },                                          -- ours
    issue_unplaced = { en = "{materia} (no free socket on {gear})", ja = "{materia}（{gear}に空きマテリア穴がありません）" }, -- ours
    issue_lost = { en = "{pair} (no linked sockets for them on {gear})", ja = "{pair}（{gear}に連結マテリア穴がありません）" }, -- ours
    issue_crossed = { en = "{pair} (moved to {gear} to stay linked)", ja = "{pair}（連結を保つため{gear}へ）" }, -- ours
    issue_filled = { en = "{materia} (on {gear}: no free socket on the {from})",
                     ja = "{materia}（{gear}へ：{from}に空きマテリア穴がありません）" },               -- ours
    records_mismatch = { en = "The save's Materia records don't match the sockets.",
                         ja = "セーブデータのマテリアの記録がマテリア穴と一致しません。" },             -- ours
    stray = { en = "{item} was left in a socket {who}'s {gear} doesn't have; it goes back to your Materia.",
              ja = "{item}は{who}の{gear}にないマテリア穴に残っていたので、所持マテリアに戻ります。" }, -- ours
    not_in_save = { en = "That character isn't in this save.", ja = "このキャラクターはこのセーブデータにいません。" }, -- ours
    not_available = { en = "{who} isn't available at this point in the story.",
                      ja = "{who}はストーリーのこの時点では参加できません。" },                         -- ours
    two_setups = { en = "This loadout puts two setups on {who}.", ja = "この装備セットは{who}に2つの装備を割り当てています。" }, -- ours
    none_available = { en = "No one in this loadout is available now.",
                       ja = "この装備セットのキャラクターは、今はだれも参加できません。" },             -- ours
    cant_use_picked = { en = "{who} can't use the weapon picked for them.", ja = "{who}は選んだ武器を装備できません。" }, -- ours
    no_longer_yours = { en = "{item} from this loadout is no longer yours.", ja = "この装備セットの{item}はもう持っていません。" }, -- ours
    cant_use_keeps = { en = "{who} can't use {weapon}; the current weapon stays.",
                       ja = "{who}は{weapon}を装備できないので、今の武器のままです。" },               -- ours
    weapon_held = { en = "{item} is equipped on {holder}; {who}'s current weapon stays.",
                    ja = "{item}は{holder}が装備しているので、{who}は今の武器のままです。" },          -- ours
    cant_wear_keeps = { en = "{who} can't wear {item}; the current {part} stays.",
                        ja = "{who}は{item}を装備できないので、今の{part}のままです。" },               -- ours
    worn_away = { en = "{item} is worn by {who}, who isn't available.", ja = "{item}は今は参加できない{who}が装備しています。" }, -- ours
    worn_by = { en = "{item} is worn by {who}.", ja = "{item}は{who}が装備しています。" },             -- ours
    own_too_few = { en = "You own {n} {item}, and this loadout needs more.",
                    ja = "{item}は{n}個しか持っていないので、この装備セットには足りません。" },       -- ours
    not_in_materia = { en = "{item} from this loadout is no longer in your Materia.",
                       ja = "この装備セットの{item}は所持マテリアにありません。" },                     -- ours
    used_twice = { en = "This loadout uses {item} twice.", ja = "この装備セットは{item}を2回使っています。" }, -- ours
    summon_needs_mod = { en = "{materia} isn't put in {gear}: only a mod that allows summon materia there can use it.",
                         ja = "{materia}は{gear}にはセットしません。召喚マテリアをセットできるMODが必要です。" }, -- ours
    socket_dropped = { en = "{materia} in {gear} socket {k} wasn't saved: the game shows no socket there.",
                       ja = "{gear}の穴{k}の{materia}は保存していません。ゲームにその穴は表示されていません。" }, -- ours
    wrong_slot = { en = "{item} can't go in that slot.", ja = "{item}はそこにはセットできません。" },   -- ours
    held_away = { en = "{item} is held by a character who isn't available.",
                  ja = "{item}は今は参加できないキャラクターが持っています。" },                       -- ours
    equipped_on = { en = "{item} is equipped on {who}.", ja = "{item}は{who}にセットされています。" }, -- ours
    sockets_unknown = { en = "Can't tell how many sockets {gear} has.", ja = "{gear}のマテリア穴の数がわかりません。" }, -- ours
    sockets_short = { en = "{gear} will have {n} sockets; this loadout needs socket {k}.",
                      ja = "{gear}のマテリア穴は{n}個になりますが、この装備セットには{k}番目のマテリア穴が必要です。" }, -- ours
    hidden_from = { en = "{materia} comes from a socket {who}'s {gear} doesn't show.",
                    ja = "{materia}は{who}の{gear}の表示されないマテリア穴から外します。" },           -- ours
    skills_not_shared = { en = "Weapon skills aren't applied from shared codes; {who} keeps the skills set on {weapon}.",
                          ja = "共有コードの武器スキルは適用しません。{who}は{weapon}にセットされている武器スキルのままです。" }, -- ours
    missing_gear = { en = "{item} ({gear})", ja = "{item}（{gear}）" },                                -- ours
    lower_level = { en = "{materia} (the loadout has {level})", ja = "{materia}（装備セットでは{level}）" }, -- ours
    missing_materia = { en = "{materia} ({who})", ja = "{materia}（{who}）" },                         -- ours
    missing_owned = { en = "{materia} ({who}; you have {n}, none free)", ja = "{materia}（{who}：{n}個所持、空きなし）" }, -- ours

    -- Names (ml_store, ml_page).
    loadout = { en = "Loadout", ja = "装備セット" },                                                   -- ours
    whole_party = { en = "Whole party", ja = "パーティ全員" },                                         -- ours
    everyone = { en = "Everyone", key = K.everyone, ja = "全員" },
    name_with = { en = "{lead}: {word}", ja = "{lead}：{word}" },                                      -- ours
    names_sep = { en = ", ", ja = "、" },                                                               -- ours

    -- Why a paste or a save didn't work (ml_share, ml_store, the clipboard).
    paste_nothing = { en = "nothing to paste", ja = "貼り付けるものがありません" },                   -- ours
    paste_too_long = { en = "too long to be a loadout code", ja = "装備セットのコードにしては長すぎます" }, -- ours
    paste_no_code = { en = "no loadout code found", ja = "装備セットのコードが見つかりません" },        -- ours
    paste_damaged = { en = "the code is damaged or incomplete (check that all of it was copied)",
                      ja = "コードが壊れているか、足りません（すべてコピーできたか確かめてください）" }, -- ours
    paste_unreadable = { en = "the code can't be read ({what})", ja = "コードを読み取れません（{what}）" }, -- ours
    no_such_slot = { en = "no such slot", ja = "そのスロットはありません" },                           -- ours
    one_character_slot = { en = "a character slot holds one character", ja = "キャラクターのスロットには1人分だけ登録できます" }, -- ours
    empty_name = { en = "empty name", ja = "名前がありません" },                                       -- ours
    clip_empty = { en = "empty", ja = "空" },                                                           -- ours
    clip_too_long = { en = "too long", ja = "長すぎます" },                                             -- ours
    clip_busy = { en = "busy", ja = "使用中" },                                                         -- ours
    clip_failed = { en = "failed", ja = "失敗" },                                                       -- ours
}

-- The Final Fantasy jobs offered as loadout names (ml_page.NAME_WORDS), in their usual Japanese names (the game has
-- none of them), and the game's fight tiers by key. Ours, except the three keys.
M.JOBS = {
    Arcanist = "巴術士", Archer = "弓使い", Bard = "吟遊詩人", Beastmaster = "魔獣使い", Berserker = "バーサーカー",
    ["Black Mage"] = "黒魔道士", ["Blue Mage"] = "青魔道士", Brutal = "チャレンジ", Chemist = "薬師",
    Dancer = "踊り子", ["Dark Knight"] = "暗黒騎士", Dragoon = "竜騎士", Fighter = "ファイター",
    Freelancer = "すっぴん", Geomancer = "風水士", Gladiator = "剣闘士", Gunner = "ガンナー", Knight = "ナイト",
    Legendary = "レジェンド", Machinist = "機工士", Mime = "ものまね士", Monk = "モンク",
    ["Mystic Knight"] = "魔法剣士", Ninja = "忍者", ["Onion Knight"] = "たまねぎ剣士", Oracle = "予言士",
    Paladin = "パラディン", Ranger = "狩人", ["Red Mage"] = "赤魔道士", Sage = "賢者", Samurai = "侍",
    Scholar = "学者", Simulator = "バトルシミュレーター", Spellblade = "スペルブレード", Summoner = "召喚士",
    Thief = "シーフ", ["Time Mage"] = "時魔道士", Warrior = "戦士", ["White Mage"] = "白魔道士",
}
M.JOB_KEYS = {
    Brutal = "$menu_Colosseum_group_vr_05",       -- チャレンジ (the combat simulator's Brutal tier)
    Legendary = "$menu_Colosseum_group_vr_06",    -- レジェンド
    Simulator = "$menu_map_journal_0001_0014",    -- バトルシミュレーター
}

-- The story bosses (ml_page.BOSS_NAMES) by the game's enemy name keys; a pair is two keys joined with "＆" as the
-- game joins two names (チョコボ＆モーグリ). `ja` is only the fallback.
M.BOSSES = {
    ["Materia Guardian"] = { "$en_MateriaKeeper_Standard", ja = "マテリアキーパー" },
    Midgardsormr = { "$en_MidgarZolom_Standard", ja = "ミドガルズオルム" },
    ["Rude and Elena"] = { "$en_Rude_Standard", "$en_Elena_Standard", ja = "ルード＆イリーナ" },
    ["Mythril Golem"] = { "$en_MythrilGolem_Standard", ja = "ミスリルゴーレム" },
    ["Terror of the Deep"] = { "$en_BottomSwell_Standard", ja = "ボトムスウェル" },
    Roche = { "$en_Soldier3rd_Locche", ja = "ローチェ" },
    ["Jenova Emergent"] = { "$en_JenovaBirth_Standard", ja = "ジェノバ Birth" },
    Grasptropod = { "$en_CatchMech_Standard", ja = "セイザースネイル" },
    ["Custom Valkyrie"] = { "$en_HeliGunnerCustom_Standard", ja = "ヘリガンナーカスタム" },
    Gigatrice = { "$en_Gigatolis_Standard", ja = "ギガトリス" },
    Dyne = { "$en_Dyne_Standard", ja = "ダイン" },
    ["Anuran Suppressor"] = { "$en_PalmerMech_Standard", ja = "トードエボルブ" },
    ["Specimen H1024"] = { "$en_BiologicalBoss_Standard", ja = "サンプル：Ｈ１０２４" },
    ["Crimson Mare Mk. II"] = { "$en_ScrMagArmorCustom_Standard", ja = "クリムゾン・メア改" },
    ["Gi Nattak"] = { "$en_GiNattak_Standard", ja = "ギ・ナタタク" },
    ["Forgotten Specimen"] = { "$en_LostNumber_Standard", ja = "ロストナンバー" },
    ["Galian Beast"] = { "$en_VincentValentine_Standard", ja = "ガリアンビースト" },
    Abzu = { "$en_Aps_Standard", ja = "アプス" },
    ["Rufus and Darkstar"] = { "$en_Rufus_Standard", "$en_DarkNation_Standard", ja = "ルーファウス＆ダークネイション" },
    ["Red Dragon"] = { "$en_RedDragon_Standard", ja = "レッドドラゴン" },
    ["Reno and Rude"] = { "$en_Reno_Standard", "$en_Rude_Standard", ja = "レノ＆ルード" },
    ["Tseng and Elena"] = { "$en_Tseng_Standard", "$en_Elena_Standard", ja = "ツォン＆イリーナ" },
    ["Demon Gate"] = { "$en_DemonsGate_Standard", ja = "デモンズゲイト" },
    ["Jenova Lifeclinger"] = { "$en_JenovaLife_Standard", ja = "ジェノバ Life" },
    ["Sephiroth Reborn"] = { "$en_BizarroSephiroth_Standard", ja = "リバース＝セフィロス" },
}
M.PAIR_JOIN = "＆"

local log = function() end
local options = {}

-- (Re)makes the word source. opts: force ("auto", "en", "ja"), lookup (tests), log.
function M.setup(opts)
    options = opts or {}
    if options.log then log = options.log end
    M.L = game_lang.new({ words = M.WORDS, force = options.force, lookup = options.lookup, log = log })
    return M.L
end
M.setup()

function M.t(name, values) return M.L:t(name, values) end
function M.english() return M.L:english() end
function M.language() return M.L:language() end
-- The language once the game has answered (or the setting forced it), else nil.
function M.known_language()
    M.L:language()
    return M.L.lang
end

-- A job word in the player's language.
function M.job(word)
    if M.L:english() then return word end
    return (M.JOB_KEYS[word] and M.L:game(M.JOB_KEYS[word], 24)) or (M.L:japanese() and M.JOBS[word]) or word
end

-- A boss name in the player's language: the game's enemy names (a pair joined as the game does).
function M.boss(name)
    if M.L:english() then return name end
    local b = M.BOSSES[name]
    if not b then return name end
    local parts = {}
    for _, key in ipairs(b) do
        local text = M.L:game(key, 24)
        if not text then parts = nil; break end
        parts[#parts + 1] = text
    end
    if parts then return table.concat(parts, M.PAIR_JOIN) end
    return M.L:japanese() and b.ja or name
end

-- A status word from the clipboard or a reason from the store, in the player's language (anything else as it is).
local REASONS = {
    empty = "clip_empty", ["too long"] = "clip_too_long", busy = "clip_busy", failed = "clip_failed",
    ["no such slot"] = "no_such_slot", ["a character slot holds one character"] = "one_character_slot",
    ["empty name"] = "empty_name",
}
function M.reason(why)
    local name = REASONS[tostring(why)]
    if not name or M.L:english() then return tostring(why) end
    return M.t(name)
end

-- The language for the row's header, which goes to RebirthUI at start, before the game can say which language its
-- text is in (ml_ui.start): the game's option save (saved: "ja", "en" or nil, why: where from or why not; the native
-- helper reads it), else the language the game answered last time (remembered, language.txt), else English.
-- Returns the language (nil for English) and where it came from, for the log.
function M.start_language(saved, why, remembered)
    if saved == "ja" or saved == "en" then return saved, tostring(why) end
    if remembered then return remembered, "language.txt (option save: " .. tostring(why) .. ")" end
    return nil, "English (option save: " .. tostring(why) .. "; no language.txt)"
end

-- The row's header for that language.
function M.header_for(lang)
    local w = M.WORDS.row_header
    return (lang and lang ~= "en" and w[lang]) or w.en
end

return M
