#!/usr/bin/env bash
# eisen-remote — a self-healing terminal on this box, reachable from anywhere.
#
#   curl -fsSL https://github.com/eisen0xx/eisencode-install/raw/main/eisen-remote.sh | bash
#
# What it sets up (all as systemd user units, so they survive reboots):
#   eisen-ttyd    ttyd terminal server on 127.0.0.1:PORT, Restart=always
#   eisen-tunnel  cloudflared quick tunnel to it, Restart=always
#   eisen-link    watches the tunnel, writes the current public link to
#                 ~/.eisen-remote/link and — when a GitHub token with gist
#                 scope is stored in ~/.eisen-remote/token — publishes it to
#                 the eisen-remote gist, so any machine can find this box.
#
# Quick-tunnel hostnames rotate on every cloudflared restart; that is normal
# and the units handle it. The recurring breakage (dead link after logout,
# reboot or a crash) is what Restart=always + lingering fix here.
#
#   --status      show units, the current link and the login
#   --uninstall   stop and remove the units and binaries (keeps ~/.eisen-remote)
#   --port N      pick the ttyd port (default 7683)
set -euo pipefail

PORT=7683
DIR="$HOME/.eisen-remote"
BIN="$HOME/.local/bin"
GIST_ID="001e20f947d46bb4dff6727b7193fdbb"
UNITS_DIR="$HOME/.config/systemd/user"
CMD=deploy
PASSWORD=""

die()  { echo "eisen-remote: $*" >&2; exit 1; }
note() { echo "  $*"; }

[ $# -eq 0 ] || while [ $# -gt 0 ]; do
  case "$1" in
    --status)    CMD=status ;;
    --uninstall) CMD=uninstall ;;
    --port)      PORT="${2:?--port needs a number}"; shift ;;
    --password)  PASSWORD="${2:?--password needs a value}"; shift ;;
    -h|--help)    sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *)           die "unknown flag: $1 (try --status, --uninstall, --port N, --password PW)" ;;
  esac
  shift
done

command -v systemctl >/dev/null 2>&1 || die "systemd user units need systemd"
systemctl --user status >/dev/null 2>&1 || die "no systemd user session (log in over ssh, not cron)"

OS="$(uname -s)"
case "$OS" in
  Linux)  OS_NAME="linux" ;;
  Darwin) OS_NAME="darwin" ;;
  *) die "unsupported OS: $OS" ;;
esac
ARCH="$(uname -m)"
case "$ARCH" in
  x86_64|amd64) ARCH_NAME="amd64" ;;
  aarch64|arm64) ARCH_NAME="arm64" ;;
  *) die "unsupported arch: $ARCH" ;;
esac

# --- binaries ---------------------------------------------------------------
ensure_bin() {
  local name="$1" found=""
  for d in "$BIN" /usr/local/bin /usr/bin; do
    [ -x "$d/$name" ] && { found="$d/$name"; break; }
  done
  [ -n "$found" ] && { echo "$found"; return 0; }
}

install_ttyd() {
  local found; found="$(ensure_bin ttyd)" && { echo "$found"; return 0; }
  note "installing ttyd (~/.local/bin/ttyd)"
  local asset
  case "$OS_NAME-$ARCH_NAME" in
    linux-amd64)  asset="ttyd.x86_64" ;;
    linux-arm64)  asset="ttyd.aarch64" ;;
    darwin-arm64) asset="ttyd.arm64" ;;
    darwin-amd64) asset="ttyd.x86_64" ;;
    *) die "no ttyd release asset for $OS_NAME-$ARCH_NAME" ;;
  esac
  mkdir -p "$BIN"
  curl -fsSL --retry 3 "https://github.com/tsl0922/ttyd/releases/latest/download/$asset" -o "$BIN/ttyd" || die "ttyd download failed"
  chmod +x "$BIN/ttyd"
  echo "$BIN/ttyd"
}

install_cloudflared() {
  local found; found="$(ensure_bin cloudflared)" && { echo "$found"; return 0; }
  note "installing cloudflared (~/.local/bin/cloudflared)"
  mkdir -p "$BIN"
  curl -fsSL --retry 3 "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-${OS_NAME}-${ARCH_NAME}" -o "$BIN/cloudflared" || die "cloudflared download failed"
  chmod +x "$BIN/cloudflared"
  echo "$BIN/cloudflared"
}

# --- uninstall --------------------------------------------------------------
if [ "$CMD" = "uninstall" ]; then
  systemctl --user disable --now eisen-link.service eisen-tunnel.service eisen-ttyd.service 2>/dev/null || true
  rm -f "$UNITS_DIR"/eisen-{ttyd,tunnel,link}.service "$DIR"/link-watch.sh
  systemctl --user daemon-reload
  note "units stopped and removed"
  note "kept $DIR (login password, token) and the ttyd/cloudflared binaries"
  exit 0
fi

mkdir -p "$DIR" "$UNITS_DIR" "$BIN"
TTYD="$(install_ttyd)"
CFD="$(install_cloudflared)"

# --- login ------------------------------------------------------------------
if [ -n "$PASSWORD" ]; then
  PASS="$PASSWORD"
  umask 077
  printf '%s' "$PASS" > "$DIR/passwd"
  note "login password set from --password ($DIR/passwd)"
elif [ -s "$DIR/passwd" ]; then
  PASS="$(cat "$DIR/passwd")"
  note "reusing the existing login password ($DIR/passwd)"
else
  PASS="$(tr -dc 'a-zA-Z0-9' < /dev/urandom | head -c 16)"
  umask 077
  printf '%s' "$PASS" > "$DIR/passwd"
  note "generated a login password ($DIR/passwd)"
fi

# --- status -----------------------------------------------------------------
if [ "$CMD" = "status" ]; then
  systemctl --user --no-pager --line-limit=3 status eisen-ttyd.service eisen-tunnel.service eisen-link.service 2>&1 | sed 's/^/  /' || true
  echo
  echo "Port: $PORT (ttyd)"
  echo "Public link: $(cat "$DIR/link" 2>/dev/null || echo 'not published yet')"
  echo "Login: admin / $PASS"
  echo "Local: http://127.0.0.1:$PORT"
  echo "Logs: journalctl --user -u eisen-ttyd -u eisen-tunnel -u eisen-link -f"
  exit 0
fi

# --- units ------------------------------------------------------------------
cat > "$UNITS_DIR/eisen-ttyd.service" <<EOF
[Unit]
Description=eisen-remote terminal (ttyd)
After=network.target

[Service]
ExecStart=$TTYD -W -p $PORT -c admin:$PASS --max-clients 3 bash
Restart=always
RestartSec=2

[Install]
WantedBy=default.target
EOF

cat > "$UNITS_DIR/eisen-tunnel.service" <<EOF
[Unit]
Description=eisen-remote tunnel (cloudflared quick tunnel)
After=eisen-ttyd.service

[Service]
ExecStart=$CFD tunnel --url http://127.0.0.1:$PORT --no-autoupdate
Restart=always
RestartSec=5

[Install]
WantedBy=default.target
EOF

cat > "$DIR/link-watch.sh" <<EOF
#!/usr/bin/env bash
# Publishes the current quick-tunnel link to ~/.eisen-remote/link and, when
# ~/.eisen-remote/token holds a GitHub token with gist scope, to the gist.
DIR="$DIR"
GIST_ID="$GIST_ID"
last=""
while sleep 5; do
  url="\$(journalctl --user -u eisen-tunnel.service --since -10min -o cat 2>/dev/null \
    | grep -oE 'https://[a-z0-9-]+\\.trycloudflare\\.com' | tail -1)"
  [ -n "\$url" ] && [ "\$url" != "\$last" ] || continue
  last="\$url"
  echo "\$url" > "\$DIR/link"
  if [ -s "\$DIR/token" ]; then
    curl -fsS -X PATCH \
      -H "Authorization: token \$(cat "\$DIR/token")" \\
      -H "Content-Type: application/json" \\
      "https://api.github.com/gists/\$GIST_ID" \\
      -d "{\\"files\\":{\\"link.txt\\":{\\"content\\":\"\$url\"}}}" >/dev/null 2>&1 || true
  fi
done
EOF
chmod 700 "$DIR/link-watch.sh"

cat > "$UNITS_DIR/eisen-link.service" <<EOF
[Unit]
Description=eisen-remote link publisher
After=eisen-tunnel.service

[Service]
ExecStart=$DIR/link-watch.sh
Restart=always
RestartSec=5

[Install]
WantedBy=default.target
EOF

systemctl --user daemon-reload
systemctl --user enable --now eisen-ttyd.service eisen-tunnel.service eisen-link.service >/dev/null 2>&1 \
  || systemctl --user restart eisen-ttyd.service eisen-tunnel.service eisen-link.service

# Keep the user units running after logout; needs root once.
if ! loginctl show-user "$USER" 2>/dev/null | grep -q '^Linger=yes'; then
  if sudo -n loginctl enable-linger "$USER" 2>/dev/null; then
    note "lingering enabled — units now survive logout and reboot"
  else
    note "run once so the tunnel survives logout/reboot:  sudo loginctl enable-linger \$USER"
  fi
fi

# --- status -----------------------------------------------------------------
LINK=""
for _ in $(seq 1 20); do
  [ -s "$DIR/link" ] && { LINK="$(cat "$DIR/link")"; break; }
  sleep 1
done

echo
echo "Port: $PORT (ttyd)"
if [ -n "$LINK" ]; then
  echo "Public link: $LINK"
else
  echo "Public link: starting — check again in a moment with:  eisen-remote.sh --status"
fi
echo "Login: admin / $PASS"
echo "Local: http://127.0.0.1:$PORT"
echo "Logs: journalctl --user -u eisen-ttyd -u eisen-tunnel -u eisen-link -f"
[ -s "$DIR/token" ] || note "off-box link discovery: put a GitHub token with gist scope in $DIR/token"
