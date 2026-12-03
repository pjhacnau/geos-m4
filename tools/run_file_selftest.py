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


def install_files(disk_path):
    dmk = Dmk(disk_path.read_bytes())
    directory = bytearray(dmk.lread(CYLINDER, 3))
    directory[2:34] = directory_entry(b"SEQTEST", (TRACK, 5), (TRACK, 4), 0, 508)
    directory[34:66] = directory_entry(b"VLIRTEST", (TRACK, 7), (TRACK, 9), 1, 254)
    directory[66:98] = directory_entry(b"APPTEST", (TRACK, 12), (TRACK, 11), 0, 5, 6)
    directory[98:130] = directory_entry(b"DACTEST", (TRACK, 14), (TRACK, 13), 0, 5, 5)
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
    for address in (0x0400, 0x5FFF, 0x6000, 0x7F3F, 0x9000, 0xAF3F,
                    int(symbol("SpriteData"), 16), int(symbol("MsSave"), 16)):
        desk_code.extend((0x3E, 0xCC, 0x32, address & 0xFF, address >> 8))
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
            seq = dump(proc, send, "0400", 5)
            seq_boundary = dump(proc, send, "04fe", 4)
            vlir = dump(proc, send, "0700", 2)
            vlir_end = dump(proc, send, "07fd", 1)
            overlay = dump(proc, send, "0800", 2)
            header = dump(proc, send, "8d44", 9)
            expected_seq = bytes((0x25 + 3 * i) & 0xFF for i in range(5))
            expected_boundary = bytes((0x25 + 3 * i) & 0xFF for i in range(254, 258))
            expected_vlir = bytes((0xB0, 0xB7))
            expected_overlay = bytes((0x3C, 0x43))
            print(f"file_selftest={result} sequential={seq.hex()} "
                  f"boundary={seq_boundary.hex()} vlir={vlir.hex()}/{vlir_end.hex()} "
                  f"overlay={overlay.hex()} "
                  f"header={header.hex()}")
            ok = (result == 0 and seq == expected_seq and
                  seq_boundary == expected_boundary and vlir == expected_vlir and
                  vlir_end == bytes(((0xB0 + 7 * 253) & 0xFF,)) and
                  overlay == expected_overlay and
                  header == bytes((0x83, 0, 0, 0, 0x0D, 5, 0x0D, 0, 0x0D)))
            print("PASS" if ok else "FAIL")
            return 0 if ok else 1
        finally:
            if proc.poll() is None:
                send("quit")
                proc.wait(timeout=20)


if __name__ == "__main__":
    raise SystemExit(main())
