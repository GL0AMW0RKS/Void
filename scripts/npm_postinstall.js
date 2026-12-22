#!/usr/bin/env node
"use strict";

const { spawnSync } = require("child_process");
const fs = require("fs");
const path = require("path");

if (process.env.VOID_SKIP_POSTINSTALL === "1") {
  process.exit(0);
}

const pkgRoot = path.resolve(__dirname, "..");

if (process.platform !== "win32") {
  // Ensure prebuilt native binaries and launcher scripts are executable
  const execPaths = [
    "bin/voidc.js",
    "scripts/voidc",
    "scripts/cli_commands.sh",
    "scripts/host_entry.sh",
    "scripts/install_editor_support.sh",
    "build/native/voidc-macos",
    "build/native/voidc-linux",
    "build/native/void-lower",
    "build/native/void-plan",
    "build/native/void-tools-arm64",
  ];
  for (const rel of execPaths) {
    const full = path.join(pkgRoot, rel);
    if (fs.existsSync(full)) {
      try { fs.chmodSync(full, 0o755); } catch (_) {}
    }
  }
  // On Apple Silicon, ensure Rosetta 2 is installed for x86_64 bootstrap binary
  if (process.platform === "darwin" && process.arch === "arm64") {
    const check = spawnSync("arch", ["-x86_64", "/usr/bin/true"]);
    if (check.status !== 0) {
      spawnSync("/usr/sbin/softwareupdate", ["--install-rosetta", "--agree-to-license"], { stdio: "inherit" });
    }
  }
  // Auto-install editor syntax highlighting & OS file icons
  const editorScript = path.join(pkgRoot, "scripts", "install_editor_support.sh");
  if (fs.existsSync(editorScript)) {
    spawnSync("bash", [editorScript], { stdio: "inherit" });
  }
}
