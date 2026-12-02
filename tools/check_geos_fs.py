#!/usr/bin/env python3
"""Validate the GEOS metadata written into a bootable DMK image."""

import sys
from pathlib import Path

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
    free_blocks = sum(free(t, s) for t in range(1, dmk.cylinders + 1)
                      for s in range(SECTORS))
    print(f"GEOS metadata OK: {free_blocks} free blocks, directory {TRACK}/{DIR_SECTOR}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
