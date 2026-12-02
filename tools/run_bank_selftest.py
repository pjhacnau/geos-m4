#!/usr/bin/env python3
"""Boot the BANK_SELFTEST/APP_AREA_TEST DMK in xtrs and check the results."""

import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from run_selftest import ROM, XTRS, read_until, symbol


def main():
    work = Path(tempfile.mkdtemp(prefix="geos-bank-"))
    try:
        shutil.copy(sys.argv[1], work / "disk4-0")
        proc = subprocess.Popen(
            [str(XTRS), "-model", "4", "-microlabs", "-romfile3", str(ROM),
             "-diskdir", str(work), "-debug"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        send = lambda c: (proc.stdin.write((c + "\n").encode()), proc.stdin.flush())
        read_until(proc, "(zbx)", 20)
        send(f"break {symbol('GEOSResetHandle')}")
        send("run")
        out = read_until(proc, "Stopped at", 120)
        if "Stopped at" not in out:
            raise SystemExit("FAIL: GEOS never reached GEOSResetHandle")
        send("8491 / 1")
        mask_out = read_until(proc, "8491:", 20) + read_until(proc, "(zbx)", 5)
        send("849e / 1")
        res_out = read_until(proc, "849e:", 20) + read_until(proc, "(zbx)", 5)
        send("849f / 1")
        app_out = read_until(proc, "849f:", 20) + read_until(proc, "(zbx)", 5)
        send("quit")
        proc.wait(timeout=20)
        mask = int(re.search(r"8491:\s+([0-9a-f]{2})", mask_out).group(1), 16)
        step = int(re.search(r"849e:\s+([0-9a-f]{2})", res_out).group(1), 16)
        app = int(re.search(r"849f:\s+([0-9a-f]{2})", app_out).group(1), 16)
        print(f"bank_mask={mask:#04x} bank_selftest={step} app_area={app}")
        ok = mask == 7 and step == 0 and app == 0
        print("PASS" if ok else "FAIL")
        return 0 if ok else 1
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
