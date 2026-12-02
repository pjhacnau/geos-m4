#!/usr/bin/env python3
"""Append the transfer-address record required by the CMD loader."""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "MTK"))
from cmdfile import records

# GEOS applications own $0000-$7F3F, the bounce buffer is $7F80-$7FFF and
# RAM_PAGEMAP starts at $F000, so the kernel may only load into the 64-byte
# common core and the upper-memory image area.
ALLOWED = ((0x7F40, 0x7F7F), (0x8000, 0xEFFF))


def check_load_range(address, length):
    end = address + length - 1
    for lo, hi in ALLOWED:
        if lo <= address and end <= hi:
            return
    raise ValueError(f"load ${address:04X}-${end:04X} is outside the kernel "
                     "areas $7F40-$7F7F and $8000-$EFFF")


def main() -> int:
    if len(sys.argv) != 3:
        print(f"usage: {sys.argv[0]} image.cmd address", file=sys.stderr)
        return 2
    path = Path(sys.argv[1])
    address = int(sys.argv[2], 0)
    if not 0 <= address <= 0xFFFF:
        raise SystemExit("address must fit in 16 bits")
    data = path.read_bytes()
    for record in records(str(path)):
        if record.record_type == 2:
            raise SystemExit("image already contains a transfer record")
        if record.record_type == 1:
            try:
                check_load_range(record.address, len(record.data))
            except ValueError as exc:
                raise SystemExit(str(exc)) from exc
    path.write_bytes(data + bytes((0x02, 0x02, address & 0xFF, address >> 8)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
