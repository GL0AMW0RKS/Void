#!/usr/bin/env python3
"""Verify voidc CLI: version, new, build, run, and doc HTML generation."""

import os
import subprocess
import tarfile
import sys
import tempfile

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
VOIDC = os.path.join(REPO_ROOT, "scripts", "voidc")


def run_cli(*args):
    return subprocess.run(
        [VOIDC, *args],
        cwd=REPO_ROOT, capture_output=True, text=True,
    )


def main():
    checks = []
    r = run_cli("version")
    checks.append(("voidc version prints 1.1.3", r.returncode == 0 and "1.1.3" in r.stdout))

    with tempfile.TemporaryDirectory() as tmp:
        proj = os.path.join(tmp, "demo_app")
        r = run_cli("new", proj)
        checks.append((
            "voidc new scaffolds void.toml + void.project.json + void.lock + src/main.void",
            r.returncode == 0
            and os.path.isfile(os.path.join(proj, "void.toml"))
            and os.path.isfile(os.path.join(proj, "void.project.json"))
            and os.path.isfile(os.path.join(proj, "void.lock"))
            and os.path.isfile(os.path.join(proj, "src", "main.void")),
        ))

        r = run_cli("build", proj, "--target=win", "-o", os.path.join(proj, "build", "main.exe"))
        exe_path = os.path.join(proj, "build", "main.exe")
        pe_ok = os.path.isfile(exe_path) and open(exe_path, "rb").read(2) == b"MZ"
        checks.append(("voidc build emits valid PE32+ .exe", r.returncode == 0 and pe_ok))

        r = run_cli("run", proj)
        checks.append((
            "voidc run executes project with stdlib imports",
            r.returncode == 0 and "Hello from demo_app!" in r.stdout and "2^8 = 256" in r.stdout,
        ))

        r = run_cli("test", proj)
        checks.append(("voidc test runs project tests", r.returncode == 0 and "1 passed, 0 failed" in r.stdout))

        pkg_tar = os.path.join(tmp, "demo_app.tar.gz")
        r = run_cli("pack", proj, "-o", pkg_tar)
        checks.append(("voidc pack archives project", r.returncode == 0 and os.path.isfile(pkg_tar)))

        flat = os.path.join(tmp, "flat_app")
        os.makedirs(os.path.join(flat, "web"))
        os.makedirs(os.path.join(flat, "dist"))
        for f in ("server.void", "web/app.void", "build.sh", "dist/arena_server"):
            with open(os.path.join(flat, f), "w", encoding="utf-8") as fh:
                fh.write("fixture")
        flat_tar = os.path.join(flat, "dist", "bundle.tar.gz")
        r = run_cli("pack", flat, "-o", flat_tar)
        repeat = run_cli("pack", flat, "-o", flat_tar)
        ok = r.returncode == repeat.returncode == 0
        if ok:
            with tarfile.open(flat_tar) as archive:
                members = {name.removeprefix("./") for name in archive.getnames()}
            ok = {"flat_app/server.void", "flat_app/web/app.void",
                  "flat_app/build.sh", "flat_app/dist/arena_server"} <= members
            ok = ok and "flat_app/dist/bundle.tar.gz" not in members
        checks.append(("voidc pack includes flat project sources and dist, not itself", ok))

        web_src = os.path.join(tmp, "counter.void")
        with open(web_src, "w", encoding="utf-8") as fh:
            fh.write(
                'component Counter {\n'
                '    state count = 0\n'
                '    template { <button @click={count += 1}>Count: {count}</button> }\n'
                '}\n'
                'mount(Counter, "#app")\n'
            )
        web_out = os.path.join(tmp, "web_dist")
        r = run_cli("build", "--target=web", web_src, "-o", web_out)
        web_html = os.path.join(web_out, "index.html")
        web_js = os.path.join(web_out, "app.js")
        web_ok = (
            r.returncode == 0
            and os.path.isfile(web_html)
            and os.path.isfile(web_js)
            and "state.count += 1" in open(web_js, "r", encoding="utf-8").read()
            and "VoidWeb.mount" in open(web_js, "r", encoding="utf-8").read()
        )
        checks.append(("voidc build --target=web compiles reactive component to HTML+JS", web_ok))

        mixed_out = os.path.join(tmp, "mixed_app")
        r = run_cli(
            "build",
            os.path.join(REPO_ROOT, "examples", "mixed", "main.c"),
            os.path.join(REPO_ROOT, "examples", "mixed", "math.void"),
            os.path.join(REPO_ROOT, "examples", "mixed", "score.c"),
            "-o", mixed_out,
        )
        checks.append(("voidc build compiles & links mixed C+Void into one binary", r.returncode == 0 and os.path.isfile(mixed_out)))

        r = run_cli(
            "run",
            os.path.join(REPO_ROOT, "examples", "mixed", "main.c"),
            os.path.join(REPO_ROOT, "examples", "mixed", "math.void"),
            os.path.join(REPO_ROOT, "examples", "mixed", "score.c"),
        )
        checks.append(("voidc run compiles, links & executes mixed C+Void (204 55 212)", r.returncode == 0 and "204 55 212" in r.stdout))

        doc_out = os.path.join(tmp, "docs_html")
        r = run_cli("doc", os.path.join(REPO_ROOT, "stdlib"), "-o", doc_out)
        idx_p = os.path.join(doc_out, "index.html")
        math_p = os.path.join(doc_out, "std_math.html")
        doc_ok = (
            r.returncode == 0
            and os.path.isfile(idx_p)
            and os.path.isfile(math_p)
            and "pow_int" in open(math_p, "r", encoding="utf-8").read()
            and "std.collections" in open(idx_p, "r", encoding="utf-8").read()
        )
        checks.append(("voidc doc generates HTML docs from /// comments", doc_ok))

    failures = 0
    for name, ok in checks:
        if ok:
            print(f"ok   {name}")
        else:
            failures += 1
            print(f"FAIL {name}")
    print(f"\n{len(checks) - failures} passed, {failures} failed, {len(checks)} total")
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
