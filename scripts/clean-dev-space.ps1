#!/usr/bin/env pwsh
#Requires -Version 5.1
<#
.SYNOPSIS
  Reclaim disk space that local IRIS development leaves behind.

.DESCRIPTION
  The artifact graph comes from .github/workflows/ci.yml:

    build-windows  flutter build windows -> build/windows/.../Release
                   -> IRIS/ staging -> IRIS-windows-v<ver>.zip
                   -> inno.iss installer, msix pack
    build-android  flutter build apk --flavor tifi7 --split-per-abi
                   -> build/app/outputs/flutter-apk/app-<abi>-tifi7-release.apk
                   -> renamed to IRIS-android-<abi>-v<ver>.apk at the repo root
    release        artifacts/SHA256SUMS.txt

  Locally those steps leave regenerable build caches plus throwaway copies of
  the published packages. This script reports them, and deletes them only when
  -Apply is passed.

  Levels (deepest selected level wins):

    safe      IRIS/ staging, artifacts/, temps/, *.log, the root release
              packages beyond -Keep, build/test_cache. Nothing a build needs.
    standard  safe + every build/ child except build/app/outputs, plus
              .dart_tool/flutter_build and the project-level .gradle caches.
              A freshly built APK under build/app/outputs survives.
    deep      standard + the whole build/ and .dart_tool/ (equivalent to
              flutter clean; run codegen and pub get afterwards).

  Global caches are never touched unless asked for:
    -IncludeGlobalCaches  ~/.gradle/caches, stale %TEMP% flutter_tools.*,
                          robolectric-nativeruntime* and iris_scale* folders
    -IncludePubCache      the pub cache (every dependency is re-downloaded)

  Safety:
    - a target must live inside the repository root, except global caches;
    - a target that git tracks is never deleted, so android/version.properties,
      pubspec.lock, windows/portable_update_by_zip.* and inno.iss are safe;
    - signing material (android/key.properties, android/app/keystore.jks) and
      the hooks / docs / source trees are hard-protected: CI regenerates the
      signing files from secrets, a local copy cannot be rebuilt;
    - a build/, .gradle/ or .dart_tool/ target is skipped while a java, dart or
      flutter process is running; -Force overrides that, -SkipGradleStop keeps
      the gradle daemon alive.

  The script is deliberately plain ASCII: Windows PowerShell 5.1 reads a .ps1
  without a byte-order mark in the system code page.

  Exit code 0 = done, 1 = a deletion failed, 2 = the self-test is broken.

.PARAMETER Level
  safe | standard | deep. Default: standard.

.PARAMETER Apply
  Delete the planned targets. Without it the script only reports.

.PARAMETER Keep
  Release package families to retain, newest -KeepLast copies each.
  Default on this machine: arm64-v8a and the windows packages.

.PARAMETER KeepLast
  How many copies of each retained family to keep. Default: 1.

.PARAMETER OlderThanDays
  Only drop a release package whose file is older than N days (0 = no limit).
  Protects a package built or downloaded minutes ago; build caches are always
  in scope.

.PARAMETER IncludeGlobalCaches
  Also clean ~/.gradle/caches and the stale %TEMP% folders listed above.

.PARAMETER IncludePubCache
  Also clean the pub cache (implies re-downloading every dependency).

.PARAMETER SkipGradleStop
  Do not run `gradlew --stop` before deleting gradle caches.

.PARAMETER Force
  Delete even when a java/dart/flutter process may hold the files.

.EXAMPLE
  pwsh -NoProfile -File scripts/clean-dev-space.ps1
  pwsh -NoProfile -File scripts/clean-dev-space.ps1 -Level safe -Apply
  pwsh -NoProfile -File scripts/clean-dev-space.ps1 -Apply
  pwsh -NoProfile -File scripts/clean-dev-space.ps1 -Level deep -Apply -IncludeGlobalCaches
  pwsh -NoProfile -File scripts/clean-dev-space.ps1 -SelfTest
#>
[CmdletBinding()]
param(
  [ValidateSet('safe', 'standard', 'deep')]
  [string]$Level = 'standard',

  [switch]$Apply,

  [string[]]$Keep = @('arm64-v8a', 'windows'),

  [int]$KeepLast = 1,

  [int]$OlderThanDays = 0,

  [switch]$IncludeGlobalCaches,

  [switch]$IncludePubCache,

  [switch]$SkipGradleStop,

  [switch]$Force,

  [switch]$SelfTest
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$invariant = [System.Globalization.CultureInfo]::InvariantCulture

function Format-Bytes([long]$Bytes) {
  if ($Bytes -ge 1GB) { return [string]::Format($invariant, '{0:N1} GB', ($Bytes / 1GB)) }
  if ($Bytes -ge 1MB) { return [string]::Format($invariant, '{0:N1} MB', ($Bytes / 1MB)) }
  if ($Bytes -ge 1KB) { return [string]::Format($invariant, '{0:N1} KB', ($Bytes / 1KB)) }
  return [string]::Format($invariant, '{0} B', $Bytes)
}

# Directory sizes are summed with .NET so a 30k-file build/ tree stays quick;
# an unreadable subtree contributes nothing instead of aborting the report.
function Get-ItemBytes([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path)) { return [long]0 }
  $item = Get-Item -LiteralPath $Path -Force
  if (-not $item.PSIsContainer) { return [long]$item.Length }
  [long]$sum = 0
  try {
    foreach ($file in [System.IO.Directory]::EnumerateFiles($Path, '*', [System.IO.SearchOption]::AllDirectories)) {
      try { $sum += (New-Object System.IO.FileInfo $file).Length } catch { }
    }
  } catch { }
  return $sum
}

# True when Child is Parent or sits below it. Used as the containment gate for
# every in-repository target: a resolved `..` or a reparse point cannot escape.
function Test-PathInside([string]$Parent, [string]$Child) {
  $p = [System.IO.Path]::GetFullPath($Parent).TrimEnd('\', '/')
  $c = [System.IO.Path]::GetFullPath($Child).TrimEnd('\', '/')
  if ($c.Equals($p, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
  return $c.StartsWith($p + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-RelativePath([string]$Root, [string]$Path) {
  $full = [System.IO.Path]::GetFullPath($Path).TrimEnd('\', '/')
  $base = [System.IO.Path]::GetFullPath($Root).TrimEnd('\', '/')
  if ($full.Equals($base, [System.StringComparison]::OrdinalIgnoreCase)) { return '.' }
  if (-not $full.StartsWith($base + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)) {
    return $null
  }
  return $full.Substring($base.Length + 1).Replace('\', '/')
}

# The published package name is the only thing that identifies a family; the CI
# job renames each build to it, so the name is a stable contract.
function Get-ArtifactFamily([string]$Name) {
  if ($Name -match '^IRIS-android-(arm64-v8a|armeabi-v7a|x86_64|universal)-v[\d.]+\.apk$') {
    return $Matches[1]
  }
  if ($Name -match '^IRIS-windows(-installer|-store)?(-v[\d.]+)?\.(zip|exe|msix)$') {
    return 'windows'
  }
  return $null
}

# Retention: a retained family keeps its newest -KeepLast copies; a family that
# is not retained is removed entirely, unless -OlderThanDays still shields it.
function Get-ArtifactPlan {
  param(
    [object[]]$Files,
    [string[]]$Keep,
    [int]$KeepLast,
    [int]$OlderThanDays,
    [datetime]$Now = (Get-Date)
  )

  $plan = New-Object System.Collections.ArrayList
  if ($null -eq $Files -or $Files.Count -eq 0) { return @() }

  $groups = $Files | Group-Object -Property { Get-ArtifactFamily $_.Name }
  $cutoff = $null
  if ($OlderThanDays -gt 0) { $cutoff = $Now.AddDays(-1 * $OlderThanDays) }

  foreach ($group in $groups) {
    $family = [string]$group.Name
    $retained = @($Keep | Where-Object { $_.Trim().ToLowerInvariant() -eq $family.ToLowerInvariant() }).Count -gt 0
    $ordered = @($group.Group | Sort-Object -Property LastWriteTime -Descending)

    for ($i = 0; $i -lt $ordered.Count; $i++) {
      $file = $ordered[$i]
      $keepThis = $false
      $reason = ''

      if ($null -ne $cutoff -and $file.LastWriteTime -gt $cutoff) {
        $keepThis = $true
        $reason = 'recent'
      } elseif ($retained -and $i -lt $KeepLast) {
        $keepThis = $true
        $reason = 'newest ' + $family
      } elseif (-not $retained) {
        $keepThis = $false
        $reason = 'family not retained'
      } else {
        $keepThis = $false
        $reason = 'superseded'
      }

      $null = $plan.Add([pscustomobject]@{
          File   = $file
          Name   = $file.Name
          Action = $(if ($keepThis) { 'keep' } else { 'delete' })
          Reason = $reason
        })
    }
  }

  return @($plan)
}

function Test-SelfTest {
  $failures = New-Object System.Collections.ArrayList
  function Assert-Equal($Expected, $Actual, [string]$What) {
    if ("$Expected" -ne "$Actual") {
      $null = $failures.Add("$What : expected [$Expected] got [$Actual]")
    }
  }

  Assert-Equal '0 B' (Format-Bytes 0) 'zero'
  Assert-Equal '1.0 KB' (Format-Bytes 1024) 'kb'
  Assert-Equal '1.5 MB' (Format-Bytes 1572864) 'mb'
  Assert-Equal '2.0 GB' (Format-Bytes 2147483648) 'gb'

  Assert-Equal $true (Test-PathInside 'C:\work\repo' 'C:\work\repo\build\x') 'inside child'
  Assert-Equal $true (Test-PathInside 'C:\work\repo' 'C:\work\repo') 'inside self'
  Assert-Equal $false (Test-PathInside 'C:\work\repo' 'C:\work\repo2\x') 'sibling prefix'
  Assert-Equal $false (Test-PathInside 'C:\work\repo' 'C:\work\other\x') 'outside'

  Assert-Equal 'arm64-v8a' (Get-ArtifactFamily 'IRIS-android-arm64-v8a-v2.1.0.apk') 'family arm64'
  Assert-Equal 'x86_64' (Get-ArtifactFamily 'IRIS-android-x86_64-v2.0.0.apk') 'family x86'
  Assert-Equal 'windows' (Get-ArtifactFamily 'IRIS-windows-v2.1.1.zip') 'family zip'
  Assert-Equal 'windows' (Get-ArtifactFamily 'IRIS-windows-installer-v2.1.1.exe') 'family exe'
  Assert-Equal 'windows' (Get-ArtifactFamily 'IRIS-windows-store-v2.1.1.msix') 'family msix'
  Assert-Equal $null (Get-ArtifactFamily 'pubspec.yaml') 'family none'
  Assert-Equal $null (Get-ArtifactFamily 'IRIS-android-universal.apk') 'family unversioned'

  $now = Get-Date
  $fake = @(
    [pscustomobject]@{ Name = 'IRIS-android-arm64-v8a-v2.0.0.apk'; LastWriteTime = $now.AddDays(-10) }
    [pscustomobject]@{ Name = 'IRIS-android-arm64-v8a-v2.1.0.apk'; LastWriteTime = $now.AddDays(-2) }
    [pscustomobject]@{ Name = 'IRIS-android-x86_64-v2.0.0.apk'; LastWriteTime = $now.AddDays(-10) }
    [pscustomobject]@{ Name = 'IRIS-android-x86_64-v2.0.1.apk'; LastWriteTime = $now.AddDays(-3) }
    [pscustomobject]@{ Name = 'IRIS-windows-v2.1.1.zip'; LastWriteTime = $now.AddDays(-1) }
  )

  $plan = Get-ArtifactPlan -Files $fake -Keep @('arm64-v8a', 'windows') -KeepLast 1 -OlderThanDays 0 -Now $now
  $deletes = @($plan | Where-Object { $_.Action -eq 'delete' } | ForEach-Object { $_.Name })
  $keeps = @($plan | Where-Object { $_.Action -eq 'keep' } | ForEach-Object { $_.Name })
  Assert-Equal 3 $deletes.Count 'delete count'
  Assert-Equal 2 $keeps.Count 'keep count'
  Assert-Equal $true ($deletes -contains 'IRIS-android-arm64-v8a-v2.0.0.apk') 'superseded arm64 deleted'
  Assert-Equal $true ($deletes -contains 'IRIS-android-x86_64-v2.0.1.apk') 'dropped family deleted'
  Assert-Equal $true ($keeps -contains 'IRIS-android-arm64-v8a-v2.1.0.apk') 'newest arm64 kept'
  Assert-Equal $true ($keeps -contains 'IRIS-windows-v2.1.1.zip') 'windows kept'

  $guarded = Get-ArtifactPlan -Files $fake -Keep @('arm64-v8a') -KeepLast 1 -OlderThanDays 5 -Now $now
  $guardedDeletes = @($guarded | Where-Object { $_.Action -eq 'delete' } | ForEach-Object { $_.Name })
  Assert-Equal $false ($guardedDeletes -contains 'IRIS-android-x86_64-v2.0.1.apk') 'recent package shielded'

  if ($failures.Count -gt 0) {
    foreach ($failure in $failures) { [Console]::Error.WriteLine("self-test: $failure") }
    exit 2
  }
  Write-Host 'self-test: ok'
  exit 0
}

if ($SelfTest) { Test-SelfTest }

$root = [System.IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
if (-not (Test-Path -LiteralPath (Join-Path $root 'pubspec.yaml'))) {
  [Console]::Error.WriteLine("error: not a repository checkout: $root")
  exit 1
}

$rankOf = @{ safe = 1; standard = 2; deep = 3 }
$selectedRank = $rankOf[$Level]

# Hard-protected paths. The first two are the signing material CI recreates
# from repository secrets; a local copy is the only one this machine has.
$protectedPaths = @(
  'android/key.properties'
  'android/app/keystore.jks'
  'android/version.properties'
  'pubspec.yaml'
  'pubspec.lock'
  'windows/portable_update_by_zip.bat'
  'windows/portable_update_by_zip.ps1'
  'inno.iss'
  '.githooks'
  '.local_privacy'
  '.github'
  'docs'
  'lib'
  'test'
  'assets'
  'macos'
  'ios'
  'linux'
)

$tracked = @()
try {
  $tracked = @(& git -C $root ls-files 2>$null | ForEach-Object { $_.Replace('\', '/') })
} catch {
  $tracked = @()
}

function Get-BlockReason([string]$RelativePath) {
  if (-not $RelativePath) { return 'outside repository' }
  foreach ($guarded in $protectedPaths) {
    if ($RelativePath -eq $guarded -or $RelativePath.StartsWith($guarded + '/') -or $guarded.StartsWith($RelativePath + '/')) {
      return "protected: $guarded"
    }
  }
  foreach ($file in $tracked) {
    if ($file -eq $RelativePath -or $file.StartsWith($RelativePath + '/')) {
      return 'tracked by git'
    }
  }
  return $null
}

$targets = New-Object System.Collections.ArrayList
function Add-Target {
  param(
    [string]$Name,
    [string]$Path,
    [int]$Rank,
    [switch]$Global,
    [string]$ForcedAction = '',
    [string]$Reason = '',
    [long]$SizeBytes = -1
  )
  if ($Rank -gt $selectedRank) { return }
  if (-not (Test-Path -LiteralPath $Path)) { return }
  $null = $targets.Add([pscustomobject]@{
      Name         = $Name
      FullPath     = [System.IO.Path]::GetFullPath($Path)
      Rank         = $Rank
      Global       = [bool]$Global
      ForcedAction = $ForcedAction
      Reason       = $Reason
      SizeBytes    = $SizeBytes
    })
}

# --- safe level: pure waste, nothing a build reads back -----------------------
Add-Target 'IRIS/ staging' (Join-Path $root 'IRIS') 1
Add-Target 'artifacts/' (Join-Path $root 'artifacts') 1
Add-Target 'temps/' (Join-Path $root 'temps') 1
Add-Target 'build/test_cache' (Join-Path $root 'build\test_cache') 1

foreach ($log in @(Get-ChildItem -LiteralPath $root -File -Filter '*.log' -ErrorAction SilentlyContinue)) {
  Add-Target $log.Name $log.FullName 1
}

$rootPackages = @(Get-ChildItem -LiteralPath $root -File -ErrorAction SilentlyContinue |
  Where-Object { $null -ne (Get-ArtifactFamily $_.Name) })
if ($rootPackages.Count -gt 0) {
  foreach ($entry in (Get-ArtifactPlan -Files $rootPackages -Keep $Keep -KeepLast $KeepLast -OlderThanDays $OlderThanDays)) {
    Add-Target $entry.Name $entry.File.FullName 1 -ForcedAction $entry.Action -Reason $entry.Reason
  }
}

# --- standard level: regenerable build caches --------------------------------
if ($selectedRank -ge $rankOf.standard) {
  $buildDir = Join-Path $root 'build'
  foreach ($child in @(Get-ChildItem -LiteralPath $buildDir -Directory -ErrorAction SilentlyContinue)) {
    if ($child.Name -eq 'app') {
      foreach ($sub in @(Get-ChildItem -LiteralPath $child.FullName -Directory -ErrorAction SilentlyContinue)) {
        if ($sub.Name -ne 'outputs') {
          Add-Target "build/app/$($sub.Name)" $sub.FullName 2
        }
      }
    } else {
      Add-Target "build/$($child.Name)" $child.FullName 2
    }
  }
  Add-Target '.dart_tool/flutter_build' (Join-Path $root '.dart_tool\flutter_build') 2
  Add-Target '.gradle/' (Join-Path $root '.gradle') 2
  Add-Target 'android/.gradle' (Join-Path $root 'android\.gradle') 2
  Add-Target 'android/app/build' (Join-Path $root 'android\app\build') 2
}

# --- deep level: whole build tree, equivalent to flutter clean ----------------
if ($selectedRank -ge $rankOf.deep) {
  Add-Target 'build/ (all)' (Join-Path $root 'build') 3
  Add-Target '.dart_tool/ (all)' (Join-Path $root '.dart_tool') 3
}

# --- global caches (opt-in) --------------------------------------------------
if ($IncludeGlobalCaches) {
  $gradleHome = if ($env:GRADLE_USER_HOME) { $env:GRADLE_USER_HOME } else { Join-Path $env:USERPROFILE '.gradle' }
  Add-Target 'gradle caches' (Join-Path $gradleHome 'caches') 2 -Global
  $tempRoot = [System.IO.Path]::GetTempPath()
  foreach ($pattern in @('flutter_tools.*', 'robolectric-nativeruntime*', 'iris_scale*')) {
    foreach ($dir in @(Get-ChildItem -LiteralPath $tempRoot -Directory -Filter $pattern -ErrorAction SilentlyContinue)) {
      # A killed flutter run leaves hundreds of empty shells behind, often with
      # empty subfolders inside. They take no space, so listing them would bury
      # the few folders that do.
      $size = Get-ItemBytes $dir.FullName
      if ($size -le 0) { continue }
      Add-Target ("temp/" + $dir.Name) $dir.FullName 1 -Global -SizeBytes $size
    }
  }
}

if ($IncludePubCache) {
  $pubCache = if ($env:PUB_CACHE) { $env:PUB_CACHE } else { Join-Path $env:USERPROFILE 'AppData\Local\Pub\Cache' }
  Add-Target 'pub cache' $pubCache 3 -Global
}

# A parent target swallows its children: deep must not list build/app/x twice.
$ordered = @($targets | Sort-Object -Property { $_.FullPath.Length })
$pruned = New-Object System.Collections.ArrayList
foreach ($target in $ordered) {
  $inside = $false
  foreach ($kept in $pruned) {
    if (-not $target.Global -and -not $kept.Global -and (Test-PathInside $kept.FullPath $target.FullPath)) { $inside = $true; break }
  }
  if (-not $inside) { $null = $pruned.Add($target) }
}

# Parent-first is what pruning needs; the table reads better grouped by level.
$display = @($pruned | Sort-Object -Property @{ Expression = { $_.Rank } }, @{ Expression = { $_.Name } })

$gradleTargets = @($pruned | Where-Object { $_.FullPath -match '[\\/]\.gradle([\\/]|$)' })

if ($Apply -and -not $SkipGradleStop -and $gradleTargets.Count -gt 0) {
  $gradlew = Join-Path $root 'android\gradlew.bat'
  if (Test-Path -LiteralPath $gradlew) {
    try {
      Write-Host 'stopping gradle daemons...'
      & $gradlew --stop 2>&1 | Out-Null
    } catch {
      Write-Host 'warning: gradlew --stop failed; locked files will be skipped'
    }
  }
}

# Re-read after the daemon stop: a lingering java process is the daemon this
# script just asked to exit, not a build in progress.
#
# A plain `java` (the idle Gradle daemon) and `dart` (the analysis server the
# IDE keeps alive) are always present and hold none of the build outputs. Only
# a command line that is actually compiling counts, and only when deleting: a
# report must describe the plan, not the current process table.
function Get-BusyBuilds {
  $result = New-Object System.Collections.ArrayList
  try {
    $candidates = @(Get-CimInstance -ClassName Win32_Process -ErrorAction Stop |
      Where-Object { $_.Name -match '^(java|dart|flutter|dartaotruntime)\.exe$' })
  } catch {
    return @()
  }
  foreach ($proc in $candidates) {
    $cmd = [string]$proc.CommandLine
    if (-not $cmd) { continue }
    if ($cmd -match 'GradleDaemon') { continue }
    if ($cmd -match 'analysis_server|dartdev_server|dartvm_service') { continue }
    if ($cmd -match '(flutter_tools\.snapshot|build_runner|dart\.exe|flutter\.exe).*\b(build|run|test|clean|get|pub)\b') {
      $null = $result.Add($proc.Name)
    }
  }
  return @($result | Sort-Object -Unique)
}
$busyNames = @()
if ($Apply -and -not $Force) { $busyNames = @(Get-BusyBuilds) }

function Get-FreeBytes([string]$Path) {
  try {
    $qualifier = Split-Path -Qualifier ([System.IO.Path]::GetFullPath($Path))
    $drive = Get-PSDrive -Name $qualifier.TrimEnd(':') -ErrorAction Stop
    return [long]$drive.Free
  } catch {
    return [long](-1)
  }
}

# Global caches sit on the system drive while the checkout may be on another
# one; report every drive a target touches instead of only the repository's.
# An array of rows, not a hashtable: PowerShell enumerates a returned hashtable
# into DictionaryEntry values and the binding silently changes shape.
function Get-DriveFree([string[]]$Paths) {
  $seen = @{}
  $rows = New-Object System.Collections.ArrayList
  foreach ($path in $Paths) {
    try {
      $qualifier = Split-Path -Qualifier ([System.IO.Path]::GetFullPath($path))
      if (-not $qualifier) { continue }
      $key = $qualifier.TrimEnd(':')
      if ($seen.ContainsKey($key)) { continue }
      $seen[$key] = $true
      $free = Get-FreeBytes $path
      $null = $rows.Add([pscustomobject]@{ Drive = $key; Free = $free })
    } catch { }
  }
  return @($rows)
}

function Write-FreeSpace {
  param([object[]]$Before, [object[]]$After)

  $first = $true
  foreach ($entry in @($Before | Sort-Object -Property Drive)) {
    if ($entry.Free -lt 0) { continue }
    $label = if ($first) { 'free space : ' } else { '             ' }
    $first = $false

    $afterFree = [long](-1)
    if ($null -ne $After) {
      $match = @($After | Where-Object { $_.Drive -eq $entry.Drive })
      if ($match.Count -gt 0) { $afterFree = [long]$match[0].Free }
    }

    if ($afterFree -ge 0) {
      Write-Host ("{0}{1}: {2} -> {3}" -f $label, $entry.Drive, (Format-Bytes $entry.Free), (Format-Bytes $afterFree))
    } else {
      Write-Host ("{0}{1}: {2}" -f $label, $entry.Drive, (Format-Bytes $entry.Free))
    }
  }
}

$allPaths = @($root) + @($display | ForEach-Object { $_.FullPath })
$freeBefore = Get-DriveFree $allPaths

Write-Host ''
Write-Host ("repository : {0}" -f $root)
Write-Host ("mode       : {0}" -f $(if ($Apply) { 'apply (deleting)' } else { 'report only (pass -Apply to delete)' }))
Write-Host ("level      : {0}" -f $Level)
Write-Host ("keep       : {0}  (newest {1} each)" -f (($Keep -join ', ')), $KeepLast)
if ($OlderThanDays -gt 0) { Write-Host ("shield     : newer than {0} day(s)" -f $OlderThanDays) }
Write-Host ''

$header = "{0,-44} {1,10} {2,-6} {3}" -f 'TARGET', 'SIZE', 'ACTION', 'DETAIL'
Write-Host $header
Write-Host ('-' * 96)

[long]$reclaimable = 0
[long]$deleted = 0
$deleteCount = 0
$keepCount = 0
$skipCount = 0
$failures = New-Object System.Collections.ArrayList

foreach ($target in $display) {
  if ($target.SizeBytes -lt 0) { $target.SizeBytes = Get-ItemBytes $target.FullPath }

  $action = 'delete'
  $detail = $target.Reason
  if ($target.ForcedAction) { $action = $target.ForcedAction }

  # A retained package is done; everything else still has to pass the safety
  # gates, including the packages this script itself decided to drop.
  if ($action -ne 'keep') {
    $relative = $null
    if (-not $target.Global) { $relative = Get-RelativePath $root $target.FullPath }

    $block = $null
    if ($target.Global) {
      # A global cache lives outside the checkout by design.
      $block = $null
    } elseif (-not (Test-PathInside $root $target.FullPath)) {
      $block = 'outside repository'
    } else {
      $block = Get-BlockReason $relative
    }

    if ($block) {
      $action = 'skip'; $detail = $block
    } elseif (-not $target.Global -and $target.FullPath -match '[\\/](build|\.gradle|\.dart_tool)([\\/]|$)' -and $busyNames.Count -gt 0 -and -not $Force) {
      $action = 'skip'; $detail = 'running: ' + ($busyNames -join ',')
    }
  }

  if ($action -eq 'skip') { $skipCount++ }
  elseif ($action -eq 'keep') { $keepCount++ }
  else { $deleteCount++; $reclaimable += $target.SizeBytes }

  Write-Host ("{0,-44} {1,10} {2,-6} {3}" -f $target.Name, (Format-Bytes $target.SizeBytes), $action, $detail)

  if ($action -ne 'delete' -or -not $Apply) { continue }

  try {
    Remove-Item -LiteralPath $target.FullPath -Recurse -Force -ErrorAction Stop
    $deleted += $target.SizeBytes
  } catch {
    $null = $failures.Add("$($target.Name): $($_.Exception.Message)")
  }
}

Write-Host ('-' * 96)
Write-Host ("{0} delete, {1} keep, {2} skip" -f $deleteCount, $keepCount, $skipCount)

$freeAfter = Get-DriveFree $allPaths
if ($Apply) {
  Write-Host ("reclaimed  : {0}" -f (Format-Bytes $deleted))
  Write-FreeSpace $freeBefore $freeAfter
} else {
  Write-Host ("reclaimable: {0}" -f (Format-Bytes $reclaimable))
  Write-FreeSpace $freeBefore $null
  Write-Host 'nothing was deleted; re-run with -Apply'
}

if ($failures.Count -gt 0) {
  Write-Host ''
  foreach ($failure in $failures) { [Console]::Error.WriteLine("failed: $failure") }
  Write-Host 'some targets could not be removed (a file lock is the usual cause); close the build and retry'
  exit 1
}

if ($Apply -and $selectedRank -ge $rankOf.deep) {
  Write-Host ''
  Write-Host 'deep clean: run flutter pub get and build_runner before the next build'
}

exit 0
