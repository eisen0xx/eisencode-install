# eisencode installer for Windows - one command (PowerShell 5.1+):
#
#   irm https://github.com/eisen0xx/eisencode-install/raw/main/install-eisencode.ps1 | iex
#
# Auto-detects CPU arch and AVX2, asks CLI or desktop app (the desktop app
# exists for x64), installs everything, and pins the matching eisencode theme
# so CLI, TUI and desktop share the same look.
#
# Non-interactive (before the one-liner):  $env:EISEN_INSTALL = 'cli'|'gui'|'all'
# Pin a version:                            $env:EISEN_VERSION = 'eisen-v2.4.9'
# Uninstall:                                $env:EISEN_INSTALL = 'uninstall'; then the one-liner
#
# Binaries live in the public distribution repo eisen0xx/eisencode-install;
# the source is public at eisen0xx/eisencode-opencode.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$BinRepo  = 'eisen0xx/eisencode-install'
$Theme    = 'eisencode'
$Mode     = if ($env:EISEN_INSTALL) { $env:EISEN_INSTALL.ToLower() } else { '' }
$Version  = if ($env:EISEN_VERSION) { $env:EISEN_VERSION } else { 'latest' }

function Say($m)  { Write-Host $m -ForegroundColor DarkCyan }
function Ok($m)   { Write-Host $m -ForegroundColor Green }
function Warn($m) { Write-Host $m -ForegroundColor DarkYellow }
function Die($m)  { Write-Host "error: $m" -ForegroundColor Red; exit 1 }

# ---------------------------------------------------------------- detection --
$arch = switch ($env:PROCESSOR_ARCHITECTURE) {
  'AMD64' { 'x64'; break }
  'ARM64' { 'arm64'; break }
  default { Die "unsupported arch: $($env:PROCESSOR_ARCHITECTURE)" }
}
$avx2 = $true
try { if (-not [System.Numerics.Vector256]::IsHardwareAccelerated) { $avx2 = $false } }
catch { $avx2 = $false }   # Windows PowerShell 5.1 (.NET Framework) cannot test AVX2: safe baseline

if ($env:EISEN_TARGET) { $target = $env:EISEN_TARGET }
else {
  if ($arch -eq 'x64') { $target = if ($avx2) { 'windows-x64' } else { 'windows-x64-baseline' } }
  else                 { $target = 'windows-arm64' }
}

# Latest release ships the CLI on every target; desktop packages are not attached.
$guiOk = $false

# ---------------------------------------------------------------- uninstall --
if ($Mode -eq 'uninstall') {
  Say 'uninstalling eisencode...'
  $binDir = Join-Path $env:LOCALAPPDATA 'eisencode\bin'
  if (Test-Path $binDir) { Remove-Item -Recurse -Force $binDir }
  $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
  if ($userPath) {
    $parts = $userPath.Split(';') | Where-Object { $_ -and ($_ -ne $binDir) }
    [Environment]::SetEnvironmentVariable('Path', ($parts -join ';'), 'User')
  }
  Ok "removed $binDir and its PATH entry"
  Warn 'desktop app: remove it via Settings > Apps > eisencode (or the Uninstall entry in the Start menu)'
  Say  "config/auth kept in $env:APPDATA\eisencode"
  exit 0
}

# ------------------------------------------------------------- mode prompt --
if (-not $Mode) {
  if ($guiOk) {
    Write-Host ''
    Write-Host '  1) CLI       the eisencode terminal agent (recommended)'
    Write-Host '  2) Desktop   the eisencode desktop app (GUI)'
    Write-Host '  3) Both      CLI + Desktop'
    $ans = Read-Host 'Install what? [1]'
    switch ($ans) { '2' { $Mode = 'gui' } '3' { $Mode = 'all' } default { $Mode = 'cli' } }
  } else {
    Warn "desktop app: not available for $target yet - installing the CLI"
    $Mode = 'cli'
  }
}
if ($Mode -notin @('cli', 'gui', 'all')) { Die "EISEN_INSTALL must be cli, gui or all" }

# ------------------------------------------------------------- version/url --
$vraw = $Version -replace '^eisen-', '' -replace '^v', ''
if ($vraw -ne 'latest' -and $vraw -notmatch '^\d+\.\d+\.\d+$') {
  Die "unknown version: $Version (examples: latest, eisen-v2.4.9)"
}
if ($vraw -eq '2.4.7') { Die 'v2.4.7 mirrors are linux-only; use eisen-v2.4.9 or latest' }

function VerUrl($asset) {
  if ($vraw -eq 'latest') { "https://github.com/$BinRepo/releases/latest/download/$asset" }
  else                    { "https://github.com/$BinRepo/releases/download/eisen-v$vraw/$asset" }
}

$cliUrl = VerUrl "cli-$target.tar.gz"

$guiPkg = ''
if ($Mode -ne 'cli') {
  if (-not $guiOk) { Die "the desktop app is not available for $target (windows x64 only)" }
  $guiPkg = 'eisencode-desktop-win-x64.exe'
}
$guiUrl = if ($guiPkg) { VerUrl $guiPkg } else { '' }

Say "eisencode installer - $target - $Version - $Mode"

# ------------------------------------------------------------- downloads ---
if (-not (Get-Command tar.exe -ErrorAction SilentlyContinue)) {
  Die 'tar.exe not found - needs Windows 10 1803+ (or install it and retry)'
}

$tmp = Join-Path ([IO.Path]::GetTempPath()) ("eisencode-install-" + [IO.Path]::GetRandomFileName())
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
  if ($Mode -eq 'cli' -or $Mode -eq 'all') {
    Say "downloading CLI ($target)..."
    Invoke-WebRequest -UseBasicParsing -Uri $cliUrl -OutFile (Join-Path $tmp 'eisencode.tar.gz')
    if (-not (Test-Path (Join-Path $tmp 'eisencode.tar.gz'))) { Die 'CLI download failed' }

    & tar.exe -xzf (Join-Path $tmp 'eisencode.tar.gz') -C $tmp
    $bin = Join-Path $tmp 'eisencode.exe'
    if (-not (Test-Path $bin)) { Die 'archive did not contain eisencode.exe' }

    $binDir = Join-Path $env:LOCALAPPDATA 'eisencode\bin'
    New-Item -ItemType Directory -Path $binDir -Force | Out-Null
    Copy-Item $bin (Join-Path $binDir 'eisencode.exe') -Force

    $verOut = & (Join-Path $binDir 'eisencode.exe') --version
    if (-not $verOut) { Die 'installed binary failed to run' }

    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    if (-not $userPath) { $userPath = '' }
    if ((";${userPath};") -notlike "*;$binDir;*") {
      [Environment]::SetEnvironmentVariable('Path', ($userPath.TrimEnd(';') + ";$binDir"), 'User')
    }
    if ((";${env:Path};") -notlike "*;$binDir;*") { $env:Path += ";$binDir" }
    Ok "CLI -> $binDir\eisencode.exe ($($verOut | Select-Object -First 1))"
    Warn 'open a NEW terminal for the updated PATH to apply'
  }

  if ($Mode -eq 'gui' -or $Mode -eq 'all') {
    Say "downloading desktop app ($guiPkg)..."
    $guiFile = Join-Path $tmp $guiPkg
    Invoke-WebRequest -UseBasicParsing -Uri $guiUrl -OutFile $guiFile
    Warn 'unsigned build: if Windows SmartScreen warns, click "More info" -> "Run anyway"'
    Start-Process -FilePath $guiFile -ArgumentList '/S' -Wait
    Ok 'desktop installed (.exe) - find "eisencode" in the Start menu'
  }
}
finally { Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue }

# ------------------------------------------------------------ theme pin ----
$cfgDir = Join-Path $env:APPDATA 'eisencode'
$cfg    = Join-Path $cfgDir 'eisencode.json'
if (-not (Test-Path $cfg) -and -not (Test-Path (Join-Path $cfgDir 'eisencode.jsonc'))) {
  New-Item -ItemType Directory -Path $cfgDir -Force | Out-Null
  Set-Content -Path $cfg -Value "{`n  `"theme`": { `"name`": `"$Theme`" }`n}"
  Ok "theme -> $Theme (CLI, TUI and desktop share the same look; change it in the TUI with /themes)"
} else {
  Say "existing config kept ($cfg)"
}

Write-Host ''
Say 'next:'
if ($Mode -ne 'gui') {
  Write-Host '  eisencode auth login      # integration "eisen" - paste an sk_eis_ key'
  Write-Host '  eisencode models          # the catalog (E-1 Flash is the default model)'
  Write-Host '  eisencode run "hello"'
}
Write-Host 'existing auth/sessions in ~\.local\share\eisencode carry over.'
