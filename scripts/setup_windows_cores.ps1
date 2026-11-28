<#
.SYNOPSIS
  Reproducibly downloads, verifies, and stages all Azadi VPN Windows (x64)
  multi-core native binaries (`sing-box.exe`, `aether.exe`, `pt/lyrebird.exe`,
  `pt/psiphon-tunnel-core.exe`, and `wintun.dll`).

.DESCRIPTION
  Keeps heavy Windows binaries out of Git history (`app/windows/cores/` stays
  git-ignored) while guaranteeing exact upstream SHA-256 verification and
  deterministic CI / local setup via `scripts/SHA256SUMS`.
#>
[CmdletBinding()]
param(
  [string]$WorkDir = "",
  [switch]$VerifyOnly
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem

$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$repoRoot = Split-Path -Parent $scriptDir
if ([string]::IsNullOrWhiteSpace($WorkDir)) {
  $WorkDir = Join-Path $repoRoot ".cores-build"
}

$winCoresDir = Join-Path $repoRoot "app\windows\cores"
$checksumFile = Join-Path $scriptDir "SHA256SUMS"

$singBoxVer = "1.14.5"
$singBoxUrl = "https://github.com/SagerNet/sing-box/releases/download/v$singBoxVer/sing-box-$singBoxVer-windows-amd64.zip"
$singBoxZipSha = "b935f7b38bffcc1f600165e79e5d0c2d58b547942ac1b6cf61a27b5447c089e7"

$aetherTag = "v2.4.0"
$aetherUrl = "https://github.com/CluvexStudio/Aether/releases/download/$aetherTag/aether-windows-x86_64.zip"
$aetherZipSha = "21b1444628d37121e873878e2eddd7932215418af1a2a12470caee5809026f1a"

$wintunVer = "0.14.1"
$wintunUrl = "https://www.wintun.net/builds/wintun-$wintunVer.zip"
$wintunZipSha = "07c256185d6ee3652e09fa55c0b673e2624b565e02c4b9091c79ca7d2f24ef51"

function Assert-FileSha256([string]$Path, [string]$ExpectedHash) {
  if (!(Test-Path $Path)) {
    throw "Missing file for checksum check: $Path"
  }
  $actual = (Get-FileHash -Path $Path -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($actual -ne $ExpectedHash.ToLowerInvariant()) {
    throw "SHA-256 mismatch for $Path`n  expected: $ExpectedHash`n  actual:   $actual"
  }
}

function Verify-StagedWindowsChecksums {
  Write-Output "=== Verifying Windows entries in scripts/SHA256SUMS ==="
  $lines = Get-Content -Path $checksumFile | Where-Object { $_ -and -not $_.StartsWith('#') }
  $checked = 0
  foreach ($line in $lines) {
    if ($line -match '^([a-fA-F0-9]{64})\s+(.+)$') {
      $expected = $matches[1].ToLowerInvariant()
      $relPath = $matches[2].Trim()
      if ($relPath -like 'app/windows/cores/*' -or $relPath -like 'app/android/app/src/main/assets/rules/*') {
        $winRelPath = $relPath.Replace('/', '\')
        $fullPath = Join-Path $repoRoot $winRelPath
        Assert-FileSha256 -Path $fullPath -ExpectedHash $expected
        Write-Output "  OK: $relPath"
        $checked++
      }
    }
  }
  if ($checked -lt 7) {
    throw "Expected at least 7 verified Windows/SmartRoute entries in scripts/SHA256SUMS; found $checked."
  }
}

if ($VerifyOnly) {
  Verify-StagedWindowsChecksums
  exit 0
}

$downloadsDir = Join-Path $WorkDir "downloads"
New-Item -ItemType Directory -Force -Path `
  $downloadsDir, `
  $winCoresDir, `
  (Join-Path $winCoresDir "pt"), `
  (Join-Path $winCoresDir "LICENSES") | Out-Null

Write-Output "=== 1. Downloading & verifying sing-box v$singBoxVer (windows-amd64) ==="
$sbZip = Join-Path $downloadsDir "sing-box-$singBoxVer-windows-amd64.zip"
if (!(Test-Path $sbZip)) {
  curl.exe -fsSL $singBoxUrl -o $sbZip
}
Assert-FileSha256 $sbZip $singBoxZipSha

$sbUnpack = Join-Path $WorkDir "singbox-win-unpack"
if (Test-Path $sbUnpack) { Remove-Item -Recurse -Force $sbUnpack }
[System.IO.Compression.ZipFile]::ExtractToDirectory($sbZip, $sbUnpack)
$sbExe = Get-ChildItem $sbUnpack -Recurse -Filter "sing-box.exe" | Select-Object -First 1
if (-not $sbExe) { throw "sing-box.exe not found inside $sbZip" }
Copy-Item $sbExe.FullName (Join-Path $winCoresDir "sing-box.exe") -Force
$sbLic = Get-ChildItem $sbUnpack -Recurse -Filter "LICENSE*" | Select-Object -First 1
if ($sbLic) {
  Copy-Item $sbLic.FullName (Join-Path $winCoresDir "LICENSES\sing-box-LICENSE.txt") -Force
}

Write-Output "=== 2. Downloading & verifying Aether $aetherTag (windows-x86_64) ==="
$aetherZip = Join-Path $downloadsDir "aether-windows-x86_64.zip"
if (!(Test-Path $aetherZip)) {
  curl.exe -fsSL $aetherUrl -o $aetherZip
}
Assert-FileSha256 $aetherZip $aetherZipSha

$aetherUnpack = Join-Path $WorkDir "aether-win-unpack"
if (Test-Path $aetherUnpack) { Remove-Item -Recurse -Force $aetherUnpack }
[System.IO.Compression.ZipFile]::ExtractToDirectory($aetherZip, $aetherUnpack)
$aetherExe = Get-ChildItem $aetherUnpack -Recurse -Filter "aether.exe" | Select-Object -First 1
$lyrebirdExe = Get-ChildItem $aetherUnpack -Recurse -Filter "lyrebird.exe" | Select-Object -First 1
$psiphonExe = Get-ChildItem $aetherUnpack -Recurse -Filter "psiphon-tunnel-core.exe" | Select-Object -First 1
if (-not $aetherExe -or -not $lyrebirdExe -or -not $psiphonExe) {
  throw "Expected aether.exe, lyrebird.exe, and psiphon-tunnel-core.exe inside $aetherZip"
}
Copy-Item $aetherExe.FullName (Join-Path $winCoresDir "aether.exe") -Force
Copy-Item $lyrebirdExe.FullName (Join-Path $winCoresDir "pt\lyrebird.exe") -Force
Copy-Item $psiphonExe.FullName (Join-Path $winCoresDir "pt\psiphon-tunnel-core.exe") -Force
$aetherLicDir = Get-ChildItem $aetherUnpack -Recurse -Directory -Filter "LICENSES" | Select-Object -First 1
if ($aetherLicDir) {
  Copy-Item "$($aetherLicDir.FullName)\*" (Join-Path $winCoresDir "LICENSES\") -Force -Recurse
}

Write-Output "=== 3. Downloading & verifying Wintun $wintunVer (amd64) ==="
$wintunZip = Join-Path $downloadsDir "wintun-$wintunVer.zip"
if (!(Test-Path $wintunZip)) {
  curl.exe -fsSL $wintunUrl -o $wintunZip
}
Assert-FileSha256 $wintunZip $wintunZipSha

$wintunUnpack = Join-Path $WorkDir "wintun-unpack"
if (Test-Path $wintunUnpack) { Remove-Item -Recurse -Force $wintunUnpack }
[System.IO.Compression.ZipFile]::ExtractToDirectory($wintunZip, $wintunUnpack)
$wintunDll = Join-Path $wintunUnpack "wintun\bin\amd64\wintun.dll"
if (!(Test-Path $wintunDll)) { throw "wintun.dll (amd64) not found in $wintunZip" }
Copy-Item $wintunDll (Join-Path $winCoresDir "wintun.dll") -Force
$wintunLic = Join-Path $wintunUnpack "wintun\LICENSE.txt"
if (Test-Path $wintunLic) {
  Copy-Item $wintunLic (Join-Path $winCoresDir "LICENSES\wintun-LICENSE.txt") -Force
}

Write-Output "=== 4. Staged Windows Binary SHA-256 Digests ==="
@(
  "app/windows/cores/sing-box.exe",
  "app/windows/cores/aether.exe",
  "app/windows/cores/pt/lyrebird.exe",
  "app/windows/cores/pt/psiphon-tunnel-core.exe",
  "app/windows/cores/wintun.dll"
) | ForEach-Object {
  $full = Join-Path $repoRoot ($_.Replace('/', '\'))
  $hash = (Get-FileHash -Path $full -Algorithm SHA256).Hash.ToLowerInvariant()
  Write-Output "$hash  $_"
}
