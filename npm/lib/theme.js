// Pin the eisencode theme so CLI, TUI and desktop share the same look.
// Same rule as the shell installer: never clobber an existing config.
"use strict"

const fs = require("fs")
const path = require("path")
const os = require("os")

const THEME = "eisencode"

function configDir() {
  if (process.platform === "linux") return path.join(process.env.XDG_CONFIG_HOME || path.join(os.homedir(), ".config"), "eisencode")
  if (process.platform === "darwin") return path.join(os.homedir(), "Library", "Application Support", "eisencode")
  return path.join(process.env.APPDATA || path.join(os.homedir(), "AppData", "Roaming"), "eisencode")
}

function pinTheme({ quiet, skip = false } = {}) {
  if (skip) return // e.g. postinstall under sudo — the launcher pins on first run
  const dir = configDir()
  const json = path.join(dir, "eisencode.json")
  const jsonc = path.join(dir, "eisencode.jsonc")
  try {
    if (!fs.existsSync(json) && !fs.existsSync(jsonc)) {
      fs.mkdirSync(dir, { recursive: true })
      fs.writeFileSync(json, `{\n  "theme": { "name": "${THEME}" }\n}\n`)
      if (!quiet) console.log(`    theme -> ${THEME} (CLI, TUI and desktop share the same look; /themes in the TUI changes it)`)
    } else if (!quiet) {
      console.log(`    existing config kept (${json}*)`)
    }
  } catch { /* a theme pin must never break an install */ }
}

module.exports = { pinTheme, configDir }
