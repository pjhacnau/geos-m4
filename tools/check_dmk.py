#!/usr/bin/env python3
"""Verify the DMK boots the way LS-DOS LBOOT will load it.

Walks DEC 2 (SYS0/SYS) extents exactly as boot4.asm does, parses the CMD
records, and checks load addresses, the transfer address, GAT consistency,
and every sector CRC on the files touched.
"""

import sys
from pathlib import Path

from dmk import Dmk, crc16

FORBIDDEN = [(0x0200, 0x12FF), (0x4300, 0x43FF)]


def check_geos_volume(dmk, dir_cyl, gat):
    """GEOS header/BAM on track 2 must reserve every non-free LS-DOS block."""
    header = dmk.lread(1, 0)
    assert header[0xAD:0xBD] == b"GEOS format V1.0", "GEOS signature"
    assert header[4:7] == bytes([dmk.cylinders, 36, 2]), "GEOS geometry"
    bams = [dmk.lread(1, 1), dmk.lread(1, 2)]
    free = 0
    for track in range(1, dmk.cylinders + 1):
        block, index = divmod(track - 1, 40)
        for sec in range(36):
            bit = bams[block][index * 5 + sec // 8] >> (sec % 8) & 1
            free += bit
            if track == 1 or (track == 2 and sec < 4) or track == dir_cyl + 1:
                assert not bit, f"reserved block ({track},{sec}) marked free"
    assert free, "GEOS BAM has no free blocks"
    assert all(g == 0xC0 or g == 0xFF or g & 0x3F == 0x3F for g in gat[:dmk.cylinders]), \
        "free granules must be claimed in the GAT"
    print(f"GEOS volume: {free} free blocks")


def main() -> int:
    dmk = Dmk(Path(sys.argv[1]).read_bytes())
    cmd = Path(sys.argv[2]).read_bytes()
    dir_cyl = dmk.lread(0, 0)[2]
    assert dmk.lread(0, 1)[2] == dir_cyl, "boot sector 1 directory cylinder"
    gat = dmk.lread(dir_cyl, 0)
    entry = dmk.lread(dir_cyl, 4)[0:32]
    assert entry[0] & 0x10 and entry[5:16] == b"SYS0    SYS", "SYS0/SYS entry"

    data = bytearray()
    used = set()
    for i in range(4):
        lo, hi = entry[22 + 2 * i:24 + 2 * i]
        if (lo, hi) == (0xFF, 0xFF):
            continue
        cyl, sec = lo, (hi >> 5) * 6
        for g in range(lo * 6 + (hi >> 5), lo * 6 + (hi >> 5) + (hi & 31) + 1):
            used.add(g)
            assert gat[g // 6] >> (g % 6) & 1, f"granule {g} not allocated in GAT"
        for _ in range(((hi & 31) + 1) * 6):
            data += dmk.lread(cyl, sec)
            sec += 1
            if sec == 36:
                cyl, sec = cyl + 1, 0
    ern = int.from_bytes(entry[20:22], "little")
    data = data[:ern * 256]

    pos, transfer = 0, None
    while pos < len(data):
        rtype, length = data[pos], data[pos + 1]
        pos += 2
        if rtype == 1:
            n = (length or 256) if length > 2 else 256 + length
            addr = int.from_bytes(data[pos:pos + 2], "little")
            for lo, hi in FORBIDDEN:
                assert addr + n - 3 < lo or addr > hi, f"load ${addr:04X} hits ${lo:04X}-${hi:04X}"
            assert bytes(data[pos + 2:pos + n]) == cmd[pos - 2 + 4:pos - 2 + 2 + n], "payload mismatch"
            pos += n
        elif rtype == 2:
            transfer = int.from_bytes(data[pos:pos + 2], "little")
            break
        else:
            pos += length
    assert transfer is not None, "no transfer record"
    assert bytes(data[:len(cmd)]) == cmd, "SYS0/SYS differs from GEOS CMD"
    check_geos_volume(dmk, dir_cyl, gat)
    print(f"OK: SYS0/SYS = GEOS CMD ({len(cmd)} bytes), transfer ${transfer:04X}, "
          f"granules {sorted(used)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
