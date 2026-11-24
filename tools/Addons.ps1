<#
.SYNOPSIS
    The addon folders of this repository, for the other scripts (dot-source this file).

.DESCRIPTION
    An addon folder is a folder with a TOC of its own name: AllExtensions\AllExtensions.toc,
    AllExtensions_RestedXP\AllExtensions_RestedXP.toc and so on. The ones at the top of the
    repository are what gets installed, packed and released. AllExtensions itself comes first.
#>

function Get-AddonFolders([string]$In) {
    $names = @(Get-ChildItem -LiteralPath $In -Directory |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName ($_.Name + '.toc')) } |
        ForEach-Object { $_.Name } | Sort-Object)
    @($names | Where-Object { $_ -eq 'AllExtensions' }) + @($names | Where-Object { $_ -ne 'AllExtensions' })
}
