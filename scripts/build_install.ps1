#!/usr/bin/env pwsh
#Requires -Version 5.1
<#
.SYNOPSIS
  Build the Android APK matching the connected device ABI and install it.

.DESCRIPTION
  Mirrors the local build/install flow used by the Aves project, but with
  IRIS's two flavors and the split-APK versionCode offsets documented in
  AGENTS.md:

    1. require exactly one ready adb device (or -Serial);
    2. read ro.product.cpu.abi (fallback: ro.product.cpu.abilist);
    3. resolve the flavor/mode package id and APK path;
    4. optionally run codegen, then build ONLY that ABI with --split-per-abi;
    5. run scripts/check-apk-install.ps1 (downgrade / split-mix guard);
    6. adb install -r, then read back versionName/versionCode and compare with
       the pending APK.

  A split APK carries a +2000 (arm64) or +1000 (32-bit / x86_64) versionCode
  offset. Installing it and later running via Android Studio / flutter run
  (universal, plain base) is a DOWNGRADE and forces uninstall + data loss.

.PARAMETER Mode
  debug | profile | release. Default: release.

.PARAMETER Flavor
  tifi7 | nini22p. Default: tifi7 (the published flavor).

.PARAMETER Serial
  Target device serial when several devices are connected.

.PARAMETER Codegen
  Run flutter pub get + build_runner before the build.

.PARAMETER SkipBuild
  Reuse the APK already in build/app/outputs/flutter-apk (still guards and
  installs). Useful right after a manual build.

.PARAMETER DryRun
  Print the detected target and the commands, then exit without doing work.

.EXAMPLE
  pwsh -NoProfile -File scripts/build_install.ps1 -DryRun
  pwsh -NoProfile -File scripts/build_install.ps1
  pwsh -NoProfile -File scripts/build_install.ps1 -SkipBuild -Serial DEVICE
#>
[CmdletBinding()]
param(
  [ValidateSet('debug', 'profile', 'release')]
  [string]$Mode = 'release',
  [ValidateSet('tifi7', 'nini22p')]
  [string]$Flavor = 'tifi7',
  [string]$Serial = '',
  [switch]$Codegen,
  [switch]$SkipBuild,
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Die([string]$Message) {
  [Console]::Error.WriteLine("error: $Message")
  exit 1
}

# Same offsets as scripts/check-apk-install.ps1 and the Gradle split build.
$abiTarget = @{
  'arm64-v8a'   = 'android-arm64'
  'armeabi-v7a' = 'android-arm'
  'x86_64'      = 'android-x64'
}
$abiOffset = @{
  'arm64-v8a'   = 2000
  'armeabi-v7a' = 1000
  'x86_64'      = 1000
}

function Get-VersionBase {
  $path = 'android/version.properties'
  if (Test-Path -LiteralPath $path) {
    foreach ($line in (Get-Content -LiteralPath $path)) {
      if ($line -match '^\s*versionCode\s*=\s*(\d+)\s*$') {
        return [int]$Matches[1]
      }
    }
  }
  return $null
}

function Get-SdkRoot {
  if ($env:ANDROID_HOME) { return $env:ANDROID_HOME }
  if ($env:ANDROID_SDK_ROOT) { return $env:ANDROID_SDK_ROOT }
  # Gradle writes the real SDK location here on machines with no Android env
  # vars; without this probe the post-install comparison uses a guessed code.
  $p = 'android/local.properties'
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

function Get-ApkVersionCode {
  param([string]$Path, [int]$Fallback)

  $patterns = New-Object System.Collections.Generic.List[string]
  $sdk = Get-SdkRoot
  foreach ($root in @($sdk, $env:ANDROID_HOME, $env:ANDROID_SDK_ROOT)) {
    if ($root) { $patterns.Add((Join-Path $root 'build-tools\*\aapt.exe')) }
  }
  $patterns.Add('aapt')

  foreach ($pattern in $patterns) {
    try {
      if ($pattern -like '*`**') {
        $hit = Get-ChildItem -Path $pattern -ErrorAction SilentlyContinue |
          Sort-Object FullName -Descending | Select-Object -First 1
        if (-not $hit) { continue }
        $exe = $hit.FullName
      } else {
        if (-not (Get-Command $pattern -ErrorAction SilentlyContinue)) { continue }
        $exe = $pattern
      }
      $out = & $exe dump badging $Path 2>$null | Select-String 'versionCode'
      if ($out -and $out.ToString() -match "versionCode='(\d+)'") {
        return [int]$Matches[1]
      }
    } catch {
      continue
    }
  }
  # Without aapt the expected code is only an estimate: a stale APK reused with
  # -SkipBuild after a version bump would otherwise fail the read-back check.
  Write-Warning 'aapt unavailable: pending versionCode is estimated from android/version.properties.'
  return $Fallback
}

function Get-InstalledVersionCode {
  param([string]$PackageId)
  $info = & adb -s $Serial shell dumpsys package $PackageId 2>$null
  foreach ($line in $info) {
    if ($line -match 'versionCode=(\d+)') { return [int]$Matches[1] }
  }
  return $null
}

function Get-InstalledVersionName {
  param([string]$PackageId)
  $info = & adb -s $Serial shell dumpsys package $PackageId 2>$null
  foreach ($line in $info) {
    if ($line -match 'versionName=(\S+)') { return $Matches[1] }
  }
  return ''
}

$repoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $repoRoot

if (-not (Get-Command adb -ErrorAction SilentlyContinue)) {
  Die 'adb not found in PATH'
}

# Exactly one target, or an explicit serial.
$ready = New-Object System.Collections.Generic.List[string]
foreach ($line in (& adb devices 2>$null)) {
  if ($line -match '^(\S+)\s+device(\s|$)') { $ready.Add($Matches[1]) }
}
if ($Serial) {
  if ($ready -notcontains $Serial) { Die "device is not ready: $Serial" }
} else {
  if ($ready.Count -eq 0) { Die 'no connected device is ready for adb' }
  if ($ready.Count -gt 1) {
    Die "several devices are ready: $($ready -join ', ') (use -Serial)"
  }
  $Serial = $ready[0]
}

$rawAbi = ((& adb -s $Serial shell getprop ro.product.cpu.abi 2>$null) -join '').Trim()
if (-not $abiTarget.ContainsKey($rawAbi)) {
  $abilist = ((& adb -s $Serial shell getprop ro.product.cpu.abilist 2>$null) -join '').Trim()
  foreach ($candidate in ($abilist -split ',')) {
    $candidate = $candidate.Trim()
    if ($abiTarget.ContainsKey($candidate)) {
      $rawAbi = $candidate
      break
    }
  }
}
if (-not $abiTarget.ContainsKey($rawAbi)) {
  Die "unsupported device ABI: '$rawAbi' (abilist: '$abilist')"
}
$abi = $rawAbi

$packageId = 'nini22p.iris'
if ($Flavor -eq 'tifi7') { $packageId += '.tifi7' } else { $packageId += '.nini22p' }
if ($Mode -eq 'debug') { $packageId += '.debug' }

$apkDir = Join-Path $repoRoot 'build\app\outputs\flutter-apk'
$apk = Join-Path $apkDir "app-$abi-$Flavor-$Mode.apk"
$base = Get-VersionBase
$expectedCode = $null
if ($null -ne $base) { $expectedCode = $base + $abiOffset[$abi] }

if ($DryRun) {
  Write-Host "device:   $Serial ($rawAbi -> $abi)"
  Write-Host "flavor:   $Flavor, mode: $Mode, package: $packageId"
  Write-Host "apk:      $apk"
  Write-Host "commands:"
  if (-not $SkipBuild) {
    if ($Codegen) {
      Write-Host '  flutter pub get'
      Write-Host '  dart run build_runner build --delete-conflicting-outputs'
    }
    Write-Host '  flutter gen-l10n'
    Write-Host "  flutter build apk --$Mode --split-per-abi --flavor $Flavor --target-platform $($abiTarget[$abi])"
  }
  Write-Host "  pwsh -NoProfile -File scripts/check-apk-install.ps1 -ApkPath $apk -AppId $packageId -Serial $Serial"
  Write-Host "  adb -s $Serial install -r $apk"
  exit 0
}

if (-not $SkipBuild -and $Mode -eq 'release' -and
  -not (Test-Path -LiteralPath 'android/key.properties')) {
  Die 'release needs android/key.properties; refusing to build an unsigned APK'
}

if (-not $SkipBuild) {
  if ($Codegen) {
    & flutter pub get
    if ($LASTEXITCODE -ne 0) { Die 'flutter pub get failed' }
    & dart run build_runner build --delete-conflicting-outputs
    if ($LASTEXITCODE -ne 0) { Die 'build_runner failed' }
  }
  & flutter gen-l10n
  if ($LASTEXITCODE -ne 0) { Die 'flutter gen-l10n failed' }

  Write-Host "Building $Mode split APK for $abi ..." -ForegroundColor Cyan
  & flutter build apk "--$Mode" --split-per-abi --flavor $Flavor `
    --target-platform $abiTarget[$abi]
  if ($LASTEXITCODE -ne 0) { Die "flutter build apk failed ($LASTEXITCODE)" }
}

if (-not (Test-Path -LiteralPath $apk)) {
  Get-ChildItem -Path $apkDir -Filter '*.apk' -ErrorAction SilentlyContinue |
    ForEach-Object { [Console]::Error.WriteLine("  candidate: $($_.FullName)") }
  Die "APK not found: $apk"
}

$guard = Join-Path $PSScriptRoot 'check-apk-install.ps1'
Write-Host 'Checking install safety ...' -ForegroundColor Cyan
& pwsh -NoProfile -File $guard -ApkPath $apk -AppId $packageId -Serial $Serial
if ($LASTEXITCODE -ne 0) { Die 'install guard blocked the APK (see the message above)' }

$pendingCode = Get-ApkVersionCode -Path $apk -Fallback $(if ($null -eq $expectedCode) { 0 } else { $expectedCode })

Write-Host "Installing $apk to $Serial ..." -ForegroundColor Cyan
$installOutput = & adb -s $Serial install -r $apk 2>&1
$installStatus = $LASTEXITCODE
$installOutput | ForEach-Object { Write-Host $_ }
if ($installStatus -ne 0) {
  $text = ($installOutput | Out-String)
  if ($text -match 'INSTALL_FAILED_(UPDATE_INCOMPATIBLE|DOWNGRADE)|signature') {
    [Console]::Error.WriteLine(
      'hint: signature conflict or downgrade; uninstall clears that app data')
  }
  Die "adb install failed ($installStatus)"
}

$installedCode = Get-InstalledVersionCode -PackageId $packageId
$installedName = Get-InstalledVersionName -PackageId $packageId
Write-Host "installed $packageId versionName=$installedName versionCode=$installedCode" -ForegroundColor Green
if ($null -eq $installedCode -or $installedCode -ne $pendingCode) {
  Die "versionCode mismatch: installed $installedCode, apk $pendingCode"
}
