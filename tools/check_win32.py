#!/usr/bin/env python3
"""W0-W9 Windows x86 (32-bit IA-32 / PE32) Native Verification Suite.

Verifies:
  W0: Target architecture & PE32 validator
  W1: IA-32 machine code encoder (ModR/M, SIB, GPR, SSE2)
  W2: PE32 (0x014C / 0x010B) executable & COFF i386 .obj format
  W3: Win32 ABI (cdecl, stdcall, fastcall, stdcall callback trampoline)
  W4/W5: 64-bit EDX:EAX arithmetic, mul, div, rem, shifts, signed cmp, regalloc spills
  W6: Win32 runtime (VirtualAlloc/Free, CreateFileA/WriteFile/ReadFile, WSAStartup, LoadLibraryA/GetProcAddress)
  W7: State backend with SSE2 4-wide vectorized max(score) scan
  W8: Standalone native 32-bit PE32 host compiler (`voidc-x86.exe`) compiling .void -> PE32 .exe inside Unicorn32
  W9: CLI `--target=win --arch=x86` / `--target=win32` end-to-end
"""

import os
import struct
import subprocess
import sys
import tempfile

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
sys.path.insert(0, os.path.join(REPO_ROOT, "tools", "emu"))
import run_win32  # noqa: E402

VOID_WIN32 = os.path.join(REPO_ROOT, "build", "native", "void-win32")
VOIDC_X86 = os.path.join(REPO_ROOT, "build", "native", "voidc-x86.exe")
VOIDC = os.path.join(REPO_ROOT, "scripts", "voidc")


def main():
    checks = []

    # Build bootstrap voidc-x86.exe
    r = subprocess.run([VOID_WIN32, "bootstrap", VOIDC_X86], cwd=REPO_ROOT, capture_output=True, text=True)
    checks.append(("W8 bootstrap emits build/native/voidc-x86.exe", r.returncode == 0 and os.path.isfile(VOIDC_X86)))

    with tempfile.TemporaryDirectory() as tmp:
        r = subprocess.run([VOID_WIN32, "selftest", tmp], cwd=REPO_ROOT, capture_output=True, text=True)
        checks.append(("W1-W7 selftest artifacts emitted", r.returncode == 0))

        # W2: Verify COFF i386 .obj header (Machine 0x014C, OptionalHeaderSize == 0)
        obj_path = os.path.join(tmp, "t_w2_obj.obj")
        with open(obj_path, "rb") as fh:
            obj_raw = fh.read()
        mach, nsec, _, _, nsym, optsz, _ = struct.unpack_from("<HHIIIHH", obj_raw, 0)
        checks.append((
            "W2 COFF i386 .obj valid (Machine=0x014C, 1 section, 1 symbol)",
            mach == 0x014C and nsec == 1 and nsym == 1 and optsz == 0,
        ))

        # W1-W3: ABI (fastcall, stdcall, cdecl64, stdcall callback trampoline)
        res_abi = run_win32.run_pe32(os.path.join(tmp, "t_w1_w3_abi.exe"), cwd=tmp)
        checks.append((
            "W1-W3 PE32 (0x014C/0x010B) + fastcall/stdcall/cdecl64/callback == 42, 100, 77",
            res_abi["exit_code"] == 0
            and res_abi["info"]["machine"] == 0x014C
            and res_abi["info"]["magic"] == 0x010B
            and res_abi["stdout"].strip() == "42\n100\n77",
        ))

        # W4-W5: 64-bit EDX:EAX arithmetic + regalloc spills
        res_i64 = run_win32.run_pe32(os.path.join(tmp, "t_w4_i64.exe"), cwd=tmp)
        exp_i64 = "12000000000\n1000000000000\n-14285714285\n-5\n4\n1\n1"
        checks.append((
            "W4-W5 64-bit EDX:EAX (add/mul/div/rem/shl/sar/cmp + spills)",
            res_i64["exit_code"] == 0 and res_i64["stdout"].strip() == exp_i64,
        ))

        # W6: Win32 runtime (VirtualAlloc/Free, File IO, WSAStartup, LoadLibraryA/GetProcAddress)
        res_rt = run_win32.run_pe32(os.path.join(tmp, "t_w6_rt.exe"), cwd=tmp)
        checks.append((
            "W6 Win32 runtime (VirtualAlloc, File IO, Winsock, LoadLibraryA/GetProcAddress)",
            res_rt["exit_code"] == 0 and res_rt["stdout"].strip() == "void-win32-ok\n0\n1",
        ))

        # W7: State backend with SSE2 4-wide vectorized max(score) scan
        res_st = run_win32.run_pe32(os.path.join(tmp, "t_w7_state_sse2.exe"), cwd=tmp)
        checks.append((
            "W7 State backend IA-32 + SSE2 4-wide max(score) == 123456",
            res_st["exit_code"] == 0 and res_st["stdout"].strip() == "123456",
        ))

        # W8: Execute standalone 32-bit PE32 `voidc-x86.exe` inside Unicorn32 to compile input.void -> output.exe!
        with open(os.path.join(tmp, "input.void"), "w", encoding="utf-8") as fh:
            fh.write('print("hello from x86 host!")\n')
        res_host = run_win32.run_pe32(VOIDC_X86, cwd=tmp)
        out_exe = os.path.join(tmp, "output.exe")
        host_ok = res_host["exit_code"] == 0 and os.path.isfile(out_exe)
        if host_ok:
            res_child = run_win32.run_pe32(out_exe, cwd=tmp)
            host_ok = (
                res_child["exit_code"] == 0
                and res_child["info"]["machine"] == 0x014C
                and res_child["info"]["magic"] == 0x010B
                and res_child["stdout"].strip() == "hello from x86 host!"
            )
        checks.append((
            "W8 native PE32 voidc-x86.exe compiles input.void -> PE32 output.exe & executes natively",
            host_ok,
        ))

        # W9: CLI `--target=win --arch=x86` end-to-end
        cli_src = os.path.join(tmp, "cli_x86.void")
        cli_exe = os.path.join(tmp, "cli_x86.exe")
        with open(cli_src, "w", encoding="utf-8") as fh:
            fh.write('print("win32-cli-ok")\nprint(9876543210)\n')
        rc_cli = subprocess.run(
            [VOIDC, "build", "--target=win", "--arch=x86", cli_src, "-o", cli_exe],
            cwd=REPO_ROOT, capture_output=True, text=True,
        )
        cli_ok = False
        if rc_cli.returncode == 0 and os.path.isfile(cli_exe):
            res_cli = run_win32.run_pe32(cli_exe, cwd=tmp)
            cli_ok = (
                res_cli["exit_code"] == 0
                and res_cli["stdout"].strip() == "win32-cli-ok\n9876543210"
            )
        checks.append(("W9 voidc build --target=win --arch=x86 produces runnable PE32", cli_ok))

    fails = 0
    for name, ok in checks:
        if ok:
            print(f"ok   {name}")
        else:
            fails += 1
            print(f"FAIL {name}")
    print(f"\n{len(checks) - fails} passed, {fails} failed, {len(checks)} total")
    return 0 if fails == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
