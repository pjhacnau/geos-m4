#!/usr/bin/env python3
"""Extract the application-area desktop from a layout-only assembly."""

import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "MTK"))
from cmdfile import records

BASE = 0x0400
LIMIT = 0x6000


def extract(command, listing):
    match = re.search(r"^DesktopImageEnd\s+([0-9A-F]{1,4})\b",
                      listing.read_text(), re.MULTILINE)
    if not match:
        raise SystemExit("desktop end symbol not found")
    end = int(match.group(1), 16)
    if not BASE < end <= LIMIT:
        raise SystemExit(f"invalid desktop bounds: ${BASE:04X}-${end:04X}")
    image = bytearray(end - BASE)
    written = bytearray(len(image))
    for record in records(str(command)):
        if record.record_type != 1:
            raise SystemExit(f"unexpected CMD record type {record.record_type}")
        start = record.address
        stop = start + len(record.data)
        if start < LIMIT and stop > BASE:
            if start < BASE or stop > end:
                raise SystemExit(f"desktop record out of bounds: ${start:04X}-${stop - 1:04X}")
            offset = start - BASE
            if any(written[offset:offset + len(record.data)]):
                raise SystemExit(f"overlapping desktop record at ${start:04X}")
            image[offset:offset + len(record.data)] = record.data
            written[offset:offset + len(record.data)] = bytes([1]) * len(record.data)
    if not written[0]:
        raise SystemExit("desktop entry is not present at $0400")
    return bytes(image)


def main():
    if len(sys.argv) != 4:
        raise SystemExit("usage: extract_desktop_image.py LAYOUT.cmd LAYOUT.lst OUTPUT.bin")
    command, listing, output = map(Path, sys.argv[1:])
    image = extract(command, listing)
    output.write_bytes(image)
    print(f"desktop layout: ${BASE:04X}-${BASE + len(image) - 1:04X}, {len(image)} bytes")


if __name__ == "__main__":
    main()
