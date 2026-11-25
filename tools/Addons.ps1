<#
.SYNOPSIS
    The addon folders of this repository and of its module repositories, for the other
    scripts (dot-source this file).

.DESCRIPTION
    An addon folder is a folder with a TOC of its own name: AllExtensions\AllExtensions.toc,
    AllExtensions_RestedXP\AllExtensions_RestedXP.toc and so on. The core is at the top of
    this repository. Each module has a repository of its own, checked out as a git submodule
    under modules\: the module's folder and the folders of its integrations are at its top.
    These folders are what gets installed and packed. AllExtensions itself comes first.
#>

function Get-AddonFolders([string]$In) {
    $names = @(Get-ChildItem -LiteralPath $In -Directory |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName ($_.Name + '.toc')) } |
        ForEach-Object { $_.Name } | Sort-Object)
    @($names | Where-Object { $_ -eq 'AllExtensions' }) + @($names | Where-Object { $_ -ne 'AllExtensions' })
}

# Where addon folders are taken from: this repository, then each module repository.
function Get-AddonPlaces([string]$Root) {
    $places = @($Root)
    $modules = Join-Path $Root 'modules'
    if (Test-Path -LiteralPath $modules -PathType Container) {
        foreach ($repo in (Get-ChildItem -LiteralPath $modules -Directory | Sort-Object Name)) {
            if (@(Get-AddonFolders $repo.FullName).Count -eq 0) {
                throw "modules\$($repo.Name) has no addon folder. Run: git submodule update --init"
            }
            $places += $repo.FullName
        }
    }
    $places
}

# Every addon folder with its Name and Path, the core first. The game knows a folder by its
# name, so a name may come up only once.
function Get-Addons([string]$Root) {
    $seen = @{}
    foreach ($place in @(Get-AddonPlaces $Root)) {
        foreach ($name in @(Get-AddonFolders $place)) {
            if ($seen.ContainsKey($name)) { throw "Two folders are named ${name}: in $($seen[$name]) and in $place" }
            $seen[$name] = $place
            [pscustomobject]@{ Name = $name; Path = (Join-Path $place $name) }
        }
    }
}
