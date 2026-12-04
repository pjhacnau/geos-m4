#!/usr/bin/env python3
"""Verify disk-loaded production LdApplic startup and return behavior in xtrs."""

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from dmk import Dmk
from run_file_selftest import block, install_files
from run_selftest import ROM, XTRS, dump, read_until, symbol


def production_app():
    stack = int(symbol("ProdLaunchStack"), 16)
    iff = int(symbol("ProdLaunchIff"), 16)
    entered = int(symbol("ProdLaunchEntered"), 16)
    code = bytearray((0xED, 0x73, stack & 0xFF, stack >> 8,
                      0xED, 0x57, 0xE2, 0x0F, 0x0C,
                      0x3E, 1, 0xC3, 0x10, 0x0C, 0xAF,
                      0x32, iff & 0xFF, iff >> 8,
                      0x3E, 0xA5, 0x32, entered & 0xFF, entered >> 8,
                      0xC9))
    return bytes(code).ljust(254, b"\x00")


def main():
    image = Path(sys.argv[1])
    with tempfile.TemporaryDirectory(prefix="geos-production-launch-") as work:
        disk = Path(work) / "disk4-0"
        shutil.copyfile(image, disk)
        install_files(disk)
        dmk = Dmk(disk.read_bytes())
        dmk.lwrite(1, 12, block(0, 0, production_app()))
        disk.write_bytes(dmk.image)
        proc = subprocess.Popen(
            [str(XTRS), "-model", "4", "-microlabs", "-romfile3", str(ROM),
             "-diskdir", work, "-debug"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT)

        def send(command):
            proc.stdin.write((command + "\n").encode())
            proc.stdin.flush()

        try:
            if not read_until(proc, "(zbx)", 20):
                raise RuntimeError("xtrs debugger did not start")
            send(f"break {symbol('MainLoopPoll')}")
            send("run")
            first_stop = read_until(proc, "Stopped at", 180)
            if "Stopped at" not in first_stop:
                raise RuntimeError("production application did not reach MainLoop")

            stack = dump(proc, send, symbol("ProdLaunchStack"), 2)
            iff = dump(proc, send, symbol("ProdLaunchIff"), 1)[0]
            entered = dump(proc, send, symbol("ProdLaunchEntered"), 1)[0]
            launch = dump(proc, send, "84d3", 5)
            expected_stack = (0x81FE).to_bytes(2, "little")
            if (stack != expected_stack or iff != 0 or entered != 0xA5 or
                    launch[:4] != bytes((1, 1, 0, 0x0C))):
                print(f"stack={stack.hex()} iff={iff:02x} entered={entered:02x} "
                      f"launch={launch.hex()}")
                print("FAIL: production application entry state")
                return 1

            send("delete *")
            send(f"break {symbol('MainLoopTickWork')}")
            send("cont")
            tick_stop = read_until(proc, "Stopped at", 90)
            if "Stopped at" not in tick_stop:
                print(f"stack={stack.hex()} iff={iff:02x} entered={entered:02x} "
                      f"launch={launch.hex()}")
                print("FAIL: MainLoop did not service an enabled interrupt")
                return 1
            print(f"app_stack={stack.hex()} app_iff={iff:02x} "
                  f"entered={entered:02x} launch={launch.hex()}")
            print("PASS: returned to MainLoop and serviced an interrupt")
            return 0
        finally:
            if proc.poll() is None:
                send("quit")
                proc.wait(timeout=20)


if __name__ == "__main__":
    raise SystemExit(main())
