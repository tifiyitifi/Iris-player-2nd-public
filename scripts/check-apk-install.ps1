#!/usr/bin/env pwsh
#Requires -Version 5.1
<#
.SYNOPSIS
  Pre-install guard for Android APKs: prevents accidental versionCode
  downgrade (+ uninstall + data loss) and detects split→universal mix.

  Rules (per user spec):
    - downgrade: pending < installed  -> must warn (would require uninstall)
    - excessive jump: pending - installed > 600 -> warn (split's +2000/+1000 is split, normal commit is +1)

  Usage:
    pwsh scripts/check-apk-install.ps1 [path/to.apk]
    pwsh scripts/check-apk-install.ps1 -ApkPath build/app/outputs/flutter-apk/app-tifi7-debug.apk
    pwsh scripts/check-apk-install.ps1 -ApkPath <apk> -AppId <packageId> -Serial <device>
    pwsh scripts/check-apk-install.ps1 -SelfTest
  Pass -Serial whenever several devices are connected; otherwise the installed
  probe cannot read the target and the guard must not claim a safe install.
  Exit 0 = safe, 1 = blocked / probe could not run (fail closed).

  Notes:
    - Reads pending versionCode via: aapt dump badging (preferred; SDK from
      ANDROID_HOME / ANDROID_SDK_ROOT / android/local.properties sdk.dir)
      -> file-name fallback (arm64=+2000, armeabi-v7a/x86_64=+1000 per
      AGENTS.md:469) -> version.properties base fallback
    - Reads installed versionCode via: adb shell dumpsys package <appId>
      (queries both iris and iris.tifi7 flavors)
    - Never modifies files. Pure read/inspect.
#>
[CmdletBinding()]
param(
  [Parameter(Position = 0)]
  [string]$ApkPath = "build/app/outputs/flutter-apk/app-tifi7-debug.apk",

  [string]$AppId = "",

  # Target device for the installed-version probe. Required when more than one
  # device is connected: without it every `adb shell` call fails and the guard
  # would report "fresh install -> safe" without reading anything.
  [string]$Serial = "",

  [int]$ExcessiveThreshold = 600,

  [switch]$SelfTest
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# A backtick-escaped '*' is a LITERAL wildcard in a -like pattern; a bare
# command name must never take the glob branch.
$AaptGlobPattern = '*`**'

function Invoke-Adb([string[]]$argv) {
  if ($Serial) { & adb -s $Serial @argv } else { & adb @argv }
}

# Distinguishes "the device has no iris package" (a safe fresh install) from
# "the probe could not run" (no adb / no ready device / wrong Serial). The
# guard must fail closed on the latter, never print "fresh install -> safe".
function Test-AdbReady {
  if (-not (Get-Command adb -ErrorAction SilentlyContinue)) { return $false }
  try {
    $state = (Invoke-Adb @('get-state') 2>$null) -join ''
    return ($state.Trim() -eq 'device')
  } catch { return $false }
}

function Get-SdkRoot {
  if ($env:ANDROID_HOME) { return $env:ANDROID_HOME }
  if ($env:ANDROID_SDK_ROOT) { return $env:ANDROID_SDK_ROOT }
  # Gradle writes the real SDK location here on machines with no Android env
  # vars; without this probe the guard silently falls back to a filename guess.
  $p = "android/local.properties"
  if (Test-Path -LiteralPath $p) {
    foreach ($line in Get-Content -LiteralPath $p) {
      if ($line -match '^\s*sdk\.dir\s*=\s*(.+?)\s*$') {
        $dir = $Matches[1].Trim().Trim('"').Replace('\\', '\').Replace('\:', ':')
        if (Test-Path -LiteralPath $dir) { return $dir }
      }
    }
  }
  return $null
}

function Read-VersionPropertiesBase {
  $p = "android/version.properties"
  if (Test-Path -LiteralPath $p) {
    foreach ($line in Get-Content -LiteralPath $p) {
      if ($line -match '^\s*versionCode\s*=\s*(\d+)\s*$') { return [int]$Matches[1] }
    }
  }
  return $null
}

function Get-PendingVersionCode {
  param([string]$Path)
  # 1) aapt dump badging (most accurate)
  $roots = @()
  $sdk = Get-SdkRoot
  foreach ($root in @($sdk, $env:ANDROID_HOME, $env:ANDROID_SDK_ROOT)) {
    if ($root -and $roots -notcontains $root) { $roots += $root }
  }
  $aaptCandidates = @()
  foreach ($root in $roots) { $aaptCandidates += (Join-Path $root 'build-tools\*\aapt.exe') }
  $aaptCandidates += 'aapt'
  $script:PendingSource = 'estimate'
  foreach ($pat in $aaptCandidates) {
    try {
      $aapt = $null
      # Only the build-tools glob takes this branch; the bare `aapt` name
      # still reaches Get-Command (see the -SelfTest assertions).
      if ($pat -like $AaptGlobPattern) {
        $hits = Get-ChildItem -Path $pat -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | Select-Object -First 1
        if ($hits) { $aapt = $hits.FullName }
      } elseif (Get-Command $pat -ErrorAction SilentlyContinue) {
        $aapt = $pat
      }
      if (-not $aapt -or -not (Test-Path -LiteralPath $Path)) { continue }
      $out = & $aapt dump badging $Path 2>$null | Select-String "versionCode"
      if ($out -and $out.ToString() -match "versionCode='(\d+)'") {
        $script:PendingSource = 'aapt'
        return [int]$Matches[1]
      }
    } catch { continue }
  }
  # 2) file-name heuristic (split): AGENTS.md:469 arm64 ~ base+2000
  $base = Read-VersionPropertiesBase
  if ($null -ne $base -and (Test-Path -LiteralPath $Path)) {
    $name = Split-Path -Leaf $Path
    if ($name -match "arm64") { return $base + 2000 }
    if ($name -match "armeabi|arm-v7a|x86_64") { return $base + 1000 }
    return $base
  }
  return $base
}

function Get-InstalledVersionCode {
  param([string]$AppIdHint)
  $ids = @()
  if ($AppIdHint) { $ids += $AppIdHint }
  $ids += @("nini22p.iris.tifi7", "nini22p.iris", "iris.tifi7", "iris", "com.example.iris")
  # also probe via adb shell pm list packages
  try {
    $list = Invoke-Adb @('shell', 'pm', 'list', 'packages') 2>$null
    foreach ($line in $list) {
      if ($line -match "package:(.*iris.*)") {
        $pkg = $Matches[1].Trim()
        if ($pkg -and $ids -notcontains $pkg) { $ids += $pkg }
      }
    }
  } catch {}

  foreach ($id in $ids) {
    try {
      $out = Invoke-Adb @('shell', 'dumpsys', 'package', $id) 2>$null
      foreach ($line in $out) {
        if ($line -match 'versionCode=(\d+)') { return @{ appId = $id; versionCode = [int]$Matches[1] } }
      }
    } catch { continue }
  }
  return $null
}

if ($SelfTest) {
  $script:failures = 0
  function Assert([bool]$Ok, [string]$What) {
    if ($Ok) { Write-Host "[PASS] $What" }
    else { Write-Host "[FAIL] $What"; $script:failures++ }
  }
  Assert (-not ('aapt' -like $AaptGlobPattern)) `
    'bare aapt is not treated as a build-tools glob'
  Assert ('C:\work\build-tools\*\aapt.exe' -like $AaptGlobPattern) `
    'build-tools glob is recognised'
  $savedHome = $env:ANDROID_HOME
  $savedRoot = $env:ANDROID_SDK_ROOT
  $env:ANDROID_HOME = ''
  $env:ANDROID_SDK_ROOT = ''
  Assert ($null -ne (Get-SdkRoot)) 'sdk.dir resolves from android/local.properties'
  $env:ANDROID_HOME = $savedHome
  $env:ANDROID_SDK_ROOT = $savedRoot
  if ($script:failures -gt 0) { exit 1 }
  Write-Host '[self-test] all 3 case(s) passed'
  exit 0
}

$pending = Get-PendingVersionCode -Path $ApkPath
if ($null -eq $pending) {
  Write-Warning "[check-apk-install] BLOCKED: cannot determine pending versionCode (apk not found or no aapt). apk=$ApkPath"
  Write-Host "[check-apk-install] tip: build first with: flutter build apk --debug --flavor tifi7  (universal, see AGENTS.md:474)"
  exit 1
}
if ($script:PendingSource -ne 'aapt') {
  Write-Warning "[check-apk-install] aapt unavailable: pending versionCode=$pending is ESTIMATED from the APK name + android/version.properties, not read from the APK."
}

$installed = Get-InstalledVersionCode -AppIdHint $AppId
if ($null -eq $installed) {
  if (-not (Test-AdbReady)) {
    Write-Warning "[check-apk-install] BLOCKED: cannot read the installed version (adb unavailable, no ready device, or several devices without -Serial)."
    Write-Host "[check-apk-install] run 'adb devices' and pass -Serial for the target."
    exit 1
  }
  Write-Host "[check-apk-install] no installed iris package found on the ready device (fresh install). pending=$pending apk=$ApkPath -> safe."
  exit 0
}

$installedVc = $installed.versionCode
$installedId = $installed.appId
$delta = $pending - $installedVc

Write-Host "[check-apk-install] installed $installedId versionCode=$installedVc  pending $ApkPath versionCode=$pending  delta=$delta  threshold=$ExcessiveThreshold"

# Rule 1: downgrade
if ($pending -lt $installedVc) {
  Write-Warning "[check-apk-install] BLOCKED: downgrade ($pending < $installedVc) -> Android will require uninstall + DATA LOSS."
  Write-Host "  Fix: install the same form (universal vs split, debug vs release) and same flavor."
  Write-Host "  Studio Run users: keep Run config --flavor tifi7 + Build Variants tifi7Debug; do not install CI split apks on the dev device."
  Write-Host "  If you must downgrade, use: adb install -d <apk>  (still risky) or adb uninstall -k $installedId first."
  exit 1
}

# Rule 2: excessive jump (>600 per user spec) -> split mix
if ($delta -gt $ExcessiveThreshold) {
  Write-Warning "[check-apk-install] BLOCKED: excessive jump (+$delta > $ExcessiveThreshold). Likely split(+2000) vs universal mix."
  Write-Host "  Fix: use the universal apk for manual installs: build/app/outputs/flutter-apk/app-tifi7-debug.apk"
  Write-Host "  CI split apks (IRIS-android-*.apk) are for distribution only (ci.yml:96 --split-per-abi)."
  exit 1
}

Write-Host "[check-apk-install] OK: safe to install (delta=$delta within threshold)."
exit 0
