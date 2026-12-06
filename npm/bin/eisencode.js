#!/usr/bin/env node
// eisencode launcher.
//
//   eisencode <anything>   -> passes through to the eisencode CLI binary
//                             (downloads it first if missing, pins the theme)
//   eisencode install      -> interactive installer: CLI / desktop / both
//   eisencode desktop      -> install the desktop app (same as install --gui)
//
// Everything else (run, models, auth, serve, uninstall, upgrade, ...) is the
// real CLI's own command surface, forwarded untouched.
"use strict"

const { spawnSync } = require("child_process")

async function main() {
  const args = process.argv.slice(2)

  if (args[0] === "install" || args[0] === "desktop") {
    const wasDesktop = args[0] === "desktop"
    args.shift()
    if (wasDesktop && !args.some((a) => a === "--cli" || a === "--gui" || a === "--all")) {
      args.unshift("--gui")
    }
    return require("../lib/install").run(args)
  }

  const { ensureCli, findCli } = require("../lib/cli")
  let bin = findCli()
  if (!bin) bin = await ensureCli({ quiet: true })

  const res = spawnSync(bin, args, { stdio: "inherit", env: process.env })
  process.exit(res.status === null ? (res.signal ? 1 : 1) : res.status)
}

main().catch((err) => {
  console.error(`error: ${err && err.message ? err.message : err}`)
  process.exit(1)
})
