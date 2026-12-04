#!/usr/bin/env python3
"""Check desktop image extraction boundaries and sparse initialization."""

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

TOOL = Path(__file__).with_name("extract_desktop_image.py")


def load_record(address, data):
    return bytes((1, (len(data) + 2) & 0xFF, address & 0xFF, address >> 8)) + data


class DesktopImageTest(unittest.TestCase):
    def extract(self, command, end):
        with tempfile.TemporaryDirectory(prefix="geos-desktop-image-") as work:
            path = Path(work)
            (path / "layout.cmd").write_bytes(command)
            (path / "layout.lst").write_text(f"DesktopImageEnd  {end:X}      {end}\n")
            result = subprocess.run(
                [sys.executable, str(TOOL), str(path / "layout.cmd"),
                 str(path / "layout.lst"), str(path / "desktop.bin")],
                capture_output=True, text=True, check=False)
            output = (path / "desktop.bin").read_bytes() if result.returncode == 0 else None
            return result, output

    def test_sparse_image_is_zero_padded(self):
        command = (load_record(0xB000, b"\x99") +
                   load_record(0x0400, b"\x11\x22") +
                   load_record(0x0404, b"\x33"))
        result, output = self.extract(command, 0x0406)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(output, b"\x11\x22\x00\x00\x33\x00")

    def test_rejects_bad_layouts(self):
        for command, end in (
            (load_record(0x0401, b"\x01"), 0x0402),
            (load_record(0x0400, b"\x01") + load_record(0x0400, b"\x02"), 0x0401),
            (load_record(0x03FF, b"\x01\x02"), 0x0401),
            (load_record(0x0400, b"\x01\x02"), 0x0401),
            (load_record(0x0400, b"\x01"), 0x6001),
        ):
            with self.subTest(command=command, end=end):
                result, _ = self.extract(command, end)
                self.assertNotEqual(result.returncode, 0)


if __name__ == "__main__":
    unittest.main()
