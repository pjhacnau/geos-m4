#!/usr/bin/env python3
"""Exercise production desktop activation and application exit in xtrs."""

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from dmk import Dmk
from run_file_selftest import block, install_files
from run_selftest import ROM, XTRS, dump, read_until, symbol


def main():
    with tempfile.TemporaryDirectory(prefix="geos-desktop-launch-") as work:
        disk = Path(work) / "disk4-0"
        shutil.copyfile(Path(sys.argv[1]), disk)
        install_files(disk)
        dmk = Dmk(disk.read_bytes())
        enter_desktop = int(symbol("EnterDesktop"), 16)
        # Install an exit-key vector, mark initialization, and return. The
        # vector transfers to EnterDesktop on the subsequent main-loop event.
        app = bytes((
            0x21, 0x0C, 0x0C, 0x22, 0xA3, 0x84,
            0x3E, 0xA5, 0x32, 0xD9, 0x84, 0xC9,
            0xC3, enter_desktop & 0xFF, enter_desktop >> 8,
        )).ljust(254, b"\x00")
        dmk.lwrite(1, 12, block(0, 0, app))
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
            failed = symbol("DesktopLaunchTestFailed")
            send(f"break {draw}")
            send("run")
            first = read_until(proc, "Stopped at", 180)
            if f"stopped at {draw}" not in first.lower():
                raise RuntimeError(f"initial desktop not reached: {first[-400:]}")
            send("delete *")
            send(f"break {draw}")
            send(f"break {failed}")
            send("cont")
            stop = read_until(proc, "Stopped at", 240)
            if f"stopped at {failed}" in stop.lower():
                result = dump(proc, send, symbol("DesktopLaunchTestResult"), 1)[0]
                raise RuntimeError(f"desktop launch fixture failed at step {result}")
            if f"stopped at {draw}" not in stop.lower():
                raise RuntimeError(f"desktop return not reached: {stop[-400:]}")
            send("dump")
            registers = read_until(proc, "(zbx)", 20)
            selection = dump(proc, send, symbol("DesktopSelection"), 1)[0]
            stage = dump(proc, send, symbol("DesktopLaunchTestStage"), 1)[0]
            result = dump(proc, send, symbol("DesktopLaunchTestResult"), 1)[0]
            active = dump(proc, send, "84da", 1)[0]
            app_marker = dump(proc, send, "84d9", 1)[0]
            mouse = dump(proc, send, "84a1", 2)
            key = dump(proc, send, "84a3", 2)
            expected_mouse = int(symbol("DesktopMouseHandler"), 16).to_bytes(2, "little")
            expected_key = int(symbol("DesktopKeyHandler"), 16).to_bytes(2, "little")
            if (selection, stage, result, active, app_marker, mouse, key) != (
                    2, 2, 4, 1, 0xA5, expected_mouse, expected_key):
                raise RuntimeError(
                    f"bad returned state: selection={selection} stage={stage} "
                    f"step={result} active={active} app={app_marker:02x} "
                    f"mouse={mouse.hex()} key={key.hex()}")
            send("delete *")
            send(f"break {symbol('MainLoopTickWork')}")
            send("cont")
            if "Stopped at" not in read_until(proc, "Stopped at", 90):
                raise RuntimeError("desktop did not resume interrupt-driven main loop")
            print(f"PASS: unsupported and load errors, double-click accessory, "
                  f"Enter application, init return and desktop exit; "
                  f"DesktopDrawn PC={draw} "
                  f"selection={selection}")
            print(registers.strip())
            return 0
        finally:
            if proc.poll() is None:
                send("quit")
                proc.wait(timeout=20)


if __name__ == "__main__":
    raise SystemExit(main())
