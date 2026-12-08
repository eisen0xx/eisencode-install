#!/usr/bin/env bash
# eisenfree installer — one command, any platform.
#
#   macOS / Linux:
#     curl -fsSL https://eisencode.tech/eisenfree.sh | bash
#
# eisenfree gives you the opencode free models in a terminal or a browser —
# no account, no API key, nothing to sign up for. It is a separate tool from
# the eisencode CLI; its data lives in ~/.eisenfree only.
#
#   curl -fsSL https://github.com/eisen0xx/eisencode-install/raw/main/install-eisenfree.sh | bash
#
# Non-interactive: ... | bash -s -- --dest /usr/local/bin
# Pin a version:   ... | bash -s -- --version eisenfree-v0.1.0
# Plan only:      ... | bash -s -- --dry-run
# Remove:         ... | bash -s -- --uninstall
set -euo pipefail

REPO="eisen0xx/eisencode-install"
TOOL="eisenfree"
VERSION="latest"
# Baked-in fallback: the release this installer shipped with. Used only
# when the GitHub API is unreachable or rate-limited, so an install never
# depends on api.github.com answering.
LAST_KNOWN="eisenfree-v0.1.2"
DEST="${EISENFREE_DEST:-$HOME/.local/bin}"
DRYRUN=0
UNINSTALL=0

die()  { echo "install-eisenfree: $*" >&2; exit 1; }
note() { echo "  $*"; }

usage() {
  sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'
}

[ $# -eq 0 ] || while [ $# -gt 0 ]; do
  case "$1" in
    --version)   VERSION="${2:?}"; shift 2 ;;
    --dest)      DEST="${2:?}"; shift 2 ;;
    --dry-run)   DRYRUN=1; shift ;;
    --uninstall) UNINSTALL=1; shift ;;
    -h|--help)   usage; exit 0 ;;
    *) die "unknown flag: $1 (try --help)" ;;
  esac
done

# --- platform ---------------------------------------------------------------
OS_K="$(uname -s)"
case "$OS_K" in
  Linux)  OS="linux" ;;
  Darwin) OS="darwin" ;;
  *) die "unsupported OS: $OS_K (Windows: use install-eisenfree.ps1)" ;;
esac

ARCH_K="$(uname -m)"
case "$ARCH_K" in
  x86_64|amd64)   ARCH="amd64" ;;
  aarch64|arm64)  ARCH="arm64" ;;
  *) die "unsupported arch: $ARCH_K" ;;
esac

# --- uninstall --------------------------------------------------------------
if [ "$UNINSTALL" = 1 ]; then
  if [ -e "$DEST/$TOOL" ]; then
    [ "$DRYRUN" = 1 ] || rm -f "$DEST/$TOOL"
    note "removed $DEST/$TOOL"
    note "kept ~/.eisenfree (config and logs) — delete it to forget eisenfree entirely"
  else
    note "nothing to remove ($DEST/$TOOL not found)"
  fi
  exit 0
fi

# --- resolve version --------------------------------------------------------
resolve_version() {
  if [ "$VERSION" != "latest" ]; then
    case "$VERSION" in
      eisenfree-*) echo "$VERSION" ;;
      v*)          echo "eisenfree-$VERSION" ;;
      *)           echo "eisenfree-v$VERSION" ;;
    esac
    return
  fi
  local via_api
  via_api="$(curl -fsSL "https://api.github.com/repos/$REPO/releases?per_page=30" 2>/dev/null \
    | grep -o '"tag_name": *"eisenfree-v[0-9.]*"' | head -1 | grep -o 'eisenfree-v[0-9.]*')" || true
  if [ -n "$via_api" ]; then
    echo "$via_api"
  else
    # api.github.com unreachable or rate-limited: fall back to the release
    # this installer shipped with rather than failing the install.
    echo "$LAST_KNOWN"
  fi
}

TAG="$(resolve_version)" || die "could not resolve the latest eisenfree release"
[ -n "$TAG" ] || die "no eisenfree release found in $REPO"
ASSET="$TOOL-$OS-$ARCH.tar.gz"
URL="https://github.com/$REPO/releases/download/$TAG/$ASSET"

# --- plan (dry run) ---------------------------------------------------------
if [ "$DRYRUN" = 1 ]; then
  note "plan: install $TOOL $TAG"
  note "  from: $URL"
  note "  to:   $DEST/$TOOL"
  exit 0
fi

# --- download + install -----------------------------------------------------
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

note "installing $TOOL ${TAG#eisenfree-v} ($OS-$ARCH)"
curl -fSL --retry 3 -o "$TMP/$ASSET" "$URL" || die "download failed: $URL"

# verify against the published checksum when one matches
SHA_URL="https://github.com/$REPO/releases/download/$TAG/checksums.txt"
if curl -fsSL --retry 2 -o "$TMP/checksums.txt" "$SHA_URL"; then
  WANT="$(grep " $ASSET\$" "$TMP/checksums.txt" | awk '{print $1}')"
  if [ -n "$WANT" ]; then
    GOT="$(sha256sum "$TMP/$ASSET" | awk '{print $1}')"
    [ "$GOT" = "$WANT" ] || die "checksum mismatch for $ASSET"
    note "checksum ok"
  fi
fi

mkdir -p "$DEST"
tar -xzf "$TMP/$ASSET" -C "$DEST" "$TOOL" || die "extract failed"
chmod +x "$DEST/$TOOL"

note "installed: $DEST/$TOOL"
case ":$PATH:" in
  *":$DEST:"*) ;;
  *) [ "${NO_MODIFY_PATH:-0}" = "1" ] || note "add $DEST to PATH:  export PATH=\"$DEST:\$PATH\"" ;;
esac
note "try it:      $TOOL models"
note "web chat:    $TOOL gui"
echo
"$DEST/$TOOL" --version || true
