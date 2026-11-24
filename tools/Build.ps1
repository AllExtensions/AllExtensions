<#
.SYNOPSIS
    Tests AllExtensions and packs it for upload.

.DESCRIPTION
    Runs the offline tests, checks that every file the TOC lists exists, and writes
    dist\AllExtensions-<version>.zip. The version is read from the TOC. The zip holds one
    folder, AllExtensions, with the addon plus LICENSE.txt and CHANGELOG.md.

.PARAMETER SkipTests
    Pack without running the tests (when Python or lupa is not installed).

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools\Build.ps1
#>
param([switch]$SkipTests)

$ErrorActionPreference = 'Stop'

$root  = Split-Path -Parent $PSScriptRoot
$addon = Join-Path $root 'AllExtensions'
$toc   = Join-Path $addon 'AllExtensions.toc'

$tocLines = Get-Content -LiteralPath $toc -Encoding UTF8
$versionLine = $tocLines | Where-Object { $_ -match '^## Version:\s*(\S+)\s*$' } | Select-Object -First 1
if (-not $versionLine) { throw "No '## Version:' line in $toc" }
$version = ($versionLine -replace '^## Version:\s*', '').Trim()

# Every file the TOC lists must be there: a missing one only shows in game as a silent gap.
$missing = @()
foreach ($line in $tocLines) {
    $file = $line.Trim()
    if ($file -eq '' -or $file.StartsWith('#')) { continue }
    if (-not (Test-Path -LiteralPath (Join-Path $addon $file))) { $missing += $file }
}
if ($missing.Count -gt 0) { throw "The TOC lists files that do not exist: $($missing -join ', ')" }

# ...and every Lua file in the folder should be listed, or it never loads.
$listed = $tocLines | ForEach-Object { $_.Trim().ToLower() }
$unlisted = Get-ChildItem -LiteralPath $addon -Recurse -File -Filter '*.lua' |
    ForEach-Object { $_.FullName.Substring($addon.Length + 1) } |
    Where-Object { $listed -notcontains $_.ToLower() }
if ($unlisted) { throw "Lua files the TOC does not list: $($unlisted -join ', ')" }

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
foreach ($f in Get-ChildItem -LiteralPath $addon -Recurse -File) {
    $rel = $f.FullName.Substring($addon.Length + 1)
    if ($rel -match $skip) { continue }
    $entries += [pscustomobject]@{ Path = $f.FullName; Name = 'AllExtensions/' + $rel.Replace('\', '/') }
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
"AllExtensions ${version}: $($entries.Count) files, $size KB"
$zipPath
