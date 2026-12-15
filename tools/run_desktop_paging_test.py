#!/usr/bin/env python3
"""Exercise production desktop paging, refresh safety and directory errors."""

import os
import pty
import shutil
import subprocess
import sys
import tempfile
import tty
from pathlib import Path

from dmk import Dmk
from run_selftest import ROM, XTRS, dump, read_until, symbol

TEST_ICON = b"\xa5\x5a\xf0" * 21


def fixture(disk, case):
    dmk = Dmk(disk.read_bytes())
    first = bytearray(dmk.lread(1, 3))
    first[:2] = bytes((2, 20))
    second = bytearray(256)
    second[:2] = bytes((2, 3)) if case == "cycle" else b"\x00\xff"
    for index in range(0 if case == "empty" else 13):
        entry = bytearray(30)
        entry[0] = 0x83
        entry[3:19] = f"FILE {index + 1:02}".encode().ljust(16, b" ")
        if case == "pages" and index < 3:
            entry[19:21] = bytes((2, 22 + index))
        if case == "pages" and index == 3:
            entry[19:21] = bytes((41, 0))
        if case == "pages" and index == 10:
            entry[22] = 6
            entry[28:30] = b"\x34\x12"
        block, slot = (first, index) if index < 7 else (second, index - 7)
        offset = 2 + slot * 32
        block[offset:offset + 30] = entry
    if case == "empty":
        first[2:2 + 7 * 32] = bytes(7 * 32)
    dmk.lwrite(1, 3, first)
    dmk.lwrite(1, 20, second)
    bam = bytearray(dmk.lread(1, 1))
    bam[7] &= ~(1 << 4)
    if case == "pages":
        for sector in (22, 23, 24):
            bam[5 + sector // 8] &= ~(1 << (sector % 8))
            header = bytearray(256)
            header[:5] = b"\x00\xff\x03\x15\xbf"
            header[5:68] = TEST_ICON
            if sector == 23:
                header[2] = 4
            dmk.lwrite(1, sector, header)
        offset, _ = dmk.locate(1, 1, 24 - 18)
        dmk.image[offset + 256] ^= 1
    if case == "bad-bam":
        bam[4] |= 0x80
    dmk.lwrite(1, 1, bam)
    if case == "bad-crc":
        offset, _ = dmk.locate(1, 1, 2)
        dmk.image[offset + 256] ^= 1
    disk.write_bytes(dmk.image)
    return sum(value.bit_count() for value in bam[:40 * 5])


def boot(image, case):
    with tempfile.TemporaryDirectory(prefix="geos-pages-") as work:
        disk = Path(work) / "disk4-0"
        shutil.copyfile(image, disk)
        expected_free = fixture(disk, case)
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
            result = read_until(proc, "Stopped at", 180)
            if f"stopped at {address}" not in result.lower():
                raise RuntimeError(f"{case}: did not reach {name}: {result[-400:]}")

        def byte(name):
            return dump(proc, send, symbol(name), 1)[0]

        def page(offset, count, overflow, first_name):
            actual_offset = int.from_bytes(dump(proc, send, symbol("DesktopPageOffset"), 2), "little")
            first = dump(proc, send, f"{int(symbol('DesktopItems'), 16) + 3:04x}", 16)
            actual = actual_offset, byte("DesktopCount"), byte("DesktopOverflow"), first
            expected = offset, count, overflow, first_name.ljust(16, b" ")
            if actual != expected:
                raise RuntimeError(f"{case}: page mismatch: {actual!r} != {expected!r}")

        try:
            if not read_until(proc, "(zbx)", 20):
                raise RuntimeError("xtrs debugger did not start")
            draw = symbol("DesktopDrawn")
            send(f"break {draw}")
            send("run")
            output = read_until(proc, "Stopped at", 180)
            if f"stopped at {draw}" not in output.lower():
                raise RuntimeError(f"{case}: desktop not reached: {output[-400:]}")
            if byte("DesktopWindowOpen") != 0:
                raise RuntimeError("desktop did not start with the volume icon visible")
            if case == "pages":
                icons = int(symbol("DesktopIcons"), 16)
                fallback = dump(proc, send, symbol("DesktopDefaultIcon"), 4)
                if dump(proc, send, f"{icons:04x}", 4) != b"\xbf" + TEST_ICON[:3]:
                    raise RuntimeError("valid header icon not cached")
                for index in (1, 2, 3, 4):
                    if dump(proc, send, f"{icons + index * 64:04x}", 4) != fallback:
                        raise RuntimeError(f"entry {index} did not use the fallback icon")
                if (byte("DesktopIconFallback"), byte("DesktopIconError")) != (1, 35):
                    raise RuntimeError("icon fallback or header read error not reported")
            send("assign 8504 = 0d")
            send(f"assign $pc = {symbol('DesktopKeyHandler')}")
            stop_at("DesktopFolderOpened")
            if byte("DesktopWindowOpen") != 1:
                raise RuntimeError("Enter did not open the volume folder")
            if case == "pages":
                stop_at("DesktopItemsDrawn")
                for y in (36, 40, 56):
                    address = 0x9000 + y * 40 + 5
                    if dump(proc, send, f"{address:04x}", 3) != TEST_ICON[:3]:
                        raise RuntimeError(f"icon pixels incorrect at row {y}")
                address = 0x9000 + 37 * 40 + 18
                if dump(proc, send, f"{address:04x}", 3) != b"\x01\xff\x00":
                    raise RuntimeError("fallback icon pixels incorrect")
            error = byte("DesktopDiskError")
            if case == "empty":
                if error or byte("DesktopCount") != 0:
                    raise RuntimeError("empty fixture is not an empty readable volume")
                send("assign 8504 = 69")
                send(f"assign $pc = {symbol('DesktopKeyHandler')}")
                stop_at("DesktopInfoReady")
                expected = int(symbol("DesktopNoSelectionText"), 16)
                actual = int.from_bytes(dump(proc, send, symbol("DesktopInfoNamePtr"), 2), "little")
                if byte("DesktopModal") != 2 or actual != expected:
                    raise RuntimeError("information did not report no file selected")
                print("empty: file information reports no selection")
                return
            if case in ("cycle", "bad-crc"):
                expected = 18 if case == "cycle" else 35
                if error != expected or byte("DesktopCount") != 0:
                    raise RuntimeError(f"{case}: error={error}, count={byte('DesktopCount')}")
                print(f"{case}: late directory error {error}, no partial listing")
                return
            if error:
                raise RuntimeError(f"{case}: unexpected disk error {error}")
            page(0, 6, 1, b"FILE 01")
            if dump(proc, send, symbol("DesktopVolumeName"), 6) != b"GEOSM4":
                raise RuntimeError("incorrect volume title")
            valid = byte("DesktopBamValid")
            if case == "bad-bam":
                if valid:
                    raise RuntimeError("invalid BAM shown as valid")
                print("bad-bam: free count unavailable")
                return
            digits = dump(proc, send, symbol("DesktopFreeDigits"), 4)
            if valid != 1 or digits != f"{expected_free:04}".encode():
                raise RuntimeError(f"free blocks: valid={valid}, digits={digits!r}")

            updated_icon = b"\x18\x3c\x7e" * 21
            dmk = Dmk(disk.read_bytes())
            header = bytearray(dmk.lread(1, 22))
            header[5:68] = updated_icon
            dmk.lwrite(1, 22, header)
            dmk.lwrite(1, 24, header)
            disk.write_bytes(dmk.image)
            send("assign 8504 = 72")
            send(f"assign $pc = {symbol('DesktopKeyHandler')}")
            stop_at("DesktopDraw")
            if (dump(proc, send, symbol("DesktopIcons"), 4) != b"\xbf" + updated_icon[:3]
                    or byte("DesktopIconError") != 0
                    or byte("DesktopIconFallback") != 1):
                raise RuntimeError("refresh did not reload icons or clear the header read error")
            stop_at("DesktopItemsDrawn")
            if dump(proc, send, f"{0x9000 + 36 * 40 + 5:04x}", 3) != updated_icon[:3]:
                raise RuntimeError("refreshed icon was not rendered")

            def queue_key(value):
                queue = int(symbol("KbdQueue"), 16)
                send(f"assign {symbol('KbdQueHead')} = 00")
                send(f"assign {symbol('KbdQueTail')} = 01")
                send(f"assign {queue:04x} = {value:02x}")
                send(f"assign {symbol('PressFlag')} = 80")
                send(f"assign $pc = {symbol('DoCheckButtons')}")
                stop_at("DesktopPageDraw")

            for key, offset, count, overflow, name in (
                ("6e", 6, 6, 1, b"FILE 07"),
                ("4e", 12, 1, 0, b"FILE 13"),
                ("70", 6, 6, 1, b"FILE 07"),
                ("50", 0, 6, 1, b"FILE 01"),
            ):
                queue_key(int(key, 16))
                page(offset, count, overflow, name)
            saved = int(symbol("DesktopSavedName"), 16)
            for index, value in enumerate(b"FILE 11".ljust(16, b" ")):
                send(f"assign {saved + index:04x} = {value:02x}")
            send(f"assign {symbol('DesktopRestoreSelection')} = 1")
            send(f"assign $pc = {symbol('EnterDesktop')}")
            stop_at("DesktopDrawn")
            page(6, 6, 1, b"FILE 07")
            if byte("DesktopSelection") != 4:
                raise RuntimeError("selection not restored on middle page")
            send("assign 8504 = 0d")
            send(f"assign $pc = {symbol('DesktopKeyHandler')}")
            stop_at("DesktopFolderOpened")
            if byte("DesktopWindowOpen") != 1:
                raise RuntimeError("Enter did not reopen the folder after application return")
            dmk = Dmk(disk.read_bytes())
            first = bytearray(dmk.lread(1, 3))
            first[2 + 6 * 32 + 3:2 + 6 * 32 + 19] = b"CHANGED 07".ljust(16, b" ")
            dmk.lwrite(1, 3, first)
            bam = bytearray(dmk.lread(1, 1))
            bam[7] &= ~(1 << 5)
            dmk.lwrite(1, 1, bam)
            disk.write_bytes(dmk.image)
            send("assign 8504 = 52")
            send(f"assign $pc = {symbol('DesktopKeyHandler')}")
            stop_at("DesktopDraw")
            page(6, 6, 1, b"CHANGED 07")
            if (byte("DesktopDiskError"), byte("DesktopSelection"),
                    byte("DesktopBamValid"),
                    dump(proc, send, symbol("DesktopFreeDigits"), 4)) != (
                    0, 4, 1, f"{expected_free - 1:04}".encode()):
                raise RuntimeError("refresh did not reload listing, selection and BAM")

            send("assign 8504 = 6d")
            send(f"assign $pc = {symbol('DesktopKeyHandler')}")
            stop_at("DesktopMenuReady")
            if byte("DesktopModal") != 1:
                raise RuntimeError("M did not open the menu")
            send("assign 8504 = 69")
            send(f"assign $pc = {symbol('DesktopKeyHandler')}")
            stop_at("DesktopInfoReady")
            if (byte("DesktopModal"),
                    dump(proc, send, symbol("DesktopNameBuffer"), 8),
                    dump(proc, send, symbol("DesktopInfoTypeDigits"), 2),
                    dump(proc, send, symbol("DesktopInfoSizeDigits"), 4)) != (
                    2, b"FILE 11\x00", b"06", b"1234"):
                raise RuntimeError("file information does not match the selected directory entry")
            send("assign 8504 = 1b")
            send(f"assign $pc = {symbol('DesktopKeyHandler')}")
            stop_at("DesktopDraw")
            if byte("DesktopModal") != 0 or byte("DesktopSelection") != 4:
                raise RuntimeError("dismissing information lost the selection")

            send("assign 8504 = 4d")
            send(f"assign $pc = {symbol('DesktopKeyHandler')}")
            stop_at("DesktopMenuReady")
            send("assign 8504 = 1b")
            send(f"assign $pc = {symbol('DesktopKeyHandler')}")
            stop_at("DesktopDraw")
            if byte("DesktopModal") != 0 or byte("DesktopSelection") != 4:
                raise RuntimeError("menu cancellation changed the selection")

            send("assign 8504 = 6d")
            send(f"assign $pc = {symbol('DesktopKeyHandler')}")
            stop_at("DesktopMenuReady")
            send("assign 8504 = 72")
            send(f"assign $pc = {symbol('DesktopKeyHandler')}")
            stop_at("DesktopDraw")
            if byte("DesktopModal") != 0 or byte("DesktopSelection") != 4:
                raise RuntimeError("menu refresh did not preserve the selection")
            page(6, 6, 1, b"CHANGED 07")

            send("assign 0032 = 10")
            send("assign 0033 = 00")
            send("assign 0034 = 08")
            send("assign 8505 = 00")
            send(f"assign $pc = {symbol('DesktopMouseHandler')}")
            stop_at("DesktopMenuReady")
            send("assign 0032 = 50")
            send("assign 0034 = 42")
            send(f"assign $pc = {symbol('DesktopMouseHandler')}")
            stop_at("DesktopInfoReady")
            if byte("DesktopModal") != 2:
                raise RuntimeError("mouse did not open file information from the menu")
            send("assign 8504 = 0d")
            send(f"assign $pc = {symbol('DesktopKeyHandler')}")
            stop_at("DesktopDraw")

            send("assign 8504 = 1b")
            send(f"assign $pc = {symbol('DesktopKeyHandler')}")
            stop_at("DesktopFolderClosed")
            if byte("DesktopWindowOpen") != 0:
                raise RuntimeError("Escape did not close the volume window")
            send("assign 8504 = 0d")
            send(f"assign $pc = {symbol('DesktopKeyHandler')}")
            stop_at("DesktopFolderOpened")
            if (byte("DesktopWindowOpen"), byte("DesktopSelection"),
                    int.from_bytes(dump(proc, send, symbol("DesktopPageOffset"), 2), "little")) != (1, 4, 6):
                raise RuntimeError("Enter did not reopen the selected folder page")

            mouse_x = 0x0032
            send(f"assign {mouse_x:04x} = 36")
            send(f"assign {mouse_x + 1:04x} = 01")
            send("assign 0034 = 08")
            send("assign 8505 = 00")
            send(f"assign $pc = {symbol('DesktopMouseHandler')}")
            stop_at("DesktopFolderClosed")
            if byte("DesktopWindowOpen") != 0:
                raise RuntimeError("window close control did not close the folder")

            send(f"assign {mouse_x:04x} = a0")
            send(f"assign {mouse_x + 1:04x} = 00")
            send("assign 0034 = 50")
            send("assign 8505 = 00")
            send(f"assign $pc = {symbol('DesktopMouseHandler')}")
            stop_at("DesktopClickRecorded")
            if (byte("DesktopClickItem"), byte("DesktopWindowOpen")) != (254, 0):
                raise RuntimeError("first folder click changed the window state")
            send("assign 8505 = 80")
            send(f"assign $pc = {symbol('DesktopMouseHandler')}")
            stop_at("DesktopMouseReleased")
            send("assign 8505 = 00")
            send(f"assign $pc = {symbol('DesktopMouseHandler')}")
            stop_at("DesktopFolderOpened")
            if (byte("DesktopWindowOpen"), byte("DesktopSelection"),
                    int.from_bytes(dump(proc, send, symbol("DesktopPageOffset"), 2), "little")) != (1, 4, 6):
                raise RuntimeError("double-click did not reopen the same folder view")

            second = bytearray(dmk.lread(1, 20))
            second[2 + 3 * 32 + 22] = 0
            dmk.lwrite(1, 20, second)
            disk.write_bytes(dmk.image)
            send("assign 8504 = 69")
            send(f"assign $pc = {symbol('DesktopKeyHandler')}")
            stop_at("DesktopActivationStale")
            if (byte("DesktopModal"), byte("DesktopMediaChanged")) != (0, 1):
                raise RuntimeError("file information displayed a changed directory entry")
            # Restore the cached selection so launch independently rechecks it.
            second[2 + 3 * 32 + 22] = 6
            dmk.lwrite(1, 20, second)
            disk.write_bytes(dmk.image)
            send("assign 8504 = 52")
            send(f"assign $pc = {symbol('DesktopKeyHandler')}")
            stop_at("DesktopDraw")
            second[2 + 3 * 32 + 22] = 0
            dmk.lwrite(1, 20, second)
            disk.write_bytes(dmk.image)
            send("assign 8504 = 0d")
            send(f"assign $pc = {symbol('DesktopKeyHandler')}")
            stop_at("DesktopActivationStale")
            stale_state = byte("DesktopMediaChanged"), dump(proc, send, "84d3", 1)[0]
            if stale_state != (1, 0):
                raise RuntimeError(f"changed entry was not refused before launch: {stale_state}")
            dmk = Dmk(disk.read_bytes())
            header = bytearray(dmk.lread(1, 0))
            header[0xAD] ^= 1
            dmk.lwrite(1, 0, header)
            disk.write_bytes(dmk.image)
            send("assign 8504 = 52")
            send(f"assign $pc = {symbol('DesktopKeyHandler')}")
            stop_at("DesktopDraw")
            if (byte("DesktopDiskError"), byte("DesktopCount"), byte("DesktopBamValid"),
                    dump(proc, send, symbol("DesktopVolumeName"), 1)[0]) != (14, 0, 0, 0):
                raise RuntimeError("failed refresh retained stale volume metadata")
            print("pages: navigation, refresh, stale-launch refusal and failed-refresh invalidation")
        finally:
            if proc.poll() is None:
                send("quit")
                proc.wait(timeout=20)
            os.close(master)
            os.close(slave)


def main():
    for case in ("pages", "empty", "cycle", "bad-crc", "bad-bam"):
        boot(Path(sys.argv[1]), case)
    print("PASS")


if __name__ == "__main__":
    main()
