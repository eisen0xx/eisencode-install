#!/usr/bin/env bash
# eisencode (opencode fork) installer · one command from the web:
#   curl -fsSL https://eisen-scripts.vercel.app/install-eisencode.sh | bash
#
# Installs the eisencode opencode fork CLI (eisen0xx/eisencode-opencode)
# as ~/.local/bin/eisencode. Public binaries live in the helper repo
# eisen0xx/eisencode-install (the fork source itself is private).
#
# Optional env:  EISEN_VERSION (default: latest)
set -euo pipefail

REPO="eisen0xx/eisencode-install"
VERSION="${EISEN_VERSION:-latest}"

say() { printf '\033[38;5;33m%s\033[0m\n' "$*"; }
die() { printf '\033[38;5;160merror: %s\033[0m\n' "$*" >&2; exit 1; }

OS="$(uname -s | tr '[:upper:]' '[:lower:]')"
case "$OS" in
  linux) OS=linux ;;
  darwin) die "macOS: grab cli-darwin-* from eisen0xx/eisencode-opencode releases (ask for it to be mirrored here)" ;;
  *) die "unsupported OS: $OS" ;;
esac

ARCH="$(uname -m)"
case "$ARCH" in
  x86_64|amd64) TARGET="cli-linux-x64" ;;
  aarch64|arm64) TARGET="cli-linux-arm64" ;;
  *) die "unsupported arch: $ARCH" ;;
esac

if [ "$VERSION" = "latest" ]; then
  URL="https://github.com/${REPO}/releases/latest/download/${TARGET}.tar.gz"
else
  URL="https://github.com/${REPO}/releases/download/${VERSION}/${TARGET}.tar.gz"
fi

DEST="${EISEN_BIN_DIR:-$HOME/.local/bin}"
mkdir -p "$DEST"

say "eisencode (opencode fork) · ${TARGET} · ${VERSION}"

# --- clear anything already taking the name -------------------------------
rm -f "$DEST/eisencode"
# fish functions shadow binaries — disable any wrapper named eisencode
if [ -n "${HOME:-}" ] && [ -f "$HOME/.config/fish/functions/eisencode.fish" ]; then
  mv "$HOME/.config/fish/functions/eisencode.fish" \
     "$HOME/.config/fish/functions/eisencode.fish.installer.bak" 2>/dev/null || true
  say "moved fish function wrapper eisencode.fish → eisencode.fish.installer.bak"
fi

# --- download --------------------------------------------------------------
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
say "downloading $URL"
if command -v curl >/dev/null 2>&1; then
  curl -fsSL "$URL" -o "$TMP/eisencode.tar.gz" || die "download failed: $URL"
else
  wget -qO "$TMP/eisencode.tar.gz" "$URL" || die "download failed: $URL"
fi

tar -xzf "$TMP/eisencode.tar.gz" -C "$TMP"
BIN="$(find "$TMP" -type f -name eisencode | head -1)"
[ -n "$BIN" ] || die "no eisencode binary in tarball"

install -m 0755 "$BIN" "$DEST/eisencode"
say "installed → $DEST/eisencode"

# --- verify ----------------------------------------------------------------
"$DEST/eisencode" --version || die "installed binary failed to run"

# --- PATH check ------------------------------------------------------------
case ":$PATH:" in
  *":$DEST:"*) ;;
  *) say "note: add $DEST to your PATH:"
     say "  export PATH=\"$DEST:\$PATH\"" ;;
esac

# --- fish hint -------------------------------------------------------------
SHELL_NAME="$(basename "${SHELL:-}")"
if [ "$SHELL_NAME" = "fish" ]; then
  say "fish: type eisencode must show $DEST/eisencode (not a function)."
  say "  start a new shell, then: eisencode --version"
else
  say "fish users: open fish and run 'type eisencode' — it must show the path,"
  say "not a function; ~/.local/bin precedes /usr/local/bin by default."
fi

echo
say "next:"
echo "  eisencode models | grep ^eisen/   # the eisen catalog"
echo "  eisencode auth login               # integration 'eisen', sk_eis_ key"
echo "  eisencode run \"hello\""
echo "existing auth/sessions in ~/.local/share/eisencode carry over."
