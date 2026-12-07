# GEOS on LSDOS-format Disk: Initial Boot and Disk Layout (TRS-80 Model 4)

Status: design specification. Companion to `lsdos-disk-format.md` (the
general LSDOS format, which is the evidence base). Statements marked
**[Evidence]** are verified against the LS-DOS 6.3.1 source, the Model 4 ROM
or the reference DMK images. Statements marked **[Proposal]** are design
choices for GEOS. Section 9 lists open decisions.

Implementation update: the production builder generates a clean 40-cylinder,
double-sided DMK and fresh directory metadata, retaining the 16 `BOOT/SYS`
sectors unchanged from the 40-cylinder `LD4-631.DSK`. It does not apply the
boot-sector patches proposed in section 3.

## 1. Scope and requirements

Source: `geos-conversion.md`.

- Output is a standalone DMK image. GEOS does not run under LSDOS and must
  not call LSDOS SVCs or use LSDOS file-system code at runtime.
- The disk is 5.25" double-sided 360K, laid out as LSDOS lays out a 360K
  disk, including the boot sector location.
- The loader starts from the LSDOS loader; after that the GEOS boot sequence
  stays the same (`_ResetHandle` -> `FirstInit` -> `EnterDeskTop`).
- It boots to the graphical desktop. No sound. Functional testing is out of
  scope.

## 2. Physical parameters (fixed by LSDOS) [Evidence]

| Item | Value |
|---|---|
| Cylinders / sides | 40 / 2 |
| Sectors per track | 18 x 256 bytes, double density (MFM) |
| Sectors per cylinder | 36 (logical 0-17 side 0, 18-35 side 1) |
| Granule | 6 sectors (1.5 KB); 240 granules; 368,640 bytes |
| Directory cylinder | 20 (`$14`), `(MAXCYL+1)/2` |
| Sector interleave | `0,9,1,10,...,8,17`, start index `(11*cyl+side) mod 18` |
| DAM | `FB` data; `F8` in directory cylinder |
| DMK | track length `$1900`, 40 tracks x 2 sides, header per `lsdos-disk-format.md` section 11 |

Use `lsdos-disk-format.md` sections 1 and 10-11 for the exact track byte
layout and write order. The image builder must reproduce them byte for byte
for cylinder 0 and the directory cylinder.

## 3. Boot chain [Evidence]

1. Model 4 ROM: selects drive 0 (`OUT $F4,81H`), restores, reads
   **cylinder 0, side 0, sector ID 1** (256 bytes, DDEN) into `$4300`, then
   `JP $4300` if the FDC status is clean. Sector ID 0 is never executed.
2. Boot code at `$4300` (`BOOT/SYS` sector 1): maps memory, reads track 0
   sectors 0-15 into pages `$02`-`$11` (`$0200-$12FF`), reads the GAT and
   directory sector 4, requires directory entry DEC 2 (`SYS0/SYS`) to be in
   use (else prints "No system"), copies its first 4 extents to `BOOTBUF`
   (`$43F6`), and enters `LBOOT`.
3. `LBOOT` reads the `.CMD` records of `SYS0/SYS`, then jumps to its
   transfer address.

Track 0 content that GEOS keeps unchanged:

| Logical sector | Memory page | Content |
|---|---|---|
| 0 | `$0200` | BUR/BAR/LBANK$, DCBs, `LBOOT`; byte 2 = directory cylinder (`$14`) |
| 1 | `$0300` | ROM boot code (this is the sector the ROM reads) |
| 2 | `$0400` | SYSINFO (DCT at `$0470`) |
| 3-15 | `$0500-$12FF` | FDC driver and system I/O drivers |

**[Proposal]** Take these 16 sectors from a stock `BOOT/SYS` (for example
extracted from `LD4-631.DSK`), patching only: the directory cylinder byte,
the DCT for 40-cyl DS/DD, and the step-rate operand (`BOOT+$9D`).

## 4. `SYS0/SYS` replacement: the GEOS loader

**[Evidence]** constraints from `LBOOT`:

- Standard `.CMD` records; at most 4 extents (each up to 32 granules).
- Record type 1 load blocks, type 2 transfer address (ends loading).
  Data length = LENGTH-2 (0/1/2 mean 254/255/256 data bytes).
- Loaded code must not overwrite `$0200-$12FF` (drivers, DCT, `LBOOT`) or
  `$4000-$43FF` (the boot stack near `$4080`, ROM boot page and `BOOTBUF`).
  Install GEOS interrupt and NMI vectors only after LBOOT transfers control.
  The build checks these load reservations in `tools/set_cmd_start.py`.
- `LBOOT` sets `DISKEI=FB` and jumps via the transfer address with the
  resident driver still available.

**[Proposal]** The file `SYS0/SYS` is a small stage-2 loader (target under
about 4 KB, loaded at `$1300` or higher (the GEOS-M4 kernel instead loads at `$B000`; see `geos-memory-map.md`), transfer address its first
instruction). Stage 2:

1. Disables interrupts, sets SP, and keeps the resident FDC driver (reached
   via the DCT driver vector, function 9 = read sector, B = 9 convention in
   `lsdos-disk-format.md` section 7) usable.
2. Reads the GEOS image area (section 5) with that driver into its final
   addresses. Because `LBOOT` only follows 4 extents, everything beyond
   stage 2 is read by stage 2 itself by absolute cylinder/sector, not via
   the directory.
3. Relocates the kernal pieces into the converted GEOS memory map
   (`geos-conversion-memory-model.md`), including anything that must live in
   bank 0 above `$8000` (port `$84` mapping), while the loader itself stays
   in common memory `$0000-$7FFF`.
4. Overwrites the low-memory driver area when no longer needed (the GEOS
   disk driver replaces the LSDOS driver) and jumps to the converted
   `_ResetHandle` (the equivalent of `$5000` in `start64.s`).

The ROM-loaded page at `$4300` lies in the GEOS application area, so the
loader must not rely on it after stage 1 and GEOS must treat it as free RAM.

## 5. Disk map for GEOS

**[Proposal]** The image is a valid LSDOS system disk (DSKTYP `FF`, GAT
config byte bit 7 = 0, directory cylinder 20) so that standard tools and the
ROM/boot code accept it. Contents:

| Area | Location | Notes |
|---|---|---|
| Boot track | cyl 0 side 0, sectors 0-15 | section 3 |
| Cyl 0 rest | sectors 16-17 | free / `BOOT/SYS` granule 0-2 remainder |
| Directory cylinder 20 | both sides | GAT (sector 0), HIT (sector 1), directory sectors 2-35 as LSDOS; `DIR/SYS`, `BOOT/SYS`, `SYS0/SYS` entries and hashes as in `lsdos-disk-format.md` section 3 |
| `SYS0/SYS` | extents in granules after cyl 0 | stage-2 loader, within 4 extents |
| GEOS kernal image | contiguous granules | one file, e.g. `GEOS/SYS`, flagged system-hidden. Stage 2 locates it by a fixed granule number stored in the stage-2 header, not by directory lookup |
| GEOS disk driver + desktop + data | remaining granules | see section 6 |

All directory-cylinder sectors use DAM `F8`; others use `FB`.

## 6. GEOS runtime disk model [Proposal]

GEOS code after boot talks to its own disk driver (the converted
`diskdrv.inc` interface: `ReadBlock`, `WriteBlock`, `OpenDisk`, `GetDirHead`,
`BlkAlloc`, `Get1stDirEntry`, ...) that implements GEOS (track, sector)
addressing on top of the raw FDC driver. This matches the closest GEOS analog,
the 1581 driver (mid-disk directory, 256-byte sectors).

- Block mapping: GEOS track t (1-40) = LSDOS cylinder t-1; GEOS sector s
  (0-35) = LSDOS logical sector s on that cylinder (side by s >= 18, sector
  ID by interleave table). The driver converts to FDC head/sector register
  per `lsdos-disk-format.md` section 1.
- GEOS directory header / BAM lives on GEOS logical track 2 (physical
  cylinder 1), in blocks reserved by the GEOS BAM. The complete LSDOS
  directory cylinder (physical cylinder 20, GEOS logical track 21) remains
  reserved for GAT/HIT/directory metadata; it is not reused for GEOS
  metadata. (`DIR_TRACK` becomes 2.)
- Files: GEOS keeps its own directory entries (30 bytes, file type, GEOS
  type, header block, VLIR index) and chains of 254-byte data blocks (two
  link bytes). Info block and VLIR index are ordinary 256-byte blocks. The
  LSDOS directory is not used for these files at runtime.
- GEOS boot-file search (`AUTO_EXEC` type 14 files in `start64.s`) operates
  on the GEOS directory, not the LSDOS one.
- Deskop and system files (`SYSTEM_BOOT`, `DESK_ACC`, etc.) retain their GEOS
  file-type constants from `inc/const.inc`.

The selected design is the direct block mapping in
`generated-specs/geos-disk-setup.md`; GEOS files are not represented as
individual LS-DOS directory files or hidden inside one LS-DOS container file.

## 7. SYSINFO, DCT, FDC settings [Evidence + Proposal]

- DCT entry for drive 0 describes 40-cyl, 18 sectors/track, 6 sectors per
  granule, two-sided, double density; the GAT config byte is `6A`/`42`
  family (dd bit 6, two-sided bit 5, granules/track-1 = 2).
- ZERO$ (`SYSINFO+01`) = `C9` (no CONFIG). AUTO buffer empty.
- Step rate byte at `BOOT+$9D`: keep the stock value or set to the drive's
  requirement.
- FDC port `$F4`: DDEN set, side bit 4 for head 1, drive bits 0-3.

## 8. Image build and validation [Proposal]

Builder steps:

1. Assemble stage 2 (`zmac`), wrap it in `.CMD` records (type 1 blocks, type
   2 transfer).
2. Assemble/convert GEOS kernal, disk driver, desktop; place per section 5.
3. Create 40x2 DMK (`$1900` tracks), write each track with IDAM/data layout
   and interleave from `lsdos-disk-format.md`.
4. Write boot track, GAT (allocate system and GEOS granules, lockout all
   clear), HIT, directory entries.

Checks (a script should parse the image):

- sector ID 1 on cyl 0 side 0 is the boot code with `NOP` start and byte 2 =
  20.
- sector 2 of boot track is SYSINFO, drivers end at or below `$1200`.
- GAT version `63`; allocation bits match file extents.
- Directory entry DEC 2 has attribute bit 4 set and at most 4 extents.
- `.CMD` records of `SYS0/SYS` do not target `$0200-$12FF` or `$4300-$43FF`
  and end with a transfer record.
- Every track has 18 sectors with the correct skew and DAM.
- Optionally boot the image in `xtrs-tm` to confirm that stage 2 starts.

## 9. Historical open decisions

- Exact GEOS block to LSDOS sector mapping and the track used for GEOS
  header/BAM (resolved by `generated-specs/geos-disk-setup.md`).
- Whether GEOS files are visible in the LSDOS directory (resolved: no).
- Where the kernal and desktop reside and how stage 2 finds them (the stage-2
  image descriptor remains the selected mechanism).
- Use of AUTO/CONFIG and step-rate patching.
- Final low-memory reservation after boot (`$0000-$00FF`, GEOS R0-R15 at
  `$02-$21`, and the ROM-clobbered `$4300` page).
- Behavior when GEOS disk driver replaces the resident LSDOS driver at
  `$0500-$11FF`.
