#!/usr/bin/env python3
"""Run CLI as a normal user from an immutable installed directory."""
import argparse
import hashlib
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile

p = argparse.ArgumentParser()
p.add_argument("kit", type=pathlib.Path)
p.add_argument("--arch", choices=("arm64", "x86_64"))
p.add_argument("--in-place", action="store_true")
a = p.parse_args()
source = a.kit.resolve()
assert os.geteuid() != 0, "Run this test as the end user, not root"

def fingerprint(root):
    result = {}
    for f in root.rglob("*"):
        if f.is_file():
            result[str(f.relative_to(root))] = (f.stat().st_mtime_ns, hashlib.sha256(f.read_bytes()).hexdigest())
    return result

with tempfile.TemporaryDirectory(prefix="void-installed-") as temp:
    work = pathlib.Path(temp)
    kit = source if a.in_place else work / "installed"
    if not a.in_place:
        kit.mkdir()
        for name in ("scripts", "compiler", "stdlib", "tools", "examples"):
            shutil.copytree(source / name, kit / name, ignore=shutil.ignore_patterns("__pycache__"))
        (kit / "build").mkdir()
        shutil.copytree(source / "build/native", kit / "build/native")
        (kit / "build/native/.installed").touch()
        # Recreate the observed installer bug: lower newer than the bundled CLI.
        for name in ("void-lower", "void-lower-arm64", "void-lower-linux-arm64"):
            lower = kit / "build/native" / name
            if lower.exists():
                lower.touch()
        for f in [kit, *kit.rglob("*")]:
            if not f.is_symlink():
                f.chmod(f.stat().st_mode & ~0o222)
    try:
        assert (kit / "build/native/.installed").is_file()
        assert not os.access(kit / "build/native", os.W_OK), "toolchain is writable"
        before = fingerprint(kit / "build/native")
        project = work / "work"
        project.mkdir()
        launcher = [str(kit / "scripts/voidc")]
        if a.arch and sys.platform == "darwin":
            launcher = ["arch", "-" + a.arch, "/bin/bash", *launcher]
        env = {**os.environ, "VOID_DEV": "1", "VOIDC_PROC_DIR": str(work / "procs")}
        def command(*args, expect=None, code=0):
            r = subprocess.run([*launcher, *map(str,args)], cwd=project, env=env, capture_output=True, text=True, timeout=90)
            assert r.returncode == code, (args, r.returncode, r.stdout, r.stderr)
            if expect is not None:
                assert r.stdout.strip() == expect, (args, r.stdout, r.stderr)
            print("PASS", *args, flush=True)
            return r.stdout
        version = command("version").strip()
        assert version.startswith("voidc ")
        command("--version", expect=version)
        hello = project / "hello.void"
        hello.write_text('fn main() -> int { print("hello, void") return 0 }\n')
        command("check", hello)
        bad = project / "invalid.void"
        bad.write_text("fn main() -> int { return undefined_name }\n")
        command("check", bad, code=1)
        command("build", hello, "-o", "hello")
        assert subprocess.check_output([str(project / "hello")], text=True).strip() == "hello, void"
        command("run", hello, expect="hello, void")
        command("build", "--emit=object", hello, "-o", "hello.o")
        assert (project / "hello.o").stat().st_size
        command("new", "sample")
        command("test", "sample")
        command("pack", "sample", "-o", "sample.tar.gz")
        command("doc", "sample/src", "-o", "docs")
        assert (project / "docs/index.html").exists()
        web = project / "app.void"
        web.write_text('component App { template { <p>Hello</p> } }\nmount(App,"#app")\n')
        command("build", "--target=web", web, "-o", "web")
        assert (project / "web/app.js").exists()
        # State host support is tested on its native ARM64 target.
        machine = a.arch or os.uname().machine
        if machine in ("arm64", "aarch64"):
            case = kit / "compiler/tests/e2e/120_state_main.void"
            if case.exists():
                command("build", case, "-o", "state")
                assert subprocess.check_output([str(project / "state")]) == case.with_suffix(".expected").read_bytes()
        assert before == fingerprint(kit / "build/native"), "the installed toolchain changed"
        print("PASS immutable compiler kit", version)
    finally:
        if not a.in_place:
            for f in [kit, *kit.rglob("*")]:
                if not f.is_symlink():
                    f.chmod(f.stat().st_mode | 0o200)
