// eisencode desktop app install — the npm port of install-eisencode.sh's
// install_gui: deb/rpm when sudo works (else a rootless AppImage with a menu
// entry + icon), a .app zip on macOS, the NSIS .exe (/S) on Windows.
"use strict"

const fs = require("fs")
const path = require("path")
const os = require("os")
const { spawnSync } = require("child_process")
const { say, ok, warn, die, download, untar, tmpdir } = require("./util")
const { detect } = require("./platform")
const { versionTag } = require("./cli")
const { pinTheme } = require("./theme")

const BINREPO = "eisen0xx/eisencode-install"

function has(cmd) {
  // `command -v` is a shell builtin; search the PATH ourselves instead.
  try {
    const exts = process.platform === "win32" ? [".exe", ".cmd", ".bat", ""] : [""]
    for (const dir of (process.env.PATH || "").split(process.platform === "win32" ? ";" : ":")) {
      if (!dir) continue
      for (const ext of exts) {
        try {
          const p = `${dir}${process.platform === "win32" ? "\\" : "/"}${cmd}${ext}`
          fs.accessSync(p, fs.constants.X_OK)
          if (fs.statSync(p).isFile()) return true
        } catch {}
      }
    }
    return false
  } catch { return false }
}

function desktopUrl(asset) {
  return `https://github.com/${BINREPO}/releases/download/${versionTag()}/${asset}`
}

function pickPackage() {
  const { os: osName, arch } = detect()
  if (osName === "darwin") {
    return arch === "arm64" ? "eisencode-desktop-mac-arm64.zip" : "eisencode-desktop-mac-x64.zip"
  }
  const want = (process.env.EISEN_GUI_PKG || "auto").toLowerCase()
  if (want === "appimage") return "eisencode-desktop-linux-x86_64.AppImage"
  if (want === "deb") return "eisencode-desktop-linux-amd64.deb"
  if (want === "rpm") return "eisencode-desktop-linux-x86_64.rpm"
  if (has("dpkg") && has("sudo")) return "eisencode-desktop-linux-amd64.deb"
  if ((has("dnf") || has("rpm")) && has("sudo")) return "eisencode-desktop-linux-x86_64.rpm"
  return "eisencode-desktop-linux-x86_64.AppImage"
}

async function installDesktop({ dryRun = false } = {}) {
  const { target, guiOk } = detect()
  if (!guiOk) die(`the desktop app is not available for ${target} (linux x64 glibc, darwin x64/arm64, windows x64 only)`)
  if (process.env.EISEN_TARGET && !target.startsWith(detect().os)) {
    die(`EISEN_TARGET (${target}) does not match this host — a desktop install needs the host's own target`)
  }

  const asset = pickPackage()
  const url = desktopUrl(asset)
  if (dryRun) {
    console.log(`target      : ${target}`)
    console.log(`version     : ${versionTag()}`)
    console.log(`desktop pkg : ${asset}`)
    console.log(`url         : ${url}`)
    return
  }

  say(`downloading eisencode desktop (${asset})...`)
  const tmp = tmpdir("eisencode-desktop-")
  try {
    const file = path.join(tmp, asset)
    await download(url, file)
    const { os: osName } = detect()

    if (osName === "darwin") {
      const { execFileSync } = require("child_process")
      execFileSync("unzip", ["-q", file, "-d", path.join(tmp, "gui")])
      const app = path.join(tmp, "gui", "eisencode.app")
      if (!fs.existsSync(app)) die("archive did not contain eisencode.app")
      let dest = "/Applications"
      try { fs.accessSync("/Applications", fs.constants.W_OK) } catch { dest = path.join(os.homedir(), "Applications") }
      fs.mkdirSync(dest, { recursive: true })
      fs.rmSync(path.join(dest, "eisencode.app"), { recursive: true, force: true })
      fs.renameSync(app, path.join(dest, "eisencode.app"))
      try { execFileSync("xattr", ["-dr", "com.apple.quarantine", path.join(dest, "eisencode.app")]) } catch {}
      warn("unsigned build: if macOS blocks the first launch, right-click the app -> Open")
      ok(`desktop -> ${path.join(dest, "eisencode.app")}`)
    } else if (osName === "linux") {
      if (asset.endsWith(".deb")) {
        if (has("apt-get")) runSudo(["apt-get", "install", "-y", file])
        else runSudo(["dpkg", "-i", file])
        ok('desktop installed (.deb) — find "eisencode" in your application menu')
      } else if (asset.endsWith(".rpm")) {
        if (has("dnf")) runSudo(["dnf", "install", "-y", file])
        else runSudo(["rpm", "-Uvh", "--force", file])
        ok('desktop installed (.rpm) — find "eisencode" in your application menu')
      } else {
        const binDir = process.env.EISEN_BIN_DIR || path.join(os.homedir(), ".local", "bin")
        const appImage = path.join(binDir, "eisencode-desktop.AppImage")
        fs.mkdirSync(binDir, { recursive: true })
        fs.copyFileSync(file, appImage)
        fs.chmodSync(appImage, 0o755)

        const iconDir = path.join(os.homedir(), ".local", "share", "icons")
        const entryDir = path.join(os.homedir(), ".local", "share", "applications")
        fs.mkdirSync(iconDir, { recursive: true })
        fs.mkdirSync(entryDir, { recursive: true })
        try {
          await download(`https://raw.githubusercontent.com/${BINREPO}/main/.github/assets/eisencode-logo.svg`, path.join(iconDir, "eisencode.svg"), { maxSec: 60 })
        } catch { /* icon is cosmetic */ }
        fs.writeFileSync(
          path.join(entryDir, "eisencode.desktop"),
          [
            "[Desktop Entry]",
            "Type=Application",
            "Name=eisencode",
            "Comment=The eisen-series coding agent",
            `Exec=${appImage}`,
            "Icon=eisencode",
            "Terminal=false",
            "Categories=Development;",
            "",
          ].join("\n"),
        )
        ok(`desktop -> ${appImage} + application menu entry`)
      }
    } else {
      warn('unsigned build: if Windows SmartScreen warns, click "More info" -> "Run anyway"')
      const res = spawnSync(file, ["/S"], { stdio: "inherit" })
      if (res.error || res.status !== 0) die(`desktop installer failed (exit ${res.status})`)
      ok('desktop installed (.exe) — find "eisencode" in the Start menu')
    }

    pinTheme({})
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true })
  }
}

function runSudo(args) {
  const res = spawnSync("sudo", ["--", ...args], { stdio: "inherit" })
  if (res.error || res.status !== 0) die(`sudo ${args[0]} failed (exit ${res.status}) — or force a rootless AppImage: EISEN_GUI_PKG=appimage`)
}

module.exports = { installDesktop }
