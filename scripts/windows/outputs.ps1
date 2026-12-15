#!/usr/bin/env pwsh
# Runs golem on fixed inputs and lists every output for the comparison of
# Linux and Windows (root ADR 0668, root ADR 0682 I3):
#
#   pwsh scripts/windows/outputs.ps1 GOLEM OUT
#
# GOLEM is the golem executable; OUT is a new directory. The same script
# runs on both runners, under PowerShell 7. It writes OUT/files with the
# outputs, and OUT/list.tsv with one line per output, sorted by ordinal:
#
#   <relative path> TAB <length> TAB <SHA-256 of the raw bytes>
#
# and one line `exit/<name> TAB <code>` per run of golem. Nothing is
# converted before hashing: neither the newlines nor the times in ZIPs.
#
# The inputs are copied into a working directory whose name has a space,
# Japanese, and a character of a supplementary plane, under the runner's
# temporary directory.
#
# - bibtex-i3: `golem import bibtex` of the input of root ADR 0682 I3,
#   whose title has a quote, a reverse solidus, TAB, CR, LF and UTF-8.
# - sample: `golem build` of examples/driver/sample to the targets html,
#   epub and text.
param(
  [Parameter(Mandatory = $true)][string]$Golem,
  [Parameter(Mandatory = $true)][string]$Out
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$Root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$Golem = (Resolve-Path $Golem).Path
$temp = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { [IO.Path]::GetTempPath() }
# "golem 作業 𠮷": a space, Japanese, and U+20BB7
$work = Join-Path $temp ("golem " + [char]0x4F5C + [char]0x696D + " " + [char]::ConvertFromUtf32(0x20BB7))
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue -LiteralPath $work
New-Item -ItemType Directory $work | Out-Null
if (Test-Path -LiteralPath $Out) { throw "outputs: $Out exists" }
New-Item -ItemType Directory (Join-Path $Out 'files') | Out-Null
$Out = (Resolve-Path -LiteralPath $Out).Path
$lines = [Collections.Generic.List[string]]::new()

function Invoke-Golem([string]$name, [string]$dir, [string[]]$arguments) {
  Push-Location -LiteralPath $dir
  try {
    & $Golem @arguments
    $lines.Add("exit/$name`t$LASTEXITCODE")
  } finally {
    Pop-Location
  }
}

function Add-Outputs([string]$name, [string]$dir, [string[]]$relatives) {
  foreach ($relative in $relatives) {
    $source = Join-Path $dir $relative
    $target = Join-Path (Join-Path $Out 'files') (Join-Path $name $relative)
    New-Item -ItemType Directory -Force (Split-Path $target) | Out-Null
    Copy-Item -LiteralPath $source -Destination $target
    $length = (Get-Item -LiteralPath $source).Length
    $sha = (Get-FileHash -Algorithm SHA256 -LiteralPath $source).Hash.ToLowerInvariant()
    $lines.Add("$name/$($relative.Replace('\', '/'))`t$length`t$sha")
  }
}

# --- bibtex-i3
$bib = Join-Path $work 'bibtex-i3'
New-Item -ItemType Directory $bib | Out-Null
# @book{a, sChOoL={校}, YEAR=0026, TITLE={A"\B<TAB><CR><LF>書}}
$source = '@book{a, sChOoL={' + [char]0x6821 + '}, YEAR=0026, TITLE={A"\B' + "`t`r`n" + [char]0x66F8 + '}}'
[IO.File]::WriteAllBytes((Join-Path $bib 'refs.bib'), [Text.UTF8Encoding]::new($false).GetBytes($source))
Invoke-Golem 'bibtex-i3' $bib @('import', 'bibtex', 'refs.bib', '--output', 'refs.json')
Add-Outputs 'bibtex-i3' $bib @('refs.bib', 'refs.json')

# --- sample
$sample = Join-Path $work 'sample'
Copy-Item -Recurse -LiteralPath (Join-Path $Root 'examples/driver/sample') -Destination $sample
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue -LiteralPath (Join-Path $sample 'build')
Invoke-Golem 'sample' $sample @('build', '--target', 'html', '--target', 'epub', '--target', 'text', '--no-notices')
$built = Join-Path $sample 'build'
$relatives = if (Test-Path -LiteralPath $built) {
  @(Get-ChildItem -LiteralPath $built -Recurse -File | ForEach-Object {
      [IO.Path]::GetRelativePath($sample, $_.FullName)
    })
} else { @() }
Add-Outputs 'sample' $sample $relatives

$sorted = [string[]]$lines.ToArray()
[Array]::Sort($sorted, [StringComparer]::Ordinal)
[IO.File]::WriteAllText((Join-Path $Out 'list.tsv'), (($sorted | ForEach-Object { "$_`n" }) -join ''), [Text.UTF8Encoding]::new($false))
Get-Content -LiteralPath (Join-Path $Out 'list.tsv')
Remove-Item -Recurse -Force -ErrorAction SilentlyContinue -LiteralPath $work
