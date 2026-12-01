"""Minimal DMK reader/writer for double-density 256-byte-sector LS-DOS disks."""

HEADER_SIZE = 16
IDAM_TABLE = 0x80
DATA_DAMS = (0xFB, 0xF8, 0xFA, 0xF9)


def crc16(data, crc=0xFFFF):
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) & 0xFFFF if crc & 0x8000 else (crc << 1) & 0xFFFF
    return crc


class Dmk:
    def __init__(self, raw):
        self.image = bytearray(raw)
        self.tracks = self.image[1]
        self.track_len = int.from_bytes(self.image[2:4], "little")
        self.sides = 1 if self.image[4] & 0x10 else 2
        expect = HEADER_SIZE + self.tracks * self.sides * self.track_len
        if len(self.image) != expect:
            raise ValueError(f"DMK size {len(self.image)} != expected {expect}")

    @property
    def cylinders(self):
        return self.tracks

    def _track_base(self, cyl, side):
        return HEADER_SIZE + (cyl * self.sides + side) * self.track_len

    def locate(self, cyl, side, sector):
        """Return (data offset in image, DAM) for a physical sector ID."""
        base = self._track_base(cyl, side)
        for i in range(0, IDAM_TABLE, 2):
            ptr = int.from_bytes(self.image[base + i:base + i + 2], "little")
            if ptr == 0:
                break
            p = base + (ptr & 0x3FFF)
            if self.image[p] != 0xFE or self.image[p + 3] != sector:
                continue
            q = p + 7
            while self.image[q] not in DATA_DAMS:
                q += 1
            return q + 1, self.image[q]
        raise KeyError(f"sector c{cyl} s{side} id{sector} not found")

    def read(self, cyl, side, sector):
        off, _ = self.locate(cyl, side, sector)
        return bytes(self.image[off:off + 256])

    def write(self, cyl, side, sector, data):
        if len(data) != 256:
            raise ValueError("sector data must be 256 bytes")
        off, dam = self.locate(cyl, side, sector)
        self.image[off:off + 256] = data
        crc = crc16(bytes([0xA1, 0xA1, 0xA1, dam]) + bytes(data))
        self.image[off + 256:off + 258] = crc.to_bytes(2, "big")

    # LS-DOS logical sector: 0-17 on side 0, 18-35 on side 1 (ID = n - 18).
    def lread(self, cyl, n):
        return self.read(cyl, *((0, n) if n < 18 else (1, n - 18)))

    def lwrite(self, cyl, n, data):
        self.write(cyl, *((0, n) if n < 18 else (1, n - 18)), data)
