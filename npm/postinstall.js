// postinstall: download the CLI binary for this machine (pinned to this
// package's release) and pin the eisencode theme. Non-interactive by design —
// safe in CI. The desktop app comes separately: `eisencode install` / `--gui`.
"use strict"

const asSudo = typeof process.getuid === "function" && process.getuid() === 0 && process.env.SUDO_UID

require("./lib/cli")
  .ensureCli({ quiet: false, skipTheme: !!asSudo })
  .then(() => {
    const { detect } = require("./lib/platform")
    const { guiOk } = detect()
    console.log("")
    console.log("next:")
    console.log("  eisencode auth login     # integration 'eisen' — paste an sk_eis_ key")
    console.log("  eisencode models         # the catalog (E-1 Flash is the default model)")
    console.log('  eisencode run "hello"')
    if (guiOk) console.log("  eisencode install        # add the desktop app (GUI)")
    console.log("update: npm update -g eisencode")
  })
  .catch((err) => {
    console.error(`error: ${err && err.message ? err.message : err}`)
    process.exit(1)
  })
