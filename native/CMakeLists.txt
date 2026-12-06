cmake_minimum_required(VERSION 3.22)
# Materia Loadouts Native, built against the installed UE4SS v3.0.1 (c0a8d4c) interface. Use Build.ps1.
set(TARGET MateriaLoadoutsNative)
project(${TARGET} LANGUAGES CXX)

# RebirthUI: this mod's own copy of the framework library (RUI_ROOT, the framework checkout; Build.ps1), as library
# version 1.2.9 (framework page-fixes-9 fa336aa, on 97ee06a and acdcb2c: the empty socket's cursor ring whichever way
# the cursor arrives, from the socket's own Blueprint hover/unhover events, and the socket's button made unfocusable so
# Up after a game list keeps the row lit, so this copy wins the election over an
# older copy another mod carries; release DLL for 1.0.0), built with the DLL CRT.
if(NOT EXISTS "${RUI_ROOT}/include/rebirth_ui.h")
    message(FATAL_ERROR "RUI_ROOT must name a RebirthUI checkout; use Build.ps1")
endif()
set(RUI_SOURCES
    ${RUI_ROOT}/src/rui_connect.cpp ${RUI_ROOT}/src/rui_impl.cpp ${RUI_ROOT}/src/rui_hooks.cpp
    ${RUI_ROOT}/src/rui_screen.cpp ${RUI_ROOT}/src/rui_left.cpp ${RUI_ROOT}/src/rui_chain.cpp
    ${RUI_ROOT}/src/rui_probe.cpp ${RUI_ROOT}/src/rui_build.cpp ${RUI_ROOT}/src/rui_sites.cpp
    ${RUI_ROOT}/src/rui_game.cpp ${RUI_ROOT}/src/rui_page.cpp ${RUI_ROOT}/src/rui_names.cpp
    ${RUI_ROOT}/src/rui_game_install.cpp)
add_library(rebirth_ui_ml STATIC ${RUI_SOURCES})
set_property(TARGET rebirth_ui_ml PROPERTY MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>DLL")
target_compile_features(rebirth_ui_ml PRIVATE cxx_std_17)
target_include_directories(rebirth_ui_ml PUBLIC ${RUI_ROOT}/include PRIVATE ${RUI_ROOT}/src)
target_compile_definitions(rebirth_ui_ml PRIVATE RUI_LIB_MAJOR=1 RUI_LIB_MINOR=2 RUI_LIB_PATCH=9)
target_compile_options(rebirth_ui_ml PRIVATE /W4 /permissive-)

add_library(${TARGET} SHARED "src/dllmain.cpp")
target_compile_features(${TARGET} PRIVATE cxx_std_23)
set_property(TARGET ${TARGET} PROPERTY MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>DLL")
target_compile_definitions(${TARGET} PRIVATE
    UE_GAME UE_BUILD_SHIPPING PLATFORM_WINDOWS PLATFORM_MICROSOFT
    OVERRIDE_PLATFORM_HEADER_NAME=Windows UBT_COMPILED_PLATFORM=Win64
    UNICODE _UNICODE NOMINMAX)
if(NOT EXISTS "${INSTALLED_INTERFACE}/UE4SS/include/Mod/CppUserModBase.hpp")
    message(FATAL_ERROR "The installed c0a8d4c mod interface is required; use Build.ps1")
endif()
target_include_directories(${TARGET} BEFORE PRIVATE
    "${INSTALLED_INTERFACE}/UE4SS/include"
    "${INSTALLED_INTERFACE}/deps/first/String/include")
target_include_directories(${TARGET} PRIVATE
    "${UE4SS_SOURCE}/UE4SS/include"
    "${UE4SS_SOURCE}/deps/first/LuaMadeSimple/include"
    "${UE4SS_SOURCE}/deps/first/LuaRaw/include"
    "${UE4SS_SOURCE}/deps/first/File/include"
    "${UE4SS_SOURCE}/deps/first/DynamicOutput/include"
    "${UE4SS_SOURCE}/deps/first/Input/include"
    "${UE4SS_SOURCE}/deps/first/Helpers/include"
    "${UE4SS_SOURCE}/deps/first/Function/include"
    "${UE4SS_SOURCE}/deps/first/Constructs/include"
    "${UE4SS_SOURCE}/deps/first/ASMHelper/include"
    "${ZYDIS_SOURCE}/include"
    "${ZYDIS_SOURCE}/dependencies/zycore/include"
    "${IMGUI_SOURCE}"
    "${IMGUI_TEXT_EDIT_SOURCE}"
    "${UEPSEUDO_SOURCE}/include"
    "${UEPSEUDO_SOURCE}/generated_include"
    "${UEPSEUDO_SOURCE}/include/Unreal"
    "${UEPSEUDO_SOURCE}/include/Unreal/Core")
target_link_libraries(${TARGET} PRIVATE rebirth_ui_ml "${UE4SS_IMPORT_LIB}")
set_target_properties(${TARGET} PROPERTIES OUTPUT_NAME "main")

# Offline check of the snapshot writer against tools/sav_snapshot.py (tests/native_snapshot.py); not shipped.
add_executable(snapshot_test "test/snapshot_test.cpp")
target_compile_features(snapshot_test PRIVATE cxx_std_23)
target_compile_definitions(snapshot_test PRIVATE NOMINMAX)

add_executable(clipboard_test "test/clipboard_test.cpp")
target_compile_features(clipboard_test PRIVATE cxx_std_23)
target_compile_definitions(clipboard_test PRIVATE NOMINMAX)
target_link_libraries(clipboard_test PRIVATE user32)
