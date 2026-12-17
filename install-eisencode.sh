#!/usr/bin/env bash
# eisencode installer — one command, any platform.
#
#   macOS / Linux:
#     curl -fsSL https://github.com/eisen0xx/eisencode-install/raw/main/install-eisencode.sh | bash
#   Windows (PowerShell):
#     irm https://github.com/eisen0xx/eisencode-install/raw/main/install-eisencode.ps1 | iex
#
# Auto-detects OS, CPU arch, libc and AVX2, asks CLI or desktop app (when the
# desktop app exists for the platform), installs everything, and pins the
# matching eisencode theme so CLI, TUI and desktop share the same look.
#
# Binaries for v2.4.9+ live in the public distribution repo
# eisen0xx/eisencode-install; the source is public at
# eisen0xx/eisencode-opencode. The v2.4.7 linux mirror and the codeload
# xz-parts fallback live here in eisen0xx/eisencode-install.
#
# Non-interactive:  --cli | --gui | --all | --uninstall | --dry-run
#                   --version eisen-v2.4.9   (or EISEN_VERSION)
# Env:              EISEN_INSTALL=cli|gui|all   EISEN_BIN_DIR   EISEN_TARGET
#                   EISEN_GUI_PKG=deb|rpm|appimage (linux desktop package)
set -euo pipefail

BINREPO="eisen0xx/eisencode-install"   # public mirror: every platform, every asset
LEGACY="eisen0xx/eisencode-install"   # this repo: v2.4.7 linux mirror + xz-parts
THEME="eisencode"

say()  { printf '\033[38;5;33m%s\033[0m\n' "$*"; }
ok()   { printf '\033[38;5;70m%s\033[0m\n' "$*"; }
warn() { printf '\033[38;5;214m%s\033[0m\n' "$*"; }
die()  { printf '\033[38;5;160merror: %s\033[0m\n' "$*" >&2; exit 1; }

MODE="${EISEN_INSTALL:-}"
VERSION="${EISEN_VERSION:-latest}"
DRYRUN=0
FORCE_TARGET="${EISEN_TARGET:-}"

while [ $# -gt 0 ]; do
  case "$1" in
    --cli)       MODE="cli" ;;
    --gui)       MODE="gui" ;;
    --all)       MODE="all" ;;
    --uninstall) MODE="uninstall" ;;
    --dry-run)   DRYRUN=1 ;;
    --no-modify-path) NO_MODIFY_PATH=1 ;;  # updater compat: accepted, PATH is never modified anyway
    --version)   shift; [ $# -gt 0 ] || die "--version needs a value (e.g. eisen-v2.4.9)"; VERSION="$1" ;;
    -h|--help)   sed -n '2,24p' "$0" 2>/dev/null || true; exit 0 ;;
    *)           die "unknown flag: $1 (see --help)" ;;
  esac
  shift
done

# ---------------------------------------------------------------- detection --
OS_K="$(uname -s)"
case "$OS_K" in
  Linux)  OS="linux" ;;
  Darwin) OS="darwin" ;;
  MINGW*|MSYS*|CYGWIN*)
    die "you are in Git Bash — use the PowerShell one-liner instead:
  irm https://github.com/eisen0xx/eisencode-install/raw/main/install-eisencode.ps1 | iex" ;;
  *) die "unsupported OS: $OS_K" ;;
esac

ARCH_K="$(uname -m)"
case "$ARCH_K" in
  x86_64|amd64)   ARCH="x64" ;;
  aarch64|arm64)  ARCH="arm64" ;;
  *) die "unsupported arch: $ARCH_K" ;;
esac

has_avx2() {
  case "$OS" in
    linux)  grep -qm1 avx2 /proc/cpuinfo 2>/dev/null ;;
    darwin) [ "$ARCH" = "arm64" ] || sysctl -n machdep.cpu.features 2>/dev/null | grep -qi avx2 ;;
  esac
}
is_musl() {
  [ -e /etc/alpine-release ] && return 0
  ls /lib/ld-musl-* >/dev/null 2>&1 && return 0
  ldd --version 2>&1 | head -n1 | grep -qi musl
}

if [ -n "$FORCE_TARGET" ]; then
  TARGET="$FORCE_TARGET"
else
  if [ "$ARCH" = "x64" ]; then
    if has_avx2; then AVX=""; else AVX="-baseline"; fi
  else
    AVX=""
  fi
  if [ "$OS" = "linux" ] && is_musl; then LIBC="-musl"; else LIBC=""; fi
  TARGET="${OS}-${ARCH}${AVX}${LIBC}"
fi

case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) die "use the PowerShell installer for Windows" ;;
esac
case "$TARGET" in
  linux-x64|linux-x64-baseline|linux-x64-musl|linux-x64-baseline-musl|\
  linux-arm64|linux-arm64-musl|darwin-x64|darwin-x64-baseline|darwin-arm64) ;;
  *) die "no release asset for target: $TARGET" ;;
esac

# The current release ships the CLI on every target; desktop packages were
# only attached to older releases, so the interactive installer offers CLI.
GUI_OK=0

DEST="${EISEN_BIN_DIR:-$HOME/.local/bin}"
# An upgrade replaces the existing copy in place, wherever it lives, so
# `eisencode upgrade` always updates the binary that is running.
if [ -z "${EISEN_BIN_DIR:-}" ]; then
  for cand in "$HOME/.eisencode/bin/eisencode" "$HOME/.local/bin/eisencode"; do
    [ -x "$cand" ] && DEST="$(dirname "$cand")" && break
  done
fi

# --------------------------------------------------------------- uninstall --
uninstall() {
  say "uninstalling eisencode…"
  rm -f "$DEST/eisencode" \
        "$HOME/.local/bin/eisencode-desktop.AppImage" \
        "$HOME/.local/share/applications/eisencode.desktop" \
        "$HOME/.local/share/icons/eisencode.svg" 2>/dev/null || true
  rm -rf "/Applications/eisencode.app" "$HOME/Applications/eisencode.app" 2>/dev/null || true
  command -v dpkg >/dev/null 2>&1 && dpkg -s eisencode >/dev/null 2>&1 && \
    warn "desktop .deb still installed — remove with: sudo apt remove eisencode"
  command -v rpm  >/dev/null 2>&1 && rpm -q eisencode >/dev/null 2>&1 && \
    warn "desktop .rpm still installed — remove with: sudo dnf remove eisencode"
  ok "removed CLI, desktop app, menu entry and icon"
  say "config/auth kept in ${XDG_CONFIG_HOME:-$HOME/.config}/eisencode and ~/.local/share/eisencode"
}

[ "$MODE" = "uninstall" ] && { uninstall; exit 0; }

# ------------------------------------------------------------- mode prompt --
if [ -z "$MODE" ]; then
  if [ "$GUI_OK" = "1" ] && [ -r /dev/tty ] && [ -t 1 ]; then
    echo
    echo "  1) CLI       the eisencode terminal agent (recommended)"
    echo "  2) Desktop   the eisencode desktop app (GUI)"
    echo "  3) Both      CLI + Desktop"
    printf '\033[38;5;33mInstall what? [1] \033[0m'
    IFS= read -r ans </dev/tty || ans=""
    case "$ans" in
      2) MODE="gui" ;;
      3) MODE="all" ;;
      *) MODE="cli" ;;
    esac
  else
    [ "$GUI_OK" = "0" ] && warn "desktop app: not available for ${TARGET} yet — installing the CLI"
    MODE="cli"
  fi
fi
case "$MODE" in
  cli|gui|all) ;;
  *) die "EISEN_INSTALL must be cli, gui or all" ;;
esac

# ------------------------------------------------------------- version/url --
VRAW="${VERSION#eisen-}"   # eisen-v2.4.9 -> v2.4.9
VRAW="${VRAW#v}"           # v2.4.9      -> 2.4.9
case "$VRAW" in
  latest|[0-9]*.[0-9]*.[0-9]*) ;;
  *) die "unknown version: $VERSION (examples: latest, eisen-v2.4.9, v2.4.7)" ;;
esac

ver_url() { # asset -> download url
  if [ "$VRAW" = "latest" ]; then
    echo "https://github.com/${BINREPO}/releases/latest/download/$1"
  elif [ "$VRAW" = "2.4.7" ]; then
    echo "https://github.com/${LEGACY}/releases/download/v2.4.7/$1"
  else
    echo "https://github.com/${BINREPO}/releases/download/eisen-v${VRAW}/$1"
  fi
}

CLI_URL="$(ver_url "cli-${TARGET}.tar.gz")"

GUI_PKG=""
if [ "$MODE" != "cli" ]; then
  [ "$GUI_OK" = "1" ] || die "the desktop app is not available for ${TARGET} (linux x64 glibc, darwin x64/arm64 only)"
  case "$TARGET" in
    "$OS"-*) ;;
    *) die "EISEN_TARGET ($TARGET) does not match this host ($OS) — a GUI install needs the host's own target" ;;
  esac
  GUI_KIND="${EISEN_GUI_PKG:-auto}"
  case "$OS" in
    darwin)
      if [ "$ARCH" = "arm64" ]; then GUI_PKG="eisencode-desktop-mac-arm64.zip"
      else GUI_PKG="eisencode-desktop-mac-x64.zip"; fi ;;
    linux)
      if [ "$GUI_KIND" = "appimage" ]; then GUI_PKG="eisencode-desktop-linux-x86_64.AppImage"
      elif [ "$GUI_KIND" = "deb" ]; then GUI_PKG="eisencode-desktop-linux-amd64.deb"
      elif [ "$GUI_KIND" = "rpm" ]; then GUI_PKG="eisencode-desktop-linux-x86_64.rpm"
      elif command -v dpkg >/dev/null 2>&1 && command -v sudo >/dev/null 2>&1; then
        GUI_PKG="eisencode-desktop-linux-amd64.deb"
      elif { command -v dnf >/dev/null 2>&1 || command -v rpm >/dev/null 2>&1; } && command -v sudo >/dev/null 2>&1; then
        GUI_PKG="eisencode-desktop-linux-x86_64.rpm"
      else
        GUI_PKG="eisencode-desktop-linux-x86_64.AppImage"
      fi ;;
  esac
fi
GUI_URL=""; [ -n "$GUI_PKG" ] && GUI_URL="$(ver_url "$GUI_PKG")"

if [ "$DRYRUN" = "1" ]; then
  echo "target   : $TARGET"
  echo "version  : $VERSION"
  echo "mode     : $MODE"
  echo "bin dir  : $DEST"
  echo "cli url  : $CLI_URL"
  [ -n "$GUI_URL" ] && echo "gui pkg  : $GUI_PKG ($GUI_URL)"
  exit 0
fi

say "eisencode installer — $TARGET · $VERSION · ${MODE}"

# ------------------------------------------------------------- downloads ---
NEED_KB=700000; [ "$MODE" != "cli" ] && NEED_KB=1900000
AVAIL="$(df -Pk "${TMPDIR:-/tmp}" 2>/dev/null | awk 'NR==2{print $4}')"
[ -n "$AVAIL" ] || AVAIL=9999999
[ "$AVAIL" -ge "$NEED_KB" ] || die "not enough disk space (need ~$((NEED_KB/1024))MB free, have $((AVAIL/1024))MB)"

fetch() { # url outfile [maxsec]
  local t="${3:-600}" progress=(-sS)
  [ -t 1 ] && progress=(--progress-bar)
  if command -v curl >/dev/null 2>&1; then
    curl -fL --retry 2 --connect-timeout 20 --max-time "$t" "${progress[@]}" "$1" -o "$2" || return 1
  elif command -v wget >/dev/null 2>&1; then
    wget -q --timeout=60 --tries=2 -O "$2" "$1" || return 1
  else
    die "need curl or wget to download"
  fi
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fetch_cli() {
  say "downloading CLI (${TARGET})…"
  if fetch "$CLI_URL" "$TMP/eisencode.tar.gz" 900 && [ -s "$TMP/eisencode.tar.gz" ]; then
    tar -xzf "$TMP/eisencode.tar.gz" -C "$TMP"
  elif [ "$VRAW" = "2.4.7" ] && { [ "$TARGET" = "linux-x64" ] || [ "$TARGET" = "linux-arm64" ]; }; then
    # legacy fallback: codeload xz-parts, for networks where the release CDN is blocked
    warn "release asset unreachable — falling back to codeload xz-parts"
    fetch "https://codeload.github.com/${LEGACY}/tar.gz/refs/heads/bin-v2.4.7" "$TMP/repo.tgz" 900 \
      || die "both download strategies failed (network?)"
    tar -xzf "$TMP/repo.tgz" -C "$TMP"
    local root; root="$(find "$TMP" -maxdepth 1 -type d -name "${LEGACY##*/}-*" | head -1)"
    cat "$root/${ARCH}.part-00" "$root/${ARCH}.part-01" > "$TMP/eisencode.bin.xz"
    xz -d -c "$TMP/eisencode.bin.xz" > "$TMP/eisencode" || die "xz decompress failed (corrupt download?)"
  else
    die "download failed — check the network, or try EISEN_VERSION=v2.4.7 on linux"
  fi
  [ -f "$TMP/eisencode" ] || die "archive did not contain the eisencode binary"
}

install_cli() {
  mkdir -p "$DEST"
  rm -f "$DEST/eisencode"
  install -m 0755 "$TMP/eisencode" "$DEST/eisencode"
  if [ -n "${HOME:-}" ] && [ -f "$HOME/.config/fish/functions/eisencode.fish" ]; then
    mv "$HOME/.config/fish/functions/eisencode.fish" \
       "$HOME/.config/fish/functions/eisencode.fish.installer.bak" 2>/dev/null || true
    warn "moved fish wrapper eisencode.fish → eisencode.fish.installer.bak"
  fi
  "$DEST/eisencode" --version >/dev/null || die "installed binary failed to run"
  case ":$PATH:" in
    *":$DEST:"*) ;;
    *) [ "${NO_MODIFY_PATH:-0}" = "1" ] || warn "add $DEST to PATH:  export PATH=\"$DEST:\$PATH\"" ;;
  esac
  # An older or broken eisencode earlier in PATH keeps running after this
  # install; point at it so the box is not left with two copies.
  if command -v eisencode >/dev/null 2>&1; then
    FOUND="$(command -v eisencode 2>/dev/null)"
    if [ -n "$FOUND" ] && [ "$FOUND" != "$DEST/eisencode" ]; then
      warn "another eisencode is first in PATH: $FOUND"
      warn "this install is $DEST/eisencode — remove the other copy or reorder PATH"
    fi
  fi
  ok "CLI → $DEST/eisencode ($("$DEST/eisencode" --version 2>/dev/null | head -n1))"
}

pin_theme() { # never clobber an existing config
  local cfgdir
  case "$OS" in
    linux)  cfgdir="${XDG_CONFIG_HOME:-$HOME/.config}/eisencode" ;;
    darwin) cfgdir="$HOME/Library/Application Support/eisencode" ;;
  esac
  if [ ! -f "$cfgdir/eisencode.json" ] && [ ! -f "$cfgdir/eisencode.jsonc" ]; then
    mkdir -p "$cfgdir"
    printf '{\n  "theme": { "name": "%s" }\n}\n' "$THEME" > "$cfgdir/eisencode.json"
    ok "theme → ${THEME} (CLI, TUI and desktop share the same look; change it in the TUI with /themes)"
  else
    say "existing config kept (${cfgdir}/eisencode.json*)"
  fi
}

install_gui() {
  say "downloading desktop app (${GUI_PKG})…"
  fetch "$GUI_URL" "$TMP/$GUI_PKG" 2400 || die "desktop download failed (network?)"
  case "$OS" in
    darwin)
      unzip -q "$TMP/$GUI_PKG" -d "$TMP/gui"
      local app="$TMP/gui/eisencode.app"
      [ -d "$app" ] || die "archive did not contain eisencode.app"
      local target="/Applications"
      [ -w /Applications ] || { target="$HOME/Applications"; mkdir -p "$target"; }
      rm -rf "$target/eisencode.app"
      mv "$app" "$target/eisencode.app"
      xattr -dr com.apple.quarantine "$target/eisencode.app" 2>/dev/null || true
      warn "unsigned build: if macOS blocks the first launch, right-click the app → Open"
      ok "desktop → $target/eisencode.app"
      ;;
    linux)
      case "$GUI_PKG" in
        *.deb)
          if command -v apt-get >/dev/null 2>&1; then sudo apt-get install -y "$TMP/$GUI_PKG"
          else sudo dpkg -i "$TMP/$GUI_PKG"; fi
          ok "desktop installed (.deb) — find “eisencode” in your application menu" ;;
        *.rpm)
          if command -v dnf >/dev/null 2>&1; then sudo dnf install -y "$TMP/$GUI_PKG"
          else sudo rpm -Uvh --force "$TMP/$GUI_PKG"; fi
          ok "desktop installed (.rpm) — find “eisencode” in your application menu" ;;
        *.AppImage)
          mkdir -p "$DEST" "$HOME/.local/share/applications" "$HOME/.local/share/icons"
          install -m 0755 "$TMP/$GUI_PKG" "$DEST/eisencode-desktop.AppImage"
          fetch "https://raw.githubusercontent.com/${BINREPO}/main/.github/assets/eisencode-logo.svg" \
                "$HOME/.local/share/icons/eisencode.svg" 60 || true
          cat > "$HOME/.local/share/applications/eisencode.desktop" <<DESK
[Desktop Entry]
Type=Application
Name=eisencode
Comment=The eisen-series coding agent
Exec=$DEST/eisencode-desktop.AppImage
Icon=eisencode
Terminal=false
Categories=Development;
DESK
          ok "desktop → $DEST/eisencode-desktop.AppImage + application menu entry" ;;
      esac
      ;;
  esac
}

if [ "$MODE" = "cli" ] || [ "$MODE" = "all" ]; then
  fetch_cli
  install_cli
fi
if [ "$MODE" = "gui" ] || [ "$MODE" = "all" ]; then
  install_gui
fi
pin_theme

echo
say "next:"
[ "$MODE" != "gui" ] && echo "  eisencode auth login      # integration 'eisen' — paste an sk_eis_ key"
[ "$MODE" != "gui" ] && echo "  eisencode models          # the catalog (DeepSeek V4.1 Flash is the default model)"
[ "$MODE" != "gui" ] && echo "  eisencode run \"hello\""
echo "existing auth/sessions in ~/.local/share/eisencode carry over."
