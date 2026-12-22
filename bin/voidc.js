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

// Auto-run once on first invocation if npm skipped postinstall
const markerDir = path.join(os.homedir(), ".void");
const marker = path.join(markerDir, ".ide_1_0_1");
if (!fs.existsSync(marker)) {
  try {
    runIdeSetup(false);
    fs.mkdirSync(markerDir, { recursive: true });
    fs.writeFileSync(marker, "ok\n");
  } catch (_) {}
}

if (process.platform === "win32") {
  const exe = path.join(pkgRoot, "build", "native", "voidc.exe");
  if (!fs.existsSync(exe)) {
    console.error("voidc.exe not found in package.");
    process.exit(1);
  }
  const res = spawnSync(exe, args, { stdio: "inherit" });
  process.exit(res.status === null ? 1 : res.status);
} else {
  const script = path.join(pkgRoot, "scripts", "voidc");
  const res = spawnSync("bash", [script, ...args], { stdio: "inherit" });
  process.exit(res.status === null ? 1 : res.status);
}
