// eisencode CLI binary management: locate (fast path), download, verify.
// The binary lives in vendor/<target>/ inside the package, or, when that is
// not writable, in ~/.eisencode/vendor/<target>/.
"use strict"

const fs = require("fs")
const path = require("path")
const os = require("os")
const { spawnSync } = require("child_process")
const { say, ok, warn, die, download, untar, tmpdir } = require("./util")
const { detect } = require("./platform")
const { pinTheme } = require("./theme")

const BINREPO = "eisen0xx/eisencode-install"

function pkgRoot() { return path.join(__dirname, "..") }
function pkgVersion() { return require(path.join(pkgRoot(), "package.json")).version }

function normalizeVersion(v) {
  if (!v) return `eisen-v${pkgVersion()}`
  let raw = String(v).replace(/^eisen-/, "").replace(/^v/, "")
  if (raw === "latest") return "latest"
  if (!/^\d+\.\d+\.\d+$/.test(raw)) die(`unknown version: ${v} (examples: eisen-v2.4.9, latest)`)
  return `eisen-v${raw}`
}

function versionTag() {
  const v = normalizeVersion(process.env.EISEN_VERSION)
  if (v !== "latest") return v
  return `eisen-v${pkgVersion()}` // "latest" tracks the package's own pinned release
}

function binName() { return process.platform === "win32" ? "eisencode.exe" : "eisencode" }

function vendorDirs(target) {
  return [
    path.join(pkgRoot(), "vendor", target),
    path.join(os.homedir(), ".eisencode", "vendor", target),
  ]
}

// Fast path: probe vendor dirs for an existing matching binary — no platform
// detection (that would spawn sysctl/PowerShell on every launch, too slow).
function findCli() {
  const { OS } = require("./platform")
  const bin = binName()
  for (const root of [path.join(pkgRoot(), "vendor"), path.join(os.homedir(), ".eisencode", "vendor")]) {
    let entries = []
    try { entries = fs.readdirSync(root) } catch { continue }
    const match = entries.find(
      (t) => t.startsWith(`${OS}-${process.arch}`) && fs.existsSync(path.join(root, t, bin)),
    )
    if (match) return path.join(root, match, bin)
  }
  return null
}

function cliUrl(target) {
  return `https://github.com/${BINREPO}/releases/download/${versionTag()}/cli-${target}.tar.gz`
}

// Ensure the CLI binary exists; download + verify when missing.
async function ensureCli({ quiet = false, skipTheme = false } = {}) {
  const { target } = detect()
  const existing = findCli()
  if (existing) {
    if (!quiet) console.log(`    CLI already installed (${target}) -> ${existing}`)
    pinTheme({ quiet, skip: skipTheme })
    return existing
  }

  if (!quiet) say(`downloading eisencode CLI (${target}, ${versionTag()})...`)
  else process.stderr.write(`eisencode: fetching the CLI (${target})...\n`)

  const url = cliUrl(target)
  for (const dir of vendorDirs(target)) {
    try {
      fs.mkdirSync(dir, { recursive: true })
      fs.accessSync(dir, fs.constants.W_OK)
    } catch { continue }

    const tmp = tmpdir("eisencode-cli-")
    try {
      const tarball = path.join(tmp, "cli.tar.gz")
      await download(url, tarball)
      untar(tarball, tmp)
      const inner = path.join(tmp, binName())
      if (!fs.existsSync(inner)) throw new Error("archive did not contain the eisencode binary")
      const bin = path.join(dir, binName())
      fs.rmSync(bin, { force: true })
      fs.copyFileSync(inner, bin)
      fs.chmodSync(bin, 0o755)

      const run = spawnSync(bin, ["--version"], { encoding: "utf8" })
      if (run.status !== 0) throw new Error(`binary failed to run (exit ${run.status}) — wrong arch for this machine?`)

      if (!quiet) ok(`CLI -> ${bin} (${String(run.stdout).trim()})`)
      pinTheme({ quiet, skip: skipTheme })
      return bin
    } catch (err) {
      fs.rmSync(dir, { recursive: true, force: true })
      if (!quiet) warn(`install into ${dir} failed: ${err.message}`)
      // fall through to the next vendor dir
    } finally {
      fs.rmSync(tmp, { recursive: true, force: true })
    }
  }
  die("could not install the eisencode CLI (see messages above; try the shell installer: https://github.com/eisen0xx/eisencode-install)")
}

module.exports = { ensureCli, findCli, cliUrl, versionTag, vendorDirs, binName, pkgRoot }
