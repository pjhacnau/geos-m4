#!/usr/bin/env python3
"""Regression tests for the kernel load-address map."""

import unittest

from set_cmd_start import check_load_range


class BootRangesTest(unittest.TestCase):
    def test_kernel_areas_are_allowed(self):
        for address, length in ((0x7F40, 0x40), (0x8000, 1),
                                (0xB000, 0x100), (0xEFFF, 1)):
            with self.subTest(address=address):
                check_load_range(address, length)

    def test_application_and_reserved_areas_are_rejected(self):
        for address, length in ((0x0400, 1), (0x1300, 1), (0x4400, 1),
                                (0x5FFF, 1), (0x7F3F, 1), (0x7F41, 0x40),
                                (0x7F80, 1), (0x7FFF, 2), (0xEFFF, 2),
                                (0xF000, 1)):
            with self.subTest(address=address), self.assertRaises(ValueError):
                check_load_range(address, length)


if __name__ == "__main__":
    unittest.main()
