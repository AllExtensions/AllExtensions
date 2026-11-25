<#
.SYNOPSIS
    Tests AllExtensions and packs it for upload.

.DESCRIPTION
    Runs the offline tests, checks every addon folder (the files its TOC lists exist, every Lua
    file is listed) and writes dist\AllExtensions-<version>.zip. The version is read from the
    core's TOC. The zip holds one folder per addon: AllExtensions from this repository, and
    each module and integration from the module repositories under modules\. LICENSE.txt and
    CHANGELOG.md go into the AllExtensions folder.

    An addon folder is a folder with a TOC of its own name, at the top of this repository or
    of a module repository (tools\Addons.ps1). The folders under examples\ and tests\ are not
    packed.

.PARAMETER SkipTests
    Pack without running the tests (when Python or lupa is not installed).

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools\Build.ps1
#>
param([switch]$SkipTests)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'Addons.ps1')
$addons = @(Get-Addons $root)

$coreToc = Join-Path $root 'AllExtensions\AllExtensions.toc'
$versionLine = Get-Content -LiteralPath $coreToc -Encoding UTF8 | Where-Object { $_ -match '^## Version:\s*(\S+)\s*$' } | Select-Object -First 1
if (-not $versionLine) { throw "No '## Version:' line in $coreToc" }
$version = ($versionLine -replace '^## Version:\s*', '').Trim()

foreach ($a in $addons) {
    $name = $a.Name
    $addon = $a.Path
    $tocLines = Get-Content -LiteralPath (Join-Path $addon "$name.toc") -Encoding UTF8

    # Every file the TOC lists must be there: a missing one only shows in game as a silent gap.
    $missing = @()
    foreach ($line in $tocLines) {
        $file = $line.Trim()
        if ($file -eq '' -or $file.StartsWith('#')) { continue }
        if (-not (Test-Path -LiteralPath (Join-Path $addon $file))) { $missing += $file }
    }
    if ($missing.Count -gt 0) { throw "The TOC of $name lists files that do not exist: $($missing -join ', ')" }

    # ...and every Lua file in the folder should be listed, or it never loads.
    $listed = $tocLines | ForEach-Object { $_.Trim().ToLower() }
    $unlisted = Get-ChildItem -LiteralPath $addon -Recurse -File -Filter '*.lua' |
        ForEach-Object { $_.FullName.Substring($addon.Length + 1) } |
        Where-Object { $listed -notcontains $_.ToLower() }
    if ($unlisted) { throw "Lua files the TOC of $name does not list: $($unlisted -join ', ')" }

    # A module is loaded by the core, never by the game itself.
    if ($name -ne 'AllExtensions' -and -not ($tocLines -match '^## LoadOnDemand:\s*1\s*$')) {
        throw "The TOC of $name needs '## LoadOnDemand: 1'."
    }
}

if (-not (Select-String -LiteralPath (Join-Path $root 'CHANGELOG.md') -Pattern ("^## " + [regex]::Escape($version) + "\s*$") -Quiet)) {
    throw "CHANGELOG.md has no section '## $version'."
}

if (-not $SkipTests) {
    & py -3 (Join-Path $root 'tests\run_tests.py')
    if ($LASTEXITCODE -ne 0) { throw 'Tests failed; nothing was packed.' }
}

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$dist = Join-Path $root 'dist'
New-Item -ItemType Directory -Force $dist | Out-Null
$zipPath = Join-Path $dist "AllExtensions-$version.zip"
if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Confirm:$false }

# Entry names are written by hand with forward slashes: Compress-Archive on Windows PowerShell
# writes backslashes, which other unpackers turn into file names instead of folders.
$skip = '\.(bak|orig|tmp|psd|xcf)$|(^|\\)(\.|Thumbs\.db$|desktop\.ini$)'
$entries = @()
foreach ($a in $addons) {
    $name = $a.Name
    $addon = $a.Path
    foreach ($f in Get-ChildItem -LiteralPath $addon -Recurse -File) {
        $rel = $f.FullName.Substring($addon.Length + 1)
        if ($rel -match $skip) { continue }
        $entries += [pscustomobject]@{ Path = $f.FullName; Name = "$name/" + $rel.Replace('\', '/') }
    }
}
$entries += [pscustomobject]@{ Path = (Join-Path $root 'LICENSE');      Name = 'AllExtensions/LICENSE.txt' }
$entries += [pscustomobject]@{ Path = (Join-Path $root 'CHANGELOG.md'); Name = 'AllExtensions/CHANGELOG.md' }

$zip = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($e in $entries) {
        [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
            $zip, $e.Path, $e.Name, [System.IO.Compression.CompressionLevel]::Optimal)
    }
} finally {
    $zip.Dispose()
}

$size = [math]::Round((Get-Item -LiteralPath $zipPath).Length / 1KB)
"AllExtensions ${version}: $($addons.Count) addon folders, $($entries.Count) files, $size KB"
$zipPath
