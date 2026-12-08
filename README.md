# eisencode-install

One-command installers for **eisencode** — the eisen-series coding agent for
the terminal, the browser and the desktop. The source repo stays private;
this public repo serves the installers, and the distribution repo
[`eisen0xx/eisencode-install`](https://github.com/eisen0xx/eisencode-install)
serves the release binaries (12 CLI builds + 6 desktop packages).

Current release: **eisencode 2.4.14** — a retryable failure never stops the
session (dropped streams, provider 5xx, rate limits, timeouts and network
outages all retry with capped gaps; non-retryable errors still stop
immediately).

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
npm install -g https://github.com/eisen0xx/eisencode-install/raw/main/npm/eisencode-2.4.14.tgz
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
| Pin a version | `--version eisen-v2.4.14` (or `EISEN_VERSION=eisen-v2.4.14`) |
| Custom bin dir | `EISEN_BIN_DIR=…` |
| Linux desktop package | `EISEN_GUI_PKG=deb\|rpm\|appimage` (default: deb/rpm when `sudo` works, else AppImage — never needs root) |
| Force a target | `EISEN_TARGET=…` (advanced; e.g. `linux-x64-baseline`) |
| Plan only | `--dry-run` |
| Uninstall | `--uninstall` |

The old v2.4.7 linux-only flow still works: `EISEN_VERSION=v2.4.7` installs
from this repo's mirror — release asset first, then the codeload xz-parts
fallback for networks where the release-assets CDN is blocked.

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
