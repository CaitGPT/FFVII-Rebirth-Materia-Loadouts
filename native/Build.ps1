param(
    [string]$BuildDirectory = (Join-Path (Split-Path $PSScriptRoot -Parent) 'build\native'),
    [string]$Source = $PSScriptRoot,
    # Build and run only the offline tests (no UE4SS or RebirthUI needed, only CMake and MSVC).
    [switch]$TestsOnly,
    # With -TestsOnly: game exes (ff7rebirth_.exe, any build) to run the helper's code search on, read from disk.
    [string[]]$GameExe = @()
)
# Builds Materia Loadouts Native against pinned UE4SS v3.0.1 (c0a8d4c) sources and an import library for the UE4SS.dll you run.
# The machine's paths come from tools\build-config.local.json (not in git):
#   cmake              CMake that can drive Visual Studio 2022's C++ build tools
#   python             a Python that can run the interface script below
#   ue4ssWork          a folder with official-ue4ss-v3.0.1\ (RE-UE4SS template, UEPseudo, header deps) and BenchSlot2OfficialNoOp\UE4SS.lib
#   telemetryExporter  a folder with Prepare-InstalledUe4ssInterface.py, which extracts the installed build's mod interface
#   rebirthUi          optional: a checkout of https://github.com/CaitGPT/RebirthUI at the tag this mod carries
#                      (v1.3.1, matching RUI_LIB_PATCH in CMakeLists.txt; default Documents\RebirthUI); the build
#                      prints its tag and warns when it is anything else
# The output is build\native\Release\main.dll, which the release puts in ue4ss\MateriaLoadoutsNative\dlls\.
$ErrorActionPreference = 'Stop'
$configPath = Join-Path (Split-Path $PSScriptRoot -Parent) 'tools\build-config.local.json'
if (-not (Test-Path -LiteralPath $configPath)) { throw "Missing $configPath; see the comments at the top of this script." }
$config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
(Get-Process -Id $PID).PriorityClass = 'BelowNormal'   # the game may be running
if ($TestsOnly) {
    $testDirectory = Join-Path $BuildDirectory 'tests'
    & $config.cmake -S $Source -B $testDirectory -G 'Visual Studio 17 2022' -A x64 '-DML_TESTS_ONLY=ON'
    if ($LASTEXITCODE -ne 0) { throw "CMake configure failed with exit code $LASTEXITCODE" }
    & $config.cmake --build $testDirectory --config Release
    if ($LASTEXITCODE -ne 0) { throw "CMake build failed with exit code $LASTEXITCODE" }
    if ($GameExe.Count) {
        & (Join-Path $testDirectory 'Release\sites_test.exe') @GameExe
        if ($LASTEXITCODE -ne 0) { throw "sites_test failed on at least one exe ($LASTEXITCODE failures)" }
    }
    return
}
$work = $config.ue4ssWork
$sourceRoot = "$work\official-ue4ss-v3.0.1\UE4SSCPPTemplate\RE-UE4SS"
New-Item -ItemType Directory -Force $BuildDirectory | Out-Null
$interfaceRoot = Join-Path $BuildDirectory 'installed-interface'
$rui = if ($config.PSObject.Properties.Name -contains 'rebirthUi') { $config.rebirthUi } else { Join-Path $env:USERPROFILE 'Documents\RebirthUI' }
if (-not (Test-Path -LiteralPath (Join-Path $rui 'include\rebirth_ui.h'))) { throw "RebirthUI not found at $rui (set rebirthUi in $configPath)" }
$ruiCommit = & git -C $rui rev-parse --short HEAD
$ruiDirty = & git -C $rui status --porcelain
$ruiTag = & git -C $rui describe --tags --exact-match 2>$null
Write-Host "RebirthUI: $rui at $ruiCommit $(if ($ruiTag) { $ruiTag } else { '(no tag)' })$(if ($ruiDirty) { ' (uncommitted changes)' })"
if ($ruiTag -ne 'v1.3.1' -or $ruiDirty) { Write-Warning 'RebirthUI is not a clean v1.3.1 checkout: fine for development, not for a release.' }
& $config.python (Join-Path $config.telemetryExporter 'Prepare-InstalledUe4ssInterface.py') $sourceRoot $interfaceRoot
if ($LASTEXITCODE -ne 0) { throw 'Could not prepare the pinned installed-build interface.' }
& $config.cmake -S $Source -B $BuildDirectory -G 'Visual Studio 17 2022' -A x64 `
    "-DINSTALLED_INTERFACE=$interfaceRoot" `
    "-DUE4SS_SOURCE=$sourceRoot" `
    "-DUEPSEUDO_SOURCE=$work\official-ue4ss-v3.0.1\UEPseudo-authenticated" `
    "-DIMGUI_SOURCE=$work\official-ue4ss-v3.0.1\header-deps\imgui" `
    "-DIMGUI_TEXT_EDIT_SOURCE=$work\official-ue4ss-v3.0.1\header-deps\ImGuiColorTextEdit" `
    "-DZYDIS_SOURCE=$sourceRoot/../../header-deps/zydis-v4.1.0" `
    "-DUE4SS_IMPORT_LIB=$work\BenchSlot2OfficialNoOp\UE4SS.lib" `
    "-DRUI_ROOT=$($rui -replace '\\', '/')"
if ($LASTEXITCODE -ne 0) { throw "CMake configure failed with exit code $LASTEXITCODE" }
& $config.cmake --build $BuildDirectory --config Release -- /m
if ($LASTEXITCODE -ne 0) { throw "CMake build failed with exit code $LASTEXITCODE" }
$dll = Join-Path $BuildDirectory 'Release\main.dll'
if (-not (Test-Path -LiteralPath $dll)) { throw "Build did not produce $dll" }
Get-FileHash -Algorithm SHA256 -LiteralPath $dll
