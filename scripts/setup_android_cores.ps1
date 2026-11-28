<#
.SYNOPSIS
  Reproducibly downloads, compiles, stages, and verifies all Azadi VPN Android
  multi-core native binaries (`.aar`, `.so`) and Smart Route `.srs` rule-sets.

.DESCRIPTION
  Keeps heavy binaries out of Git history (`app/android/app/libs/*.aar` and
  `app/android/app/src/main/jniLibs/**/*.so` remain git-ignored) while ensuring
  reproducible local and CI builds with SHA-256 verification and 16 KB ELF
  page-size checks (Google Play `targetSdk 36` compliance).
#>
[CmdletBinding()]
param(
  [string]$WorkDir = "",
  [string]$SdkRoot = $(if ($env:ANDROID_HOME) { $env:ANDROID_HOME } elseif (Test-Path "F:\Dev\Android\Sdk") { "F:\Dev\Android\Sdk" } else { "$env:LOCALAPPDATA\Android\Sdk" }),
  [string]$NdkVersion = "28.2.13676358",
  [string]$JavaHome = $(if ($env:JAVA_HOME) { $env:JAVA_HOME } elseif (Test-Path "C:\Program Files\Java\jdk-22") { "C:\Program Files\Java\jdk-22" } else { "" }),
  [switch]$VerifyOnly
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem

$scriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$repoRoot = Split-Path -Parent $scriptDir
if ([string]::IsNullOrWhiteSpace($WorkDir)) {
  $WorkDir = Join-Path $repoRoot ".cores-build"
}
$appAndroid = Join-Path $repoRoot "app\android\app"
$checksumFile = Join-Path $PSScriptRoot "SHA256SUMS"

$singBoxTag = "v1.14.5"
$gomobileVer = "v0.1.12"
$aetherTag = "v2.4.0"
$aetherArm64Sha = "02f1a1d673cf2f3e5592c90ce7ef4d6f03e218d41a333bdd175e0da92ce2073c"
$aetherArmv7Sha = "13a170d175eab5a64d69c6fa3c174430754f01171d616a00eba0b3598315da1d"
$hevTag = "2.20.0"
$hevAarSha = "ae8a2e96b80b4eccccd037805a4bb4a278090c89dbcae8bc6fcb7634e9a255b9"
$iranRulesCommit = "99e8211732df9597b413bfb5a1f0d59b4d9d0e2a"

function Assert-FileSha256([string]$Path, [string]$ExpectedHash) {
  if (!(Test-Path $Path)) {
    throw "Missing file for checksum check: $Path"
  }
  $actual = (Get-FileHash -Path $Path -Algorithm SHA256).Hash.ToLowerInvariant()
  if ($actual -ne $ExpectedHash.ToLowerInvariant()) {
    throw "SHA-256 mismatch for $Path`n  expected: $ExpectedHash`n  actual:   $actual"
  }
}

function Verify-StagedChecksums {
  Write-Output "=== Verifying scripts/SHA256SUMS ==="
  $lines = Get-Content -Path $checksumFile | Where-Object { $_ -and -not $_.StartsWith('#') }
  foreach ($line in $lines) {
    if ($line -match '^([a-fA-F0-9]{64})\s+(.+)$') {
      $expected = $matches[1].ToLowerInvariant()
      $relPath = $matches[2].Trim().Replace('/', '\')
      $fullPath = Join-Path $repoRoot $relPath
      Assert-FileSha256 -Path $fullPath -ExpectedHash $expected
      Write-Output "  OK: $relPath"
    }
  }
}

function Verify-16KbAlignment([string]$LlvmReadobj) {
  if (!(Test-Path $LlvmReadobj)) {
    Write-Warning "llvm-readobj not found at $LlvmReadobj; skipping ELF 16 KB check."
    return
  }

  New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null
  $unpackDir = Join-Path $WorkDir "verify-libbox"
  if (Test-Path $unpackDir) { Remove-Item -Recurse -Force $unpackDir }
  [System.IO.Compression.ZipFile]::ExtractToDirectory((Join-Path $appAndroid "libs\libbox.aar"), $unpackDir)

  $hevDir = Join-Path $WorkDir "verify-hev"
  if (Test-Path $hevDir) { Remove-Item -Recurse -Force $hevDir }
  [System.IO.Compression.ZipFile]::ExtractToDirectory((Join-Path $appAndroid "libs\hev-socks5-tunnel.aar"), $hevDir)

  $targets = @(
    (Join-Path $unpackDir "jni\arm64-v8a\libbox.so"),
    (Join-Path $hevDir "jni\arm64-v8a\libhev-socks5-tunnel.so"),
    (Join-Path $appAndroid "src\main\jniLibs\arm64-v8a\libaether.so"),
    (Join-Path $appAndroid "src\main\jniLibs\arm64-v8a\liblyrebird.so"),
    (Join-Path $appAndroid "src\main\jniLibs\arm64-v8a\libpsiphon.so")
  )

  Write-Output "=== Checking 16 KB ELF LOAD alignment on arm64-v8a binaries ==="
  foreach ($elf in $targets) {
    $lines = & $LlvmReadobj -l $elf
    $inLoad = $false
    $foundAny = $false
    foreach ($line in $lines) {
      if ($line -match 'Type:\s*PT_LOAD') { $inLoad = $true }
      elseif ($line -match 'Type:\s*PT_') { $inLoad = $false }
      if ($inLoad -and $line -match 'Alignment:\s*(\d+)') {
        $foundAny = $true
        $align = [int64]$matches[1]
        if ($align -lt 16384 -or ($align % 16384) -ne 0) {
          throw "16 KB alignment failure ($align bytes) in $elf"
        }
      }
    }
    if (-not $foundAny) { throw "No PT_LOAD alignment segments parsed for $elf" }
    Write-Output "  16KB OK: $(Split-Path -Leaf $elf)"
  }
}

$ndkPath = Join-Path $SdkRoot "ndk\$NdkVersion"
$llvmReadobj = Join-Path $ndkPath "toolchains\llvm\prebuilt\windows-x86_64\bin\llvm-readobj.exe"

if ($VerifyOnly) {
  Verify-StagedChecksums
  Verify-16KbAlignment -LlvmReadobj $llvmReadobj
  exit 0
}

New-Item -ItemType Directory -Force -Path `
  $WorkDir, `
  "$WorkDir\downloads", `
  "$appAndroid\libs", `
  "$appAndroid\src\main\jniLibs\arm64-v8a", `
  "$appAndroid\src\main\jniLibs\armeabi-v7a", `
  "$appAndroid\src\main\assets\rules" | Out-Null

Write-Output "=== 1. Downloading pinned Aether $aetherTag Android releases ==="
$aetherArm64Tgz = "$WorkDir\downloads\aether-android-arm64.tar.gz"
$aetherArmv7Tgz = "$WorkDir\downloads\aether-android-armv7.tar.gz"
if (!(Test-Path $aetherArm64Tgz)) {
  curl.exe -fsSL "https://github.com/CluvexStudio/Aether/releases/download/$aetherTag/aether-android-arm64.tar.gz" -o $aetherArm64Tgz
}
if (!(Test-Path $aetherArmv7Tgz)) {
  curl.exe -fsSL "https://github.com/CluvexStudio/Aether/releases/download/$aetherTag/aether-android-armv7.tar.gz" -o $aetherArmv7Tgz
}
Assert-FileSha256 $aetherArm64Tgz $aetherArm64Sha
Assert-FileSha256 $aetherArmv7Tgz $aetherArmv7Sha

$aetherUnpack = "$WorkDir\aether-unpack"
New-Item -ItemType Directory -Force -Path "$aetherUnpack\arm64","$aetherUnpack\armv7" | Out-Null
tar -xf $aetherArm64Tgz -C "$aetherUnpack\arm64"
tar -xf $aetherArmv7Tgz -C "$aetherUnpack\armv7"
Copy-Item "$aetherUnpack\arm64\aether" "$appAndroid\src\main\jniLibs\arm64-v8a\libaether.so" -Force
Copy-Item "$aetherUnpack\arm64\pt\lyrebird" "$appAndroid\src\main\jniLibs\arm64-v8a\liblyrebird.so" -Force
Copy-Item "$aetherUnpack\arm64\pt\psiphon-tunnel-core" "$appAndroid\src\main\jniLibs\arm64-v8a\libpsiphon.so" -Force
Copy-Item "$aetherUnpack\armv7\aether" "$appAndroid\src\main\jniLibs\armeabi-v7a\libaether.so" -Force
Copy-Item "$aetherUnpack\armv7\pt\lyrebird" "$appAndroid\src\main\jniLibs\armeabi-v7a\liblyrebird.so" -Force
Copy-Item "$aetherUnpack\armv7\pt\psiphon-tunnel-core" "$appAndroid\src\main\jniLibs\armeabi-v7a\libpsiphon.so" -Force

Write-Output "=== 2. Downloading pinned hev-socks5-tunnel $hevTag AAR ==="
$hevAar = "$appAndroid\libs\hev-socks5-tunnel.aar"
if (!(Test-Path $hevAar)) {
  curl.exe -fsSL "https://github.com/heiher/hev-socks5-tunnel/releases/download/$hevTag/hev-socks5-tunnel.aar" -o $hevAar
}
Assert-FileSha256 $hevAar $hevAarSha

Write-Output "=== 3. Downloading pinned Iran-sing-box-rules ($iranRulesCommit) ==="
curl.exe -fsSL "https://raw.githubusercontent.com/Chocolate4U/Iran-sing-box-rules/$iranRulesCommit/geoip-ir.srs" -o "$appAndroid\src\main\assets\rules\geoip-ir.srs"
curl.exe -fsSL "https://raw.githubusercontent.com/Chocolate4U/Iran-sing-box-rules/$iranRulesCommit/geosite-ir.srs" -o "$appAndroid\src\main\assets\rules\geosite-ir.srs"

Write-Output "=== 4. Building pinned sing-box $singBoxTag libbox.aar (if not staged) ==="
$libboxAar = "$appAndroid\libs\libbox.aar"
$needBuildLibbox = $true
if (Test-Path $libboxAar) {
  try {
    Assert-FileSha256 $libboxAar "eb5851644181e7407dd0fe42669483e0032c4d41a24266449d252cee73a4db9f"
    $needBuildLibbox = $false
    Write-Output "libbox.aar already matches pinned SHA-256; skipping rebuild."
  } catch {
    $needBuildLibbox = $true
  }
}

if ($needBuildLibbox) {
  if (!(Get-Command go -ErrorAction SilentlyContinue) -and (Test-Path "F:\Dev\Go\bin\go.exe")) {
    $env:Path = "F:\Dev\Go\bin;" + $env:Path
  }
  if (!(Get-Command go -ErrorAction SilentlyContinue)) {
    throw "Go toolchain is required to compile libbox.aar. Install GoLang.Go via winget."
  }
  if (!(Test-Path $ndkPath)) {
    throw "Android NDK $NdkVersion not found at $ndkPath"
  }
  if ($JavaHome) { $env:JAVA_HOME = $JavaHome }
  $env:ANDROID_HOME = $SdkRoot
  $env:ANDROID_NDK_HOME = $ndkPath
  $env:GOPATH = if ($env:GOPATH) { $env:GOPATH } else { "$WorkDir\go-workspace" }
  $env:Path = "$env:GOPATH\bin;" + $env:Path
  $env:CGO_LDFLAGS = "-O2 -s -w -Wl,-z,max-page-size=16384"

  $singBoxSrc = "$WorkDir\sing-box"
  if (!(Test-Path $singBoxSrc)) {
    git clone --depth 1 --branch $singBoxTag https://github.com/SagerNet/sing-box.git $singBoxSrc
  }
  Push-Location $singBoxSrc
  try {
    Remove-Item -Recurse -Force "$singBoxSrc\build" -ErrorAction SilentlyContinue
    go install -v "github.com/sagernet/gomobile/cmd/gomobile@$gomobileVer"
    go install -v "github.com/sagernet/gomobile/cmd/gobind@$gomobileVer"
    gomobile init
    $tags = "with_gvisor,with_quic,with_wireguard,with_utls,with_naive_outbound,with_clash_api,with_usbip,with_openvpn,with_openconnect,with_tailscale,ts_omit_logtail,ts_omit_ssh,ts_omit_drive,ts_omit_taildrop,ts_omit_webclient,ts_omit_doctor,ts_omit_capture,ts_omit_kube,ts_omit_aws,ts_omit_synology,ts_omit_bird,with_low_memory,badlinkname,tfogo_checklinkname0"
    $ldflags = "-X github.com/sagernet/sing-box/constant.Version=1.14.5 -X runtime.godebugDefault=multipathtcp=0,tlssha1=1 -checklinkname=0 -s -w -buildid="
    & gomobile bind -v -o $libboxAar "-target=android/arm64,android/arm" -androidapi 24 '-javapkg=io.nekohasekai' '-libname=box' -trimpath -buildvcs=false "-ldflags=$ldflags" "-tags=$tags" ./experimental/libbox
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
  } finally {
    Pop-Location
  }
}

Verify-StagedChecksums
Verify-16KbAlignment -LlvmReadobj $llvmReadobj
Write-Output "=== Android cores setup completed & verified cleanly ==="
