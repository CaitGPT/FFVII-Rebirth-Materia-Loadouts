// The Loadouts row and page through RebirthUI (the shared Materia & Equipment framework, ABI 1.2), for the Lua side.
// Included by dllmain.cpp inside namespace MateriaLoadoutsNative, after State, Take and the game-thread check.
//
// RebirthUI owns the screen: the row in the overview list, the item list the page lives in, Back and the keys. Its
// callbacks run on the game thread inside the game's own calls. Native code never calls Lua (UE4SS 3.0.1 can't do that
// safely: its lua_instances race, and ProcessEvent callbacks stop the game under Proton). Instead each callback queues
// an event and rings a doorbell: it calls the window's own OnMemberListPressedItem through ProcessEvent with a marker
// index. That is an ordinary call of a UFunction, so Lua runs only in its ordinary RegisterHook pre-hook on that
// function, which drains the queue (Materia Loadouts 1.0's Back signal worked the same way in game, turns 8-35). The
// bell guard below, in the function's native pointer since start-up (before UE4SS wraps it), stops the marker call
// before it reaches the game's handler. A callback that needs an answer (Back, a press) finds Lua's answer when the
// ring returns: the drain runs inside it.
//
// The UFunction for the bell: the member list's press handler. Nothing in RebirthUI uses it, the game calls it only
// when the player presses a character in the member list (not on the overview or the item list), and its parameters
// are one int32 at +0 (CXXHeaderDump: OnMemberListPressedItem(int32 CellIndex)).
#pragma once

namespace Ui
{
    constexpr int32_t Bell = -0x4D4C4B;
    constexpr const wchar_t* BellPath = L"/Script/EndGame.EndEquipWindow:OnMemberListPressedItem";
    constexpr size_t BellParams = 64;
    constexpr char FieldSep = '\x1f', EventSep = '\x1e';

    const RuiApi* g_api{};
    RuiRow g_row{};
    RuiPage g_page{};
    std::string g_status{"not connected"};
    std::string g_version;
    std::vector<std::string> g_events;      // game thread only (callbacks and Lua's drain run there)
    int64_t g_seq{};
    int64_t g_answer_seq{-1};
    int g_answer{};
    int g_ringing{};
    uint64_t g_rings{}, g_bell_skips{}, g_ring_faults{};
    RC::Unreal::UFunction* g_bell{};
    RC::Unreal::UnrealScriptFunction g_bell_original{};
    std::vector<std::string> g_swallow;     // key names for the page (Lua: MateriaLoadoutsNativeUiSwallow)
    std::wstring g_header{L"Loadouts"};     // the row's header, in the game's text language (Lua: MateriaLoadoutsNativeUiStart)

    // ---- the bell ----
    // FFrame in this build (checked against the game's own exec thunks): Node +0x10, Code +0x20, Locals +0x28.
    void BellThunk(RC::Unreal::UObject* context, RC::Unreal::FFrame& stack, void* result)
    {
        auto* frame = reinterpret_cast<uint8_t*>(&stack);
        auto* node = *reinterpret_cast<RC::Unreal::UFunction**>(frame + 0x10);
        auto* code = *reinterpret_cast<uint8_t**>(frame + 0x20);
        auto* locals = *reinterpret_cast<uint8_t**>(frame + 0x28);
        if (node == g_bell && !code && locals && *reinterpret_cast<int32_t*>(locals) == Bell) {
            ++g_bell_skips;
            return;
        }
        g_bell_original(context, stack, result);
    }

    // ---- beside reLink: the game's colour setter ----
    // RebirthUI keeps the Materia orbs of a page in full colour with a filter in UserWidget:SetColorAndOpacity's native
    // pointer, and leaves it there. reLink (2.1.0) opens its Mods page only while that pointer is the game's own: after
    // one look at the Loadouts page it said "No mod settings available" until a restart (seen in game, 2026-12-22). So
    // with reLink's copy running the screen, the filter is in only while the page is open. Game thread only.
    constexpr const wchar_t* ColorPath = L"/Script/UMG.UserWidget:SetColorAndOpacity";
    RC::Unreal::UFunction* g_color{};
    RC::Unreal::UnrealScriptFunction g_color_game{};      // read at start-up, before anything draws
    RC::Unreal::UnrealScriptFunction g_color_filter{};

    bool FromRelink(const void* code)
    {
        HMODULE module = nullptr;
        return GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                                  static_cast<LPCWSTR>(code), &module) && GetProcAddress(module, "RF_GetUI");
    }
    void ColorFilterOut()
    {
        if (!g_color || !g_color_game) return;
        const auto now = g_color->GetFuncPtr();
        if (now == g_color_game) return;
        if (now != g_color_filter) {
            if (!FromRelink(reinterpret_cast<const void*>(now))) return;      // another mod's hook, or no reLink: left alone
            g_color_filter = now;
        }
        g_color->SetFuncPtr(g_color_game);
    }
    void ColorFilterIn()
    {
        if (g_color && g_color_filter && g_color->GetFuncPtr() == g_color_game) g_color->SetFuncPtr(g_color_filter);
    }

    // At start-up, before any Lua hook: UE4SS wraps whatever pointer it finds, so the Lua pre-hook still sees the call.
    void InstallBell()
    {
        g_bell = RC::Unreal::UObjectGlobals::StaticFindObject<RC::Unreal::UFunction*>(nullptr, nullptr, BellPath);
        if (!g_bell) { g_status = "off: OnMemberListPressedItem not found"; return; }
        if (g_bell->GetPropertiesSize() > int32_t(BellParams)) { g_status = "off: OnMemberListPressedItem's parameters differ"; g_bell = nullptr; return; }
        g_bell_original = g_bell->GetFuncPtr();
        if (!g_bell_original) { g_status = "off: OnMemberListPressedItem has no native pointer"; g_bell = nullptr; return; }
        g_bell->SetFuncPtr(&BellThunk);
        g_color = RC::Unreal::UObjectGlobals::StaticFindObject<RC::Unreal::UFunction*>(nullptr, nullptr, ColorPath);
        if (g_color) g_color_game = g_color->GetFuncPtr();
    }

    bool CallBell(RC::Unreal::UObject* window)
    {
        alignas(16) uint8_t params[BellParams]{};
        *reinterpret_cast<int32_t*>(params) = Bell;
        __try { window->ProcessEvent(g_bell, params); return true; } __except (1) { return false; }
    }

    // Rings unless a drain is already running on this thread (a callback that came from Lua's own call, such as
    // close_page's on_close): that drain takes the new event before it returns.
    void Ring()
    {
        if (g_ringing || !g_bell || !g_api) return;
        auto* window = static_cast<RC::Unreal::UObject*>(g_api->window());
        if (!window) return;
        ++g_ringing;
        ++g_rings;
        if (!CallBell(window)) ++g_ring_faults;
        --g_ringing;
    }

    int64_t Push(const char* kind, const std::string& a = {}, const std::string& b = {})
    {
        std::string e = std::to_string(++g_seq);
        e += FieldSep; e += kind;
        e += FieldSep; e += a;
        e += FieldSep; e += b;
        // a Lua side that never drains (its hook missing) mustn't grow this without end: the oldest go
        if (g_events.size() >= 256) g_events.erase(g_events.begin(), g_events.begin() + 128);
        g_events.push_back(std::move(e));
        return g_seq;
    }
    void Note(const std::string& text) { Push("log", text); }

    // An event that wants Lua's answer: true when Lua answered this one.
    bool Ask(int64_t seq)
    {
        Ring();
        return g_answer_seq == seq;
    }

    std::wstring Wide(const std::string& s)
    {
        if (s.empty()) return {};
        const int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), int(s.size()), nullptr, 0);
        std::wstring w(size_t(n > 0 ? n : 0), L'\0');
        if (n > 0) MultiByteToWideChar(CP_UTF8, 0, s.data(), int(s.size()), w.data(), n);
        return w;
    }

    std::vector<std::string> Split(const std::string& s, char sep)
    {
        std::vector<std::string> out;
        size_t start = 0;
        while (true) {
            const size_t at = s.find(sep, start);
            out.push_back(s.substr(start, at == std::string::npos ? std::string::npos : at - start));
            if (at == std::string::npos) break;
            start = at + 1;
        }
        return out;
    }

    // ---- the page's callbacks ----
    void PageSelect(void*, RuiPage, int32_t index) { Push("select", std::to_string(index)); Ring(); }
    RuiReply PagePress(void*, RuiPage, int32_t index)
    {
        const int64_t seq = Push("press", std::to_string(index));
        return Ask(seq) && g_answer == RUI_CLOSE ? RUI_CLOSE : RUI_HANDLED;
    }
    RuiReply PageBack(void*, RuiPage)
    {
        const int64_t seq = Push("back");
        if (!Ask(seq)) return RUI_PASS;            // no answer: the page closes (the game's Back)
        return g_answer == RUI_HANDLED ? RUI_HANDLED : RUI_CLOSE;
    }
    RuiReply PageKey(void*, RuiPage, const RuiKey* key)
    {
        Push("key", key && key->name ? key->name : "");
        Ring();
        return RUI_HANDLED;
    }
    void PageMember(void*, RuiPage, int32_t member) { Push("member", std::to_string(member)); Ring(); }
    void PageClose(void*, RuiPage page)
    {
        if (page == g_page) g_page = 0;
        ColorFilterOut();
        Push("close");
        Ring();
    }

    // ---- the row's callbacks ----
    void RowRefresh(void*, RuiRow, int32_t member) { Push("refresh", std::to_string(member)); Ring(); }

    RuiReply RowPress(void*, RuiRow row, int32_t member)
    {
        RuiPageCallbacks cb{};
        cb.size = sizeof cb;
        cb.on_select = PageSelect;
        cb.on_press = PagePress;
        cb.on_back = PageBack;
        cb.on_key = PageKey;
        cb.on_member = PageMember;
        cb.on_close = PageClose;
        RuiPage page{};
        ColorFilterIn();
        const RuiResult r = g_api->open_page(row, 0, &cb, &page);
        if (r != RUI_OK) {
            Note("open_page refused (" + std::to_string(int(r)) + ")");
            Ring();
            return RUI_HANDLED;
        }
        g_page = page;
        if (!g_swallow.empty()) {
            std::vector<const char*> keys;
            for (const auto& k : g_swallow) keys.push_back(k.c_str());
            g_api->swallow_keys(page, keys.data(), int32_t(keys.size()));
        }
        // Lua fills the page now (its rows show when the game has built its list); without Lua's answer it closes
        if (!Ask(Push("open", std::to_string(member)))) {
            g_api->close_page(page);
            g_page = 0;
        }
        return RUI_PASS;
    }

    // ---- start-up ----
    // on_unreal_init, after the build check and before any Lua: the bell's guard, so UE4SS's wrap goes over it.
    void Start(const std::string& build_status)
    {
        if (build_status != "ok") { g_status = "off: " + build_status; return; }
        g_status = "not started";
        InstallBell();
    }

    // From Lua once its bell hook is in place (MateriaLoadoutsNativeUiStart): joins RebirthUI and adds the row. Without
    // Lua there is no row at all (nothing would answer it). The header is Lua's (its word in the game's text language);
    // RebirthUI keeps the first 47 characters of it.
    void Connect()
    {
        if (!g_bell || g_api) return;
        g_api = rui_connect(RUI_ABI_MAJOR, 2, "caitgpt.materia-loadouts", "1.1.0");
        if (!g_api) { g_status = std::string("off: RebirthUI: ") + rui_last_error(); return; }
        g_version = g_api->version ? g_api->version() : "";
        RuiRowSpec spec{};
        spec.size = sizeof spec;
        spec.id = "caitgpt.materia-loadouts.loadouts";
        spec.header = g_header.c_str();
        spec.icon = RuiIcon{RUI_ICON_BORROWED, "materia.weapon_skills", 0};
        spec.order = 200;
        spec.cb.size = sizeof spec.cb;
        spec.cb.on_refresh = RowRefresh;
        spec.cb.on_press = RowPress;
        const RuiResult r = g_api->register_row(&spec, &g_row);
        if (r != RUI_OK) { g_status = "off: register_row " + std::to_string(int(r)); rui_disconnect(); g_api = nullptr; return; }
        // The row is registered, so the framework is on. Its status() carries a note even then ("installed on
        // epic-1.005, late: UFunction::Func", game turn 1 of this build); it goes in the log beside the version.
        const char* note = g_api->status ? g_api->status() : nullptr;
        if (note && *note && std::string(note) != "ok") g_version += std::string("; ") + note;
        g_status = "ok";
    }

    // ---- beside reLink ----
    // reLink (https://github.com/SkylerWallace/reLink) carries its own copy of RebirthUI, and only that copy can show
    // retroFITS's FITS row. Whichever copy starts first runs the screen for every mod. Ours starts as the game loads and
    // reLink's at the title menu, so with reLink here ours waits for it and joins it; started first, it took the FITS
    // row away (seen in game, 2026-12-22). The title comes before any Materia & Equipment, so the row is never late.
    // Without reLink nothing waits. If reLink's copy hasn't started after HostWait, ours starts by itself.
    constexpr int HostPollMs = 250, HostWaitMs = 300000;

    bool RelinkLoaded()
    {
        HMODULE modules[1024];
        DWORD bytes = 0;
        if (!K32EnumProcessModules(GetCurrentProcess(), modules, sizeof modules, &bytes)) return false;
        const size_t count = std::min<size_t>(bytes / sizeof(HMODULE), std::size(modules));
        for (size_t i = 0; i < count; ++i)
            if (GetProcAddress(modules[i], "RF_GetUI")) return true;     // its documented interface
        return false;
    }

    // Some copy of RebirthUI has made the shared registry. It does that and starts under one named lock, which our
    // own join waits for, so by the time we are in, that copy runs.
    bool RegistryMade()
    {
        wchar_t name[96];
        swprintf_s(name, L"Local\\RebirthUI%u.Registry.%lu", unsigned(RUI_ABI_MAJOR), GetCurrentProcessId());   // as rui_connect.cpp names it
        HANDLE mapping = OpenFileMappingW(FILE_MAP_READ, FALSE, name);
        if (mapping) CloseHandle(mapping);
        return mapping != nullptr;
    }

    void JoinRelink()
    {
        for (int waited = 0; waited < HostWaitMs && !RegistryMade(); waited += HostPollMs) Sleep(HostPollMs);
        Connect();
    }

    // ---- Lua ----
    // MateriaLoadoutsNativeUiStart([header]) -> as MateriaLoadoutsNativeUiStatus, after joining RebirthUI and adding the
    // row; "waiting" when reLink's copy goes first (JoinRelink). header: the row's header (UTF-8); without one, "Loadouts".
    int LuaStatus(const RC::LuaMadeSimple::Lua& lua);
    int LuaStart(const RC::LuaMadeSimple::Lua& lua)
    {
        const std::wstring header = Wide(Take(lua));
        if (!header.empty()) g_header = header.size() > 47 ? header.substr(0, 47) : header;
        if (!g_bell || g_api || g_status == "waiting") return LuaStatus(lua);
        if (RelinkLoaded() && !RegistryMade()) {
            g_status = "waiting";
            const int results = LuaStatus(lua);          // before the thread can change them
            std::thread(JoinRelink).detach();
            return results;
        }
        Connect();
        return LuaStatus(lua);
    }

    // MateriaLoadoutsNativeUiStatus() -> "ok" or why the row is off, RebirthUI's active version, rings, bell calls stopped
    int LuaStatus(const RC::LuaMadeSimple::Lua& lua)
    {
        lua.set_string(g_status);
        lua.set_string(g_version);
        lua.set_integer(int64_t(g_rings));
        lua.set_integer(int64_t(g_bell_skips));
        return 4;
    }

    // MateriaLoadoutsNativeUiEvents() -> the waiting events, oldest first, one string: events split by \30, each
    // "seq\31kind\31a\31b". Lua drains them in its pre-hook on the bell's UFunction.
    int LuaEvents(const RC::LuaMadeSimple::Lua& lua)
    {
        std::string out;
        for (size_t i = 0; i < g_events.size(); ++i) {
            if (i) out += EventSep;
            out += g_events[i];
        }
        g_events.clear();
        lua.set_string(out);
        return 1;
    }

    // MateriaLoadoutsNativeUiAnswer(seq, reply): 1 handled (Back: the page went up a level), 2 close.
    int LuaAnswer(const RC::LuaMadeSimple::Lua& lua)
    {
        const int64_t seq = lua.get_stack_size() >= 1 && lua.is_integer() ? lua.get_integer() : -1;
        const int reply = lua.get_stack_size() >= 1 && lua.is_integer() ? int(lua.get_integer()) : 0;
        g_answer_seq = seq;
        g_answer = reply;
        return 0;
    }

    // MateriaLoadoutsNativeUiRows(rows, cursor) -> RuiResult. rows: one string, rows split by \30, each
    // "title\31value\31icon kind\31icon name\31icon index\31flags" (UTF-8).
    int LuaRows(const RC::LuaMadeSimple::Lua& lua)
    {
        const std::string text = Take(lua);
        const int32_t cursor = lua.get_stack_size() >= 1 && lua.is_integer() ? int32_t(lua.get_integer()) : 0;
        if (!g_api || !g_page) { lua.set_integer(RUI_E_STATE); return 1; }
        std::vector<std::wstring> titles, values;
        std::vector<std::string> icon_names;
        std::vector<RuiPageRow> rows;
        const auto lines = text.empty() ? std::vector<std::string>{} : Split(text, EventSep);
        titles.reserve(lines.size()); values.reserve(lines.size()); icon_names.reserve(lines.size());
        for (const auto& line : lines) {
            auto f = Split(line, FieldSep);
            f.resize(6);
            titles.push_back(Wide(f[0]));
            values.push_back(Wide(f[1]));
            icon_names.push_back(f[3]);
        }
        for (size_t i = 0; i < lines.size(); ++i) {
            auto f = Split(lines[i], FieldSep);
            f.resize(6);
            RuiPageRow row{};
            row.title = titles[i].c_str();
            row.value = values[i].empty() ? nullptr : values[i].c_str();
            row.icon = RuiIcon{uint32_t(std::atoi(f[2].c_str())), icon_names[i].empty() ? nullptr : icon_names[i].c_str(),
                               int32_t(std::atoi(f[4].c_str()))};
            row.flags = uint32_t(std::atoi(f[5].c_str()));
            rows.push_back(row);
        }
        lua.set_integer(g_api->set_page_rows(g_page, rows.data(), int32_t(rows.size()), cursor));
        return 1;
    }

    // MateriaLoadoutsNativeUiInfo(title, text) -> RuiResult
    int LuaInfo(const RC::LuaMadeSimple::Lua& lua)
    {
        const std::wstring title = Wide(Take(lua)), text = Wide(Take(lua));
        lua.set_integer(g_api && g_page ? g_api->set_page_info(g_page, title.c_str(), text.c_str()) : RUI_E_STATE);
        return 1;
    }

    // MateriaLoadoutsNativeUiHeader(text) -> RuiResult
    int LuaHeader(const RC::LuaMadeSimple::Lua& lua)
    {
        const std::wstring text = Wide(Take(lua));
        lua.set_integer(g_api && g_page ? g_api->set_page_header(g_page, text.c_str()) : RUI_E_STATE);
        return 1;
    }

    // MateriaLoadoutsNativeUiRowValue(member, text) -> RuiResult. The row's text for that character (any thread).
    int LuaRowValue(const RC::LuaMadeSimple::Lua& lua)
    {
        const int32_t member = lua.get_stack_size() >= 1 && lua.is_integer() ? int32_t(lua.get_integer()) : -1;
        const std::wstring text = Wide(Take(lua));
        lua.set_integer(g_api && g_row ? g_api->set_row_value(g_row, member, text.c_str()) : RUI_E_STATE);
        return 1;
    }

    // MateriaLoadoutsNativeUiChain(member, text) -> RuiResult. The loadout's entry on the gear chain (the curve of
    // weapon, armour and accessory beside the character) for that member (any thread): the game's Materia icon from the
    // item list's image set (Icon_ItemList 2, the orb; turn 1 framed each index) and the loadout's name, no sockets.
    // Empty text removes the entry.
    int LuaChain(const RC::LuaMadeSimple::Lua& lua)
    {
        const int32_t member = lua.get_stack_size() >= 1 && lua.is_integer() ? int32_t(lua.get_integer()) : -1;
        std::wstring text = Wide(Take(lua));
        if (!g_api || !g_row) { lua.set_integer(RUI_E_STATE); return 1; }
        if (text.size() > 63) text.resize(63);
        RuiChainEntry e{};
        e.size = sizeof e;
        e.icon = RuiIcon{RUI_ICON_IMAGE_SET, "Icon_ItemList", 2};
        e.text = text.c_str();
        lua.set_integer(g_api->set_chain_entry(g_row, member, text.empty() ? nullptr : &e));
        return 1;
    }

    // MateriaLoadoutsNativeUiClose() -> RuiResult (on_close then comes as an event)
    int LuaClose(const RC::LuaMadeSimple::Lua& lua)
    {
        lua.set_integer(g_api && g_page ? g_api->close_page(g_page) : RUI_E_STATE);
        return 1;
    }

    // MateriaLoadoutsNativeUiRefreshStats(member) -> RuiResult: the window's own member select (Attributes and the
    // overview's gear rows redraw), with the page open.
    int LuaRefreshStats(const RC::LuaMadeSimple::Lua& lua)
    {
        const int32_t member = lua.get_stack_size() >= 1 && lua.is_integer() ? int32_t(lua.get_integer()) : -1;
        lua.set_integer(g_api ? g_api->refresh_stats(member) : RUI_E_STATE);
        return 1;
    }

    // MateriaLoadoutsNativeUiRefreshOverview() -> RuiResult
    int LuaRefreshOverview(const RC::LuaMadeSimple::Lua& lua)
    {
        lua.set_integer(g_api ? g_api->refresh_overview() : RUI_E_STATE);
        return 1;
    }

    // MateriaLoadoutsNativeUiSwallow("name,name") -> true: keys the page answers itself (at most 8), from the next opening.
    int LuaSwallow(const RC::LuaMadeSimple::Lua& lua)
    {
        g_swallow.clear();
        for (auto& k : Split(Take(lua), ','))
            if (!k.empty() && g_swallow.size() < 8) g_swallow.push_back(k);
        lua.set_bool(true);
        return 1;
    }
}
