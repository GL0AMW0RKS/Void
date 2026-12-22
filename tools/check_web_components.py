#!/usr/bin/env python3
"""Verify the web component compiler: composition (child components + props),
state, events, and re-render.

The generated app.js is executed under a tiny DOM shim in Node so the checks
exercise real rendering instead of string-matching the output.

Usage: python3 tools/check_web_components.py
"""

import os
import shutil
import subprocess
import sys
import tempfile

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
VOIDC = os.path.join(REPO_ROOT, "scripts", "voidc")

APP_SOURCE = """component Badge {
    props label: string
    props tone: string = "info"
    template { <span class="badge" data-tone="{tone}">{label}</span> }
}

component App {
    state who = "Void"
    state hits = 0
    template {
        <div class="app">
            <h1>Hi {who}</h1>
            <Badge label={who} tone="accent"/>
            <button @click={hits += 1}>hits: {hits}</button>
        </div>
    }
}

mount(App, "#app")
"""

SHIM = r"""
const fs = require('fs');
const vm = require('vm');

function El(name) {
  this.name = name;
  this.innerHTML = '';
  this._slots = {};
  this._listeners = [];
  this.addEventListener = (ev, cb) => this._listeners.push({ ev, cb });
}

El.prototype.querySelector = function (sel) {
  const m = /\[data-vc="(\d+)"\]/.exec(sel);
  if (m) {
    const id = m[1];
    if (!this._slots[id]) this._slots[id] = new El('slot' + id);
    return this._slots[id];
  }
  return null;
};

El.prototype.querySelectorAll = function (sel) {
  const el = new El(sel);
  this._all = this._all || {};
  this._all[sel] = el;
  return [el];
};

const root = new El('root');
const sandbox = { document: { querySelector: () => root }, console };
vm.createContext(sandbox);
vm.runInContext(fs.readFileSync(process.argv[2], 'utf8'), sandbox);

const out = [];
function check(name, ok) { out.push([name, !!ok]); }

check('parent rendered state into markup', root.innerHTML.includes('Hi Void'));
check('child placeholder sits in the parent markup', root.innerHTML.includes('data-vc="0"'));
const badge = root._slots['0'];
check('child component mounted into its slot', badge && badge.innerHTML.includes('class="badge"'));
check('string prop passed by expression', badge && badge.innerHTML.includes('>Void<'));
check('literal prop passed through', badge && badge.innerHTML.includes('data-tone="accent"'));

const sel = Object.keys(root._all || {})[0];
const handler = root._all[sel]._listeners[0];
check('event handler registered on the button', !!handler);
if (handler) handler.cb();
check('parent re-rendered after the event', root.innerHTML.includes('hits: 1'));
check('child re-mounted with the new prop', root._slots['0'].innerHTML.includes('>Void<'));

console.log(JSON.stringify(out));
"""


def run(cmd, **kw):
    return subprocess.run(cmd, cwd=REPO_ROOT, capture_output=True, text=True, **kw)


def main():
    checks = []
    node = shutil.which("node")
    checks.append(("node runtime available for the DOM shim", node is not None))
    if node is None:
        print("\n0 passed, 1 failed, 1 total")
        return 1

    with tempfile.TemporaryDirectory() as tmp:
        src = os.path.join(tmp, "app.void")
        out_dir = os.path.join(tmp, "dist")
        with open(src, "w", encoding="utf-8") as fh:
            fh.write(APP_SOURCE)
        build = run([VOIDC, "build", "--target=web", src, "-o", out_dir])
        checks.append(("voidc build --target=web accepts composed components", build.returncode == 0))
        if build.returncode != 0:
            print(build.stdout[-2000:])
            print(build.stderr[-2000:])
            return report(checks)

        html = open(os.path.join(out_dir, "index.html"), encoding="utf-8").read()
        js = open(os.path.join(out_dir, "app.js"), encoding="utf-8").read()
        checks.append(("index.html mounts the root component", 'id=\'app\'' in html))
        checks.append(("generated js declares both components",
                       "function Badge(" in js and "function App(" in js))
        checks.append(("child mount passes evaluated props",
                       "mountAt(" in js and "Badge, {label: state.who" in js))

        shim_path = os.path.join(tmp, "shim.js")
        with open(shim_path, "w", encoding="utf-8") as fh:
            fh.write(SHIM)
        proc = run([node, shim_path, os.path.join(out_dir, "app.js")])
        if proc.returncode != 0:
            print(proc.stderr[-2000:])
            checks.append(("component runtime shim executes", False))
        else:
            checks.append(("component runtime shim executes", True))
            import json
            for name, ok in json.loads(proc.stdout.strip().splitlines()[-1]):
                checks.append((name, ok))

    return report(checks)


def report(checks):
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
