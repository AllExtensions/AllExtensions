<#
.SYNOPSIS
    Copies AllExtensions into the game's AddOns folder.

.DESCRIPTION
    Makes <AddOns>\AllExtensions an exact copy of the addon folder here: changed files are
    replaced and files that no longer exist here are removed there. Saved settings live in
    the game's WTF folder and are not touched.

    Changed Lua files are picked up by /reload. A first install, a changed TOC or a new file
    needs a full restart of the game.

.PARAMETER AddOns
    The game's AddOns folder.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools\Install.ps1
#>
param([string]$AddOns = 'E:\World of Warcraft\_forever_\Interface\AddOns')

$ErrorActionPreference = 'Stop'

$root   = Split-Path -Parent $PSScriptRoot
$source = Join-Path $root 'AllExtensions'
if (-not (Test-Path -LiteralPath $AddOns -PathType Container)) { throw "No such folder: $AddOns" }
$target = Join-Path $AddOns 'AllExtensions'

# /MIR: mirror. Robocopy's exit codes below 8 mean success (1 = files copied, 0 = nothing to do).
& robocopy $source $target /MIR /NJH /NJS /NDL /NP /NFL /XF *.bak | Out-Null
if ($LASTEXITCODE -ge 8) { throw "robocopy failed with exit code $LASTEXITCODE" }
$global:LASTEXITCODE = 0

$version = ((Get-Content -LiteralPath (Join-Path $target 'AllExtensions.toc')) -match '^## Version:') -replace '^## Version:\s*', ''
$count = (Get-ChildItem -LiteralPath $target -Recurse -File).Count
"AllExtensions $version installed: $count files in $target"
