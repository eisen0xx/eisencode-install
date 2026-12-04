#!/usr/bin/env bash
# eisencode (opencode fork) installer · one command from the web:
#   curl -fsSL https://github.com/eisen0xx/eisencode-install/raw/main/install-eisencode.sh | bash
#
# Installs the eisencode opencode fork CLI (eisen0xx/eisencode-opencode,
# private) as ~/.local/bin/eisencode. Binaries are mirrored in the public
# helper repo eisen0xx/eisencode-install.
#
# Download strategies, in order:
#   1. GitHub release asset (fast; blocked on some networks)
#   2. codeload repo-archive of branch bin-v2.4.7 (xz parts ≤99MB; works
#      where the release-assets CDN is blocked but codeload resolves)
#
# Optional env:  EISEN_VERSION (default: latest)   EISEN_BIN_DIR
set -euo pipefail

REPO="eisen0xx/eisencode-install"
VERSION="${EISEN_VERSION:-latest}"
say() { printf '\033[38;5;33m%s\033[0m\n' "$*"; }
die() { printf '\033[38;5;160merror: %s\033[0m\n' "$*" >&2; exit 1; }

OS="$(uname -s | tr '[:upper:]' '[:lower:]')"
case "$OS" in
  linux) ;;
  *) die "unsupported OS: $OS (linux only here; ask for darwin/windows mirrors)" ;;
esac
ARCH="$(uname -m)"
case "$ARCH" in
  x86_64|amd64) PART="x64" ;;
  aarch64|arm64) PART="arm64" ;;
  *) die "unsupported arch: $ARCH" ;;
esac

DEST="${EISEN_BIN_DIR:-$HOME/.local/bin}"
mkdir -p "$DEST"
say "eisencode (opencode fork) · ${PART} · ${VERSION}"

# --- clear anything already taking the name ---------------------------------
rm -f "$DEST/eisencode"
if [ -n "${HOME:-}" ] && [ -f "$HOME/.config/fish/functions/eisencode.fish" ]; then
  mv "$HOME/.config/fish/functions/eisencode.fish" \
     "$HOME/.config/fish/functions/eisencode.fish.installer.bak" 2>/dev/null || true
  say "moved fish function wrapper eisencode.fish → eisencode.fish.installer.bak"
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fetch() { # url outfile [maxsec]
  local t="${3:-280}"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --max-time "$t" "$1" -o "$2" || return 1
  else
    wget -q --timeout="$t" -O "$2" "$1" || return 1
  fi
}

# --- strategy 1: release asset ----------------------------------------------
say "downloading (strategy 1: release asset)…"
if [ "$VERSION" = "latest" ]; then
  RELURL="https://github.com/${REPO}/releases/latest/download/cli-linux-${PART}.tar.gz"
else
  RELURL="https://github.com/${REPO}/releases/download/${VERSION}/cli-linux-${PART}.tar.gz"
fi
if fetch "$RELURL" "$TMP/eisencode.tar.gz" 30 && [ -s "$TMP/eisencode.tar.gz" ]; then
  tar -xzf "$TMP/eisencode.tar.gz" -C "$TMP"
  BIN="$(find "$TMP" -type f -name eisencode | head -1)"
else
  # --- strategy 2: codeload archive with xz parts ---------------------------
  say "release asset unreachable — falling back to codeload archive"
  BR="bin-${VERSION#v}"; [ "$VERSION" = "latest" ] && BR="bin-v2.4.7"
  fetch "https://codeload.github.com/${REPO}/tar.gz/refs/heads/${BR}" "$TMP/repo.tgz" \
    || die "both download strategies failed (network?)"
  tar -xzf "$TMP/repo.tgz" -C "$TMP"
  ROOT="$(find "$TMP" -maxdepth 1 -type d -name "${REPO##*/}-*" | head -1)"
  cat "$ROOT/${PART}.part-00" "$ROOT/${PART}.part-01" > "$TMP/eisencode.bin.xz"
  xz -d -c "$TMP/eisencode.bin.xz" > "$TMP/eisencode" \
    || die "xz decompress failed (corrupt download?)"
  BIN="$TMP/eisencode"
fi
[ -n "${BIN:-}" ] && [ -e "$BIN" ] || die "no eisencode binary obtained"

install -m 0755 "$BIN" "$DEST/eisencode"
say "installed → $DEST/eisencode"

"$DEST/eisencode" --version || die "installed binary failed to run"

case ":$PATH:" in
  *":$DEST:"*) ;;
  *) say "note: add $DEST to your PATH:"
     say "  export PATH=\"$DEST:\$PATH\"" ;;
esac

SHELL_NAME="$(basename "${SHELL:-}")"
say "fish: open a new shell, 'type eisencode' must show the path (not a function)."

echo
say "next:"
echo "  eisencode models | grep ^eisen/   # the eisen catalog"
echo "  eisencode auth login               # integration 'eisen', sk_eis_ key"
echo "  eisencode run \"hello\""
echo "existing auth/sessions in ~/.local/share/eisencode carry over."
