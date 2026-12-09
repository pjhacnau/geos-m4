#!/usr/bin/env python3
"""Verify desktop and FindFile distinguish directory EOF from disk errors."""

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from dmk import Dmk
from run_selftest import ROM, XTRS, dump, read_until, symbol


def boot_case(image, case, expected_count, expected_error, expected_find, expected_carry=1):
    with tempfile.TemporaryDirectory(prefix="geos-directory-") as work:
        disk = Path(work) / "disk4-0"
        shutil.copyfile(image, disk)
        dmk = Dmk(disk.read_bytes())
        if case == "invalid":
            header = bytearray(dmk.lread(1, 0))
            header[0xAD] ^= 1
            dmk.lwrite(1, 0, header)
        if case in ("empty", "bad-link", "eighth-entry", "cycle", "empty-cycle"):
            directory = bytearray(dmk.lread(1, 3))
            if case in ("empty", "eighth-entry"):
                directory[2:] = bytes(254)
                if case == "eighth-entry":
                    directory[226] = 0x83
                    directory[229:245] = b"MISSING FILE    "
            elif case == "bad-link":
                directory[0:2] = bytes((255, 0))
                directory[34:] = bytes(222)
            else:
                directory[0:2] = bytes((2, 3))
                if case == "empty-cycle":
                    directory[2:] = bytes(254)
            dmk.lwrite(1, 3, directory)
        if case == "bad-crc":
            offset, _ = dmk.locate(1, 0, 3)
            dmk.image[offset + 256] ^= 1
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
            draw = symbol("DesktopDrawn")
            send(f"break {draw}")
            send("run")
            output = read_until(proc, "Stopped at", 180)
            if f"stopped at {draw}" not in output.lower():
                raise RuntimeError(f"{case}: desktop not reached: {output[-400:]}")
            send("dump")
            registers = read_until(proc, "(zbx)", 20)
            count = dump(proc, send, symbol("DesktopCount"), 1)[0]
            error = dump(proc, send, symbol("DesktopDiskError"), 1)[0]
            selection = dump(proc, send, symbol("DesktopSelection"), 1)[0]
            find = dump(proc, send, symbol("DirectoryTestResult"), 1)[0]
            carry = dump(proc, send, symbol("DirectoryTestCarry"), 1)[0]
            expected_selection = 0 if expected_count else 0xFF
            if (count, error, selection, find, carry) != (
                    expected_count, expected_error, expected_selection, expected_find, expected_carry):
                raise RuntimeError(
                    f"{case}: count={count} error={error} selection={selection} "
                    f"find={find} carry={carry}")
            print(f"{case}: desktop count={count}, disk error={error}, "
                  f"FindFile={find} carry={carry}; PC={draw}")
            if case == "eighth-entry":
                tail = dump(proc, send, symbol("DirectoryTestTail"), 2)
                if tail != b"\x00\x00":
                    raise RuntimeError(f"{case}: entry tail leaked adjacent buffer: {tail.hex()}")
            if case == "bad-link":
                print(registers.strip())
        finally:
            if proc.poll() is None:
                send("quit")
                proc.wait(timeout=20)


def main():
    image = Path(sys.argv[1])
    for case in (
        ("valid", 3, 0, 5),
        ("empty", 0, 0, 5),
        ("invalid", 0, 14, 14),
        ("bad-link", 0, 2, 2),
        ("bad-crc", 0, 35, 35),
        ("eighth-entry", 1, 0, 0, 0),
        ("cycle", 0, 18, 18),
        ("empty-cycle", 0, 18, 18),
    ):
        boot_case(image, *case)
    print("PASS")


if __name__ == "__main__":
    main()
