# eisenfree installer for Windows - one command (PowerShell 5.1+):
#
#   irm https://eisencode.tech/eisenfree.ps1 | iex
#
# eisenfree gives you the opencode free models in a terminal or a browser -
# no account, no API key, nothing to sign up for. It is a separate tool from
# the eisencode CLI; its data lives in ~\.eisenfree only.
#
# Pin a version:  $env:EISENFREE_VERSION = 'eisenfree-v0.1.0'   (then the one-liner)
# Uninstall:      $env:EISENFREE_INSTALL = 'uninstall'          (then the one-liner)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Repo   = 'eisen0xx/eisencode-install'
$Tool   = 'eisenfree'
$Mode   = if ($env:EISENFREE_INSTALL) { $env:EISENFREE_INSTALL.ToLower() } else { '' }
$Version = if ($env:EISENFREE_VERSION) { $env:EISENFREE_VERSION } else { 'latest' }
$Dest    = Join-Path $env:USERPROFILE '.local\bin'

function Say($m) { Write-Host $m -ForegroundColor DarkCyan }
function Ok($m)  { Write-Host $m -ForegroundColor Green }
function Warn($m){ Write-Host $m -ForegroundColor DarkYellow }
function Die($m) { Write-Host "error: $m" -ForegroundColor Red; exit 1 }

# ---------------------------------------------------------------- detection --
$arch = switch ($env:PROCESSOR_ARCHITECTURE) {
  'AMD64'         { 'amd64'; break }
  'ARM64'         { 'arm64'; break }
  default         { Die "unsupported arch: $env:PROCESSOR_ARCHITECTURE" }
}

# ---------------------------------------------------------------- uninstall --
if ($Mode -eq 'uninstall') {
  $exe = Join-Path $Dest "$Tool.exe"
  if (Test-Path $exe) { Remove-Item $exe -Force; Ok "removed $exe" }
  else { Warn "nothing to remove ($exe not found)" }
  Warn "kept ~\.eisenfree (config and logs) - delete it to forget eisenfree entirely"
  exit 0
}

# ------------------------------------------------------------------ version --
$LastKnown = 'eisenfree-v0.1.2'
if ($Version -eq 'latest') {
  try {
    $releases = Invoke-RestMethod "https://api.github.com/repos/$Repo/releases?per_page=30"
    $rel = $releases | Where-Object { $_.tag_name -match '^eisenfree-v[\d.]+$' } | Select-Object -First 1
    $tag = if ($rel) { $rel.tag_name } else { $LastKnown }
  } catch {
    # api.github.com unreachable or rate-limited: fall back to the release
    # this installer shipped with rather than failing the install.
    $tag = $LastKnown
  }
} else {
  $tag = if ($Version -match '^eisenfree-') { $Version } else { "eisenfree-v$Version" }
}
$asset = "$Tool-windows-$arch.tar.gz"
$url   = "https://github.com/$Repo/releases/download/$tag/$asset"

# ------------------------------------------------------------------ install --
Say "installing $Tool $($tag -replace '^eisenfree-v','') (windows-$arch)"
$tmp = New-Item -ItemType Directory -Force -Path (Join-Path $env:TEMP ([guid]::NewGuid()))
try {
  Invoke-WebRequest -Uri $url -OutFile (Join-Path $tmp $asset)
  New-Item -ItemType Directory -Force -Path $Dest | Out-Null
  tar -xzf (Join-Path $tmp $asset) -C $Dest "$Tool.exe"
  if ($LASTEXITCODE -ne 0) { Die 'extract failed' }
} finally {
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

Ok "installed: $(Join-Path $Dest "$Tool.exe")"
if ($env:PATH -notlike "*$Dest*") {
  Warn "add $Dest to PATH, or move eisenfree.exe onto a PATH directory"
}
Say "try it:  $Tool models"
Say "chat:    $Tool gui  (local web chat)"
& (Join-Path $Dest "$Tool.exe") --version
