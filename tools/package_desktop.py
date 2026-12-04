#!/usr/bin/env python3
"""Split a joint assembly into its paired kernel CMD and desktop system file."""

import binascii
import hashlib
import re
import sys
from pathlib import Path

from extract_desktop_image import BASE, LIMIT, extract
from set_cmd_start import check_load_range

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "MTK"))
from cmdfile import records


def main():
    if len(sys.argv) != 5:
        raise SystemExit("usage: package_desktop.py LAYOUT.cmd LAYOUT.lst KERNEL.cmd DESKTOP.sys")
    layout, listing, kernel_path, desktop_path = map(Path, sys.argv[1:])
    image = extract(layout, listing)
    match = re.search(r"^DesktopBuildIdentity\s+([0-9A-F]{1,4})\b",
                      listing.read_text(), re.MULTILINE)
    if not match:
        raise SystemExit("desktop build identity symbol not found")
    identity_address = int(match.group(1), 16)
    kernel_records = []
    identity_locations = {}
    kernel_ranges = []
    for record in records(str(layout)):
        if record.record_type != 1:
            raise SystemExit(f"unexpected CMD record type {record.record_type}")
        start = record.address
        end = start + len(record.data)
        if BASE <= start and end <= LIMIT:
            continue
        check_load_range(start, len(record.data))
        if any(start < other_end and other_start < end
               for other_start, other_end in kernel_ranges):
            raise SystemExit(f"overlapping kernel record at ${start:04X}")
        kernel_ranges.append((start, end))
        payload = bytearray(record.data)
        for address in range(max(start, identity_address),
                             min(end, identity_address + 12)):
            offset = address - start
            if payload[offset] != 0:
                raise SystemExit("desktop identity field is not zero")
            identity_locations[address - identity_address] = (len(kernel_records), offset)
        kernel_records.append((record.size, start, payload))
    if set(identity_locations) != set(range(12)):
        raise SystemExit("kernel pairing fields are not fully loaded")

    def serialize():
        return b"".join(bytes((1, size, address & 0xFF, address >> 8)) + data
                        for size, address, data in kernel_records)

    identity = hashlib.sha256(serialize() + image).digest()[:8]
    checksum = binascii.crc_hqx(image, 0xFFFF)
    pairing = identity + len(image).to_bytes(2, "little") + checksum.to_bytes(2, "little")
    for index, value in enumerate(pairing):
        record_index, offset = identity_locations[index]
        kernel_records[record_index][2][offset] = value
    kernel_path.write_bytes(serialize() + b"\x02\x02\x00\xb0")
    descriptor = (b"G4DT\x01\x00" + len(image).to_bytes(2, "little") +
                  b"\x00\x00" + checksum.to_bytes(2, "little") + identity)
    desktop_path.write_bytes(descriptor + image)
    print(f"paired desktop: {len(image)} bytes, CRC ${checksum:04X}, identity {identity.hex()}")


if __name__ == "__main__":
    main()
