<#
.SYNOPSIS
    Releases a new version of AllExtensions: changelog, version, tag, CurseForge upload, push.

.DESCRIPTION
    Branches: develop is where work and pull requests land; main holds released code only.
    A release runs from develop (or from a hotfix/* branch cut from main) and goes in two runs:

    1. First run, no "## <version>" section in CHANGELOG.md yet: the script writes a draft
       section from the commit subjects since the last release and stops. Rewrite the draft
       for players (docs\WRITING.md) and delete its draft comment line.
    2. Second run: checks the branch, the remote, the module repositories and the token, sets
       "## Version:" in the core's TOC, runs tools\Build.ps1 (tests and zip), asks to go on,
       then commits "[<seedling emoji>] release: <version>",
       moves main to it, tags v<version>, uploads the zip to CurseForge and pushes main, the
       branch and the tag to origin.

    A beta or alpha version (1.2.0-beta.1) is tagged on develop and main does not move.
    A hotfix release is merged back into develop afterwards.

    Each module has a repository of its own, a git submodule under modules\, and its own
    version. The download holds the commit of each module that this repository records. The
    script stops when a module repository has uncommitted changes, is at another commit than
    the recorded one, or when that commit is not on the module's remote yet.

    If the upload or the push fails, fix the cause and run the same command again: the script
    finds its own tag, skips the steps already done and does not upload the file twice.

    The CurseForge project comes from "## X-Curse-Project-ID:" in the TOC. The API token comes
    from the CF_API_TOKEN environment variable, or from the "env" block of
    settings.local.json. Create one at https://authors.curseforge.com/#/settings/api-tokens.

.PARAMETER Version
    The new version, such as 1.1.0 or 1.2.0-beta.1, or major, minor or patch to raise the last
    released version.

.PARAMETER DryRun
    Runs every check and the build, then stops. Commits, tags, uploads and pushes nothing,
    and puts the core's TOC back.

.PARAMETER Yes
    Does not ask before committing and uploading.

.PARAMETER GitHubRelease
    Also creates a GitHub release with the zip and the changelog section (needs gh).

.PARAMETER GameVersion
    CurseForge game version name to upload for, such as 1.60.1. By default it is worked out
    from "## Interface:" in the TOC.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools\Release.ps1 -Version minor
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools\Release.ps1 -Version 1.1.0 -DryRun
#>
param(
    [Parameter(Mandatory = $true)][string]$Version,
    [switch]$DryRun,
    [switch]$Yes,
    [switch]$GitHubRelease,
    [string]$GameVersion
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$root      = Split-Path -Parent $PSScriptRoot
$tocPath   = Join-Path $root 'AllExtensions\AllExtensions.toc'
$clPath    = Join-Path $root 'CHANGELOG.md'
$tocRel    = 'AllExtensions/AllExtensions.toc'
$clRel     = 'CHANGELOG.md'
# The TOCs this repository holds: the core's. A module keeps its own version, set in its own
# repository under modules\.
. (Join-Path $PSScriptRoot 'Addons.ps1')
$tocRels   = @(Get-AddonFolders $root | ForEach-Object { "$_/$_.toc" })
$remote    = 'origin'
$cfSite    = if ($env:AE_CURSEFORGE_SITE) { $env:AE_CURSEFORGE_SITE } else { 'https://wow.curseforge.com' }  # override: tests only
$draftMark = '<!-- draft:'
# The release commit prefix: the seedling emoji, U+1F331. Built from its code point: Windows PowerShell reads a script
# without a BOM as ANSI and would garble the character written out.
$seedling  = [char]::ConvertFromUtf32(0x1F331)
$utf8      = [System.Text.UTF8Encoding]::new($false)

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    $env:PATH = 'C:\Program Files\Git\cmd;' + $env:PATH
}

function Invoke-Git {
    $out = & git -C $root @args
    if ($LASTEXITCODE -ne 0) { throw "git $($args -join ' ') failed (exit code $LASTEXITCODE)." }
    $out
}

function Test-Git {
    # Windows PowerShell turns redirected stderr of a native command into an error under 'Stop'.
    $ErrorActionPreference = 'Continue'
    & git -C $root @args *> $null
    $LASTEXITCODE -eq 0
}

function Write-Step([string]$text) { Write-Host "==> $text" -ForegroundColor Cyan }

function Read-Text([string]$path) { [System.IO.File]::ReadAllText($path, $utf8) }
function Write-Text([string]$path, [string]$text) { [System.IO.File]::WriteAllText($path, $text, $utf8) }

# --- branch and working tree ----------------------------------------------------------

$branch = (Invoke-Git rev-parse --abbrev-ref HEAD) | Select-Object -First 1
$isHotfix = $branch -like 'hotfix/*'
if ($branch -ne 'develop' -and -not $isHotfix) {
    throw "Release from develop or a hotfix/* branch, not '$branch'."
}

# The download packs what is checked out under modules\. That has to be the commit of each
# module that this repository records, and the commit has to be on the module's remote.
if (Test-Path -LiteralPath (Join-Path $root '.gitmodules')) {
    $modulePaths = @(Invoke-Git config --file .gitmodules --get-regexp '^submodule\..*\.path$' |
        ForEach-Object { ($_ -split '\s+', 2)[1] })
    foreach ($path in $modulePaths) {
        $full = Join-Path $root $path
        if (-not (Test-Path -LiteralPath (Join-Path $full '.git'))) {
            throw "$path is not checked out. Run: git submodule update --init"
        }
        if (@(& git -C $full status --porcelain --untracked-files=all).Count -gt 0) {
            throw "$path has uncommitted changes. Commit them in that repository first."
        }
        $recorded = ((Invoke-Git ls-tree HEAD -- $path) -split '\s+')[2]
        $there    = (& git -C $full rev-parse HEAD) | Select-Object -First 1
        if ($recorded -ne $there) {
            throw "$path is at commit $($there.Substring(0, 7)), but this repository records $($recorded.Substring(0, 7)). Commit the module's new commit here, or run: git submodule update"
        }
        & git -C $full fetch --quiet
        if ($LASTEXITCODE -ne 0) { throw "git fetch failed in $path (exit code $LASTEXITCODE)." }
        if (@(& git -C $full branch -r --contains HEAD).Count -eq 0) {
            throw "Commit $($there.Substring(0, 7)) of $path is not on its remote. Push that repository first."
        }
    }
}

# Only the files a release changes may be modified (the changelog and the TOCs); anything else
# would end up in the zip without being in the commit.
$dirty = @(Invoke-Git status --porcelain --untracked-files=all | ForEach-Object { $_.Substring(3).Trim('"') } |
    Where-Object { $tocRels -notcontains $_ -and $_ -ne $clRel })
if ($dirty.Count -gt 0) {
    throw "Commit or stash these first: $($dirty -join ', ')"
}
# ...and a TOC only in its version line.
$versionLine = '(?m)^## Version:[ \t]*\S+'
foreach ($rel in $tocRels) {
    $headToc = (Invoke-Git show "HEAD:$rel") -join "`n"
    $workToc = (Read-Text (Join-Path $root $rel)) -replace "`r", ''
    if (($headToc.TrimEnd() -replace $versionLine, '') -ne ($workToc.TrimEnd() -replace $versionLine, '')) {
        throw "$rel has changes besides its version line. Commit or stash them first."
    }
}

Write-Step "Fetching $remote"
Invoke-Git fetch $remote --tags --prune --quiet

foreach ($b in @($branch, 'main')) {
    if (Test-Git rev-parse --verify --quiet "refs/remotes/$remote/$b") {
        $behind = [int]((Invoke-Git rev-list --count "$b..$remote/$b") | Select-Object -First 1)
        if ($behind -gt 0) { throw "$b is $behind commit(s) behind $remote/$b. Pull first." }
    }
}

# --- version --------------------------------------------------------------------------

$stableTags = @(Invoke-Git tag --list 'v*' --sort=-v:refname | Where-Object { $_ -match '^v\d+\.\d+\.\d+$' })
$lastStable = if ($stableTags.Count -gt 0) { $stableTags[0] } else { $null }

if ($Version -in @('major', 'minor', 'patch')) {
    if (-not $lastStable) { throw "No v<x.y.z> tag yet, so '$Version' has nothing to raise. Give the version." }
    $p = [int[]]($lastStable.Substring(1).Split('.'))
    switch ($Version) {
        'major' { $p = @(($p[0] + 1), 0, 0) }
        'minor' { $p = @($p[0], ($p[1] + 1), 0) }
        'patch' { $p = @($p[0], $p[1], ($p[2] + 1)) }
    }
    $Version = $p -join '.'
}
if ($Version -notmatch '^\d+\.\d+\.\d+(-(alpha|beta)(\.\d+)?)?$') {
    throw "'$Version' is not a version like 1.2.0 or 1.2.0-beta.1."
}
$releaseType = if ($Version -match '-alpha') { 'alpha' } elseif ($Version -match '-beta') { 'beta' } else { 'release' }
$isStable = $releaseType -eq 'release'
if ($isHotfix -and -not $isStable) { throw 'A hotfix release must be a full release, not a beta or alpha.' }

$tag = "v$Version"
if (Test-Git ls-remote --exit-code --tags $remote "refs/tags/$tag") {
    throw "$tag is already on $remote."
}

# A local tag that is not on the remote yet is a release this script started and did not finish.
$resume = $false
if (Test-Git rev-parse --verify --quiet "refs/tags/$tag") {
    $tagCommit = (Invoke-Git rev-parse "$tag^{commit}") | Select-Object -First 1
    $head      = (Invoke-Git rev-parse HEAD) | Select-Object -First 1
    if ($tagCommit -ne $head) { throw "A local tag $tag exists but does not point at HEAD. Delete it or check out its commit." }
    $resume = $true
    Write-Step "$tag exists locally and is not on $remote yet: finishing that release"
}

# Stable notes cover everything since the last stable release; a beta, since the last tag of any kind.
$allTags = @(Invoke-Git tag --list 'v*' --sort=-v:refname | Where-Object { $_ -ne $tag })
$since = if ($isStable) { $lastStable } elseif ($allTags.Count -gt 0) { $allTags[0] } else { $null }
if ($since -eq $tag) { $since = $null }

# --- changelog ------------------------------------------------------------------------

function Get-ChangelogSection([string]$text, [string]$ver) {
    $m = [regex]::Match($text, '(?ms)^## ' + [regex]::Escape($ver) + '[ \t]*\r?\n(.*?)(?=^## |\z)')
    if ($m.Success) { $m.Groups[1].Value.Trim() } else { $null }
}

function New-ChangelogDraft([string]$ver, [string]$from) {
    $range = if ($from) { "$from..HEAD" } else { 'HEAD' }
    $names = @{ rxp = 'RestedXP'; almanac = 'Almanac'; qol = 'Quality of Life'; ui = 'Window'; wording = 'Wording' }
    $internal = @('docs', 'tests', 'tools', 'repo', 'release', 'ci')
    $lines = @(); $left = @()
    $subjects = @(Invoke-Git log --no-merges --reverse '--format=%s' $range)
    # A module's commits are in its own repository, not in this log: take the commits each
    # module moved through since then.
    if ($from) {
        $moved = @(Invoke-Git diff --submodule=log $from HEAD -- modules |
            ForEach-Object { if ($_ -match '^  > (.+)$') { $Matches[1] } })
        [array]::Reverse($moved)
        $subjects += $moved
    }
    foreach ($s in $subjects) {
        if ($s -match '^(?:\[[^\]]*\]\s*)?([a-z0-9-]+):\s*(.+)$') {
            $scope = $Matches[1]; $summary = $Matches[2]
            if ($internal -contains $scope) { $left += $s; continue }
            $name = if ($names.ContainsKey($scope)) { $names[$scope] } else { $scope }
            $lines += "- **$name.** $summary"
        } else {
            $lines += "- $s"
        }
    }
    if ($lines.Count -eq 0) { $lines = @('- (no player-facing commits found)') }
    $out = @("## $ver", '', "$draftMark rewrite for players (docs/WRITING.md), then delete this line -->") + $lines
    if ($left.Count -gt 0) { $out += @('', "<!-- left out as internal: $($left -join '; ') -->") }
    ($out -join "`n") + "`n"
}

$changelog = Read-Text $clPath
$notes = Get-ChangelogSection $changelog $Version
if ($null -eq $notes) {
    $draft = New-ChangelogDraft $Version $since
    Write-Step "CHANGELOG.md has no '## $Version' section. Draft from the commits since $(if ($since) { $since } else { 'the start' }):"
    Write-Host ''
    Write-Host $draft
    if ($DryRun) { Write-Host 'Dry run: CHANGELOG.md was not changed.'; exit 0 }
    $m = [regex]::Match($changelog, '(?m)^## ')
    $changelog = if ($m.Success) { $changelog.Insert($m.Index, $draft + "`n") } else { $changelog.TrimEnd() + "`n`n" + $draft }
    Write-Text $clPath $changelog
    Write-Host "Written to CHANGELOG.md. Rewrite it for players, delete the draft line, then run this command again."
    exit 0
}
if ($notes.Contains($draftMark)) {
    throw "The '## $Version' section in CHANGELOG.md is still a draft. Rewrite it and delete the '$draftMark' line."
}
if ($notes -match '<!--') {
    throw "The '## $Version' section in CHANGELOG.md still has an HTML comment. Delete it; CurseForge would show it."
}

# --- CurseForge: project, token, game version -----------------------------------------

$toc = Read-Text $tocPath
$projectId = [regex]::Match($toc, '(?m)^## X-Curse-Project-ID:\s*(\d+)\s*$').Groups[1].Value
if (-not $projectId) { throw "Add '## X-Curse-Project-ID: <id>' to the TOC. The id is under About Project on the CurseForge page." }

$token = if ($env:CF_API_TOKEN) { $env:CF_API_TOKEN } else { $env:CF_API_KEY }
if (-not $token) {
    $local = Join-Path $root 'settings.local.json'
    if (Test-Path -LiteralPath $local) {
        $cfg = Get-Content -LiteralPath $local -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($cfg.env -and $cfg.env.CF_API_TOKEN) { $token = $cfg.env.CF_API_TOKEN }
    }
}
if (-not $token) { throw 'No CurseForge token: set CF_API_TOKEN, or add it to the env block of settings.local.json.' }

function Get-VersionTypeId([int]$interface) {
    switch -Regex ("$interface") {
        '^11\d{3}$' { return 67408 }   # Classic Era
        '^16\d{3}$' { return 88568 }   # Forever
        '^20\d{3}$' { return 73246 }   # Burning Crusade Classic
        '^30\d{3}$' { return 73713 }   # Wrath Classic
        '^40\d{3}$' { return 77522 }   # Cataclysm Classic
        '^50\d{3}$' { return 79434 }   # Mists Classic
        '^380\d{2}$' { return 81212 }  # Titan
        default { return 517 }         # Retail
    }
}

Write-Step 'Reading CurseForge game versions'
try {
    $cfVersions = Invoke-RestMethod -Uri "$cfSite/api/game/wow/versions" -Headers @{ 'X-Api-Token' = $token }
} catch {
    throw "CurseForge refused the version list request (is the token right?): $($_.Exception.Message)"
}

$interfaces = @([regex]::Match($toc, '(?m)^## Interface:\s*(.+?)\s*$').Groups[1].Value.Split(',') |
    ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^\d{5,6}$' })
if ($interfaces.Count -eq 0) { throw 'No "## Interface:" line in the TOC.' }

$gameVersions = @()
foreach ($i in $interfaces) {
    $typeId = Get-VersionTypeId ([int]$i)
    $ofType = @($cfVersions | Where-Object { $_.gameVersionTypeID -eq $typeId })
    $want = if ($GameVersion) { $GameVersion } else {
        '{0}.{1}.{2}' -f [int]$i.Substring(0, $i.Length - 4), [int]$i.Substring($i.Length - 4, 2), [int]$i.Substring($i.Length - 2)
    }
    $match = $ofType | Where-Object { $_.name -eq $want } | Select-Object -First 1
    if (-not $match) {
        if ($GameVersion) { throw "CurseForge has no game version '$GameVersion' for interface $i." }
        # Same fallback as the BigWigs packager: the newest version below, else the newest of the type.
        $below = @($ofType | Where-Object { try { [version]$_.name -lt [version]$want } catch { $false } })
        $match = (@(if ($below.Count) { $below } else { $ofType }) | Sort-Object id -Descending | Select-Object -First 1)
        if (-not $match) { throw "CurseForge lists no game version of type $typeId for interface $i." }
        Write-Warning "CurseForge has no game version $want; using $($match.name). Pass -GameVersion to choose."
    }
    if ($gameVersions.id -notcontains $match.id) { $gameVersions += $match }
}

# --- build ----------------------------------------------------------------------------

# The core's TOC gets the version. $tocBefore keeps what to put back if the release stops.
$tocBefore = @{}
foreach ($rel in $tocRels) {
    $path = Join-Path $root $rel
    $old = Read-Text $path
    $new = [regex]::Replace($old, $versionLine, "## Version: $Version")
    if ($new -ne $old) {
        if ($resume) { throw "The version in $rel is not $Version, but $tag already exists. Check out the tagged commit." }
        Write-Text $path $new
        $tocBefore[$path] = $old
    }
}
function Restore-Tocs {
    foreach ($path in $tocBefore.Keys) { Write-Text $path $tocBefore[$path] }
}

$zip = Join-Path $root "dist\AllExtensions-$Version.zip"
try {
    Write-Step 'Building (tests and zip)'
    & (Join-Path $PSScriptRoot 'Build.ps1') | Out-Host
} catch {
    Restore-Tocs
    throw
}
if (-not (Test-Path -LiteralPath $zip)) { throw "The build did not write $zip." }

# --- summary --------------------------------------------------------------------------

$range = if ($since) { "$since..HEAD" } else { 'HEAD' }
$commitCount = @(Invoke-Git log --no-merges --format=%h $range).Count
$sizeKb = [math]::Round((Get-Item -LiteralPath $zip).Length / 1KB)
Write-Host ''
Write-Host "  Version       $Version ($releaseType)"
Write-Host "  From branch   $branch, $commitCount commit(s) since $(if ($since) { $since } else { 'the start' })"
Write-Host "  Tag           $tag on $(if ($isStable) { 'main' } else { $branch })"
Write-Host "  CurseForge    project $projectId, game version $(($gameVersions | ForEach-Object { $_.name }) -join ', ')"
Write-Host "  Zip           $zip ($sizeKb KB)"
Write-Host ''
Write-Host $notes
Write-Host ''

if ($DryRun) {
    Restore-Tocs
    Write-Host 'Dry run: nothing was committed, tagged, uploaded or pushed.'
    exit 0
}

if (-not $Yes) {
    $answer = Read-Host "Commit, tag, upload to CurseForge and push? [y/N]"
    if ($answer -notmatch '^(y|yes)$') {
        Restore-Tocs
        Write-Host 'Stopped. The TOC is back as it was; CHANGELOG.md keeps your section.'
        exit 1
    }
}

$scratch = Join-Path $root 'dist\release'
New-Item -ItemType Directory -Force $scratch | Out-Null

# --- commit, main, tag ----------------------------------------------------------------

if (-not $resume) {
    $addArgs = @('add', '--') + $tocRels + @($clRel)
    Invoke-Git @addArgs
    if (-not (Test-Git diff --cached --quiet)) {
        $msg = "[$seedling] release: $Version"
        $msgFile = Join-Path $scratch 'commit.txt'
        Write-Text $msgFile ($msg + "`n")
        Write-Step "Committing '[$seedling] release: $Version' on $branch"
        Invoke-Git commit --quiet -F $msgFile
    }
    if ($isStable) {
        Write-Step "Moving main to $branch"
        # Fast-forward only: main has nothing that develop or the hotfix branch lacks.
        Invoke-Git fetch --quiet . "HEAD:main"
    }
    $tagFile = Join-Path $scratch 'tag.txt'
    Write-Text $tagFile ("AllExtensions $Version`n`n$notes`n")
    Write-Step "Tagging $tag"
    Invoke-Git tag -a $tag --cleanup=verbatim -F $tagFile HEAD
}

# --- upload ---------------------------------------------------------------------------

$record = Join-Path $root "dist\AllExtensions-$Version.curseforge.json"
if (Test-Path -LiteralPath $record) {
    Write-Step "Already uploaded to CurseForge (see $record), skipping the upload"
} else {
    $metadata = [ordered]@{
        displayName   = "AllExtensions $Version"
        changelog     = $notes
        changelogType = 'markdown'
        gameVersions  = @($gameVersions | ForEach-Object { [int]$_.id })
        releaseType   = $releaseType
    }
    $metaFile   = Join-Path $scratch 'metadata.json'
    $headerFile = Join-Path $scratch 'header.txt'
    $resultFile = Join-Path $scratch 'curseforge-result.json'
    Write-Text $metaFile ($metadata | ConvertTo-Json -Depth 4)
    # The token goes in through a file so it does not show in the process list.
    Write-Text $headerFile "X-Api-Token: $token`n"
    try {
        Write-Step "Uploading to CurseForge project $projectId"
        $code = & curl.exe -sS --retry 3 --retry-delay 10 -w '%{http_code}' -o $resultFile `
            -H "@$headerFile" -F "metadata=<$metaFile" -F "file=@$zip" `
            "$cfSite/api/projects/$projectId/upload-file"
        if ($LASTEXITCODE -ne 0) { throw "curl failed (exit code $LASTEXITCODE)." }
    } finally {
        Remove-Item -LiteralPath $headerFile -Force -ErrorAction SilentlyContinue
    }
    $body = if (Test-Path -LiteralPath $resultFile) { Read-Text $resultFile } else { '' }
    if ($code -ne '200') {
        throw "CurseForge upload failed (HTTP $code): $body`nNothing was pushed. Fix the cause and run the same command again."
    }
    $fileId = ($body | ConvertFrom-Json).id
    Write-Text $record (([ordered]@{ version = $Version; projectId = $projectId; fileId = $fileId; uploaded = (Get-Date).ToString('o') } | ConvertTo-Json) + "`n")
    Write-Host "  CurseForge file $fileId (processing takes a few minutes before it is public)"
}

# --- push -----------------------------------------------------------------------------

$refs = @($branch, $tag)
if ($isStable) { $refs = @('main') + $refs }
Write-Step "Pushing $($refs -join ', ') to $remote"
Invoke-Git push --atomic $remote @refs

if ($isHotfix) {
    Write-Step 'Merging the hotfix into develop'
    Invoke-Git switch --quiet develop
    if (Test-Git rev-parse --verify --quiet "refs/remotes/$remote/develop") { Invoke-Git merge --quiet --ff-only "$remote/develop" }
    $mergeMsg = "release: merge $Version into develop"
    $mergeFile = Join-Path $scratch 'merge.txt'
    Write-Text $mergeFile ($mergeMsg + "`n")
    & git -C $root merge --no-ff -F $mergeFile main
    if ($LASTEXITCODE -ne 0) {
        # The version lines and the changelog differ on every hotfix; settle those here.
        $conflicts = @(Invoke-Git diff --name-only --diff-filter=U)
        foreach ($rel in ($tocRels | Where-Object { $conflicts -contains $_ })) {
            # Three-way merge of the TOC with each side's version line set to develop's.
            $devToc = (Invoke-Git show ":2:$rel") -join "`n"
            $devVersion = [regex]::Match($devToc, '(?m)^## Version:[ \t]*(\S+)').Groups[1].Value
            $parts = @{}
            foreach ($stage in 1, 2, 3) {
                $text = ((Invoke-Git show ":${stage}:$rel") -join "`n") -replace $versionLine, "## Version: $devVersion"
                $parts[$stage] = Join-Path $scratch "toc.$stage"
                Write-Text $parts[$stage] ($text + "`n")
            }
            & git -C $root merge-file -q $parts[2] $parts[1] $parts[3]
            if ($LASTEXITCODE -eq 0) {
                Copy-Item -LiteralPath $parts[2] -Destination (Join-Path $root $rel) -Force
                Invoke-Git add -- $rel
            }
        }
        if ($conflicts -contains $clRel) {
            # develop's changelog with the hotfix section put in before the first older version.
            $devCl = ((Invoke-Git show ":2:$clRel") -join "`n") + "`n"
            $section = "## $Version`n`n$notes`n`n"
            $hot = [version]$Version
            $at = -1
            foreach ($m in [regex]::Matches($devCl, '(?m)^## (\d+\.\d+\.\d+)')) {
                if ([version]$m.Groups[1].Value -lt $hot) { $at = $m.Index; break }
            }
            $devCl = if ($at -ge 0) { $devCl.Insert($at, $section) } else { $devCl.TrimEnd() + "`n`n" + $section }
            Write-Text $clPath $devCl
            Invoke-Git add -- $clRel
        }
        $left = @(Invoke-Git diff --name-only --diff-filter=U)
        if ($left.Count -gt 0) {
            throw "The merge into develop has conflicts in $($left -join ', '). Main, the tag and the upload are done: resolve these, commit and push develop."
        }
        Invoke-Git commit --quiet -F $mergeFile
    }
    Invoke-Git push $remote develop
}

if ($GitHubRelease) {
    Write-Step "Creating the GitHub release $tag"
    $notesFile = Join-Path $scratch 'notes.md'
    Write-Text $notesFile ($notes + "`n")
    $ghArgs = @('release', 'create', $tag, $zip, '--title', "AllExtensions $Version", '--notes-file', $notesFile)
    if (-not $isStable) { $ghArgs += '--prerelease' }
    & gh @ghArgs
    if ($LASTEXITCODE -ne 0) { Write-Warning "gh release create failed; the CurseForge release and the tag are done. Run: gh $($ghArgs -join ' ')" }
}

Write-Host ''
Write-Host "AllExtensions $Version released." -ForegroundColor Green
