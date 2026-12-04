# eisencode-install

Public distribution helper for **eisencode** (the opencode fork,
`eisen0xx/eisencode-opencode` — private). This repo carries installers and
release binaries so `curl | bash` works without GitHub auth.

## Install (one command)

```bash
curl -fsSL https://github.com/eisen0xx/eisencode-install/raw/main/install-eisencode.sh | bash
```

Linux x86_64 + arm64. Installs to `~/.local/bin/eisencode`, clears any old
fish-function wrapper under the same name, prints next steps.

- Optional: `EISEN_VERSION=v2.4.7` to pin, `EISEN_BIN_DIR` to pick a dir.
- macOS/Windows binaries: request mirroring, or fetch from the private repo.

## Files

- `install-eisencode.sh` — the installer (this is what the one-liner runs)
- releases: `cli-linux-x64.tar.gz`, `cli-linux-arm64.tar.gz` (+ `checksums.txt`)
