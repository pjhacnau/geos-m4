#!/usr/bin/env python3
"""Print the address map of a TRS-80 CMD image."""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "MTK"))
from cmdfile import records


def main() -> int:
    if len(sys.argv) != 2:
        print(f"usage: {sys.argv[0]} image.cmd", file=sys.stderr)
        return 2
    for offset, record in iter_records(sys.argv[1]):
        if record.record_type == 1:
            print(f"{offset:06x}: load {record.address:04x}-{record.address + len(record.data) - 1:04x} ({len(record.data)})")
        elif record.record_type == 2:
            print(f"{offset:06x}: start {record.address:04x}")
    return 0


def iter_records(filename):
    offset = 0
    with open(filename, "rb") as stream:
        for record in records(filename):
            yield offset, record
            offset += 2 + (4 if record.record_type in (1, 2) else 0) + len(record.data or b"")


if __name__ == "__main__":
    raise SystemExit(main())
