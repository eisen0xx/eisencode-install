// Shared helpers: output, downloads, extraction. Node >= 18, zero dependencies.
"use strict"

const fs = require("fs")
const path = require("path")
const { execFileSync } = require("child_process")
const { Readable } = require("stream")

const C = { say: "38;5;33", ok: "38;5;70", warn: "38;5;214", err: "38;5;160" }

function say(msg) { console.log(color(C.say, msg)) }
function ok(msg) { console.log(color(C.ok, msg)) }
function warn(msg) { console.log(color(C.warn, msg)) }
function die(msg) { console.error(color(C.err, `error: ${msg}`)); process.exit(1) }
function color(code, msg) { return process.stdout.isTTY || process.stderr.isTTY ? `\x1b[${code}m${msg}\x1b[0m` : msg }

function mb(bytes) { return (bytes / 1024 / 1024).toFixed(1) + "MB" }

// Download `url` to `dest` with a progress line on ttys. Retries once.
async function download(url, dest, { maxSec = 1800 } = {}) {
  let lastErr
  for (let attempt = 1; attempt <= 2; attempt++) {
    let out
    try {
      const res = await fetch(url, {
        redirect: "follow",
        signal: AbortSignal.timeout(maxSec * 1000),
      })
      if (!res.ok || !res.body) throw new Error(`HTTP ${res.status}`)
      const total = Number(res.headers.get("content-length") || 0)
      await new Promise((resolve, reject) => {
        out = fs.createWriteStream(dest)
        const src = Readable.fromWeb(res.body)
        let seen = 0
        let last = 0
        src.on("data", (chunk) => {
          seen += chunk.length
          const now = Date.now()
          if (process.stderr.isTTY && now - last > 500) {
            last = now
            process.stderr.write(`\r    ${mb(seen)}${total ? ` / ${mb(total)}` : ""}   `)
          }
        })
        src.on("error", reject)
        out.on("error", reject)
        out.on("finish", resolve)
        src.pipe(out)
      })
      if (process.stderr.isTTY) process.stderr.write("\r\x1b[K")
      return dest
    } catch (err) {
      lastErr = err
      if (out) { try { out.destroy() } catch {} }
      try { fs.rmSync(dest, { force: true }) } catch {}
    }
  }
  throw new Error(`download failed (${url}): ${lastErr && lastErr.message}`)
}

// Extract a .tar.gz with the system tar (ships with Windows 10 1803+).
function untar(tarball, dir) {
  fs.mkdirSync(dir, { recursive: true })
  try {
    execFileSync("tar", ["-xzf", tarball, "-C", dir], { stdio: "ignore" })
  } catch {
    throw new Error("tar failed (corrupt download, or tar missing — Windows needs 10 1803+)")
  }
}

function tmpdir(prefix) {
  const dir = fs.mkdtempSync(path.join(require("os").tmpdir(), prefix))
  return dir
}

module.exports = { say, ok, warn, die, download, untar, tmpdir, mb }
