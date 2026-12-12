#!/usr/bin/env python3
"""Verify extracted resources regenerate the checked-in graphics data."""

import tempfile
import unittest
from pathlib import Path

import gen_font
import gen_patterns

ROOT = Path(__file__).resolve().parents[1]


class ResourceTest(unittest.TestCase):
    def test_generated_includes(self):
        with tempfile.TemporaryDirectory(prefix="geos-resources-") as work:
            for name, generator in (("font.inc", gen_font.emit),
                                    ("patterns.inc", gen_patterns.emit)):
                with self.subTest(name=name):
                    output = Path(work) / name
                    generator(output)
                    self.assertEqual(output.read_bytes(),
                                     (ROOT / "src/kernel" / name).read_bytes())


if __name__ == "__main__":
    unittest.main()
