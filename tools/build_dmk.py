#!/usr/bin/env python3
"""Create a bootable DMK whose SYS0/SYS is the GEOS CMD image.

The LS-DOS boot track (BOOT/SYS) is kept intact. LBOOT loads SYS0/SYS from
its first four extents and jumps to the CMD transfer address, so replacing
that file hands control to the GEOS bootstrap. The GAT and directory entry
are updated to match; DMK sector CRCs are recomputed.
"""

import argparse
import binascii
from pathlib import Path

from dmk import Dmk, IDAM_TABLE, crc16

GRANULE_SECTORS = 6
GRANULES_PER_CYL = 6
SECTORS_PER_CYL = 36
SYS0_DEC_SECTOR = 4  # directory sector holding DEC 2 (SYS0/SYS), record 0
MAX_EXTENTS = 4


def granule_free(gat, g):
    cyl, bit = divmod(g, GRANULES_PER_CYL)
    return not (gat[cyl] >> bit) & 1 and not (gat[0x60 + cyl] >> bit) & 1


def set_granule(gat, g, used):
    cyl, bit = divmod(g, GRANULES_PER_CYL)
    gat[cyl] = (gat[cyl] | (1 << bit)) if used else (gat[cyl] & ~(1 << bit) & 0xFF)


def blank_disk(raw):
    """Format a 40-cylinder, double-sided disk around the original boot file."""
    if len(raw) < 16:
        raise ValueError("boot image has no DMK header")
    track_len = int.from_bytes(raw[2:4], "little")
    expected = 16 + 40 * 2 * track_len
    if raw[1] != 40 or raw[4] & 0x10 or len(raw) not in (expected, expected - track_len):
        raise ValueError("boot image must be a 40-cylinder, two-sided DMK")
    source = Dmk(raw.ljust(expected, b"\x00"))
    dir_cyl = source.lread(0, 0)[2]
    if dir_cyl != 20 or source.lread(0, 1)[2] != dir_cyl:
        raise ValueError("boot image must use directory cylinder 20")
    header = bytearray(16)
    header[1] = 40
    header[2:4] = track_len.to_bytes(2, "little")
    image = bytearray(header)
    for cyl in range(40):
        base = source._track_base(cyl, 0)
        table = source.image[base:base + IDAM_TABLE]
        for side in range(2):
            track = bytearray(b"\x4e" * track_len)
            track[:IDAM_TABLE] = bytes(IDAM_TABLE)
            seen = set()
            used_ranges = []
            for i in range(0, IDAM_TABLE, 2):
                pointer = int.from_bytes(table[i:i + 2], "little")
                if not pointer:
                    break
                track[i:i + 2] = table[i:i + 2]
                p = pointer & 0x3FFF
                if p < IDAM_TABLE + 15 or p + 7 >= track_len:
                    raise ValueError("invalid ID address mark")
                ident = bytearray(source.image[base + p:base + p + 5])
                if ident[0] != 0xFE or ident[1] != cyl or ident[2] != 0 or ident[4] != 1:
                    raise ValueError("unsupported sector format in boot image")
                sector = ident[3]
                if sector >= 18 or sector in seen:
                    raise ValueError("invalid sector IDs in boot image")
                seen.add(sector)
                data_offset, _ = source.locate(cyl, 0, sector)
                q = data_offset - base - 1
                if q < p + 22 or q + 259 > track_len:
                    raise ValueError("invalid sector data position")
                for start, end in ((p - 15, p + 7), (q - 15, q + 259)):
                    if any(start < other_end and other_start < end
                           for other_start, other_end in used_ranges):
                        raise ValueError("overlapping sectors in boot image")
                    used_ranges.append((start, end))
                ident[2] = side
                track[p - 15:p] = bytes(12) + b"\xa1" * 3
                track[p:p + 7] = ident + crc16(b"\xa1" * 3 + ident).to_bytes(2, "big")
                track[q - 15:q] = bytes(12) + b"\xa1" * 3
                track[q] = 0xF8 if cyl == dir_cyl else 0xFB
                track[q + 1:q + 257] = bytes(256)
                track[q + 257:q + 259] = crc16(b"\xa1" * 3 + bytes([track[q]]) + bytes(256)).to_bytes(2, "big")
            if len(seen) != 18:
                raise ValueError("boot image must have 18 sectors per track")
            image.extend(track)
    dmk = Dmk(image)
    for sector in range(16):
        dmk.lwrite(0, sector, source.lread(0, sector))
    return dmk


def create_lsdos_directory(dmk):
    """Create only the metadata needed to boot the GEOS kernel."""
    dir_cyl = dmk.lread(0, 0)[2]
    gat = bytearray(256)
    gat[:0xC0] = b"\xff" * 0xC0
    gat[:40] = b"\xc0" * 40
    gat[0x60:0x60 + 40] = b"\xc0" * 40
    gat[0] = 0xC7
    gat[dir_cyl] = 0xFF
    gat[0xCB:0xCE] = bytes((0x63, 5, 0x6A))
    gat[0xCE:0xD0] = bytes((0xE0, 0x42))
    gat[0xD0:0xD8] = b"GEOSM4  "
    gat[0xD8:0xE0] = b"01/01/80"
    gat[0xF5:0xF9] = b"\x03631"
    gat[0xF9:0x100] = dmk.lread(0, 2)[0x73:0x7A]
    gat[0xFA] |= 0x20
    dmk.lwrite(dir_cyl, 0, bytes(gat))
    hit = bytearray(256)
    hit[:3] = bytes((0xA2, 0xC4, 0x2E))
    dmk.lwrite(dir_cyl, 1, bytes(hit))
    for sector, attr, name, count, extent in (
        (2, 0x5E, b"BOOT    SYS", 16, bytes((0, 2))),
        (3, 0x5D, b"DIR     SYS", 34, bytes((dir_cyl, 5))),
        (4, 0x5F, b"SYS0    SYS", 0, b"\xff\xff"),
    ):
        entry = bytearray(256)
        entry[0] = attr
        entry[5:16] = name
        entry[16:18] = b"\xf4\x71"
        entry[18:20] = b"\x96\x42"
        entry[20:22] = count.to_bytes(2, "little")
        entry[22:24] = extent
        entry[24:32] = b"\xff" * 8
        dmk.lwrite(dir_cyl, sector, bytes(entry))


def install_sys0(dmk, payload):
    """Replace SYS0/SYS with the GEOS CMD payload, which LBOOT loads."""
    dir_cyl = dmk.lread(0, 0)[2]
    gat = bytearray(dmk.lread(dir_cyl, 0))
    entry_sector = bytearray(dmk.lread(dir_cyl, SYS0_DEC_SECTOR))
    entry = entry_sector[0:32]
    if entry[5:16] != b"SYS0    SYS" or not entry[0] & 0x10:
        raise SystemExit("directory entry DEC 2 is not SYS0/SYS")

    for i in range(4):
        lo, hi = entry[22 + 2 * i:24 + 2 * i]
        if (lo, hi) == (0xFF, 0xFF):
            continue
        first = lo * GRANULES_PER_CYL + (hi >> 5)
        for g in range(first, first + (hi & 0x1F) + 1):
            set_granule(gat, g, False)

    sectors = -(-len(payload) // 256)
    granules = -(-sectors // GRANULE_SECTORS)
    total = dmk.cylinders * GRANULES_PER_CYL
    extents = []
    g = 0
    need = granules
    # The GEOS directory cylinder must stay free for the GEOS volume.
    geos_cyl = range((GEOS_DIR_TRACK - 1) * GRANULES_PER_CYL, GEOS_DIR_TRACK * GRANULES_PER_CYL)
    usable = lambda x: granule_free(gat, x) and x not in geos_cyl
    while need and g < total:
        if not usable(g):
            g += 1
            continue
        run = 0
        while run < min(need, 32) and g + run < total and usable(g + run):
            run += 1
        extents.append((g, run))
        need -= run
        g += run
    if need:
        raise SystemExit("not enough free granules for SYS0/SYS")
    if len(extents) > MAX_EXTENTS:
        raise SystemExit("SYS0/SYS needs more than four extents")

    padded = payload + bytes(sectors * 256 - len(payload))
    n = 0
    encoded = bytearray(b"\xff" * 8)
    for i, (first, run) in enumerate(extents):
        cyl, gran = divmod(first, GRANULES_PER_CYL)
        encoded[2 * i] = cyl
        encoded[2 * i + 1] = (gran << 5) | (run - 1)
        cyl, sec = cyl, gran * GRANULE_SECTORS
        for _ in range(run * GRANULE_SECTORS):
            if n < sectors:
                dmk.lwrite(cyl, sec, padded[n * 256:(n + 1) * 256])
                n += 1
            sec += 1
            if sec == SECTORS_PER_CYL:
                cyl, sec = cyl + 1, 0
        for g2 in range(first, first + run):
            set_granule(gat, g2, True)

    entry[22:30] = encoded
    entry[3] = len(payload) & 0xFF
    entry[20:22] = sectors.to_bytes(2, "little")
    entry_sector[0:32] = entry
    dmk.lwrite(dir_cyl, SYS0_DEC_SECTOR, bytes(entry_sector))
    dmk.lwrite(dir_cyl, 0, bytes(gat))
    return extents

GEOS_DIR_TRACK = 2
GEOS_SIGNATURE = b"GEOS format V1.0"
GEOS_RESERVED_META = 4  # header, two BAM blocks, first (empty) directory block
GEOS_DEMO_FILES = (
    (b"WELCOME", b"GEOS Model 4 demo disk."),
    (b"SAMPLE DATA", b"This is a sample GEOS file."),
    (b"GEOS INFO", b"Files appear on the desktop."),
)

DEMO_FILE_ICON = bytes.fromhex(
    "000000 01ff00 010180 010140 010120 010110 0101f8 "
    "010008 010008 017c08 010008 017c08 010008 017c08 "
    "010008 010008 010008 010008 01fff8 000000 000000"
)


def install_geos_demo_files(dmk, bam, directory):
    """Install small sequential files so a fresh image has desktop icons."""
    cyl = GEOS_DIR_TRACK - 1
    for index, (name, payload) in enumerate(GEOS_DEMO_FILES):
        header_sector = 4 + index * 2
        data_sector = header_sector + 1
        for sector in (header_sector, data_sector):
            if not bam[cyl][sector]:
                raise SystemExit(f"GEOS demo block {GEOS_DIR_TRACK}/{sector} is unavailable")
            bam[cyl][sector] = 0

        entry = bytearray(32)
        entry[0] = 0x83
        entry[1:3] = bytes((GEOS_DIR_TRACK, data_sector))
        entry[3:19] = name.ljust(16, b" ")
        entry[19:21] = bytes((GEOS_DIR_TRACK, header_sector))
        entry[21] = 0  # sequential structure
        entry[22] = 0  # ordinary data file
        entry[28:30] = len(payload).to_bytes(2, "little")
        directory[2 + index * 32:34 + index * 32] = entry

        header = bytearray(256)
        header[0:2] = bytes((0, 0xFF))
        header[2:5] = bytes((3, 21, 0xBF))
        header[5:68] = DEMO_FILE_ICON
        header[68:71] = bytes((0x83, 0, 0))
        start = 0x0400
        end = start + len(payload) - 1
        header[71:73] = start.to_bytes(2, "little")
        header[73:75] = end.to_bytes(2, "little")
        header[75:77] = start.to_bytes(2, "little")
        header[77:93] = name.ljust(16, b" ")
        dmk.lwrite(cyl, header_sector, bytes(header))

        data = bytearray(256)
        data[2:2 + len(payload)] = payload
        dmk.lwrite(cyl, data_sector, bytes(data))


def install_desktop(dmk, bam, directory, payload):
    """Install the paired desktop in the reserved eighth directory slot."""
    if (len(payload) < 21 or payload[:6] != b"G4DT\x01\x00" or
            int.from_bytes(payload[6:8], "little") != len(payload) - 20 or
            payload[8:10] != b"\x00\x00" or len(payload) > 0x5C00 + 20 or
            int.from_bytes(payload[10:12], "little") != binascii.crc_hqx(payload[20:], 0xFFFF)):
        raise SystemExit("invalid desktop system file")
    blocks_needed = 1 + (len(payload) + 253) // 254
    available = [(cyl, sec) for cyl in range(2, len(bam))
                 for sec in range(SECTORS_PER_CYL) if bam[cyl][sec]]
    if len(available) < blocks_needed:
        raise SystemExit("not enough blocks for the desktop")
    blocks = available[:blocks_needed]
    for cyl, sector in blocks:
        bam[cyl][sector] = 0
    header_block, *data_blocks = blocks
    entry = bytearray(30)
    entry[0] = 0x83
    entry[1:3] = bytes((data_blocks[0][0] + 1, data_blocks[0][1]))
    entry[3:19] = b"GEOS DESKTOP".ljust(16, b" ")
    entry[19:21] = bytes((header_block[0] + 1, header_block[1]))
    entry[22] = 0x80
    entry[28:30] = len(payload).to_bytes(2, "little")
    directory[226:256] = entry
    header = bytearray(256)
    header[0:2] = b"\x00\xff"
    header[68:71] = bytes((0x83, 0x80, 0))
    header[71:73] = (0x0400).to_bytes(2, "little")
    header[73:75] = (0x0400 + len(payload) - 21).to_bytes(2, "little")
    header[75:77] = (0x0400).to_bytes(2, "little")
    header[77:93] = b"GEOS DESKTOP".ljust(16, b" ")
    dmk.lwrite(*header_block, bytes(header))
    for index, (cyl, sector) in enumerate(data_blocks):
        next_block = data_blocks[index + 1] if index + 1 < len(data_blocks) else None
        link = bytes((next_block[0] + 1, next_block[1])) if next_block else b"\x00\x00"
        chunk = payload[index * 254:(index + 1) * 254]
        dmk.lwrite(cyl, sector, link + chunk.ljust(254, b"\x00"))


def create_geos_volume(dmk, name=b"GEOSM4", desktop=None):
    """Write the GEOS header, BAM and demo directory on logical track 2.

    A GEOS block is free only if its LS-DOS granule is free in the GAT, so
    boot files, system files and the LS-DOS directory cylinder are reserved
    automatically; GEOS logical track 1 and the metadata blocks are reserved
    explicitly. Free granules are then claimed in the GAT so LS-DOS cannot
    overwrite the GEOS volume.
    """
    dir_cyl = dmk.lread(0, 0)[2]
    gat = bytearray(dmk.lread(dir_cyl, 0))
    tracks = dmk.cylinders
    bam = [[0] * SECTORS_PER_CYL for _ in range(tracks)]
    for cyl in range(1, tracks):
        for sec in range(SECTORS_PER_CYL):
            bam[cyl][sec] = int(granule_free(gat, cyl * GRANULES_PER_CYL + sec // GRANULE_SECTORS))
    for sec in range(GEOS_RESERVED_META):
        if not bam[GEOS_DIR_TRACK - 1][sec]:
            raise SystemExit("GEOS track 2 metadata blocks are not free in the LS-DOS GAT")
        bam[GEOS_DIR_TRACK - 1][sec] = 0
    if not bam[GEOS_DIR_TRACK - 1][SECTORS_PER_CYL - 1]:
        raise SystemExit("GEOS track 2 sector 35 (self-test block) is not free")

    header = bytearray(256)
    header[0:2] = bytes([GEOS_DIR_TRACK, 3])
    header[2] = 0x41
    header[4:7] = bytes([tracks, SECTORS_PER_CYL, GEOS_DIR_TRACK])
    header[8:12] = bytes([GEOS_DIR_TRACK, 1, GEOS_DIR_TRACK, 2])
    header[0x90:0xA0] = name.ljust(16, b"\xa0")
    header[0xAD:0xAD + len(GEOS_SIGNATURE)] = GEOS_SIGNATURE

    directory = bytearray(256)
    directory[0:2] = bytes([0, 0xFF])
    install_geos_demo_files(dmk, bam, directory)
    if desktop is not None:
        install_desktop(dmk, bam, directory, desktop)

    bam_blocks = [bytearray(256), bytearray(256)]
    for t in range(1, tracks + 1):
        block, index = divmod(t - 1, 40)
        for sec in range(SECTORS_PER_CYL):
            if bam[t - 1][sec]:
                bam_blocks[block][index * 5 + sec // 8] |= 1 << (sec % 8)

    cyl = GEOS_DIR_TRACK - 1
    for sec, block in enumerate((header, *bam_blocks, directory)):
        dmk.lwrite(cyl, sec, bytes(block))

    for g in range(tracks * GRANULES_PER_CYL):
        if granule_free(gat, g):
            set_granule(gat, g, True)
    dmk.lwrite(dir_cyl, 0, bytes(gat))
    return sum(map(sum, bam))


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--boot-image", required=True, type=Path)
    parser.add_argument("--kernel", required=True, type=Path)
    parser.add_argument("--desktop", type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()

    try:
        dmk = blank_disk(args.boot_image.read_bytes())
    except ValueError as exc:
        raise SystemExit(f"bad boot image: {exc}")
    kernel = args.kernel.read_bytes()
    create_lsdos_directory(dmk)
    extents = install_sys0(dmk, kernel)
    free_blocks = create_geos_volume(
        dmk, desktop=args.desktop.read_bytes() if args.desktop else None)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_bytes(bytes(dmk.image))
    print(
        f"wrote {args.output} ({len(dmk.image)} bytes); SYS0/SYS is the "
        f"{len(kernel)}-byte GEOS CMD in extents {extents}; "
        f"GEOS volume has {free_blocks} free blocks"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
