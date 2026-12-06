// `eisencode install` — the interactive one-command installer on npm.
// Mirrors install-eisencode.sh: asks CLI / desktop / both (tty-safe),
// non-interactive flags and EISEN_INSTALL env supported.
"use strict"

const { say, ok, warn, die } = require("./util")
const { detect } = require("./platform")
const { ensureCli, findCli, cliUrl, versionTag } = require("./cli")
const { installDesktop } = require("./desktop")

function usage() {
  console.log(`
usage: eisencode install [--cli|--gui|--all] [--dry-run] [--version eisen-v2.4.9]
       eisencode desktop [--dry-run]        (same as: eisencode install --gui)
env:  EISEN_INSTALL=cli|gui|all   EISEN_VERSION=eisen-v2.4.9   EISEN_TARGET=...
      EISEN_GUI_PKG=deb|rpm|appimage (linux desktop package)`)
}

function ask(question) {
  return new Promise((resolve) => {
    const readline = require("readline")
    const rl = readline.createInterface({ input: process.stdin, output: process.stdout })
    rl.question(question, (ans) => { rl.close(); resolve(ans) })
  })
}

async function run(args) {
  let mode = (process.env.EISEN_INSTALL || "").toLowerCase()
  let dryRun = false

  for (let i = 0; i < args.length; i++) {
    const a = args[i]
    if (a === "--cli") mode = "cli"
    else if (a === "--gui" || a === "--desktop") mode = "gui"
    else if (a === "--all") mode = "all"
    else if (a === "--dry-run") dryRun = true
    else if (a === "--version") {
      const v = args[++i]
      if (!v) die("--version needs a value (e.g. eisen-v2.4.9)")
      process.env.EISEN_VERSION = v
    } else if (a === "-h" || a === "--help") return usage()
    else die(`unknown flag: ${a} (see: eisencode install --help)`)
  }

  const { target, guiOk } = detect()

  if (!mode) {
    if (guiOk && process.stdin.isTTY && process.stdout.isTTY) {
      console.log("")
      console.log("  1) CLI       the eisencode terminal agent (recommended)")
      console.log("  2) Desktop   the eisencode desktop app (GUI)")
      console.log("  3) Both      CLI + Desktop")
      const ans = await ask("Install what? [1] ")
      mode = ans === "2" ? "gui" : ans === "3" ? "all" : "cli"
    } else {
      if (!guiOk) warn(`desktop app: not available for ${target} yet`)
      mode = "cli"
    }
  }
  if (!["cli", "gui", "all"].includes(mode)) die("EISEN_INSTALL must be cli, gui or all")

  if (dryRun) {
    console.log(`target   : ${target}`)
    console.log(`version  : ${versionTag()}`)
    console.log(`mode     : ${mode}`)
    console.log(`cli url  : ${cliUrl(target)}`)
    if (mode !== "cli") await installDesktop({ dryRun: true })
    return
  }

  say(`eisencode installer — ${target} · ${versionTag()} · ${mode}`)

  if (mode === "cli" || mode === "all") {
    if (mode === "all" || !findCli()) await ensureCli({ quiet: false })
    else ok(`CLI already installed -> ${findCli()}`)
  }
  if (mode === "gui" || mode === "all") {
    await installDesktop({})
  }

  console.log("")
  say("next:")
  if (mode !== "gui") {
    console.log("  eisencode auth login      # integration 'eisen' — paste an sk_eis_ key")
    console.log("  eisencode models          # the catalog (E-1 Flash is the default model)")
    console.log('  eisencode run "hello"')
  }
  console.log("update: npm update -g eisencode   (or: eisencode install again)")
}

module.exports = { run }
