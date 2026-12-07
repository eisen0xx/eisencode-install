# eisencode (npm)

**eisencode** — the eisen-series coding agent for the terminal, the browser and
the desktop. This npm package auto-detects your platform, installs the CLI
binary, and can also install the desktop app — everything the
[curl one-liner](https://github.com/eisen0xx/eisencode-install) does, from npm.

## Install

```bash
npm install -g eisencode
```

or run it once without installing:

```bash
npx eisencode --version
```

`npm install -g eisencode` downloads the CLI binary for your machine
(pinned to this package's release) and pins the `eisencode` theme, so CLI,
TUI and desktop share the same look. No other install step.

## Add the desktop app

```bash
eisencode install        # interactive: 1) CLI 2) Desktop 3) Both
eisencode install --gui  # desktop only
```

The desktop app ships for linux x64 (`.deb` / `.rpm` when `sudo` works, else a
rootless AppImage with an application-menu entry), macOS x64/arm64 (`.app` into
`/Applications`) and windows x64 (`.exe`, silent).

## Auto-detection

The package picks the right build automatically — no flags needed:

- **OS**: linux / macOS / windows
- **arch**: x64 / arm64
- **libc**: glibc / musl (Alpine)
- **AVX2**: optimized build on modern x64 CPUs, safe `-baseline` build otherwise
  (12 CLI targets in total)

## Options

| What | How |
| --- | --- |
| Non-interactive install | `EISEN_INSTALL=cli\|gui\|all npm i -g eisencode` |
| `eisencode install` flags | `--cli` `--gui` `--all` `--dry-run` `--version eisen-v2.4.9` |
| Pin a release | `EISEN_VERSION=eisen-v2.4.9` |
| Linux desktop package | `EISEN_GUI_PKG=deb\|rpm\|appimage` |
| Force a target | `EISEN_TARGET=…` (advanced) |

Everything else you type after `eisencode` is forwarded untouched to the real
CLI (`run`, `models`, `auth login`, `serve`, `uninstall`, `upgrade`, …), so the
npm package never gets in the way.

## Notes

- The package itself is tiny; the ~130MB CLI binary is downloaded from the
  public [distribution mirror](https://github.com/eisen0xx/eisencode-install/releases)
  on install (the same way `npm i deno` works).
- Desktop builds are unsigned: on macOS right-click the app → **Open**; on
  Windows SmartScreen choose **More info → Run anyway**.
- Windows needs Windows 10 1803+ (`tar.exe` ships with it).
- Node >= 18. Zero npm dependencies.

## License

MIT — see [LICENSE](LICENSE).
