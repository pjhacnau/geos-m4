#!/usr/bin/env python3
"""Boot GEOS_FILE_SELFTEST against synthetic sequential and VLIR files."""

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from dmk import Dmk
from run_selftest import ROM, XTRS, dump, read_until, symbol


TRACK = 2
CYLINDER = TRACK - 1


def block(next_track, next_sector, payload):
    if len(payload) != 254:
        raise ValueError("GEOS block payload must be 254 bytes")
    return bytes((next_track, next_sector)) + payload


def file_header(name, structure, start, end, vector=None):
    data = bytearray(256)
    data[:2] = b"\x00\xff"
    data[68:71] = bytes((0x83, 0, structure))
    if vector is None:
        vector = start
    data[71:77] = start.to_bytes(2, "little") + end.to_bytes(2, "little") + vector.to_bytes(2, "little")
    data[77:93] = name.ljust(16, b" ")
    return bytes(data)


def directory_entry(name, data_ts, header_ts, structure, size, file_type=0):
    data = bytearray(32)
    data[0] = 0x83
    data[1:3] = bytes(data_ts)
    data[3:19] = name.ljust(16, b" ")
    data[19:21] = bytes(header_ts)
    data[21] = structure
    data[22] = file_type
    data[28:30] = size.to_bytes(2, "little")
    return data


def install_files(disk_path, extra_probes=()):
    dmk = Dmk(disk_path.read_bytes())
    directory = bytearray(dmk.lread(CYLINDER, 3))
    directory[2:34] = directory_entry(b"SEQTEST", (TRACK, 5), (TRACK, 4), 0, 508)
    directory[34:66] = directory_entry(b"VLIRTEST", (TRACK, 7), (TRACK, 9), 1, 254)
    directory[66:98] = directory_entry(b"APPTEST", (TRACK, 12), (TRACK, 11), 0, 5, 6)
    directory[98:130] = directory_entry(b"DACTEST", (TRACK, 14), (TRACK, 13), 0, 5, 5)
    directory[130:162] = directory_entry(b"FILE5", (TRACK, 0), (TRACK, 0), 0, 0)
    directory[162:194] = directory_entry(b"FILE6", (TRACK, 0), (TRACK, 0), 0, 0)
    directory[194:226] = directory_entry(b"FILE7", (TRACK, 0), (TRACK, 0), 0, 0)
    dmk.lwrite(CYLINDER, 3, bytes(directory))

    seq_payload = bytes((0x25 + 3 * i) & 0xFF for i in range(254))
    seq_payload2 = bytes((0x25 + 3 * (254 + i)) & 0xFF for i in range(254))
    dmk.lwrite(CYLINDER, 4, file_header(b"SEQTEST", 0, 0x0400, 0x05FB))
    dmk.lwrite(CYLINDER, 5, block(TRACK, 6, seq_payload))
    dmk.lwrite(CYLINDER, 6, block(0, 0, seq_payload2))

    vlir_index = bytearray(254)
    vlir_index[:2] = b"\x00\xff"
    vlir_index[2:4] = bytes((TRACK, 8))
    vlir_index[4:6] = bytes((TRACK, 10))
    dmk.lwrite(CYLINDER, 7, bytes(vlir_index) + b"\x00\x00")
    vlir_payload = bytes((0xB0 + 7 * i) & 0xFF for i in range(254))
    dmk.lwrite(CYLINDER, 8, block(0, 0, vlir_payload))
    overlay_payload = bytes((0x3C + 7 * i) & 0xFF for i in range(254))
    dmk.lwrite(CYLINDER, 10, block(0, 0, overlay_payload))
    dmk.lwrite(CYLINDER, 9, file_header(b"VLIRTEST", 1, 0x0600, 0x06FD))
    app_code = bytes((0x3E, 0xA1, 0x32, 0xD9, 0x84, 0xC9)) + bytes(248)
    desk_code = bytearray((0x21, 0xEF, 0xBE, 0x22, 0xA1, 0x84))
    snapshot_probes = (
        "KbdQueHead", "KbdQueue", "KbdCaps", "KbdRepKey",
        "MsOwner", "MsAccDX", "MouseBtnState", "MsPress", "MsPX", "MsPY",
        "MsShown", "MsSave",
        "baselineOffset", "currentMode", "leftMargin", "rightMargin",
        "StringFaultVec",
        "DISK_HDR", "DISK_BAM1", "DISK_BAM2", "DiskOp",
        "FS_BLOCK", "FS_HEADER", "FS_ENTRY", "FS_CHAIN", "FsScanTrack",
        "FsDirSector", "FsRemaining", "FsReadDest", "FsReadUnlimited",
        "SpriteData",
    ) + extra_probes
    workspace_symbols = {
        "baselineOffset": 0x84C0,
        "currentMode": 0x84C8,
        "leftMargin": 0x84CB,
        "rightMargin": 0x84CD,
        "StringFaultVec": 0x84CF,
        "DISK_HDR": 0x8600,
        "DISK_BAM1": 0x8700,
        "DISK_BAM2": 0x8800,
        "FS_BLOCK": 0x8C00,
        "FS_HEADER": 0x8D00,
        "FS_ENTRY": 0x8E00,
        "FS_CHAIN": 0x8F00,
        "FsScanTrack": 0x84E9,
        "FsDirSector": 0x84EC,
        "FsRemaining": 0x84EF,
        "FsReadDest": 0x84F3,
        "FsReadUnlimited": 0x84F9,
    }
    probe_addresses = [
        workspace_symbols[name] if name in workspace_symbols
        else int(symbol(name), 16)
        for name in snapshot_probes
    ]
    probe_table = 0x0D00 + len(desk_code) + 17
    after_table = probe_table + 2 * len(probe_addresses)
    desk_code.extend((
        0x3E, 0xCC,                         # LD A,$CC
        0x21, probe_table & 0xFF, probe_table >> 8,  # LD HL,table
        0x06, len(probe_addresses),         # LD B,count
        0x5E, 0x23, 0x56, 0x23, 0x12,      # write one byte through each address
        0x10, 0xF9,                         # DJNZ loop
        0xC3, after_table & 0xFF, after_table >> 8,
    ))
    desk_code.extend(b"".join(address.to_bytes(2, "little")
                              for address in probe_addresses))
    # Overwrite the corners, an interior byte, and a visible pointer byte.
    desk_code.extend((0x3E, 0, 0xD3, 0x80, 0xD3, 0x81,
                      0x3E, 0xCC, 0xD3, 0x82,
                      0x3E, 79, 0xD3, 0x80, 0x3E, 239, 0xD3, 0x81,
                      0x3E, 0xCC, 0xD3, 0x82,
                      0x3E, 37, 0xD3, 0x80, 0x3E, 119, 0xD3, 0x81,
                      0x3E, 0xCC, 0xD3, 0x82,
                      0x3E, 40, 0xD3, 0x80, 0x3E, 120, 0xD3, 0x81,
                      0x3E, 0xCC, 0xD3, 0x82,
                      0x3E, 0xA2, 0x32, 0xD9, 0x84, 0xC9))
    desk_code.extend(bytes(254 - len(desk_code)))
    dmk.lwrite(CYLINDER, 11, file_header(b"APPTEST", 0, 0x0C00, 0x0C05, 0x0C00))
    dmk.lwrite(CYLINDER, 12, block(0, 0, app_code))
    dmk.lwrite(CYLINDER, 13, file_header(b"DACTEST", 0, 0x0D00, 0x0D05, 0x0D00))
    dmk.lwrite(CYLINDER, 14, block(0, 0, desk_code))
    dmk.lwrite(CYLINDER, 15, file_header(b"DACTEST", 0, 0x0D00, 0x0D05, 0x0200))
    dmk.lwrite(CYLINDER, 17, block(255, 0, bytes([0xCC]) * 254))

    bam = bytearray(dmk.lread(CYLINDER, 1))
    for sector in (*range(4, 16), 17):
        bam[5 + sector // 8] &= ~(1 << (sector & 7))
    dmk.lwrite(CYLINDER, 1, bytes(bam))
    disk_path.write_bytes(dmk.image)


def main():
    image = Path(sys.argv[1])
    with tempfile.TemporaryDirectory(prefix="geos-file-") as work:
        disk = Path(work) / "disk4-0"
        shutil.copyfile(image, disk)
        install_files(disk)
        proc = subprocess.Popen(
            [str(XTRS), "-model", "4", "-microlabs", "-romfile3", str(ROM),
             "-diskdir", work, "-debug"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        send = lambda command: (proc.stdin.write((command + "\n").encode()),
                                proc.stdin.flush())
        try:
            if not read_until(proc, "(zbx)", 20):
                raise RuntimeError("xtrs debugger did not start")
            send(f"break {symbol('GEOSResetHandle')}")
            send("run")
            if "Stopped at" not in read_until(proc, "Stopped at", 180):
                raise RuntimeError("GEOS did not reach GEOSResetHandle")
            result = dump(proc, send, "84d2", 1)[0]
            if result:
                print(f"file failure: check={dump(proc, send, symbol('FsTestCheck'), 1)[0]} "
                      f"error={dump(proc, send, '8494', 1)[0]}")
            seq = dump(proc, send, "0400", 5)
            seq_boundary = dump(proc, send, "04fe", 4)
            vlir = dump(proc, send, "0700", 2)
            vlir_end = dump(proc, send, "07fd", 1)
            overlay = dump(proc, send, "0800", 2)
            header = dump(proc, send, "8d44", 9)
            send(f"break {symbol('DesktopDrawn')}")
            send("cont")
            if "Stopped at" not in read_until(proc, "Stopped at", 180):
                raise RuntimeError("GEOS did not finish drawing the desktop")
            send(f"break {symbol('DesktopInputSelfTestDone')}")
            send("cont")
            if "Stopped at" not in read_until(proc, "Stopped at", 180):
                raise RuntimeError("desktop input self-test did not complete")
            desktop_count = dump(proc, send, symbol("DesktopCount"), 1)[0]
            desktop_overflow = dump(proc, send, symbol("DesktopOverflow"), 1)[0]
            desktop_drawn = dump(proc, send, symbol("DesktopDrawnFlag"), 1)[0]
            desktop_selection = dump(proc, send, symbol("DesktopSelection"), 1)[0]
            input_result = dump(proc, send, symbol("DesktopInputTestResult"), 1)[0]
            desktop_items = int(symbol("DesktopItems"), 16)
            first_item = (dump(proc, send, f"{desktop_items:04x}", 16) +
                          dump(proc, send, f"{desktop_items + 16:04x}", 16))
            sixth_address = desktop_items + 5 * 32
            sixth_item = (dump(proc, send, f"{sixth_address:04x}", 16) +
                          dump(proc, send, f"{sixth_address + 16:04x}", 16))
            app_type = dump(proc, send, f"{desktop_items + 2 * 32 + 22:04x}", 1)[0]
            desk_acc_type = dump(proc, send, f"{desktop_items + 3 * 32 + 22:04x}", 1)[0]
            expected_seq = bytes((0x25 + 3 * i) & 0xFF for i in range(5))
            expected_boundary = bytes((0x25 + 3 * i) & 0xFF for i in range(254, 258))
            expected_vlir = bytes((0xB0, 0xB7))
            expected_overlay = bytes((0x3C, 0x43))
            print(f"file_selftest={result} sequential={seq.hex()} "
                  f"boundary={seq_boundary.hex()} vlir={vlir.hex()}/{vlir_end.hex()} "
                  f"overlay={overlay.hex()} header={header.hex()} "
                  f"desktop={desktop_count}/{desktop_overflow}/{desktop_drawn} "
                  f"selection={desktop_selection} input={input_result} "
                  f"types={app_type}/{desk_acc_type} "
                  f"items={first_item[3:19]!r}/{sixth_item[3:19]!r}")
            ok = (result == 0 and seq == expected_seq and
                  seq_boundary == expected_boundary and vlir == expected_vlir and
                  vlir_end == bytes(((0xB0 + 7 * 253) & 0xFF,)) and
                  overlay == expected_overlay and
                  header == bytes((0x83, 0, 0, 0, 0x0C, 5, 0x0C, 0, 0x0C)) and
                  desktop_count == 6 and desktop_overflow == 1 and
                  desktop_drawn == 1 and desktop_selection == 0 and
                  input_result == 0 and first_item[3:19] == b"SEQTEST         " and
                  sixth_item[3:19] == b"FILE6           " and
                  app_type == 6 and desk_acc_type == 5)
            print("PASS" if ok else "FAIL")
            return 0 if ok else 1
        finally:
            if proc.poll() is None:
                send("quit")
                proc.wait(timeout=20)


if __name__ == "__main__":
    raise SystemExit(main())
