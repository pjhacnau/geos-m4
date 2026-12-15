#!/usr/bin/env python3
"""Check the memory, math and PutDecimal services through the call gate in xtrs."""

import os
import pty
import shutil
import subprocess
import sys
import tempfile
import tty
from pathlib import Path

from run_selftest import ROM, XTRS, dump, read_until, symbol


def words(data):
    return [int.from_bytes(data[i:i + 2], "little") for i in range(0, len(data), 2)]


def main():
    with tempfile.TemporaryDirectory(prefix="geos-util-") as work:
        disk = Path(work) / "disk4-0"
        shutil.copyfile(Path(sys.argv[1]), disk)
        master, slave = pty.openpty()
        tty.setraw(slave)
        proc = subprocess.Popen(
            [str(XTRS), "-model", "4", "-microlabs", "-romfile3", str(ROM),
             "-diskdir", work, "-serial", os.ttyname(slave), "-debug"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)

        def send(command):
            proc.stdin.write((command + "\n").encode())
            proc.stdin.flush()

        def block(name, length):
            base = int(symbol(name), 16)
            return b"".join(dump(proc, send, f"{base + off:04x}", min(16, length - off))
                            for off in range(0, length, 16))

        try:
            if not read_until(proc, "(zbx)", 20):
                raise RuntimeError("xtrs debugger did not start")
            done = symbol("UtilTestDone")
            send(f"break {done}")
            send("run")
            output = read_until(proc, "Stopped at", 180)
            if f"stopped at {done}" not in output.lower():
                raise RuntimeError(f"self-test did not finish: {output[-400:]}")
            if block("UtilDone", 1)[0] != 0x5A:
                raise RuntimeError("self-test did not reach its end marker")
            res = {name: block(name, n) for name, n in (
                ("UtilResA", 16), ("UtilResB", 16), ("UtilResC", 16), ("UtilResD", 16),
                ("UtilMath", 28), ("UtilCallResult", 2), ("UtilWidths", 4),
                ("UtilDecimal", 12), ("UtilInlineMarker", 1))}
        finally:
            if proc.poll() is None:
                send("quit")
                try:
                    proc.wait(timeout=20)
                except subprocess.TimeoutExpired:
                    proc.kill()

    seq = list(range(16))
    forward = bytes(seq[2:10] + seq[8:])
    backward = bytes(seq[:2] + seq[:8] + seq[10:])
    fill = bytearray([0x11] * 16)
    fill[1:6] = b"\xAA" * 5
    after_inline = bytearray(fill)
    after_inline[8:12] = bytes((1, 2, 3, 4))
    after_inline[13:16] = b"\xCC" * 3
    w0, w4, w2, w1 = res["UtilWidths"]
    start = 10
    expected = {
        "UtilResA": forward,
        "UtilResB": backward,
        "UtilResC": bytes(fill),
        "UtilResD": bytes(after_inline),
        "UtilInlineMarker": b"\xC3",
        "UtilCallResult": b"\x00\x01",
        "UtilMath": b"".join(v.to_bytes(2, "little") for v in (
            200 * 199, 1234 * 200 & 0xFFFF, 200, 300 * 217,
            40000 // 7, 40000 % 7, 0xFFFF // 0x8001, 0xFFFF % 0x8001,
            0xFFFF, 1234, 0x00FF, 0xFFFF, 0x8001 >> 3, 0xABCD)),
        "UtilDecimal": b"".join(v.to_bytes(2, "little") for v in (
            start + 40, start + 40, start + w4 + w2, start + 3 * w0 + w4 + w2,
            start + 5 * w1, start + 5 * w1)),
    }
    failed = False
    for name, want in expected.items():
        if res[name] != want:
            failed = True
            print(f"FAIL {name}: got {res[name].hex()} expected {want.hex()}")
    if min(w0, w4, w2, w1) == 0 or 2 * w4 + 2 * w2 > 40:
        failed = True
        print(f"FAIL character widths unusable: {res['UtilWidths'].hex()}")
    if failed:
        raise SystemExit(1)
    print("utility services: MoveData, FillRam, i_ forms, math, CallRoutine, PutDecimal PASS")


if __name__ == "__main__":
    main()
