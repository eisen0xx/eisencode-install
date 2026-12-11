# eisencode-install

One-command installers for **eisencode** — the eisen-series coding agent for
the terminal, the browser and the desktop. The source repo stays private;
this public repo serves the installers, and the distribution repo
[`eisen0xx/eisencode-install`](https://github.com/eisen0xx/eisencode-install)
serves the release binaries (12 CLI builds + 6 desktop packages).

Current release: **eisencode 2.4.16** — the opencode free models with zero
setup (`eisencode free models|run|chat|gui|serve`, no account and no API
key; a missing engine self-installs on first use), and a session storage
that survives replays: a re-projected message event no longer dies with
`Failed query: insert into "session_message"`.

## Install — one command

**macOS / Linux** (asks CLI or desktop when the desktop app exists for your
machine):

```bash
curl -fsSL https://github.com/eisen0xx/eisencode-install/raw/main/install-eisencode.sh | bash
```

**Windows** (PowerShell 5.1+):

```powershell
irm https://github.com/eisen0xx/eisencode-install/raw/main/install-eisencode.ps1 | iex
```

**npm** (same auto-detect + GUI/CLI handling, zero npm dependencies):

```bash
npm install -g eisencode          # once published to the registry
npx eisencode --version           # run it without installing
eisencode install                 # asks CLI / desktop / both, pins the theme
```

Until the package lands on the npm registry, install straight from the
tarball committed in this repo:

```bash
npm install -g https://github.com/eisen0xx/eisencode-install/raw/main/npm/eisencode-2.4.16.tgz
```

Source: [`npm/`](npm/) — a tiny launcher (bin + libs). The ~130MB CLI binary
is downloaded at install time from the distribution mirror, pinned to the
package's release (same model as `npm i deno`).

Both installers:

- auto-detect OS, CPU arch (x64/arm64), libc (glibc/musl) and AVX2
- ask **CLI only / desktop app only / both** (default: CLI) — desktop offered
  where a build exists: linux x64, macOS x64/arm64, windows x64
- download the matching v2.4.9+ build for the platform, install it, verify it
- pin the **eisencode theme** so CLI, TUI and desktop share the same look
  (change it in the TUI with `/themes`)
- keep existing auth/sessions in `~/.local/share/eisencode`

## Options

| What | How |
| --- | --- |
| Non-interactive: CLI / GUI / both | `bash install-eisencode.sh --cli` `--gui` `--all` (or `EISEN_INSTALL=cli\|gui\|all` before the one-liner) |
| Pin a version | `--version eisen-v2.4.16` (or `EISEN_VERSION=eisen-v2.4.16`) |
| Custom bin dir | `EISEN_BIN_DIR=…` |
| Linux desktop package | `EISEN_GUI_PKG=deb\|rpm\|appimage` (default: deb/rpm when `sudo` works, else AppImage — never needs root) |
| Force a target | `EISEN_TARGET=…` (advanced; e.g. `linux-x64-baseline`) |
| Plan only | `--dry-run` |
| Uninstall | `--uninstall` |

The old v2.4.7 linux-only flow still works: `EISEN_VERSION=v2.4.7` installs
from this repo's mirror — release asset first, then the codeload xz-parts
fallback for networks where the release-assets CDN is blocked.

## Universal sessions (opencode ↔ eisencode)

**Built into the CLI since 2.4.17 — nothing to install.** A session changed
in either app can be resumed in the other with the whole conversation —
with **both opencode storages**: v1 (opencode 1.x `session`/`message`/`part`)
and v2 (opencode ≥ 2.x, the same schema eisencode uses, copied verbatim
both ways). The
eisencode server imports every session from the local opencode database
before it starts serving (so `eisencode -s <session-id>` opens it on the
first request), then keeps both databases in step on a 5-second loop and
right after every turn. New messages flow across both directions, every
write is INSERT OR IGNORE inside one transaction per session (safe against
simultaneous writers and re-syncs), and every shared session's title carries
a `[eisencode]` / `[opencode]` badge showing which app handled it last — on
both sides. Imports are full-fidelity: tools, reasoning, snapshots and token
usage carry across through eisencode's own decoders; rows written back to
opencode use opencode's native shapes and resolve the session's project.

Databases: `~/.local/share/eisencode/eisencode.db` and
`~/.local/share/opencode/opencode.db`. Configure with:

- `EISEN_UNIVERSAL_SESSIONS=0` — disable the sync entirely
- `EISEN_OPENCODE_DB` / `OPENCODE_DB` — a different opencode database
- `EISEN_SYNC_INTERVAL` — loop seconds (default 5)

The standalone `eisen-sync.py` (below) still works for older CLI versions
and as a manual fallback:

```bash
curl -fsSL https://github.com/eisen0xx/eisencode-install/raw/main/eisen-sync.py -o ~/.local/bin/eisen-sync
chmod +x ~/.local/bin/eisen-sync
eisen-sync sync          # one-shot bidirectional sync
eisen-sync watch         # keep syncing whenever either app writes
eisen-sync status        # list sessions on both sides + badges
```

## Free models, no API key

`eisencode free models` lists the opencode free models — no account, no API
key, nothing to sign up for, exactly like the opencode app's free tier:

```bash
eisencode free models                 # the catalog (11 models at release)
eisencode free run "your prompt"      # one-shot completion
eisencode free chat                   # interactive chat
eisencode free gui                    # local web chat in the browser
eisencode free serve                  # raw OpenAI-compatible endpoint
```

A missing free-models engine (eisenfree) self-installs on the first `free`
command, and `eisencode upgrade` bootstraps it, so the group works right
after updating. It is a separate tool with its own data in `~/.eisenfree`.

## Remote terminal (self-healing)

`eisen-remote.sh` puts a terminal on this box, reachable from anywhere, and
keeps it up: ttyd + a cloudflared quick tunnel as systemd user units with
`Restart=always`, plus a link publisher that writes the current public link
to `~/.eisen-remote/link` (and to a gist, when a gist-scoped token is
stored in `~/.eisen-remote/token`, so the box stays findable even when the
quick-tunnel hostname rotates):

```bash
curl -fsSL https://github.com/eisen0xx/eisencode-install/raw/main/eisen-remote.sh | bash -s -- --password lo
```

Keep the script for later use with:

```bash
curl -fsSL https://github.com/eisen0xx/eisencode-install/raw/main/eisen-remote.sh -o ~/.local/bin/eisen-remote.sh
chmod +x ~/.local/bin/eisen-remote.sh
eisen-remote.sh --status
```

Run `sudo loginctl enable-linger $USER` once so the units survive logout
and reboot.

## Notes

- Desktop builds are unsigned: on macOS right-click the app → **Open**; on
  Windows SmartScreen choose **More info → Run anyway**.
- Windows needs Windows 10 1803+ (`tar.exe`); open a **new** terminal after
  install so the PATH change applies.
- CLI lands in `~/.local/bin/eisencode` (Linux/macOS) or
  `%LOCALAPPDATA%\eisencode\bin\eisencode.exe` (Windows).

## Files

- `install-eisencode.sh` — the macOS/Linux installer (what the curl one-liner runs)
- `install-eisencode.ps1` — the Windows installer (what the irm one-liner runs)
- releases: v2.4.7 linux `cli-linux-x64.tar.gz`, `cli-linux-arm64.tar.gz`
  (+ `checksums.txt`) — v2.4.9+ binaries live in the distribution mirror above
