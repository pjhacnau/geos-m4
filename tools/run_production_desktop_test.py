#!/usr/bin/env python3
"""Verify an uninstrumented production image boots its loadable desktop."""

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from run_selftest import ROM, XTRS, dump, read_until, symbol


def main():
    with tempfile.TemporaryDirectory(prefix="geos-production-desktop-") as work:
        disk = Path(work) / "disk4-0"
        shutil.copyfile(Path(sys.argv[1]), disk)
        proc = subprocess.Popen(
            [str(XTRS), "-model", "4", "-microlabs", "-romfile3", str(ROM),
             "-diskdir", work, "-debug"], stdin=subprocess.PIPE,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)

        def send(command):
            proc.stdin.write((command + "\n").encode())
            proc.stdin.flush()

        try:
            if not read_until(proc, "(zbx)", 20):
                raise RuntimeError("xtrs debugger did not start")
            draw = symbol("DesktopDrawn")
            folder_draw = symbol("DesktopDrawFolder")
            failure = symbol("DesktopManagerFailure")
            send(f"break {folder_draw}")
            send(f"break {draw}")
            send(f"break {failure}")
            send("run")
            output = read_until(proc, "Stopped at", 180)
            if f"stopped at {folder_draw}" not in output.lower():
                raise RuntimeError(f"desktop volume icon was not drawn: {output[-400:]}")
            send("delete *")
            send(f"break {draw}")
            send(f"break {failure}")
            send("cont")
            output = read_until(proc, "Stopped at", 180)
            if f"stopped at {draw}" not in output.lower():
                raise RuntimeError(f"production desktop did not draw: {output[-400:]}")
            send("dump")
            registers = read_until(proc, "(zbx)", 20)
            count = dump(proc, send, symbol("DesktopCount"), 1)[0]
            selection = dump(proc, send, symbol("DesktopSelection"), 1)[0]
            window_open = dump(proc, send, symbol("DesktopWindowOpen"), 1)[0]
            active = dump(proc, send, "84da", 1)[0]
            manager = dump(proc, send, "84d7", 2)
            mouse = dump(proc, send, "84a1", 2)
            key = dump(proc, send, "84a3", 2)
            item = int(symbol("DesktopItems"), 16)
            names = [dump(proc, send, f"{item + index * 32 + 3:04x}", 16)
                     for index in range(3)]
            expected = (3, 0, 0, 1, int(symbol("DesktopManager"), 16).to_bytes(2, "little"),
                        int(symbol("DesktopMouseHandler"), 16).to_bytes(2, "little"),
                        int(symbol("DesktopKeyHandler"), 16).to_bytes(2, "little"),
                        [b"WELCOME         ", b"SAMPLE DATA     ", b"GEOS INFO       "])
            if (count, selection, window_open, active, manager, mouse, key, names) != expected:
                raise RuntimeError(
                    f"incorrect desktop state: {count}, {selection}, {window_open}, {active}, {names}")
            send("delete *")
            send(f"break {symbol('MainLoopTickWork')}")
            send("cont")
            if "Stopped at" not in read_until(proc, "Stopped at", 90):
                raise RuntimeError("production desktop did not service a tick")
            print(f"PASS: production desktop drawn at ${draw}, three demo files and main loop")
            print(registers.strip())
        finally:
            if proc.poll() is None:
                send("quit")
                proc.wait(timeout=20)


if __name__ == "__main__":
    main()
