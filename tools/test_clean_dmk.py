#!/usr/bin/env python3
"""Check boot provenance and that unrelated template data cannot survive."""

import sys
import unittest
from hashlib import sha256
from pathlib import Path

from build_dmk import blank_disk
from dmk import Dmk, crc16


class BootTemplateTest(unittest.TestCase):
    def test_sanitized_template(self):
        path = Path(__file__).resolve().parents[1] / "disk/boot-template.dmk"
        raw = path.read_bytes()
        disk = Dmk(raw)
        self.assertEqual((disk.cylinders, disk.sides), (40, 2))
        boot = b"".join(disk.lread(0, sector) for sector in range(16))
        self.assertEqual(
            sha256(boot).hexdigest(),
            "c25301bf1097c2bbe4968bba595ed6bba0ca54c17670a6be0d8df4a68b2c8d49",
        )
        for cyl in range(40):
            for side in range(2):
                for sector in range(18):
                    if cyl == 0 and side == 0 and sector < 16:
                        continue
                    offset, _ = disk.locate(cyl, side, sector)
                    self.assertEqual(bytes(disk.image[offset:offset + 256]), bytes(256),
                                     (cyl, side, sector))
        self.assertEqual(bytes(blank_disk(raw).image), raw)


class CleanDiskTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.raw = Path(sys.argv[1]).read_bytes()
        cls.image = Dmk(Path(sys.argv[2]).read_bytes())
        expected = 16 + 40 * 2 * int.from_bytes(cls.raw[2:4], "little")
        cls.source = Dmk(cls.raw.ljust(expected, b"\x00"))

    def test_boot_and_geometry(self):
        self.assertEqual((self.image.cylinders, self.image.sides), (40, 2))
        for sector in range(16):
            self.assertEqual(self.image.lread(0, sector), self.source.lread(0, sector))

    def test_template_data_and_gaps_are_not_copied(self):
        raw = bytearray(self.raw)
        offset, _ = self.source.locate(5, 0, 0)
        raw[offset:offset + 256] = b"X" * 256
        base = self.source._track_base(6, 0)
        raw[base + 128:base + 140] = b"Y" * 12
        raw[base + 50:base + 60] = b"Z" * 10
        self.assertEqual(blank_disk(raw).image, blank_disk(self.raw).image)

    def test_blank_disk_sectors_and_crcs(self):
        disk = blank_disk(self.raw)
        for cyl in range(40):
            for side in range(2):
                for sector in range(18):
                    offset, dam = disk.locate(cyl, side, sector)
                    data = bytes(disk.image[offset:offset + 256])
                    self.assertEqual(
                        int.from_bytes(disk.image[offset + 256:offset + 258], "big"),
                        crc16(b"\xa1" * 3 + bytes((dam,)) + data),
                    )
                    if cyl != 0 or side != 0 or sector >= 16:
                        self.assertEqual(data, bytes(256), (cyl, side, sector))


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("usage: test_clean_dmk.py BOOT_IMAGE OUTPUT_DMK")
    unittest.main(argv=[sys.argv[0]])
