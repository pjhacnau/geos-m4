#!/usr/bin/env python3
"""Boot copies of a production image and check successful and failed OpenDisk."""

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from dmk import Dmk
from run_selftest import ROM, XTRS, dump, read_until, symbol


def boot_case(image, invalid):
    with tempfile.TemporaryDirectory(prefix="geos-open-") as work:
        disk = Path(work) / "disk4-0"
        shutil.copyfile(image, disk)
        dmk = Dmk(disk.read_bytes())
        if invalid:
            header = bytearray(dmk.lread(1, 0))
            header[0xAD] ^= 1
            dmk.lwrite(1, 0, bytes(header))
            disk.write_bytes(dmk.image)

        proc = subprocess.Popen(
            [str(XTRS), "-model", "4", "-microlabs", "-romfile3", str(ROM),
             "-diskdir", work, "-debug"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)

        def send(command):
            proc.stdin.write((command + "\n").encode())
            proc.stdin.flush()

        try:
            if not read_until(proc, "(zbx)", 20):
                raise RuntimeError("xtrs debugger did not start")
            send(f"break {symbol('GEOSResetHandle')}")
            send("run")
            if "Stopped at" not in read_until(proc, "Stopped at", 120):
                raise RuntimeError("GEOS did not reach GEOSResetHandle")
            state = dump(proc, send, "8495", 2)
            expected = bytes((0, 0x0E)) if invalid else bytes((1, 0))
            if state != expected:
                raise RuntimeError(f"disk state/error {state.hex()}, expected {expected.hex()}")
            for sector, base, offset in ((0, 0x8600, 0xAD), (1, 0x8700, 0),
                                         (2, 0x8800, 0)):
                actual = dump(proc, send, f"{base + offset:04x}", 8)
                expected = dmk.lread(1, sector)[offset:offset + 8]
                if actual != expected:
                    raise RuntimeError(f"cached GEOS block {sector} does not match disk")
            print(f"{'invalid' if invalid else 'valid'} header: state/error {state.hex()}")
        finally:
            if proc.poll() is None:
                proc.terminate()
            proc.wait(timeout=20)


def main():
    for invalid in (False, True):
        boot_case(Path(sys.argv[1]), invalid)


if __name__ == "__main__":
    main()
