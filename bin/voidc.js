#!/usr/bin/env node
"use strict";

const { spawnSync } = require("child_process");
const fs = require("fs");
const os = require("os");
const path = require("path");

const pkgRoot = path.resolve(__dirname, "..");
const args = process.argv.slice(2);

function runIdeSetup(verbose) {
  if (process.platform === "win32") {
    const extSrc = path.join(pkgRoot, "vscode-void");
    if (!fs.existsSync(extSrc)) return;
    const home = os.homedir();
    for (const dir of [".vscode", ".vscode-insiders", ".cursor", ".windsurf", ".antigravity", ".trae", ".kiro", ".vscode-oss"]) {
      const editorDir = path.join(home, dir);
      if (fs.existsSync(editorDir)) {
        const dest = path.join(editorDir, "extensions", "voidlang.void-lang-1.0.1");
        try {
          fs.mkdirSync(path.dirname(dest), { recursive: true });
          fs.cpSync(extSrc, dest, { recursive: true, force: true });
          if (verbose) console.log("[ok] Installed Void syntax & icons for " + dir);
        } catch (_) {}
      }
    }
  } else {
    const sh = path.join(pkgRoot, "scripts", "install_editor_support.sh");
    if (fs.existsSync(sh)) {
      spawnSync("bash", [sh], { stdio: verbose ? "inherit" : "ignore" });
    }
  }
}

// Explicit command: `voidc setup-ide`
if (args[0] === "setup-ide") {
  runIdeSetup(true);
  process.exit(0);
}

if (process.platform === "win32") {
  const wantX86 =
    process.arch === "ia32" ||
    args.includes("--arch=x86") ||
    args.includes("--arch=i386") ||
    args.includes("--target=win32");
  const binName = wantX86 ? "voidc-x86.exe" : "voidc.exe";
  const exe = path.join(pkgRoot, "build", "native", binName);
  if (!fs.existsSync(exe)) {
    console.error(binName + " not found in package.");
    process.exit(1);
  }
  const res = spawnSync(exe, args, { stdio: "inherit" });
  process.exit(res.status === null ? 1 : res.status);
} else {
  const script = path.join(pkgRoot, "scripts", "voidc");
  const res = spawnSync("bash", [script, ...args], { stdio: "inherit" });
  process.exit(res.status === null ? 1 : res.status);
}
