#!/usr/bin/env python3
"""Validate the GEOS metadata written into a bootable DMK image."""

import sys
import binascii
from pathlib import Path

from build_dmk import DEMO_FILE_ICON, GEOS_DEMO_FILES
from dmk import Dmk


TRACK = 2
SECTORS = 36
DIR_SECTOR = 3
SIGNATURE = b"GEOS format V1.0"


def main() -> int:
    if len(sys.argv) not in (2, 3):
        raise SystemExit("usage: check_geos_fs.py IMAGE [DESKTOP.sys]")
    dmk = Dmk(Path(sys.argv[1]).read_bytes())
    header = dmk.lread(TRACK - 1, 0)
    if header[0xAD:0xAD + len(SIGNATURE)] != SIGNATURE:
        raise SystemExit("FAIL: GEOS signature missing")
    if header[4:7] != bytes([dmk.cylinders, SECTORS, TRACK]):
        raise SystemExit("FAIL: GEOS geometry/header mismatch")
    bam = dmk.lread(TRACK - 1, 1) + dmk.lread(TRACK - 1, 2)

    def free(track, sector):
        block, track_index = divmod(track - 1, 40)
        i = block * 256 + track_index * 5 + sector // 8
        return bool(bam[i] & (1 << (sector & 7)))

    for sector in range(4):
        if free(TRACK, sector):
            raise SystemExit(f"FAIL: metadata block {TRACK}/{sector} is free")
    if not free(TRACK, SECTORS - 1):
        raise SystemExit("FAIL: self-test block is not free")
    directory = dmk.lread(TRACK - 1, DIR_SECTOR)
    used = {(TRACK, sector) for sector in range(4)}
    if directory[:2] != b"\x00\xff":
        raise SystemExit("FAIL: initial directory terminator is invalid")
    for index, (name, payload) in enumerate(GEOS_DEMO_FILES):
        entry = directory[2 + index * 32:34 + index * 32]
        if entry[0] != 0x83 or entry[3:19] != name.ljust(16, b" "):
            raise SystemExit(f"FAIL: demo directory entry {index} is invalid")
        if entry[21:23] != b"\x00\x00":
            raise SystemExit(f"FAIL: demo file {name!r} has unexpected type/structure")
        if int.from_bytes(entry[28:30], "little") != len(payload):
            raise SystemExit(f"FAIL: demo file {name!r} has incorrect size")
        data_track, data_sector = entry[1:3]
        header_track, header_sector = entry[19:21]
        for track, sector in ((data_track, data_sector), (header_track, header_sector)):
            if not (1 <= track <= dmk.cylinders and sector < SECTORS):
                raise SystemExit(f"FAIL: demo file {name!r} has an invalid block")
            if (track, sector) in used or free(track, sector):
                raise SystemExit(f"FAIL: demo file {name!r} block is repeated or free")
            used.add((track, sector))
        header = dmk.lread(header_track - 1, header_sector)
        if header[:5] != b"\x00\xff\x03\x15\xbf" or header[5:68] != DEMO_FILE_ICON:
            raise SystemExit(f"FAIL: demo file {name!r} icon mismatch")
        if header[77:93] != name.ljust(16, b" "):
            raise SystemExit(f"FAIL: demo file {name!r} header name mismatch")
        data = dmk.lread(data_track - 1, data_sector)
        if data[2:2 + len(payload)] != payload:
            raise SystemExit(f"FAIL: demo file {name!r} data mismatch")
    if len(sys.argv) == 3:
        expected = Path(sys.argv[2]).read_bytes()
        entry = directory[226:256]
        if entry[0] != 0x83 or entry[3:19] != b"GEOS DESKTOP    " or entry[22] != 0x80:
            raise SystemExit("FAIL: desktop system entry missing")
        if int.from_bytes(entry[28:30], "little") != len(expected):
            raise SystemExit("FAIL: desktop system file size mismatch")
        if (len(expected) < 21 or expected[:6] != b"G4DT\x01\x00" or
                int.from_bytes(expected[6:8], "little") != len(expected) - 20 or
                expected[8:10] != b"\x00\x00" or
                int.from_bytes(expected[10:12], "little") != binascii.crc_hqx(expected[20:], 0xFFFF)):
            raise SystemExit("FAIL: invalid desktop descriptor or checksum")
        header_track, header_sector = entry[19:21]
        if not (1 <= header_track <= dmk.cylinders and header_sector < SECTORS):
            raise SystemExit("FAIL: invalid desktop header address")
        if (header_track, header_sector) in used or free(header_track, header_sector):
            raise SystemExit("FAIL: desktop header block is repeated or free")
        desktop_header = dmk.lread(header_track - 1, header_sector)
        if desktop_header[77:93] != b"GEOS DESKTOP    ":
            raise SystemExit("FAIL: desktop header name mismatch")
        visited = used | {(header_track, header_sector)}
        track, sector = entry[1:3]
        data = bytearray()
        block_count = (len(expected) + 253) // 254
        for _ in range(block_count):
            if not (1 <= track <= dmk.cylinders and sector < SECTORS):
                raise SystemExit("FAIL: invalid desktop chain address")
            if (track, sector) in visited or free(track, sector):
                raise SystemExit("FAIL: desktop block repeated or free")
            visited.add((track, sector))
            block = dmk.lread(track - 1, sector)
            data.extend(block[2:])
            track, sector = block[:2]
        if (track, sector) != (0, 0) or data[:len(expected)] != expected:
            raise SystemExit("FAIL: desktop chain or contents mismatch")
    free_blocks = sum(free(t, s) for t in range(1, dmk.cylinders + 1)
                      for s in range(SECTORS))
    print(f"GEOS metadata OK: {free_blocks} free blocks, "
          f"{len(GEOS_DEMO_FILES)} demo files in directory {TRACK}/{DIR_SECTOR}" +
          (", paired desktop verified" if len(sys.argv) == 3 else ""))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
