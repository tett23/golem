#!/usr/bin/env pwsh
# Prepares the native libraries of golem.exe on Windows x64 (root ADR 0668):
#
#   pwsh scripts/windows/fetch-deps.ps1
#
# - wasmtime: the x86_64-windows (MSVC) C API of the release that
#   scripts/fetch-wasmtime.sh pins, as wasmtime.dll and its import library.
# - sofel: the commit, source SHA-256 and Rust that scripts/fetch-sofel.sh
#   pins, built here with cargo for x86_64-pc-windows-msvc as a cdylib.
#
# GHC on Windows links with the MinGW lld, which cannot take the MSVC C
# runtime of a Rust staticlib. Both libraries therefore cross a C ABI DLL
# boundary: each DLL allocates and frees its own objects, and GHC links the
# import library that the DLL's own build wrote from the same exported
# symbols. The import libraries are copied as lib<name>.dll.a, which the
# MinGW lld takes for -l<name> before any static archive. The DLLs go to a
# bin directory, which the caller puts on PATH; this script prints the two
# directories, one per line, on stdout.
#
# Downloads go to GOLEM_DOWNLOADS (third_party/downloads by default) and are
# checked by SHA-256 before use, with three attempts 10 and 30 seconds
# apart, as scripts/ci/fetch-url.sh does (docs/adr/0243). The paths are
# written into cabal.project.local, as the POSIX scripts do.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$Root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$Downloads = if ($env:GOLEM_DOWNLOADS) { $env:GOLEM_DOWNLOADS } else { Join-Path $Root 'third_party/downloads' }

# The versions are those of the POSIX scripts, read from them, so that the
# two platforms cannot drift apart.
function Get-Pinned([string]$script, [string]$name) {
  $text = Get-Content -Raw (Join-Path $Root $script)
  $m = [regex]::Match($text, "(?m)^$name=(\S+)$")
  if (-not $m.Success) { throw "fetch-deps: no $name= in $script" }
  $m.Groups[1].Value
}
$WasmtimeVersion = Get-Pinned 'scripts/fetch-wasmtime.sh' 'VERSION'
$SofelVersion = Get-Pinned 'scripts/fetch-sofel.sh' 'VERSION'
$SofelCommit = Get-Pinned 'scripts/fetch-sofel.sh' 'COMMIT'
$SofelSourceSha = Get-Pinned 'scripts/fetch-sofel.sh' 'SOURCE_SHA'
$RustVersion = Get-Pinned 'scripts/fetch-sofel.sh' 'RUST_VERSION'
$EmetCommit = Get-Pinned 'scripts/fetch-emet.sh' 'EMET_COMMIT'
$EmetSha = Get-Pinned 'scripts/fetch-emet.sh' 'EMET_SHA'
$MimoidCommit = Get-Pinned 'scripts/fetch-emet.sh' 'MIMOID_COMMIT'
$MimoidSha = Get-Pinned 'scripts/fetch-emet.sh' 'MIMOID_SHA'
$EmetRustVersion = Get-Pinned 'scripts/fetch-emet.sh' 'RUST_VERSION'
$RustTarget = 'x86_64-pc-windows-msvc'

# The SHA-256 of the Windows archive of each wasmtime release. A new
# VERSION in fetch-wasmtime.sh fails here until its line is added.
$WasmtimeSha = @{
  '50.0.1' = '8b461d9dc12b076d0414b1023433bbb2dc08d3b1c0f0a156853ede35f0147802'
}[$WasmtimeVersion]
if (-not $WasmtimeSha) { throw "fetch-deps: no SHA-256 of the Windows archive of wasmtime $WasmtimeVersion" }

function Get-Sha256([string]$path) { (Get-FileHash -Algorithm SHA256 -LiteralPath $path).Hash.ToLowerInvariant() }

function Get-Pinned-File([string]$file, [string]$sha, [string]$url) {
  if ((Test-Path -LiteralPath $file) -and (Get-Sha256 $file) -eq $sha) { return }
  Remove-Item -Force -ErrorAction SilentlyContinue -LiteralPath $file
  New-Item -ItemType Directory -Force (Split-Path $file) | Out-Null
  $part = "$file.part"
  $waits = @(10, 30)
  for ($attempt = 1; $attempt -le 3; $attempt++) {
    Remove-Item -Force -ErrorAction SilentlyContinue -LiteralPath $part
    try {
      Invoke-WebRequest -Uri $url -OutFile $part -TimeoutSec 120 -MaximumRedirection 10
    } catch {
      Remove-Item -Force -ErrorAction SilentlyContinue -LiteralPath $part
      if ($attempt -eq 3) { throw "fetch-deps: $url failed: $_" }
      $wait = $waits[[Math]::Min($attempt - 1, $waits.Count - 1)]
      [Console]::Error.WriteLine("fetch-deps: $url failed: $_; next attempt in $wait s")
      Start-Sleep -Seconds $wait
      continue
    }
    $actual = Get-Sha256 $part
    if ($actual -ne $sha) {
      Remove-Item -Force -LiteralPath $part
      throw "fetch-deps: SHA-256 mismatch for ${url}: $actual, expected $sha"
    }
    Move-Item -LiteralPath $part -Destination $file
    return
  }
}

function New-TempDir([string]$parent) {
  New-Item -ItemType Directory -Force $parent | Out-Null
  $dir = Join-Path $parent ('.prepare.' + [Guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory $dir | Out-Null
  $dir
}

# --- wasmtime
$WasmtimeName = "wasmtime-v$WasmtimeVersion-x86_64-windows-c-api"
$WasmtimeDest = Join-Path $Root 'third_party/wasmtime'
$WasmtimeId = "$WasmtimeName $WasmtimeSha dll-v1"
$wasmtimeVersionFile = Join-Path $WasmtimeDest 'VERSION'
if (-not ((Test-Path $wasmtimeVersionFile) -and (Get-Content -Raw $wasmtimeVersionFile).Trim() -eq $WasmtimeId)) {
  $archive = Join-Path $Downloads "$WasmtimeName.zip"
  Get-Pinned-File $archive $WasmtimeSha "https://github.com/bytecodealliance/wasmtime/releases/download/v$WasmtimeVersion/$WasmtimeName.zip"
  $tmp = New-TempDir (Join-Path $Root 'third_party')
  try {
    Expand-Archive -LiteralPath $archive -DestinationPath $tmp
    $src = Join-Path $tmp $WasmtimeName
    $pkg = Join-Path $tmp 'package'
    New-Item -ItemType Directory (Join-Path $pkg 'lib'), (Join-Path $pkg 'bin') | Out-Null
    Copy-Item -Recurse (Join-Path $src 'include') (Join-Path $pkg 'include')
    # only the import library: the MinGW lld would take wasmtime.lib, the
    # static MSVC archive, for -lwasmtime
    Copy-Item (Join-Path $src 'lib/wasmtime.dll.lib') (Join-Path $pkg 'lib/libwasmtime.dll.a')
    Copy-Item (Join-Path $src 'lib/wasmtime.dll') (Join-Path $pkg 'bin/wasmtime.dll')
    Copy-Item (Join-Path $src 'LICENSE') (Join-Path $pkg 'LICENSE')
    Set-Content -NoNewline -LiteralPath (Join-Path $pkg 'VERSION') -Value "$WasmtimeId`n"
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue -LiteralPath $WasmtimeDest
    Move-Item -LiteralPath $pkg -Destination $WasmtimeDest
  } finally {
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue -LiteralPath $tmp
  }
}

# --- sofel
$SofelBase = Join-Path $Root 'third_party/sofel'
$SofelDest = Join-Path $SofelBase $RustTarget
$SofelId = "$SofelVersion $SofelCommit $RustTarget $SofelSourceSha dll-v1"
$sofelVersionFile = Join-Path $SofelDest 'VERSION'
if (-not ((Test-Path $sofelVersionFile) -and (Get-Content -Raw $sofelVersionFile).Trim() -eq $SofelId)) {
  $archive = Join-Path $Downloads "sofel-$SofelCommit.tar.gz"
  Get-Pinned-File $archive $SofelSourceSha "https://codeload.github.com/tett23/sofel/tar.gz/$SofelCommit"
  & rustup toolchain install $RustVersion --profile minimal --target $RustTarget | Out-Host
  if ($LASTEXITCODE -ne 0) { throw 'fetch-deps: rustup failed' }
  $tmp = New-TempDir $SofelBase
  try {
    & tar -xf $archive -C $tmp | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'fetch-deps: tar failed' }
    $src = Join-Path $tmp "sofel-$SofelCommit"
    & cargo "+$RustVersion" rustc --locked --release --manifest-path (Join-Path $src 'Cargo.toml') `
      --target-dir (Join-Path $tmp 'rust') --target $RustTarget -p sofel-capi --lib --crate-type cdylib | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'fetch-deps: cargo failed' }
    $out = Join-Path $tmp "rust/$RustTarget/release"
    $pkg = Join-Path $tmp 'package'
    New-Item -ItemType Directory (Join-Path $pkg 'include'), (Join-Path $pkg 'lib'), (Join-Path $pkg 'bin') | Out-Null
    Copy-Item (Join-Path $src 'crates/sofel-capi/include/sofel.h') (Join-Path $pkg 'include/sofel.h')
    Copy-Item (Join-Path $out 'sofel_capi.dll.lib') (Join-Path $pkg 'lib/libsofel_capi.dll.a')
    Copy-Item (Join-Path $out 'sofel_capi.dll') (Join-Path $pkg 'bin/sofel_capi.dll')
    Copy-Item (Join-Path $src 'LICENSE'), (Join-Path $src 'THIRD_PARTY_NOTICES.md') $pkg
    Set-Content -NoNewline -LiteralPath (Join-Path $pkg 'VERSION') -Value "$SofelId`n"
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue -LiteralPath $SofelDest
    Move-Item -LiteralPath $pkg -Destination $SofelDest
  } finally {
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue -LiteralPath $tmp
  }
}

# --- emet
$EmetBase = Join-Path $Root 'third_party/emet'
$EmetDest = Join-Path $EmetBase $RustTarget
$EmetId = "$EmetCommit $EmetSha $MimoidCommit $MimoidSha $EmetRustVersion $RustTarget dll-v1"
$emetVersionFile = Join-Path $EmetDest 'VERSION'
if (-not ((Test-Path $emetVersionFile) -and (Get-Content -Raw $emetVersionFile).Trim() -eq $EmetId)) {
  $emetArchive = Join-Path $Downloads "emet-$EmetCommit.tar.gz"
  $mimoidArchive = Join-Path $Downloads "mimoid-$MimoidCommit.tar.gz"
  Get-Pinned-File $emetArchive $EmetSha "https://codeload.github.com/tett23/emet/tar.gz/$EmetCommit"
  Get-Pinned-File $mimoidArchive $MimoidSha "https://codeload.github.com/tett23/mimoid/tar.gz/$MimoidCommit"
  & rustup toolchain install $EmetRustVersion --profile minimal --target $RustTarget | Out-Host
  if ($LASTEXITCODE -ne 0) { throw 'fetch-deps: rustup (emet) failed' }
  $tmp = New-TempDir $EmetBase
  try {
    $vendor = Join-Path $tmp 'vendor'
    New-Item -ItemType Directory $vendor | Out-Null
    & tar -xf $emetArchive -C $tmp | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'fetch-deps: tar (emet) failed' }
    & tar -xf $mimoidArchive -C $vendor | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'fetch-deps: tar (mimoid) failed' }
    $src = Join-Path $tmp "emet-$EmetCommit"
    $mimoid = Join-Path $vendor "mimoid-$MimoidCommit"
    Set-Content -NoNewline -LiteralPath (Join-Path $mimoid '.cargo-checksum.json') -Value '{"files":{},"package":null}'
    $cargoDir = Join-Path $src '.cargo'
    New-Item -ItemType Directory $cargoDir | Out-Null
    Set-Content -NoNewline -LiteralPath (Join-Path $cargoDir 'config.toml') -Value "[source.mimoid-git]`ngit = `"https://github.com/tett23/mimoid.git`"`nrev = `"$MimoidCommit`"`nreplace-with = `"golem-vendored`"`n`n[source.golem-vendored]`ndirectory = `"../vendor`"`n"
    Push-Location $src
    try {
      & cargo "+$EmetRustVersion" rustc --offline --locked --release --target-dir (Join-Path $tmp 'rust') `
        --target $RustTarget --lib --crate-type cdylib | Out-Host
      if ($LASTEXITCODE -ne 0) { throw 'fetch-deps: cargo (emet) failed' }
    } finally {
      Pop-Location
    }
    $out = Join-Path $tmp "rust/$RustTarget/release"
    $pkg = Join-Path $tmp 'package'
    New-Item -ItemType Directory (Join-Path $pkg 'include'), (Join-Path $pkg 'lib'), (Join-Path $pkg 'bin') | Out-Null
    Copy-Item (Join-Path $src 'include/emet.h') (Join-Path $pkg 'include/emet.h')
    Copy-Item (Join-Path $out 'emet.dll.lib') (Join-Path $pkg 'lib/libemet.dll.a')
    Copy-Item (Join-Path $out 'emet.dll') (Join-Path $pkg 'bin/emet.dll')
    Copy-Item (Join-Path $src 'LICENSE') (Join-Path $pkg 'LICENSE')
    Copy-Item (Join-Path $mimoid 'LICENSE') (Join-Path $pkg 'mimoid-LICENSE')
    Set-Content -NoNewline -LiteralPath (Join-Path $pkg 'VERSION') -Value "$EmetId`n"
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue -LiteralPath $EmetDest
    Move-Item -LiteralPath $pkg -Destination $EmetDest
  } finally {
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue -LiteralPath $tmp
  }
}

# --- cabal.project.local, with forward slashes, as cabal reads them
function Format-CabalPath([string]$p) { $p.Replace('\', '/') }
$local = Join-Path $Root 'cabal.project.local'
$text = if (Test-Path $local) { Get-Content -Raw $local } else { '' }
$wasmtimeCabal = Format-CabalPath $WasmtimeDest
$sofelCabal = Format-CabalPath $SofelDest
$emetCabal = Format-CabalPath $EmetDest
if (-not $text.Contains("$wasmtimeCabal/lib")) {
  Add-Content -LiteralPath $local -Value "`n-- written by scripts/windows/fetch-deps.ps1`npackage golem-plugin`n  extra-include-dirs: $wasmtimeCabal/include`n  extra-lib-dirs: $wasmtimeCabal/lib"
}
if (-not $text.Contains("$sofelCabal/lib")) {
  Add-Content -LiteralPath $local -Value "`n-- written by scripts/windows/fetch-deps.ps1`npackage golem-font`n  extra-include-dirs: $sofelCabal/include`n  extra-lib-dirs: $sofelCabal/lib"
}
if (-not $text.Contains("$emetCabal/lib")) {
  Add-Content -LiteralPath $local -Value "`n-- written by scripts/windows/fetch-deps.ps1`npackage golem-emet`n  extra-include-dirs: $emetCabal/include`n  extra-lib-dirs: $emetCabal/lib"
}

Join-Path $WasmtimeDest 'bin'
Join-Path $SofelDest 'bin'
Join-Path $EmetDest 'bin'
