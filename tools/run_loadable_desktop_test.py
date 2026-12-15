#!/usr/bin/env python3
"""Exercise the paired desktop's load, application return and recovery."""

import binascii
import os
import pty
import shutil
import subprocess
import sys
import tempfile
import tty
from pathlib import Path

import run_selftest
from dmk import Dmk
from run_file_selftest import block, file_header, install_files
from run_selftest import ROM, XTRS, dump, read_until, symbol

run_selftest.LISTING = Path("build/geos-m4.lst")


def boot(image, case):
    with tempfile.TemporaryDirectory(prefix="geos-loadable-") as work:
        disk = Path(work) / "disk4-0"
        shutil.copyfile(image, disk)
        if case == "lifecycle":
            install_files(disk, ("DesktopRestoreSelection", "DesktopSavedName",
                                 "DesktopPendingError"))
        dmk = Dmk(disk.read_bytes())
        directory = bytearray(dmk.lread(1, 3))
        data_track, data_sector = directory[227:229]
        if case == "lifecycle":
            enter = int(symbol("EnterDesktop"), 16)
            code = bytes((0x21, 0x0C, 0x04, 0x22, 0xA3, 0x84,
                          0x3E, 0xA5, 0x32, 0xD9, 0x84, 0xC9,
                          0xC3, enter & 0xFF, enter >> 8)).ljust(254, b"\x00")
            dmk.lwrite(1, 11, file_header(b"APPTEST", 0, 0x0400, 0x040E))
            dmk.lwrite(1, 12, block(0, 0, code))
        elif case == "invalid":
            header = bytearray(dmk.lread(1, 0))
            header[0xAD] ^= 1
            dmk.lwrite(1, 0, header)
        elif case == "missing":
            directory[226] = 0
            dmk.lwrite(1, 3, directory)
        elif case == "read-error":
            side, sector_id = divmod(data_sector, 18)
            offset, _ = dmk.locate(data_track - 1, side, sector_id)
            dmk.image[offset + 256] ^= 1
        elif case in ("identity", "crc", "cycle", "short", "long", "forged-length"):
            first = bytearray(dmk.lread(data_track - 1, data_sector))
            if case == "identity":
                first[14] ^= 1
            elif case == "crc":
                first[22] ^= 1
            elif case == "cycle":
                first[0:2] = bytes((data_track, data_sector))
            elif case == "short":
                first[0:2] = b"\x00\x00"
            elif case == "forged-length":
                first[0:2] = b"\x00\x00"
                first[8:10] = b"\x01\x00"
                first[12:14] = binascii.crc_hqx(first[22:23], 0xFFFF).to_bytes(2, "little")
            elif case == "long":
                track, sector = data_track, data_sector
                while True:
                    last = bytearray(dmk.lread(track - 1, sector))
                    next_track, next_sector = last[:2]
                    if not next_track:
                        last[:2] = bytes((data_track, data_sector))
                        dmk.lwrite(track - 1, sector, last)
                        break
                    track, sector = next_track, next_sector
            if case != "long":
                dmk.lwrite(data_track - 1, data_sector, first)
        disk.write_bytes(dmk.image)
        master, slave = pty.openpty()
        tty.setraw(slave)
        proc = subprocess.Popen(
            [str(XTRS), "-model", "4", "-microlabs", "-romfile3", str(ROM),
             "-diskdir", work, "-serial", os.ttyname(slave), "-debug"], stdin=subprocess.PIPE,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)

        def send(command):
            proc.stdin.write((command + "\n").encode())
            proc.stdin.flush()

        try:
            if not read_until(proc, "(zbx)", 20):
                raise RuntimeError("xtrs debugger did not start")
            target = symbol("DesktopLoadTestDone" if case == "lifecycle" else "DesktopRecoveryReady")
            failure = symbol("DesktopLoadTestFailure")
            send(f"break {target}")
            send(f"break {failure}")
            prepare_failed_launch = None
            if case == "lifecycle":
                prepare_failed_launch = symbol("DesktopLoadTestFailedLaunchDiskReady")
                send(f"break {prepare_failed_launch}")
            send("run")
            output = read_until(proc, "Stopped at", 240)
            if prepare_failed_launch and f"stopped at {prepare_failed_launch}" in output.lower():
                dmk = Dmk(disk.read_bytes())
                directory = bytearray(dmk.lread(1, 3))
                directory[66 + 1] = 41
                dmk.lwrite(1, 3, directory)
                disk.write_bytes(dmk.image)
                send("delete *")
                send(f"break {target}")
                send(f"break {failure}")
                send("cont")
                output = read_until(proc, "Stopped at", 240)
            if f"stopped at {target}" not in output.lower():
                stage = dump(proc, send, symbol("DesktopLoadTestStage"), 1)[0]
                details = ""
                if case == "lifecycle":
                    names = ("DesktopSelection", "DesktopError", "DesktopErrorKind",
                             "DesktopPendingError", "DesktopRestoreSelection")
                    details = ", ".join(f"{name}={dump(proc, send, symbol(name), 1)[0]}"
                                        for name in names)
                send("dump")
                registers = read_until(proc, "(zbx)", 20)
                raise RuntimeError(f"{case}: unexpected stop, stage={stage}: "
                                   f"{details}\n{output[-400:]}\n{registers}")
            send("dump")
            registers = read_until(proc, "(zbx)", 20)
            if case == "lifecycle":
                print(f"{case}: application reload, failed load recovery, accessory restore: PASS")
                print(registers.strip())
            else:
                expected_error = 14 if case == "invalid" else 35 if case == "read-error" else 13
                error = dump(proc, send, "8494", 1)[0]
                text = dump(proc, send, symbol("DesktopRecoveryHex"), 2)
                key = dump(proc, send, "84a3", 2)
                expected_key = int(symbol("DesktopRecoveryKey"), 16).to_bytes(2, "little")
                if (error, text, key) != (expected_error, f"{expected_error:02X}".encode(), expected_key):
                    raise RuntimeError(f"{case}: error={error}, text={text!r}, key={key.hex()}")
                print(f"{case}: recovery UI ready, error=${error:02X}, PC={target}")
                if case == "missing":
                    send("delete *")
                    send(f"break {symbol('DesktopManager')}")
                    send("assign 8504 = 72")
                    send(f"assign $pc = {symbol('DesktopRecoveryKey')}")
                    send("cont")
                    retry = read_until(proc, "Stopped at", 60)
                    if f"stopped at {symbol('DesktopManager')}" not in retry.lower():
                        raise RuntimeError("recovery retry did not re-enter the desktop manager")
        finally:
            if proc.poll() is None:
                send("quit")
                proc.wait(timeout=20)
            os.close(master)
            os.close(slave)


def main():
    image = Path(sys.argv[1])
    for case in ("lifecycle", "invalid", "missing", "identity", "crc", "cycle",
                 "short", "long", "forged-length", "read-error"):
        boot(image, case)
    print("PASS")


if __name__ == "__main__":
    main()
