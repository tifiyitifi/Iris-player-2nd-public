#Requires -Version 7
<#
.SYNOPSIS
  Parameterized release publisher: version bump, gate, squash and publish.

.DESCRIPTION
  A repository-agnostic release engine. Every repository-specific value is
  supplied through parameters or a JSON profile; this tracked copy contains no
  project names, branch names, local paths or credentials.

  Sequence:
    1. resolve settings (CLI > -Config profile > generic defaults)
    2. preflight: branch, allowed dirty paths, public remote, tag collision
    3. release notes check (heading, required sub-headings, numbered entries)
    4. optional feature rule registers
    5. optional version bump and one release commit
    6. optional release gate
    7. push the development branch
    8. create a squash commit on the public tip, verify tree and parent, push
    9. optional CI watch and JSON report

  Failure policy: nothing is pushed before the gate passes, and no local
  commit is reset. Re-running after a failure resumes: an already-bumped tree
  simply commits whatever release notes are still pending.

.PARAMETER Version
  Explicit release version, X.Y.Z. Mutually exclusive with -Bump.

.PARAMETER Bump
  major, minor or patch. Derives the version from -VersionFile.

.PARAMETER Config
  Path to a JSON profile. Also read from RELEASE_PUBLISH_CONFIG.

.PARAMETER ProfileName
  Named profile inside the JSON file (when it has a "profiles" object).

.PARAMETER PublicRemote
  Name of a configured git remote that receives the release. Required.

.PARAMETER SelfTest
  Run the pure-function self tests and exit. Does not touch git.

.EXAMPLE
  pwsh -NoProfile -File scripts/release-publish.ps1 -SelfTest

.EXAMPLE
  pwsh -NoProfile -File scripts/release-publish.ps1 `
    -Config ./local/release.json -Bump patch -DryRun
#>
[CmdletBinding()]
param(
    [string]$Version,
    [string]$Bump,
    [string]$Headline,
    [string]$Message,
    [string]$Config,
    [string]$ProfileName,
    [string]$DevBranch,
    [string]$PublicRemote,
    [string]$PublicBranch,
    [string]$SquashBranch,
    [string]$ChangelogPath,
    [string]$ReleaseHeadingFormat,
    [string[]]$NotesHeadings,
    [string]$VersionFile,
    [string]$VersionRegex,
    [string]$VersionCodeFile,
    [string]$CommitSubjectFormat,
    [string]$TagFormat,
    [string]$GateScript,
    [string[]]$GateArgs,
    [string]$RuleScriptGlob,
    [string[]]$AllowedDirty,
    [string[]]$AllowedDirtyPrefixes,
    [string[]]$FetchArgs,
    [string]$SquashMessageFormat,
    [string]$ReportPath,
    [switch]$DryRun,
    [switch]$SelfTest,
    [switch]$SkipGate,
    [switch]$SkipBuild,
    [switch]$NoPush,
    [switch]$NoFetch,
    [switch]$Watch
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$script:tempFiles = @()
$script:cfg = @{}
$script:profilePath = ''

function Info([string]$text) { Write-Host "[release] $text" -ForegroundColor Cyan }
function Ok([string]$text) { Write-Host "[ok] $text" -ForegroundColor Green }
function Warn([string]$text) { Write-Host "[warn] $text" -ForegroundColor Yellow }
function Fail([string]$text) {
    Write-Host "[fail] $text" -ForegroundColor Red
    foreach ($path in $script:tempFiles) {
        Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
    }
    exit 1
}

function Invoke-Native([string]$exe, [string[]]$argv) {
    & $exe @argv
    if ($LASTEXITCODE -ne 0) { throw "$exe $($argv -join ' ') exited with $LASTEXITCODE" }
}

function Invoke-Git([string[]]$argv) {
    $out = & git @argv
    if ($LASTEXITCODE -ne 0) { throw "git $($argv -join ' ') exited with $LASTEXITCODE" }
    return $out
}

function Get-GitText([string[]]$argv) {
    return ((Invoke-Git $argv) -join "`n").Trim()
}

# --- pure helpers (covered by -SelfTest) ------------------------------------

function Get-VersionParts([string]$token) {
    if ($token -notmatch '^(?<v>\d+\.\d+\.\d+)(?:\+(?<b>\d+))?$') {
        throw "cannot parse version token '$token' (expected X.Y.Z or X.Y.Z+N)"
    }
    return [pscustomobject]@{
        Version = $Matches['v']
        Build = if ($Matches.ContainsKey('b')) { $Matches['b'] } else { '' }
    }
}

function Get-BumpedVersion([string]$version, [string]$kind) {
    $parts = $version.Split('.')
    $major = [int]$parts[0]
    $minor = [int]$parts[1]
    $patch = [int]$parts[2]
    switch ($kind) {
        'major' { $major++; $minor = 0; $patch = 0 }
        'minor' { $minor++; $patch = 0 }
        'patch' { $patch++ }
        default { throw "unknown bump kind '$kind' (expected major, minor or patch)" }
    }
    return "$major.$minor.$patch"
}

function Format-Template([string]$template, [hashtable]$values) {
    $out = $template
    foreach ($key in $values.Keys) {
        $out = $out.Replace('{' + $key + '}', [string]$values[$key])
    }
    return $out
}

# `pwsh -File script.ps1 -List a,b,c` arrives as ONE string, so a single element
# that contains a comma is split again. JSON arrays are unaffected.
function Split-ListValue($value) {
    $items = @($value)
    if ($items.Count -eq 1 -and ([string]$items[0]).Contains(',')) {
        return @(([string]$items[0]).Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    }
    return $items
}

function Test-RemoteUrl([string]$url) {
    # A URL that embeds credentials leaks them; only helper-based auth is allowed.
    return ($url -notmatch '^[a-zA-Z][a-zA-Z0-9+.-]*://[^/@]*:[^/@]*@')
}

function Merge-SettingValue($cliBound, $cliValue, $configHas, $configValue, $default) {
    if ($cliBound) { return $cliValue }
    if ($configHas -and $null -ne $configValue) { return $configValue }
    return $default
}

function Get-ChangelogSection([string[]]$lines, [string]$header) {
    if ($lines.Count -eq 0) { return $null }
    if ($lines[0].Trim() -ne $header) { return $null }
    $section = @()
    for ($i = 1; $i -lt $lines.Count; $i++) {
        if ($lines[$i].StartsWith('## ')) { break }
        $section += $lines[$i]
    }
    return $section
}

function Get-RewrittenVersionText([string]$text, [string]$regex, [string]$newVersion) {
    $match = [regex]::Match($text, $regex, [System.Text.RegularExpressions.RegexOptions]::Multiline)
    if (-not $match.Success) { throw "version regex '$regex' did not match" }
    if ($match.Groups.Count -lt 2) { throw 'version regex needs one capture group around the version token' }
    $token = $match.Groups[1].Value
    $parts = Get-VersionParts $token
    $suffix = if ($parts.Build) { "+$($parts.Build)" } else { '' }
    $newToken = "$newVersion$suffix"
    return $text.Remove($match.Groups[1].Index, $match.Groups[1].Length).Insert($match.Groups[1].Index, $newToken)
}

# --- self test --------------------------------------------------------------

function Invoke-SelfTest {
    $script:cases = 0
    $script:failed = 0
    function Check([string]$name, [scriptblock]$body) {
        $script:cases++
        try {
            & $body
            Write-Host "[PASS] $name" -ForegroundColor Green
        } catch {
            $script:failed++
            Write-Host "[FAIL] $name : $($_.Exception.Message)" -ForegroundColor Red
        }
    }

    Check 'version token with build number' {
        $parts = Get-VersionParts '2.1.2+2920'
        if ($parts.Version -ne '2.1.2' -or $parts.Build -ne '2920') { throw "got $($parts.Version)/$($parts.Build)" }
        if ((Get-VersionParts '3.0.0').Build -ne '') { throw 'plain token reported a build number' }
    }
    Check 'patch/minor/major bump' {
        if ((Get-BumpedVersion '2.1.2' 'patch') -ne '2.1.3') { throw 'patch' }
        if ((Get-BumpedVersion '2.1.2' 'minor') -ne '2.2.0') { throw 'minor' }
        if ((Get-BumpedVersion '2.1.2' 'major') -ne '3.0.0') { throw 'major' }
    }
    Check 'template replacement' {
        $text = Format-Template 'feat: {version} - {headline}' @{ version = '9.9.9'; headline = 'x' }
        if ($text -ne 'feat: 9.9.9 - x') { throw $text }
    }
    Check 'credential URLs are rejected' {
        if (-not (Test-RemoteUrl 'https://github.com/acme/app.git')) { throw 'plain URL rejected' }
        $credentialUrl = 'https://' + 'user' + ':' + 'pass' + '@github.com/acme/app.git'
        if (Test-RemoteUrl $credentialUrl) { throw 'credential URL accepted' }
    }
    Check 'version rewrite keeps the build number' {
        $text = "name: app`nversion: 2.1.2+2920`ndependencies:`n"
        $new = Get-RewrittenVersionText $text '^version:\s*(\S+)' '2.1.3'
        if ($new -notmatch '(?m)^version: 2\.1\.3\+2920$') { throw $new }
    }
    Check 'release notes section parsing' {
        $lines = @('## v2.1.3', '', '### Changelog', '', '1. a', '', '### Other', '', '1. b', '', '## v2.1.2')
        $section = Get-ChangelogSection $lines '## v2.1.3'
        if ($null -eq $section) { throw 'header not matched' }
        if ($section.Count -ne 9) { throw "section count $($section.Count)" }
        if ($null -ne (Get-ChangelogSection $lines '## v9.9.9')) { throw 'wrong header accepted' }
    }
    Check 'setting precedence' {
        if ((Merge-SettingValue $true 'cli' $true 'cfg' 'def') -ne 'cli') { throw 'CLI should win' }
        if ((Merge-SettingValue $false 'cli' $true 'cfg' 'def') -ne 'cfg') { throw 'config should win' }
        if ((Merge-SettingValue $false 'cli' $false $null 'def') -ne 'def') { throw 'default should win' }
    }
    Check 'comma lists from -File are split' {
        $split = @(Split-ListValue 'a, b,c')
        if ($split.Count -ne 3 -or $split[1] -ne 'b') { throw "got $($split -join '|')" }
        $single = @(Split-ListValue @('one'))
        if ($single.Count -ne 1 -or $single[0] -ne 'one') { throw 'single value changed' }
    }
    Check 'config file loads a named profile' {
        $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('rel-selftest-' + [guid]::NewGuid().ToString('N') + '.json')
        try {
            '{"schema":1,"profiles":{"p":{"version":"1.2.3"}}}' | Set-Content -LiteralPath $tmp -Encoding utf8NoBOM
            $cfg = Read-Profile $tmp 'p'
            if ($cfg['version'] -ne '1.2.3') { throw 'profile value missing' }
        } finally {
            Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        }
    }

    Write-Host ''
    if ($script:failed -gt 0) {
        Write-Host "[self-test] $($script:failed) of $($script:cases) case(s) failed" -ForegroundColor Red
        return 1
    }
    Write-Host "[self-test] all $($script:cases) case(s) passed" -ForegroundColor Green
    return 0
}

# --- configuration ----------------------------------------------------------

function Read-Profile {
    param([string]$Path, [string]$Name)
    $result = @{}
    if (-not $Path) { return $result }
    if (-not (Test-Path -LiteralPath $Path)) { throw "config file not found: $Path" }
    $raw = Get-Content -LiteralPath $Path -Raw -Encoding utf8
    if ([string]::IsNullOrWhiteSpace($raw)) { throw "config file is empty: $Path" }
    $json = $raw | ConvertFrom-Json

    $schema = 1
    if ($json.PSObject.Properties.Name -contains 'schema') { $schema = [int]$json.schema }
    if ($schema -ne 1) { throw "unsupported config schema '$schema' (expected 1)" }

    $obj = $json
    if ($json.PSObject.Properties.Name -contains 'profiles') {
        $selected = $Name
        if (-not $selected -and ($json.PSObject.Properties.Name -contains 'defaultProfile')) {
            $selected = [string]$json.defaultProfile
        }
        if (-not $selected) {
            $names = @($json.profiles.PSObject.Properties.Name)
            if ($names.Count -eq 1) { $selected = $names[0] }
            else { throw "config has $($names.Count) profiles; pass -ProfileName" }
        }
        $property = $json.profiles.PSObject.Properties[$selected]
        if (-not $property) { throw "profile '$selected' not found in $Path" }
        $obj = $property.Value
    }

    foreach ($property in $obj.PSObject.Properties) {
        if (@('schema', 'profiles', 'defaultProfile') -contains $property.Name) { continue }
        $result[$property.Name] = $property.Value
    }
    return $result
}

if ($SelfTest) {
    exit (Invoke-SelfTest)
}

$configPath = $Config
if (-not $configPath -and $env:RELEASE_PUBLISH_CONFIG) { $configPath = $env:RELEASE_PUBLISH_CONFIG }
if ($configPath) {
    $script:profilePath = (Resolve-Path -LiteralPath $configPath).Path
    $script:cfg = Read-Profile $script:profilePath $ProfileName
} elseif ($ProfileName) {
    Fail '-ProfileName needs -Config or RELEASE_PUBLISH_CONFIG'
}

$bound = $PSBoundParameters
$knownKeys = @(
    'version', 'bump', 'headline', 'message', 'devBranch', 'publicRemote', 'publicBranch',
    'squashBranch', 'changelogPath', 'releaseHeadingFormat', 'notesHeadings', 'versionFile',
    'versionRegex', 'versionCodeFile', 'commitSubjectFormat', 'tagFormat', 'gateScript',
    'gateArgs', 'ruleScriptGlob', 'allowedDirty', 'allowedDirtyPrefixes', 'fetchArgs',
    'squashMessageFormat', 'watch', 'reportPath'
)
foreach ($key in $script:cfg.Keys) {
    if ($knownKeys -notcontains $key) { Warn "unknown profile key '$key' ignored" }
}

function Get-Setting {
    param(
        [Parameter(Mandatory)][string]$CliName,
        $CliValue,
        [Parameter(Mandatory)][string]$ConfigName,
        $Default
    )
    $configHas = $script:cfg.ContainsKey($ConfigName)
    $configValue = if ($configHas) { $script:cfg[$ConfigName] } else { $null }
    return Merge-SettingValue $bound.ContainsKey($CliName) $CliValue $configHas $configValue $Default
}

$Version = Get-Setting 'Version' $Version 'version' ''
$Bump = Get-Setting 'Bump' $Bump 'bump' ''
$Headline = Get-Setting 'Headline' $Headline 'headline' ''
$Message = Get-Setting 'Message' $Message 'message' ''
$DevBranch = Get-Setting 'DevBranch' $DevBranch 'devBranch' ''
$PublicRemote = Get-Setting 'PublicRemote' $PublicRemote 'publicRemote' ''
$PublicBranch = Get-Setting 'PublicBranch' $PublicBranch 'publicBranch' 'main'
$SquashBranch = Get-Setting 'SquashBranch' $SquashBranch 'squashBranch' 'release/squash'
$ChangelogPath = Get-Setting 'ChangelogPath' $ChangelogPath 'changelogPath' 'CHANGELOG.md'
$ReleaseHeadingFormat = Get-Setting 'ReleaseHeadingFormat' $ReleaseHeadingFormat 'releaseHeadingFormat' 'v{version}'
$NotesHeadings = @(Split-ListValue (Get-Setting 'NotesHeadings' $NotesHeadings 'notesHeadings' @()))
$VersionFile = Get-Setting 'VersionFile' $VersionFile 'versionFile' ''
$VersionRegex = Get-Setting 'VersionRegex' $VersionRegex 'versionRegex' '^version:\s*(\S+)'
$VersionCodeFile = Get-Setting 'VersionCodeFile' $VersionCodeFile 'versionCodeFile' ''
$CommitSubjectFormat = Get-Setting 'CommitSubjectFormat' $CommitSubjectFormat 'commitSubjectFormat' 'chore(release): v{version}'
$TagFormat = Get-Setting 'TagFormat' $TagFormat 'tagFormat' 'v{version}'
$GateScript = Get-Setting 'GateScript' $GateScript 'gateScript' ''
$GateArgs = @(Split-ListValue (Get-Setting 'GateArgs' $GateArgs 'gateArgs' @()))
$RuleScriptGlob = Get-Setting 'RuleScriptGlob' $RuleScriptGlob 'ruleScriptGlob' ''
$AllowedDirty = @(Split-ListValue (Get-Setting 'AllowedDirty' $AllowedDirty 'allowedDirty' @()))
$AllowedDirtyPrefixes = @(Split-ListValue (Get-Setting 'AllowedDirtyPrefixes' $AllowedDirtyPrefixes 'allowedDirtyPrefixes' @()))
$FetchArgs = @(Split-ListValue (Get-Setting 'FetchArgs' $FetchArgs 'fetchArgs' @('--prune', '--no-tags')))
$SquashMessageFormat = Get-Setting 'SquashMessageFormat' $SquashMessageFormat 'squashMessageFormat' 'feat: {version} — {headline}'
$ReportPath = Get-Setting 'ReportPath' $ReportPath 'reportPath' ''

$watchEnabled = $Watch.IsPresent
if (-not $Watch.IsPresent -and $script:cfg.ContainsKey('watch') -and $null -ne $script:cfg['watch']) {
    $watchEnabled = [bool]$script:cfg['watch']
}

# --- 1. repository and preflight -------------------------------------------

$repoRoot = Get-GitText @('rev-parse', '--show-toplevel')
Set-Location -LiteralPath $repoRoot
Info "repository: $repoRoot"
if ($script:profilePath) { Info "profile: $script:profilePath" }

$currentBranch = Get-GitText @('rev-parse', '--abbrev-ref', 'HEAD')
if ($currentBranch -eq 'HEAD') { Fail 'detached HEAD; check out the release branch first' }
$targetBranch = if ($DevBranch) { $DevBranch } else { $currentBranch }
if ($currentBranch -ne $targetBranch) {
    Fail "on '$currentBranch', expected the release branch '$targetBranch'"
}

# The release commit relies on the pre-commit hook to bump versionCode and sync
# the pubspec `+N`. A disabled hook would publish a stale pair while printing a
# versionCode it never wrote.
$hookRel = Get-GitText @('rev-parse', '--git-path', 'hooks/pre-commit')
$hookPath = if ([System.IO.Path]::IsPathRooted($hookRel)) {
    $hookRel
} else {
    Join-Path $repoRoot $hookRel
}
if (-not (Test-Path -LiteralPath $hookPath)) {
    Fail "pre-commit hook not found at '$hookPath'; the release commit needs it to bump versionCode and sync the pubspec build number. Run scripts/init-local-privacy-gate.ps1 first."
}
Ok "pre-commit hook: $hookPath"

if (-not $PublicRemote) { Fail '-PublicRemote is required (name of a configured git remote)' }
$remoteNames = @(Invoke-Git @('remote'))
if ($remoteNames -notcontains $PublicRemote) {
    Fail "git remote '$PublicRemote' does not exist; add it before releasing"
}
$remoteUrl = Get-GitText @('remote', 'get-url', $PublicRemote)
if (-not (Test-RemoteUrl $remoteUrl)) {
    Fail "remote '$PublicRemote' embeds credentials in its URL; use a credential helper"
}

$blocked = @()
$releaseChanges = @()
foreach ($line in @(Invoke-Git @('status', '--porcelain'))) {
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    $path = $line.Substring(3).Trim()
    if ($path -match ' -> ') { $path = ($path -split ' -> ')[-1] }
    $allowed = ($AllowedDirty -contains $path)
    if (-not $allowed) {
        foreach ($prefix in $AllowedDirtyPrefixes) {
            if ($prefix -and $path.StartsWith($prefix)) { $allowed = $true; break }
        }
    }
    if ($allowed) { $releaseChanges += $path } else { $blocked += $path }
}
if ($blocked.Count -gt 0) {
    Fail ("unrelated working-tree changes: {0}. Commit or set them aside first." -f (($blocked | Select-Object -First 5) -join ', '))
}

# A dry run promises "nothing was written": fetching rewrites the remote-tracking
# refs, so leave both the fetch and the tip resolution to a real release.
if (-not $NoFetch -and -not $DryRun) {
    Info "fetching origin and $PublicRemote"
    Invoke-Native 'git' (@('fetch', 'origin') + $FetchArgs)
    Invoke-Native 'git' (@('fetch', $PublicRemote) + $FetchArgs)
}

if (-not $DryRun) {
    $publicTipOutput = & git rev-parse "$PublicRemote/$PublicBranch" 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $publicTipOutput) {
        Fail "cannot resolve '$PublicRemote/$PublicBranch'; fetch the remote first"
    }
    $publicTip = ($publicTipOutput -join '').Trim()
    Ok "$PublicRemote/$PublicBranch = $publicTip"
}

# --- 2. version -------------------------------------------------------------

$currentVersion = ''
$currentBuild = ''
if ($VersionFile) {
    if (-not (Test-Path -LiteralPath $VersionFile)) { Fail "version file not found: $VersionFile" }
    $versionText = Get-Content -LiteralPath $VersionFile -Raw -Encoding utf8
    $versionMatch = [regex]::Match($versionText, $VersionRegex, [System.Text.RegularExpressions.RegexOptions]::Multiline)
    if (-not $versionMatch.Success -or $versionMatch.Groups.Count -lt 2) {
        Fail "version regex '$VersionRegex' did not match $VersionFile"
    }
    $parts = Get-VersionParts $versionMatch.Groups[1].Value
    $currentVersion = $parts.Version
    $currentBuild = $parts.Build
}

if ($Version) {
    if ($Bump) { Fail '-Version and -Bump are mutually exclusive' }
    if ($Version -notmatch '^\d+\.\d+\.\d+$') { Fail "Version must be X.Y.Z, got '$Version'" }
    $targetVersion = $Version
} elseif ($VersionFile) {
    if (-not $Bump) { $Bump = 'patch' }
    $targetVersion = Get-BumpedVersion $currentVersion $Bump
} else {
    Fail 'pass -Version, or configure versionFile for -Bump'
}

$tagName = Format-Template $TagFormat @{ version = $targetVersion }
$remoteTag = @(Invoke-Git @('ls-remote', '--tags', $PublicRemote, "refs/tags/$tagName"))
if ($remoteTag.Count -gt 0) {
    Fail "tag $tagName already exists on $PublicRemote; pick the next version"
}

Info "version: $(if ($currentVersion) { "$currentVersion+$currentBuild" } else { '(none)' }) -> $targetVersion"

# --- 3. release notes -------------------------------------------------------

if ($ChangelogPath) {
    if (-not (Test-Path -LiteralPath $ChangelogPath)) { Fail "changelog not found: $ChangelogPath" }
    $lines = @(Get-Content -LiteralPath $ChangelogPath -Encoding utf8)
    $header = '## ' + (Format-Template $ReleaseHeadingFormat @{ version = $targetVersion })
    $section = Get-ChangelogSection $lines $header
    if ($null -eq $section) {
        $found = if ($lines.Count -gt 0) { $lines[0].Trim() } else { '(empty file)' }
        Fail "$ChangelogPath must start with '$header', found '$found'"
    }
    foreach ($heading in $NotesHeadings) {
        if ($heading -and -not ($section | Where-Object { $_.Trim() -eq $heading })) {
            Fail "the $targetVersion section has no '$heading' heading"
        }
    }
    $numbered = @($section | Where-Object { $_ -match '^\d+\.\s+\S' })
    if ($numbered.Count -eq 0) { Fail "the $targetVersion section has no numbered entries" }
    Ok "$ChangelogPath $targetVersion`: $($numbered.Count) numbered entries"
}

# --- 4. feature rule registers ---------------------------------------------

if ($RuleScriptGlob) {
    $ruleScripts = @(Get-ChildItem -Path $RuleScriptGlob -File -ErrorAction SilentlyContinue | Sort-Object Name)
    if ($ruleScripts.Count -eq 0) { Warn "no rule scripts matched '$RuleScriptGlob'" }
    foreach ($ruleScript in $ruleScripts) {
        Info "rules: $($ruleScript.Name)"
        Invoke-Native 'pwsh' @('-NoProfile', '-File', $ruleScript.FullName)
    }
    Ok "$($ruleScripts.Count) rule register(s) green"
}

if ($DryRun) {
    $preview = [ordered]@{
        version = $targetVersion
        devBranch = $targetBranch
        publicRemote = $PublicRemote
        publicBranch = $PublicBranch
        squashBranch = $SquashBranch
        changelog = $ChangelogPath
        versionFile = $VersionFile
        gateScript = $GateScript
        gateArgs = $GateArgs
        ruleScriptGlob = $RuleScriptGlob
        pendingChanges = $releaseChanges
    }
    Write-Host ''
    $preview | ConvertTo-Json -Depth 4
    Ok 'dry run complete; nothing was written or pushed'
    exit 0
}

# --- 5. release commit ------------------------------------------------------

if ($VersionFile -and $currentVersion -ne $targetVersion) {
    $newText = Get-RewrittenVersionText $versionText $VersionRegex $targetVersion
    Set-Content -LiteralPath $VersionFile -Value $newText -NoNewline -Encoding utf8NoBOM
}

$stagePaths = @()
if ($VersionFile) { $stagePaths += $VersionFile }
$stagePaths += $releaseChanges
$stagePaths = @($stagePaths | Where-Object { $_ } | Select-Object -Unique)
if ($stagePaths.Count -gt 0) {
    Invoke-Native 'git' (@('add', '--') + $stagePaths)
}

& git diff --cached --quiet
$hasStaged = ($LASTEXITCODE -ne 0)
if ($hasStaged) {
    $subject = Format-Template $CommitSubjectFormat @{ version = $targetVersion }
    Invoke-Native 'git' @('commit', '-m', $subject)
} else {
    Warn 'nothing to commit; continuing with the current HEAD'
}

$releaseSha = Get-GitText @('rev-parse', 'HEAD')
$releaseTree = Get-GitText @('rev-parse', "$releaseSha^{tree}")
$versionCode = ''
if ($VersionCodeFile -and (Test-Path -LiteralPath $VersionCodeFile)) {
    $codeMatch = Select-String -LiteralPath $VersionCodeFile -Pattern '^versionCode=(\d+)'
    if ($codeMatch) { $versionCode = $codeMatch.Matches[0].Groups[1].Value }
}
Ok "release commit $($releaseSha.Substring(0, 12))$(if ($versionCode) { " (versionCode $versionCode)" })"

# --- 6. release gate --------------------------------------------------------

if (-not $SkipGate -and $GateScript) {
    if (-not (Test-Path -LiteralPath $GateScript)) { Fail "gate script not found: $GateScript" }
    $gateRunArgs = @($GateArgs)
    if ($SkipBuild) {
        $filtered = @($gateRunArgs | Where-Object { $_ -ne '-Build' })
        if ($filtered.Count -eq $gateRunArgs.Count) { Warn '-SkipBuild had no -Build argument to remove' }
        $gateRunArgs = $filtered
    }
    Info "running the gate: $GateScript $($gateRunArgs -join ' ')"
    Invoke-Native 'pwsh' (@('-NoProfile', '-File', $GateScript) + $gateRunArgs)
    Ok 'release gate passed'
}

# --- 7. development branch push --------------------------------------------

if ($NoPush) {
    Warn '-NoPush: stopping before any push'
    Info "release commit: $releaseSha"
    exit 0
}
Info "pushing $targetBranch to origin"
Invoke-Native 'git' @('push', 'origin', $targetBranch)
Ok "origin/$targetBranch updated"

# --- 8. squash commit on the public tip ------------------------------------

$squashMessage = $Message
if (-not $squashMessage) {
    $squashMessage = Format-Template $SquashMessageFormat @{ version = $targetVersion; headline = $Headline }
    if (-not $Message -and -not $Headline) {
        $squashMessage = $squashMessage -replace '\s+-\s*$', ''
        Warn "no -Message or -Headline supplied; squash message is '$squashMessage'"
    }
}

$script:srcFile = Join-Path ([System.IO.Path]::GetTempPath()) ('release-' + $targetVersion + '.txt')
$script:tempFiles += $script:srcFile
Set-Content -LiteralPath $script:srcFile -Value $squashMessage -Encoding utf8NoBOM

$squashSha = Get-GitText @('commit-tree', $releaseTree, '-p', $publicTip, '-F', $script:srcFile)
Invoke-Native 'git' @('branch', '-f', $SquashBranch, $squashSha)
Ok "squash commit $($squashSha.Substring(0, 12)) (parent $($publicTip.Substring(0, 12)))"

$squashParent = Get-GitText @('rev-parse', "$SquashBranch^")
$squashTree = Get-GitText @('rev-parse', "$SquashBranch^{tree}")
if ($squashParent -ne $publicTip) { Fail "squash parent is $squashParent, expected $publicTip" }
if ($squashTree -ne $releaseTree) { Fail "squash tree is $squashTree, expected $releaseTree" }

& git diff --quiet $SquashBranch $releaseSha -- .
if ($LASTEXITCODE -ne 0) { Fail 'squash tree differs from the release tree' }
Ok 'squash tree is byte-identical to the release commit'

Info "pushing $SquashBranch to $PublicRemote/$PublicBranch"
Invoke-Native 'git' @('push', $PublicRemote, "${SquashBranch}:$PublicBranch")

$remoteLine = Get-GitText @('ls-remote', $PublicRemote, "refs/heads/$PublicBranch")
$remoteTip = ($remoteLine -split '\s+')[0]
if ($remoteTip -ne $squashSha) {
    Fail "$PublicRemote/$PublicBranch is $remoteTip after the push, expected $squashSha"
}
Ok "$PublicRemote/$PublicBranch = $remoteTip"

foreach ($path in $script:tempFiles) {
    Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
}
$script:tempFiles = @()

# --- 9. optional verification and report -----------------------------------

$slug = ''
if ($remoteUrl -match 'github\.com[:/](?<slug>[^/]+/[^/]+?)(?:\.git)?$') { $slug = $Matches['slug'] }
$releaseUrl = if ($slug) { "https://github.com/$slug/releases/tag/$tagName" } else { '' }

if ($watchEnabled) {
    if (-not $slug) {
        Warn '-Watch needs a GitHub remote; skipping'
    } else {
        Info "latest CI run on $slug"
        Invoke-Native 'gh' @('run', 'list', '--repo', $slug, '--limit', '1')
        Info "release $tagName (may still be building)"
        & gh release view $tagName --repo $slug
    }
}

if ($ReportPath) {
    $report = [ordered]@{
        version = $targetVersion
        versionCode = $versionCode
        tag = $tagName
        devBranch = $targetBranch
        releaseCommit = $releaseSha
        squashCommit = $squashSha
        publicRemote = $PublicRemote
        publicBranch = $PublicBranch
        publicTip = $remoteTip
        releaseUrl = $releaseUrl
        timestamp = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    }
    $reportDir = Split-Path -Parent $ReportPath
    if ($reportDir -and -not (Test-Path -LiteralPath $reportDir)) {
        New-Item -ItemType Directory -Path $reportDir -Force | Out-Null
    }
    $report | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $ReportPath -Encoding utf8NoBOM
    Ok "report written to $ReportPath"
}

Write-Host ''
Write-Host '--- release summary ---' -ForegroundColor Cyan
Write-Host "  version        : $targetVersion$(if ($versionCode) { " (versionCode $versionCode)" })"
Write-Host "  release commit : $releaseSha"
Write-Host "  squash commit  : $squashSha"
Write-Host "  $PublicRemote/$PublicBranch : $remoteTip"
if ($releaseUrl) { Write-Host "  release page   : $releaseUrl" }
Write-Host ''
Ok 'done'
