#!/usr/bin/env python3
"""Append the transfer-address record required by the CMD loader."""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "MTK"))
from cmdfile import records


def main() -> int:
    if len(sys.argv) != 3:
        print(f"usage: {sys.argv[0]} image.cmd address", file=sys.stderr)
        return 2
    path = Path(sys.argv[1])
    address = int(sys.argv[2], 0)
    if not 0 <= address <= 0xFFFF:
        raise SystemExit("address must fit in 16 bits")
    data = path.read_bytes()
    if any(record.record_type == 2 for record in records(str(path))):
        raise SystemExit("image already contains a transfer record")
    path.write_bytes(data + bytes((0x02, 0x02, address & 0xFF, address >> 8)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
