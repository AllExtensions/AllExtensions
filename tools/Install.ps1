<#
.SYNOPSIS
    Copies AllExtensions and its modules into the game's AddOns folder.

.DESCRIPTION
    Makes <AddOns>\<folder> an exact copy of each addon folder: AllExtensions from this
    repository, its modules and integrations from the module repositories under modules\.
    Changed files are replaced and files that no longer exist here are removed there. Other
    folders in AddOns are left alone, so a
    module from somewhere else stays. Saved settings live in the game's WTF folder and are
    not touched.

    Changed Lua files are picked up by /reload. A first install, a new folder, a changed TOC
    or a new file needs a full restart of the game.

.PARAMETER AddOns
    The game's AddOns folder.

.PARAMETER Examples
    Also installs the example module and integration from examples\.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools\Install.ps1
#>
param(
    [string]$AddOns = 'E:\World of Warcraft\_forever_\Interface\AddOns',
    [switch]$Examples
)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'Addons.ps1')
if (-not (Test-Path -LiteralPath $AddOns -PathType Container)) { throw "No such folder: $AddOns" }

$places = @(Get-AddonPlaces $root)
if ($Examples) { $places += (Join-Path $root 'examples') }

$count = 0
$installed = @()
foreach ($place in $places) {
    foreach ($name in (Get-AddonFolders $place)) {
        $target = Join-Path $AddOns $name
        # /MIR: mirror. Robocopy's exit codes below 8 mean success (1 = files copied, 0 = nothing to do).
        & robocopy (Join-Path $place $name) $target /MIR /NJH /NJS /NDL /NP /NFL /XF *.bak | Out-Null
        if ($LASTEXITCODE -ge 8) { throw "robocopy failed for $name with exit code $LASTEXITCODE" }
        $count += (Get-ChildItem -LiteralPath $target -Recurse -File).Count
        $installed += $name
    }
}
$global:LASTEXITCODE = 0

$toc = Join-Path $AddOns 'AllExtensions\AllExtensions.toc'
$version = ((Get-Content -LiteralPath $toc) -match '^## Version:') -replace '^## Version:\s*', ''
"AllExtensions $version installed: $($installed.Count) folders, $count files in $AddOns"
$installed | ForEach-Object { "  $_" }
