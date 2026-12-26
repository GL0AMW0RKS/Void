#!/usr/bin/env python3
"""Native ARM64 optimizer and runtime regression with independent bit-vector oracle."""
import os
import pathlib
import subprocess
import tempfile

root = pathlib.Path(__file__).resolve().parent.parent
voidc = pathlib.Path(os.environ.get("VOIDC", root / "scripts/voidc")).resolve()
tests = root / "compiler/tests/arm64"
a = [0] * 137
for i in range(0, 137, 2):
    a[i] = 1
for i in range(3, 137, 3):
    a[i] = 0
for i in range(4, 137, 65):
    a[i] = 1
a[63], a[64], a[128] = 1, 0, 1
p = a.pop()
a.append(1)
bit_expected = "\n".join(map(str, [p, sum(a), len(a)-sum(a), 0, sum(v*(i+1) for i,v in enumerate(a))])) + "\n"
bit_expected += "".join(str(a[i]) for i in (62,63,64,65,127,128,129)) + "\n"

with tempfile.TemporaryDirectory(prefix="void-perf-native-") as temp:
    scratch = pathlib.Path(temp)
    for case in ("vec_bitpack", "vec_narrow_u8", "opt_cpp_parity", "coro_async_io"):
        outputs = {}
        for mode, flags, env in (("O0", ["--O0"], {}), ("optimized", [], {}), ("system-link", [], {"VOID_SYSTEM_LINK":"1"})):
            dest = scratch / (case+"-"+mode)
            subprocess.run([str(voidc),"build",*flags,str(tests/(case+".void")),"-o",str(dest)],check=True,env={**os.environ,**env},timeout=60)
            out = subprocess.check_output([str(dest)],text=True,timeout=45)
            outputs[mode] = out
            print("PASS", case, mode, repr(out), flush=True)
        assert len(set(outputs.values())) == 1, (case, outputs)
        if case == "vec_bitpack":
            assert outputs["optimized"] == bit_expected, (outputs,bit_expected)
        if case == "coro_async_io":
            assert outputs["optimized"] == "3202000\n", outputs
    # The launcher prefilter must not miss valid whitespace in State syntax.
    state = root / "compiler/tests/e2e/120_state_main.void"
    tabbed = scratch / "state-tab.void"
    tabbed.write_text(state.read_text().replace("state rows", "state\trows", 1))
    state_exe = scratch / "state-tab"
    subprocess.run([str(voidc), "build", str(tabbed), "-o", str(state_exe)], check=True, timeout=60)
    assert subprocess.check_output([str(state_exe)]) == state.with_suffix(".expected").read_bytes()
    print("PASS State tab separator")
    # A weak bootstrap stub returning 77 must not masquerade as the fused path.
    kit = voidc.parent.parent
    fused = scratch / "fused-hello"
    subprocess.run([str(kit/"build/native/voidc-macos-arm64"), "--link-macho",
                    str(kit/"build/native/void-template-arm64"), str(fused), "a",
                    str(root/"bench/cases/hello.void")], check=True, timeout=60)
    assert subprocess.check_output([str(fused)], text=True).strip() == "hello, void"
    print("PASS direct single-process compiler and linker")
    print("PASS all native optimizer/runtime differentials")
