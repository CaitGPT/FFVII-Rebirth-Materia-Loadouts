param(
    [ValidateSet('Install', 'Uninstall', 'Status')] [string]$Mode = 'Status',
    [string]$Game = 'D:\Epic Games\FinalFantasyVIIRebirth',
    [string]$NativeDll = (Join-Path (Split-Path $PSScriptRoot -Parent) 'build\native\Release\main.dll'),
    [switch]$Dev,
    [string]$Backup = 'D:\FF7RebirthModding\Mods\MateriaLoadouts\backups'
)
# Installs Materia Loadouts (Lua) and Materia Loadouts Native (C++) into a game's UE4SS Mods folder.
#   -Mode Install   copies both, adds their mods.txt lines above "Keybinds : 1" (native first), backs mods.txt up first
#   -Mode Uninstall removes the folders and lines (mods.txt backed up first)
#   -Mode Status    shows what is installed and the hashes
#   -Dev            also writes dev.txt (dev probes; never for a release)
# The game must be closed for Install/Uninstall (UE4SS hot reload crashes this game).
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$mods = Join-Path $Game 'End\Binaries\Win64\ue4ss\Mods'
$modsTxt = Join-Path $mods 'mods.txt'
$lua = Join-Path $mods 'MateriaLoadouts'
$cpp = Join-Path $mods 'MateriaLoadoutsNative'
$settings = Join-Path $Game 'End\Mods\MateriaLoadouts'     # the settings and reLink's page for them

function Save-ModsTxt {
    New-Item -ItemType Directory -Force $Backup | Out-Null
    $stamp = (Get-Date).ToUniversalTime().ToString('yyyyMMddTHHmmssZ')
    Copy-Item -LiteralPath $modsTxt (Join-Path $Backup "mods.txt.$stamp")
}
function Write-Lines([string[]]$lines) {
    [System.IO.File]::WriteAllText($modsTxt, ($lines -join "`r`n") + "`r`n", (New-Object System.Text.UTF8Encoding($false)))
}

if ($Mode -ne 'Status' -and (Get-Process ff7rebirth_ -ErrorAction SilentlyContinue)) { throw 'Close the game first.' }

switch ($Mode) {
    'Install' {
        if (-not (Test-Path -LiteralPath $NativeDll)) { throw "Build the native helper first: $NativeDll" }
        Save-ModsTxt
        New-Item -ItemType Directory -Force (Join-Path $lua 'Scripts'), (Join-Path $cpp 'dlls') | Out-Null
        Get-ChildItem -LiteralPath (Join-Path $repo 'ue4ss\MateriaLoadouts\Scripts') -Filter *.lua |
            Copy-Item -Destination (Join-Path $lua 'Scripts') -Force
        Copy-Item -LiteralPath $NativeDll (Join-Path $cpp 'dlls\main.dll') -Force
        New-Item -ItemType Directory -Force $settings | Out-Null
        Copy-Item -LiteralPath (Join-Path $repo 'relink\MateriaLoadouts\reFramework.json') $settings -Force
        $ini = Join-Path $settings 'MateriaLoadouts.ini'
        if (-not (Test-Path -LiteralPath $ini)) { Copy-Item -LiteralPath (Join-Path $repo 'relink\MateriaLoadouts\MateriaLoadouts.ini') $ini }
        $devFile = Join-Path $lua 'dev.txt'
        if ($Dev) { Set-Content -LiteralPath $devFile -Value 'dev' -Encoding ascii } elseif (Test-Path $devFile) { Remove-Item $devFile }
        $lines = @(Get-Content -LiteralPath $modsTxt | Where-Object { $_ -notmatch '^\s*MateriaLoadouts(Native)?\s*:' })
        $at = [Array]::FindIndex([string[]]$lines, [Predicate[string]]{ param($l) $l -match '^\s*Keybinds\s*:' })
        if ($at -lt 0) { $at = $lines.Count }
        $new = @()
        if ($at -gt 0) { $new += $lines[0..($at - 1)] }
        $new += 'MateriaLoadoutsNative : 1', 'MateriaLoadouts : 1'
        if ($at -lt $lines.Count) { $new += $lines[$at..($lines.Count - 1)] }
        Write-Lines $new
        "installed to $mods (dev: $([bool]$Dev))"
    }
    'Uninstall' {
        Save-ModsTxt
        foreach ($d in $lua, $cpp, $settings) { if (Test-Path -LiteralPath $d) { Remove-Item -LiteralPath $d -Recurse -Force } }
        Write-Lines @(Get-Content -LiteralPath $modsTxt | Where-Object { $_ -notmatch '^\s*MateriaLoadouts(Native)?\s*:' })
        'uninstalled'
    }
    'Status' {
        Get-Content -LiteralPath $modsTxt | Where-Object { $_ -match 'MateriaLoadouts' }
        foreach ($f in (Join-Path $cpp 'dlls\main.dll'), (Join-Path $lua 'Scripts\main.lua')) {
            if (Test-Path -LiteralPath $f) { Get-FileHash -Algorithm SHA256 -LiteralPath $f | Select-Object Hash, Path } else { "missing $f" }
        }
        if (Test-Path (Join-Path $lua 'dev.txt')) { 'dev mode ON' }
    }
}
