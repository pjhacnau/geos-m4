#!/usr/bin/env python3
"""Exercise the production desktop's bounded plain-text viewer in xtrs."""

import os
import pty
import shutil
import subprocess
import sys
import tempfile
import tty
from pathlib import Path

from build_dmk import GEOS_DEMO_FILES
from dmk import Dmk
from run_selftest import ROM, XTRS, dump, read_until, symbol


LONG_TEXT = (b"Alpha\r\nBeta\x01Z\n" + b"W" * 28 + b"\r\nEND\n" + b"x" * 254)[:254]


def install_fixture(disk):
    dmk = Dmk(disk.read_bytes())
    directory = bytearray(dmk.lread(1, 3))
    template = directory[2:34]
    for index, (name, track, sector, structure, size) in enumerate((
        (b"LONG TEXT", 2, 20, 0, len(LONG_TEXT)),
        (b"TOO LARGE", 2, 20, 0, 255),
        (b"BAD TRACK", 255, 0, 0, 1),
        (b"BAD CHAIN", 2, 21, 0, 1),
    ), start=3):
        entry = bytearray(template)
        entry[1:3] = bytes((track, sector))
        entry[3:19] = name.ljust(16, b" ")
        entry[21] = structure
        entry[28:30] = size.to_bytes(2, "little")
        directory[2 + index * 32:34 + index * 32] = entry
    dmk.lwrite(1, 3, directory)
    dmk.lwrite(1, 20, b"\x00\x00" + LONG_TEXT)
    dmk.lwrite(1, 21, b"\x02\x15" + bytes(254))
    disk.write_bytes(dmk.image)


def main():
    with tempfile.TemporaryDirectory(prefix="geos-viewer-") as work:
        disk = Path(work) / "disk4-0"
        shutil.copyfile(Path(sys.argv[1]), disk)
        install_fixture(disk)
        master, slave = pty.openpty()
        tty.setraw(slave)
        proc = subprocess.Popen(
            [str(XTRS), "-model", "4", "-microlabs", "-romfile3", str(ROM),
             "-diskdir", work, "-serial", os.ttyname(slave), "-debug"], stdin=subprocess.PIPE,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)

        def send(command):
            proc.stdin.write((command + "\n").encode())
            proc.stdin.flush()

        def stop_at(name):
            address = symbol(name)
            send("delete *")
            send(f"break {address}")
            send("cont")
            output = read_until(proc, "Stopped at", 180)
            if f"stopped at {address}" not in output.lower():
                raise RuntimeError(f"did not reach {name}: {output[-400:]}")

        def byte(name):
            return dump(proc, send, symbol(name), 1)[0]

        def memory(address, length):
            return b"".join(dump(proc, send, f"{address + offset:04x}",
                                 min(16, length - offset))
                            for offset in range(0, length, 16))

        def key(value, target):
            send(f"assign 8504 = {value:02x}")
            send(f"assign $pc = {symbol('DesktopKeyHandler')}")
            stop_at(target)

        def select(index):
            send(f"assign {symbol('DesktopSelection')} = {index:02x}")

        def line():
            start = int(symbol("DesktopViewerLine"), 16)
            end = int.from_bytes(dump(proc, send, symbol("DesktopViewerLinePtr"), 2),
                                 "little")
            return memory(start, end - start)

        try:
            if not read_until(proc, "(zbx)", 20):
                raise RuntimeError("xtrs debugger did not start")
            draw = symbol("DesktopDrawn")
            send(f"break {draw}")
            send("run")
            if f"stopped at {draw}" not in read_until(proc, "Stopped at", 180).lower():
                raise RuntimeError("desktop did not start")
            key(0x0D, "DesktopFolderOpened")

            for index, (_, payload) in enumerate(GEOS_DEMO_FILES):
                select(index)
                key(0x0D, "DesktopViewerEndRow")
                if line() != payload[:28] or byte("DesktopModal") != 3:
                    raise RuntimeError(f"demo file {index} did not render its own text")
                if memory(int(symbol("DesktopViewerData"), 16), len(payload)) != payload:
                    raise RuntimeError(f"demo file {index} loaded incorrect bytes")
                if memory(int(symbol("DesktopNameBuffer"), 16), 16).rstrip(b" \x00") != GEOS_DEMO_FILES[index][0]:
                    raise RuntimeError("viewer title did not use the selected filename")
                stop_at("DesktopViewerReady")
                key(0x1B, "DesktopDraw")
                if byte("DesktopModal") != 0 or byte("DesktopSelection") != index:
                    raise RuntimeError("closing the viewer lost the selection")

            select(3)
            key(0x0D, "DesktopViewerEndRow")
            if line() != b"Alpha":
                raise RuntimeError("CRLF did not end the first line")
            stop_at("DesktopViewerEndRow")
            if line() != b"Beta.Z":
                raise RuntimeError("LF or non-printable character handling is incorrect")
            stop_at("DesktopViewerEndRow")
            if line() != b"W" * 28:
                raise RuntimeError("full-width line did not wrap correctly")
            stop_at("DesktopViewerEndRow")
            if line() != b"END":
                raise RuntimeError("newline after a full-width line created a blank line")
            stop_at("DesktopViewerReady")
            next_offset = byte("DesktopViewerNextOffset")
            if not 0 < next_offset < len(LONG_TEXT):
                raise RuntimeError("long file did not produce another page")
            key(ord("n"), "DesktopViewerReady")
            if byte("DesktopViewerPage") != 1 or byte("DesktopViewerNextOffset") != len(LONG_TEXT):
                raise RuntimeError("next page did not reach the end")
            key(ord("p"), "DesktopViewerReady")
            if byte("DesktopViewerPage") != 0 or byte("DesktopViewerNextOffset") != next_offset:
                raise RuntimeError("previous page did not restore the first page")
            key(0x0D, "DesktopDraw")

            for index, expected in ((4, "DesktopViewerLargeText"),
                                    (5, "DesktopViewerErrorText")):
                select(index)
                key(0x0D, "DesktopViewerError")
                stop_at("DesktopModalText")
                pointer = int.from_bytes(dump(proc, send, symbol("DesktopInfoNamePtr"), 2),
                                         "little")
                if pointer != int(symbol(expected), 16):
                    raise RuntimeError(f"wrong viewer error for entry {index}")
                if index == 5 and dump(proc, send, symbol("DesktopViewerErrorDigits"), 2) != b"02":
                    raise RuntimeError("read error code was not displayed")
                key(0x1B, "DesktopDraw")

            key(ord("n"), "DesktopPageDraw")
            select(0)
            key(0x0D, "DesktopViewerError")
            stop_at("DesktopModalText")
            pointer = int.from_bytes(dump(proc, send, symbol("DesktopInfoNamePtr"), 2),
                                     "little")
            if pointer != int(symbol("DesktopViewerFormatText"), 16):
                raise RuntimeError("a linked data block was not rejected")
            key(0x1B, "DesktopDraw")
            key(ord("p"), "DesktopPageDraw")
            select(0)
            dmk = Dmk(disk.read_bytes())
            directory = bytearray(dmk.lread(1, 3))
            directory[2 + 28:2 + 30] = b"\x00\x00"
            dmk.lwrite(1, 3, directory)
            disk.write_bytes(dmk.image)
            key(0x0D, "DesktopActivationStale")
            if byte("DesktopModal") or byte("DesktopMediaChanged") != 1:
                raise RuntimeError("changed entry was displayed instead of refused")
            key(ord("r"), "DesktopDraw")
            select(0)
            key(0x0D, "DesktopViewerReady")
            if byte("DesktopViewerLength") != 0 or byte("DesktopViewerNextOffset") != 0:
                raise RuntimeError("empty file was not displayed as empty")
            key(0x1B, "DesktopDraw")

            dmk = Dmk(disk.read_bytes())
            directory = bytearray(dmk.lread(1, 3))
            directory[2 + 21] = 1
            dmk.lwrite(1, 3, directory)
            disk.write_bytes(dmk.image)
            key(ord("r"), "DesktopDraw")
            select(0)
            key(0x0D, "DesktopViewerError")
            stop_at("DesktopModalText")
            pointer = int.from_bytes(dump(proc, send, symbol("DesktopInfoNamePtr"), 2),
                                     "little")
            if pointer != int(symbol("DesktopViewerFormatText"), 16):
                raise RuntimeError("VLIR data was not rejected")
            key(0x1B, "DesktopDraw")

            dmk = Dmk(disk.read_bytes())
            directory = bytearray(dmk.lread(1, 3))
            directory[2 + 21] = 0
            directory[2 + 28] = len(GEOS_DEMO_FILES[0][1])
            dmk.lwrite(1, 3, directory)
            offset, _ = dmk.locate(1, 0, 5)
            dmk.image[offset + 256] ^= 1
            disk.write_bytes(dmk.image)
            key(ord("r"), "DesktopDraw")
            select(0)
            key(0x0D, "DesktopViewerError")
            stop_at("DesktopModalText")
            if dump(proc, send, symbol("DesktopViewerErrorDigits"), 2) != b"23":
                raise RuntimeError("data CRC error was not reported")
            print("PASS: demo files, pagination, text sanitization and read/format limits")
            return 0
        finally:
            if proc.poll() is None:
                send("quit")
                proc.wait(timeout=20)
            os.close(master)
            os.close(slave)


if __name__ == "__main__":
    raise SystemExit(main())
