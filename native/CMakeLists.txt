cmake_minimum_required(VERSION 3.22)
# Materia Loadouts Native, built against the installed UE4SS v3.0.1 (c0a8d4c) interface. Use Build.ps1.
set(TARGET MateriaLoadoutsNative)
project(${TARGET} LANGUAGES CXX)

# The address map library (third_party/rebirth_addr, MIT), in its own namespace.
set(ML_ADDR_SOURCES third_party/rebirth_addr/rebirth_addr.cpp)
set(ML_ADDR_DEFINES REBIRTH_ADDR_NAMESPACE=ml_addr NOMINMAX)

# The code search on its own, with no UE4SS or RebirthUI: -DML_TESTS_ONLY=ON builds test/sites_test.cpp (run on exe
# files) and the snapshot, clipboard and option-save language tests only.
option(ML_TESTS_ONLY "Build only the offline tests" OFF)
if(ML_TESTS_ONLY)
    add_executable(sites_test test/sites_test.cpp ${ML_ADDR_SOURCES})
    target_compile_features(sites_test PRIVATE cxx_std_17)
    target_compile_definitions(sites_test PRIVATE ${ML_ADDR_DEFINES})
    target_include_directories(sites_test PRIVATE third_party/rebirth_addr)
    add_executable(snapshot_test "test/snapshot_test.cpp")
    target_compile_features(snapshot_test PRIVATE cxx_std_23)
    target_compile_definitions(snapshot_test PRIVATE NOMINMAX)
    add_executable(clipboard_test "test/clipboard_test.cpp")
    target_compile_features(clipboard_test PRIVATE cxx_std_23)
    target_compile_definitions(clipboard_test PRIVATE NOMINMAX)
    target_link_libraries(clipboard_test PRIVATE user32)
    add_executable(language_test "test/language_test.cpp")
    target_compile_features(language_test PRIVATE cxx_std_23)
    target_compile_definitions(language_test PRIVATE NOMINMAX UNICODE _UNICODE)
    target_link_libraries(language_test PRIVATE shell32 ole32)
    add_executable(tables_test "test/tables_test.cpp")
    target_compile_features(tables_test PRIVATE cxx_std_23)
    target_compile_definitions(tables_test PRIVATE NOMINMAX)
    return()
endif()

# RebirthUI: this mod's own copy of the framework library (RUI_ROOT, a checkout of github.com/CaitGPT/RebirthUI at
# tag v1.3.1; Build.ps1), as library version 1.3.1: it finds the game's code by name on any build (its own copy of the
# address map library, namespace rui_addr), so this copy wins the election over an older copy another mod carries.
# Built with the DLL CRT.
if(NOT EXISTS "${RUI_ROOT}/include/rebirth_ui.h")
    message(FATAL_ERROR "RUI_ROOT must name a RebirthUI checkout; use Build.ps1")
endif()
set(RUI_SOURCES
    ${RUI_ROOT}/src/rui_connect.cpp ${RUI_ROOT}/src/rui_impl.cpp ${RUI_ROOT}/src/rui_hooks.cpp
    ${RUI_ROOT}/src/rui_screen.cpp ${RUI_ROOT}/src/rui_left.cpp ${RUI_ROOT}/src/rui_chain.cpp
    ${RUI_ROOT}/src/rui_probe.cpp ${RUI_ROOT}/src/rui_build.cpp ${RUI_ROOT}/src/rui_sites.cpp
    ${RUI_ROOT}/src/rui_game.cpp ${RUI_ROOT}/src/rui_page.cpp ${RUI_ROOT}/src/rui_names.cpp
    ${RUI_ROOT}/src/rui_x64.cpp ${RUI_ROOT}/src/rui_resolve.cpp ${RUI_ROOT}/src/rui_resolve_names.cpp
    ${RUI_ROOT}/src/rui_layout.cpp ${RUI_ROOT}/src/rui_addr.cpp ${RUI_ROOT}/src/rui_game_install.cpp)
add_library(rebirth_ui_ml STATIC ${RUI_SOURCES})
set_property(TARGET rebirth_ui_ml PROPERTY MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>DLL")
target_compile_features(rebirth_ui_ml PRIVATE cxx_std_17)
target_include_directories(rebirth_ui_ml PUBLIC ${RUI_ROOT}/include PRIVATE ${RUI_ROOT}/src)
target_compile_definitions(rebirth_ui_ml PRIVATE RUI_LIB_MAJOR=1 RUI_LIB_MINOR=3 RUI_LIB_PATCH=1)
target_compile_options(rebirth_ui_ml PRIVATE /W4 /permissive-)

add_library(${TARGET} SHARED "src/dllmain.cpp" ${ML_ADDR_SOURCES})
target_compile_definitions(${TARGET} PRIVATE ${ML_ADDR_DEFINES})
target_include_directories(${TARGET} PRIVATE third_party/rebirth_addr)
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
