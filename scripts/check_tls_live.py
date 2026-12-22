#!/usr/bin/env python3
"""Self-contained TLS 1.3 handshake verification against a local openssl s_server.

Skips cleanly (exit 0) if `openssl` is not installed.
"""
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(REPO_ROOT, "tools", "emu"))


def free_port():
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def main():
    if not shutil.which("openssl"):
        print("skip tls_live (openssl not found)")
        return 0

    import run_tests as rt

    os.makedirs(rt.WORK_DIR, exist_ok=True)
    if not os.path.exists(os.path.join(rt.WORK_DIR, "voidc_flat.bin")):
        subprocess.run(
            [sys.executable, os.path.join(REPO_ROOT, "tools", "emu", "build_flat.py"),
             "--nasm", os.environ.get("NASM", "nasm"), "--out", rt.WORK_DIR],
            check=True, capture_output=True,
        )
    entry_addr = int(open(os.path.join(rt.WORK_DIR, "entry.txt")).read().strip() or "0")

    port = free_port()
    src = f"""// @void03
import std.tls_client
import std.net
import std.crypto

sock = tcp_connect("127.0.0.1", {port})
h = tls_hello(sock, "localhost", 42)
print(len(h) > 96)
fin = tls_server_finish(sock, h)
print(len(fin) > 96)
st = tls_client_finish(sock, fin)
print(len(st))
msg = vec(10)
push(msg, 72)
push(msg, 101)
push(msg, 108)
push(msg, 108)
push(msg, 111)
push(msg, 32)
push(msg, 84)
push(msg, 76)
push(msg, 83)
push(msg, 10)
tls_app_send(sock, st, msg)
tcp_close(sock)
print("TLS_OK")
""".encode("utf-8")

    with tempfile.TemporaryDirectory() as d:
        key = os.path.join(d, "key.pem")
        cert = os.path.join(d, "cert.pem")
        subprocess.run([
            "openssl", "req", "-x509", "-newkey", "ec",
            "-pkeyopt", "ec_paramgen_curve:prime256v1",
            "-keyout", key, "-out", cert, "-days", "1", "-nodes",
            "-subj", "/CN=localhost",
        ], check=True, capture_output=True)

        resolved = rt.resolve_imports(src, REPO_ROOT)
        manifest, state = rt.run_compiler(resolved, entry_addr, legacy=True)
        if manifest is None:
            print("FAIL tls_live: compile failed:", state["stdout"])
            return 1

        srv = subprocess.Popen(
            ["openssl", "s_server", "-accept", f"127.0.0.1:{port}",
             "-cert", cert, "-key", key, "-tls1_3", "-naccept", "1"],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            stdin=subprocess.PIPE, text=True,
        )
        time.sleep(0.4)
        try:
            out, code = rt.run_generated(manifest, instruction_limit=500_000_000)
        finally:
            try:
                so, _ = srv.communicate(input="Q\n", timeout=3)
            except subprocess.TimeoutExpired:
                srv.kill()
                so, _ = srv.communicate()

        if code != 0 or out != "1\n1\n56\nTLS_OK\n":
            print(f"FAIL tls_live: exit={code} out={out!r}")
            return 1
        if "Hello TLS" not in so or "TLS_AES_128_GCM_SHA256" not in so:
            print("FAIL tls_live: server did not receive decrypted 'Hello TLS'")
            print(so[:800])
            return 1

    print("ok   tls_live (TLS 1.3 X25519 + AES-128-GCM + Certificate DER + Finished + AppData)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
