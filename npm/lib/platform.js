// Platform auto-detection: OS, arch, libc, AVX2 -> release target.
// Mirrors install-eisencode.sh: linux-x64[-baseline][-musl], linux-arm64[-musl],
// darwin-x64[-baseline], darwin-arm64, windows-x64[-baseline], windows-arm64.
"use strict"

const fs = require("fs")
const { execFileSync } = require("child_process")

const OS = { linux: "linux", darwin: "darwin", win32: "windows" }[process.platform]

function hasAVX2(arch) {
  if (arch !== "x64") return false
  if (OS === "linux") {
    try { return /avx2/i.test(fs.readFileSync("/proc/cpuinfo", "utf8")) } catch { return false }
  }
  if (OS === "darwin") {
    try { return /avx2/i.test(execFileSync("sysctl", ["-n", "machdep.cpu.features"]).toString()) } catch { return false }
  }
  if (OS === "windows") {
    // .NET 7+ (PowerShell 7) can test AVX2; Windows PowerShell 5.1 cannot -> safe baseline.
    try {
      const out = execFileSync(
        "powershell.exe",
        ["-NoProfile", "-NonInteractive", "-Command", "[System.Numerics.Vector256]::IsHardwareAccelerated"],
        { timeout: 15000, stdio: ["ignore", "pipe", "ignore"] },
      ).toString().trim()
      return out === "True"
    } catch { return false }
  }
  return false
}

function isMusl() {
  if (OS !== "linux") return false
  if (fs.existsSync("/etc/alpine-release")) return true
  try { if (fs.readdirSync("/lib").some((f) => f.startsWith("ld-musl-"))) return true } catch {}
  try { return /musl/i.test(execFileSync("ldd", ["--version"]).toString()) } catch { return false }
}

function detect() {
  if (!OS) { console.error(`unsupported platform: ${process.platform}`); process.exit(1) }
  const arch = process.arch
  if (arch !== "x64" && arch !== "arm64") { console.error(`unsupported arch: ${arch}`); process.exit(1) }

  let target
  if (process.env.EISEN_TARGET) {
    target = process.env.EISEN_TARGET
  } else {
    const avx2 = arch === "x64" ? hasAVX2(arch) : true
    target = `${OS}-${arch}${arch === "x64" && !avx2 ? "-baseline" : ""}${OS === "linux" && isMusl() ? "-musl" : ""}`
  }

  const guiOk = [
    "linux-x64", "linux-x64-baseline",
    "darwin-x64", "darwin-x64-baseline", "darwin-arm64",
    "windows-x64", "windows-x64-baseline",
  ].includes(target)

  return { os: OS, arch, target, guiOk }
}

module.exports = { detect, OS }
