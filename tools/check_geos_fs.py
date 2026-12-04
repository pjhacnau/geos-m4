#!/usr/bin/env python3
"""Validate the GEOS metadata written into a bootable DMK image."""

import sys
from pathlib import Path

from build_dmk import GEOS_DEMO_FILES
from dmk import Dmk


TRACK = 2
SECTORS = 36
DIR_SECTOR = 3
SIGNATURE = b"GEOS format V1.0"


def main() -> int:
    if len(sys.argv) != 2:
        raise SystemExit("usage: check_geos_fs.py IMAGE")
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
            if free(track, sector):
                raise SystemExit(f"FAIL: demo file {name!r} block is free")
        header = dmk.lread(header_track - 1, header_sector)
        if header[77:93] != name.ljust(16, b" "):
            raise SystemExit(f"FAIL: demo file {name!r} header name mismatch")
        data = dmk.lread(data_track - 1, data_sector)
        if data[2:2 + len(payload)] != payload:
            raise SystemExit(f"FAIL: demo file {name!r} data mismatch")
    free_blocks = sum(free(t, s) for t in range(1, dmk.cylinders + 1)
                      for s in range(SECTORS))
    print(f"GEOS metadata OK: {free_blocks} free blocks, "
          f"{len(GEOS_DEMO_FILES)} demo files in directory {TRACK}/{DIR_SECTOR}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
