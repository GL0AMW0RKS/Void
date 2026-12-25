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
  fs.rmSync(path.join(pkgRoot, "build/native/.installed"), { force: true });
  // Ensure prebuilt native binaries and launcher scripts are executable
  const execPaths = [
    "bin/voidc.js",
    "scripts/voidc",
    "scripts/cli_commands.sh",
    "scripts/host_entry.sh",
    "scripts/install_editor_support.sh",
    "scripts/build_unix.sh",
    "scripts/build_lower.sh",
    "scripts/build_runtime.sh",
    "scripts/build_lower_arm64.sh",
    "build/native/voidc-macos-arm64",
    "build/native/void-lower-arm64",
    "scripts/build_native_linker.sh",
    "scripts/build_linux_arm64_host.sh",
    "scripts/build_state_native_runtime.sh",
    "scripts/build_state_vsi_host.sh",
    "scripts/install_linux_arm64.sh",
    "build/native/voidc-linux-arm64",
    "build/native/void-lower-linux-arm64",
    "build/native/voidlink-linux-arm64",
    "build/native/void-tools-linux-arm64",
    "build/native/void-state-linux-arm64",
    "build/native/void-state-vsi-linux-arm64",
    "build/native/void-state-vsi-arm64",
    "build/native/void-state-vsi-x86-0",
    "build/native/void-state-vsi-x86-1",
    "build/native/voidlink-arm64",
    "scripts/build_arm64_state_frontend.sh",
    "scripts/compile_state_ir_arm64.sh",
    "scripts/compile_neon_reduction_arm64.sh",
    "scripts/package_arm64_code.sh",
    "scripts/package_arm64_object_native.sh",
    "build/native/voidc-macos",
    "build/native/void-x64",
    "build/native/void-template-x64",
    "build/native/void-template-x64-threads",
    "scripts/build_x64_native.sh",
    "build/native/void-win32",
    "build/native/voidc-linux",
    "build/native/void-lower",
    "build/native/voidc-fused",
    "build/native/void-state-arm64",
    "build/native/void-plan",
    "build/native/void-tools-arm64",
    "build/native/void-tools-x86_64",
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
  // ARM64 Linux packages are shipped with their cross-bootstrapped native kit.
  const linuxArm = process.platform === "linux" && process.arch === "arm64";
  if (linuxArm) {
    for (const name of ["voidc-linux-arm64", "void-lower-linux-arm64", "voidlink-linux-arm64", "void-tools-linux-arm64", "void-state-linux-arm64", "void-state-vsi-linux-arm64", "runtime-elf-arm64.o", "syscalls-elf-arm64.o", "syscalls-elf-arm64-threads.o", "elf-start-arm64.o", "state-wrapper-elf-arm64.o", "state-runtime-elf-arm64.o"]) {
      if (!fs.existsSync(path.join(pkgRoot, "build/native", name))) throw new Error("Missing Linux ARM64 native kit: " + name);
    }
  } else {
  // The source kit's lower tool is compiled for the installation host.
  const bootstrap = spawnSync("bash", [path.join(pkgRoot, "scripts", "build_lower.sh")], { cwd: pkgRoot, stdio: "inherit" });
  if (bootstrap.status !== 0) process.exit(bootstrap.status || 1);
  // Build the runtime object(s) for this installation's host format.
  const runtime = path.join(pkgRoot, "scripts", "build_runtime.sh");
  const arch = process.arch === "arm64" ? "arm64" : "x86_64";
  const runtimeArgs = process.platform === "darwin" ? [runtime] : [runtime, arch];
  const built = spawnSync("bash", runtimeArgs, { stdio: "inherit" });
  if (built.status !== 0) process.exit(built.status || 1);
  if (process.platform === "darwin" && process.arch === "arm64") {
    const lower = spawnSync("bash", [path.join(pkgRoot, "scripts", "build_lower_arm64.sh")], { stdio: "inherit" });
    if (lower.status !== 0) process.exit(lower.status || 1);
  }
  const linked = spawnSync("bash", [path.join(pkgRoot, "scripts", "build_native_linker.sh")], { stdio: "inherit" });
  if (linked.status !== 0) process.exit(linked.status || 1);
  if (process.platform === "darwin") {
    const x64 = spawnSync("bash", [path.join(pkgRoot, "scripts/build_x64_native.sh")], { stdio: "inherit" });
    if (x64.status !== 0) process.exit(x64.status || 1);
  }
  const stateRuntime = spawnSync("bash", [path.join(pkgRoot, "scripts", "build_state_native_runtime.sh")], { stdio: "inherit" });
  if (stateRuntime.status !== 0) process.exit(stateRuntime.status || 1);
  {
    const stateFrontend = spawnSync("bash", [path.join(pkgRoot, "scripts", "build_arm64_state_frontend.sh")], { stdio: "inherit" });
    if (stateFrontend.status !== 0) process.exit(stateFrontend.status || 1);
    const stateVsi = spawnSync("bash", [path.join(pkgRoot, "scripts", "build_state_vsi_host.sh")], { stdio: "inherit" });
    if (stateVsi.status !== 0) process.exit(stateVsi.status || 1);
  }
  }
  if (!linuxArm) {
    const arch = process.arch === "arm64" ? "arm64" : "x86_64";
    const cli = spawnSync("bash", [path.join(pkgRoot, "scripts/voidc"), "build", path.join(pkgRoot, "tools/cli_main.void"), "-o", path.join(pkgRoot, "build/native/void-tools-" + arch)], { cwd: pkgRoot, stdio: "inherit" });
    if (cli.status !== 0) process.exit(cli.status || 1);
  }
  const version = spawnSync("bash", [path.join(pkgRoot, "scripts/voidc"), "version"], { cwd: pkgRoot, stdio: "inherit" });
  if (version.status !== 0) process.exit(version.status || 1);
  fs.writeFileSync(path.join(pkgRoot, "build/native/.installed"), "");
  // npm has already linked its bin entry. Replace the JS link with the shell launcher on Unix.
  const js = path.join(pkgRoot, "bin", "voidc.js");
  const shell = path.join(pkgRoot, "scripts", "voidc");
  for (const bin of [path.resolve(pkgRoot, "..", ".bin", "voidc"), path.resolve(pkgRoot, "../../..", "bin", "voidc")]) {
    if (fs.existsSync(bin) && fs.realpathSync(bin) === js) {
      fs.unlinkSync(bin);
      fs.symlinkSync(path.relative(path.dirname(bin), shell), bin);
    }
  }
  // Auto-install editor syntax highlighting & OS file icons
  const editorScript = path.join(pkgRoot, "scripts", "install_editor_support.sh");
  if (fs.existsSync(editorScript)) {
    spawnSync("bash", [editorScript], { stdio: "inherit" });
  }
}
