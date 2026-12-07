# LS-DOS 6.x disk format (general reference)

## Scope and evidence

This document describes the on-disk format used by TRS-80 Model 4 LS-DOS /
LDOS 6.x: physical track layout, logical geometry, the boot track, the
directory cylinder (GAT, HIT, directory entries), the system information
sector, and the load-module (`.CMD`) format that the boot loader understands.
It is the general reference; how GEOS uses it is in
[`geos-lsdos-boot-and-disk-layout.md`](geos-lsdos-boot-and-disk-layout.md).

Evidence, in order of authority:

1. LS-DOS 6.3.1 source (`TRS80_LSDOS631L/LSDOS631L/lsdos631/`). Source files
   use CR-only line endings; convert (`tr '\r' '\n'`) before reading.
   * `boot4.asm` - boot sector (sectors 0 and 1 of `BOOT/SYS`)
   * `lowcore.asm` - memory image of `BOOT/SYS`, SYSINFO sector, DCTs
   * `utils/format.asm`, `utils/format2.asm` - FORMAT: track tables, GAT/HIT/
     directory/BOOT construction
   * `fdcdvr.asm` - floppy driver (sector to side mapping, DAM selection)
   * `sysinit4.asm`, `sysres.asm` - what runs after boot
2. The Model 4 boot ROM, `TRS80_LSDOS631L/MODEL4.HEX` (14 KB, `$0000-$37FF`;
   boot routine at `$3401-$34CC`).
3. Disk images in `TRS80_LSDOS631L/LSDOS631L/` (`L631BOOT.dsk`,
   `LD4-631.DSK`, DMK format), parsed to confirm every layout fact marked
   "(image)" below.
4. `LDOS6PM.pdf` (LDOS 6.2 Programmer's Manual: ch. 4 and appendices). Where
   the manual (6.2.0) and the 6.3.1 source differ, the source wins; the
   differences are listed in section 12.

All numbers are hexadecimal when written `$xx` / `xxH`, otherwise decimal.

## 1. Physical geometry

LS-DOS uses 256-byte sectors. Sector IDs are 0-based. Cylinder = track number
(0 outermost); a "cylinder" spans all sides.

| Media | Density | Sectors/track | Sectors/granule | Granules/track | Max cyl |
|---|---|---:|---:|---:|---:|
| 5.25" | SDEN (FM) | 10 | 5 | 2 | 96 |
| 5.25" | DDEN (MFM) | 18 | 6 | 3 | 96 |
| 8" | SDEN | 16 | 8 | 2 | 77 |
| 8" | DDEN | 30 | 10 | 3 | 77 |

Limits: 8 logical drives (0-7); the GAT covers 96 cylinders on floppies
(203 on hard disks, 406 with the DBLBIT flag); 256 files per drive.

### The 360K 5.25" double-sided double-density disk

| Parameter | Value |
|---|---|
| Cylinders | 40 (0-39) |
| Sides | 2 |
| Sectors/track | 18 (IDs 0-17 on **each** side) |
| Sectors/cylinder | 36 (logical sector 0-35, see 1.1) |
| Granule | 6 sectors (1536 bytes); 3 per track, 6 per cylinder |
| Granules total | 240 |
| Capacity | 40 x 36 x 256 = 368,640 bytes |
| Directory cylinder | 20 (`$14`), chosen by FORMAT (see 5.1) |
| Directory sectors | 36 (GAT, HIT, 34 directory; 32 usable, 256 files) |

DCT description of this format (image, `DCT+3..+9`): `FLAG-1=44H`,
`FLAG-2=62H`, `CURCYL`, `MAXCYL=27H` (39), `+7 = 11H` (max sector 17,
heads field 0), `+8 = 45H` (granules/track-1 = 2, sectors/granule-1 = 5),
`DIRCYL=14H`.

### 1.1 Logical sector number vs side

LS-DOS addresses a sector as (cylinder `D`, logical sector `E`) where `E`
runs 0 to (sectors/cylinder - 1). `fdcdvr.asm` (`SEEKTRK`) maps it:

* `E` <= max sector (17): side 0, FDC sector register = `E`.
* `E` > 17 and the drive is two-sided: side 1, FDC sector register = `E - 18`.

So logical sectors 0-17 are side 0 and 18-35 are side 1. A granule never
straddles sides when sectors/granule divides sectors/track (6 divides 18):
granules 0-2 of a cylinder are side 0, 3-5 are side 1.

### 1.2 Interleave and skew (image, formatter `D5TBL`)

FORMAT lays out 5.25" DDEN tracks from the sector table
`0, 9, 1, 10, 2, 11, 3, 12, 4, 13, 5, 14, 6, 15, 7, 16, 8, 17`
(interleave 2, 18 entries). The physical order on a track is this table
rotated to a start index:

```
start_index(cyl, side) = (11 * cyl + side) mod 18
```

(track skew byte 10 plus the 1-position side-1 offset applied each cylinder;
verified against cylinders 0-5 of both sides). Examples: cyl 0 side 0
starts `0,9,1,10..`; cyl 0 side 1 starts `9,1,10,..`; cyl 1 side 0 starts
`14,6,15,7,16,8,17,0,9,1,...`. The IDAM side byte equals the physical side;
the IDAM cylinder byte equals the cylinder; size code is 1 (256 bytes).

### 1.3 Data address marks

| DAM | Meaning | Written by |
|---|---|---|
| `$FB` | Normal data sector | driver function 13 (write sector), FDC cmd `A2H` |
| `$F8` | "Deleted"/system data | driver function 14 (write system sector), FDC cmd `A3H` |

All sectors of the **directory cylinder** use DAM `$F8` (image: all 36 are
`F8`). Reading such a sector with an ordinary read returns the FDC
record-type status and LS-DOS error 6 ("attempted to read system data
record"); `@RDSSC`/`@WRSSC` and the boot loader tolerate it (the boot
reader masks status with `1CH`, which excludes the record-type bit).

### 1.4 Track byte layout (DD, as written by FORMAT)

From the `D5TBL` write-track stream (`F5`/`F6`/`F7` are WD17xx write-track
codes: `F5` = `A1` with missing clock, `F7` = write CRC), confirmed in the
image (each sector occupies 342 bytes):

```
 per track:   gap4a (4E)      then per sector:
 12 x 00, 3 x A1, FE, cyl, side, sec, 01, CRC(2)        ; IDAM
 22 x 4E                                                ; gap 2
 12 x 00, 3 x A1, FB, 256 data bytes (fill E5), CRC(2)  ; data field
 24 x 4E                                                ; gap 3
 4E fill to index                                       ; gap 4
```

DMK image tracks of this layout are 6400 (`$1900`) bytes: `$80`-byte IDAM
pointer table + 6272 bytes of track data.

## 2. Allocation: granules and extents

* A **granule** is the allocation unit (here 6 sectors). The GAT keeps one
  byte per cylinder; bit *n* represents granule *n* of that cylinder
  (bit set = allocated or unavailable).
* A file is described by up to four **extents** in its directory entry
  (more via an FXDE continuation entry, section 3.4). An extent is a run of
  contiguous granules, up to 32; it may span cylinder boundaries.
* Extent encoding (2 bytes):
  * byte 0 = starting cylinder
  * byte 1 bits 7-5 = starting granule within that cylinder (0-7)
  * byte 1 bits 4-0 = (number of granules - 1)
  * `FF FF` = unused extent slot.
* Logical file sectors are numbered 0.. in extent order; sector `n` of an
  extent starting at (cyl `c`, granule `g`) is cylinder-relative logical
  sector `g*spg + n` (spg = 6), wrapping to cylinder `c+1` at 36 (the
  `RDBYTE` loop in `boot4.asm` does exactly this: `INC E`, compare with
  sectors/cylinder, `INC D`).

## 3. Directory cylinder

The directory occupies **one whole cylinder**, placed by FORMAT near the
middle of the disk (section 5.1). Its sectors, in logical order:

| Sector | Content |
|---|---|
| 0 | GAT - Granule Allocation Table |
| 1 | HIT - Hash Index Table |
| 2 .. N-1 | Directory records, 8 x 32-byte entries per sector |

(N = sectors per cylinder = 36.) Only sectors 2-33 are addressable through
the HIT (5-bit sector field), giving 32 x 8 = 256 files; FORMAT writes
`ERN = 34` records into `DIR/SYS` (capped at 34).

The directory cylinder number is stored redundantly:

* byte 2 of boot sector 0 **and** sector 1 on cylinder 0 (code operand
  `CP nn` / `LBANK$` image),
* `DCT+9` (DIRCYL),
* the `DIR/SYS` directory entry extent (byte 22).

### 3.1 GAT (directory sector 0)

| Offset | Size | Content (image, 360K system disk `L631BOOT`) |
|---|---:|---|
| `$00-$5F` | 96 | Allocation bytes, one per cylinder. Bit *n* set = granule *n* in use. For 6 granules/cyl, bits 6-7 are always set (`C0`) = nonexistent granules. Cyls beyond the disk are `FF`. Cyl 0 = `C7` (granules 0-2 hold `BOOT/SYS`); dir cyl = `FF` |
| `$60-$BF` | 96 | Lockout table, same format: granules that are bad/locked out or nonexistent (`C0` per cylinder for this format) |
| `$C0-$CA` | 11 | Unused, `FF` |
| `$CB` | 1 | DOS version (`63H` = 6.3) |
| `$CC` | 1 | Cylinder excess = cylinders - 35 (`2DH` for 80, `05H` for 40) |
| `$CD` | 1 | Disk configuration: bit 7 = data disk (0 = system disk); bit 6 = double density; bit 5 = two-sided; bit 4 = backup-limited ("protected"); bit 3 = new (6.3) date format; bits 2-0 = granules/track - 1 |
| `$CE-$CF` | 2 | Master password hash (little endian; image bytes `E0 42` = `$42E0`) |
| `$D0-$D7` | 8 | Disk (pack) name |
| `$D8-$DF` | 8 | Pack date `MM/DD/YY` |
| `$E0-$F4` | 21 | Reserved (formerly AUTO buffer) |
| `$F5-$FF` | 11 | Media data block (6.2+): `03`, `'631'`, then DCT bytes 3-9 (FLAG-1, FLAG-2, CURCYL, MAXCYL, +7, +8, DIRCYL). Written by FORMAT with `LDIR` from `GATBUF+255-10` |

For a 40-cylinder single-sided image (`LD4-631`) `CD = 42H` (system, DD,
3 granules/track, one side), `CC = 05`, and the lockout bytes are `F8`.
For the 80-cylinder two-sided disk (`L631BOOT`) `CD = 6AH`, `CC = 2DH`.

FORMAT builds the GAT by: marking verified-bad cylinders `FF`, shifting the
allocation map to the lockout table (`MOVFREE`: copy `GATBUF` -> `GATBUF+60H`
for `MAXCYL+1` bytes), then marking cylinder 0 granule 0 in use (`BOOT/SYS`)
and the whole directory cylinder (`FF`).

### 3.2 HIT (directory sector 1)

One byte per directory slot, indexed by the **directory entry code (DEC)**:

```
HIT[DEC] = hash(filename[8] + ext[3])   ; 0 = slot unused; hash is 01..FF
```

The hash is computed over the 11 space-padded name+extension bytes by the
system hash routine (`RST 40H` service, per the manual). Known values:
`BOOT/SYS` = `A2H`, `DIR/SYS` = `C4H` (FORMAT stores these literally).
Image: HIT bytes 2-7 = `2E 2F 2C 2D 2A 2B` for DEC 2-7 (`SYS0`..`SYS5`).

DEC value:

```
bits 4..0 : directory sector - 2        -> sector = (DEC & 1FH) + 2
bits 7..5 : record row in that sector   -> byte offset = (DEC & E0H)
```

Reserved DECs on a system disk (fixed by LS-DOS code):

| DEC | File | DEC | File |
|---|---|---|---|
| 00 | BOOT/SYS | 20 | SYS6/SYS |
| 01 | DIR/SYS | 21 | SYS7/SYS |
| 02 | SYS0/SYS | 22 | SYS8/SYS |
| 03 | SYS1/SYS | 23 | SYS9/SYS |
| 04 | SYS2/SYS | 24 | SYS10/SYS |
| 05 | SYS3/SYS | 25 | SYS11/SYS |
| 06 | SYS4/SYS | 26 | SYS12/SYS |
| 07 | SYS5/SYS | 27 | SYS13/SYS |

(image check: `BOOT/SYS` is at directory sector 2 offset `$00`; `DIR/SYS`
sector 3 offset `$00`; `SYS0/SYS` sector 4 offset `$00`; `SYS6/SYS` sector 2
offset `$20`.) A data disk reserves only DEC 00 and 01.

### 3.3 Directory record (32 bytes, FPDE)

| Off | Size | Field | Notes |
|---:|---:|---|---|
| 0 | 1 | Attributes | bit 7 = FXDE (extended entry); bit 6 = SYS; bit 5 = PDS; bit 4 = in use; bit 3 = invisible; bits 2-0 = protection level (0 FULL, 1 REMOVE, 2 RENAME, 3 WRITE, 4 UPDATE, 5 READ, 6 EXEC, 7 NO ACCESS) |
| 1-2 | 2 | Modification date and flags | byte 1: bit 7 = created-no-shrink, bit 6 = MOD, bit 5 = open flag, low nibble = month; byte 2: bits 7-3 = day, bits 2-0 = year - 1980 (offset). In 6.3 this word combines with offset 18-19 time/date |
| 3 | 1 | EOF byte offset | last used byte in last sector (0 = full 256) |
| 4 | 1 | LRL | logical record length (0 = 256) |
| 5-12 | 8 | File name | space padded |
| 13-15 | 3 | Extension | space padded |
| 16-17 | 2 | Owner password hash | `71F4H` = blank password |
| 18-19 | 2 | User password hash / 6.3 date-time field | `4296H` for DIR/SYS (old-style) |
| 20-21 | 2 | ERN | ending record number (count of 256-byte records; for LRL 256 = sectors) |
| 22-29 | 8 | 4 extents | see section 2; unused = `FF FF` |
| 30 | 1 | FXDE link | `FF` = none |
| 31 | 1 | FXDE link DEC | `FF` = none |

Worked examples from the 360K system image (`L631BOOT.dsk`, directory
cylinder 40 because that image has 80 cylinders):

```
BOOT/SYS: 5E 00 00 00 00 'BOOT    SYS' F4 71 54 40 10 00 | 00 02 | FF FF x3 | FF FF
          attr=5E (SYS, in use, invisible, EXEC)  ERN=16 sectors
          extent: cyl 0, granule 0, 3 granules (=18 sectors, 16 used)
DIR/SYS : 5D 00 00 00 00 'DIR     SYS' F4 71 96 42 22 00 | 28 05 | FF FF ...
          ERN=34, extent: cyl 40 (dir cyl), granule 0, 6 granules = whole cylinder
SYS0/SYS: 5F 00 00 B0 00 'SYS0    SYS' F4 71 54 40 12 00 | 04 22 | FF FF ...
          ERN=18, extent: cyl 4, start granule 1, 3 granules
```

### 3.4 FXDE (extended directory entry)

Files that need more than four extents get a second record flagged FXDE
(bit 7 of attribute) holding further extents; byte 1 of the FXDE = DEC of
the file's FPDE (backward link), and the FPDE's offset 30/31 = `FE` /
DEC of the FXDE (forward link). Not needed for boot files (the boot loader
only follows the first four extents of `SYS0/SYS`).

## 4. The boot track (cylinder 0, side 0)

The 16 sectors of `BOOT/SYS` (granules 0-2, ERN = 16) are the **memory
image of `$0200-$12FF`**, sector *n* being page `$02+n`:

| Sector | Memory page | Contents (source `lowcore.asm`) |
|---:|---|---|
| 0 | `$0200` | Page 2: `BUR$`, `BAR$`, `LBANK$` (= **directory cylinder** at offset 2), device control blocks (`KI`,`DO`,`PR`,`SI`,`SO`,`JL`), then the **stage-2 loader `LBOOT`** (from `boot4.asm`, begins at `$023A`) |
| 1 | `$0300` | **Boot sector** `BOOT` (assembled `ORG 4300H`): the code the ROM runs. Offset 2 = **directory cylinder**. Also later the system stack page |
| 2 | `$0400` | **SYSINFO sector** (section 6) |
| 3-15 | `$0500-$12FF` | I/O drivers (`IODVR`, `KIDVR`, `DODVR`, `PRDVR`, `FDCDVR`, ...) up to `DVREND$` which must be <= `$1200`; `$1200-$12FF` is the boot directory read buffer |

Each of sector 0 and sector 1 carries the directory cylinder at byte 2:
sector 1 as the operand of `CP 28H` (`00 FE 28`), sector 0 as the `LBANK$`
byte. FORMAT patches `BOOT+2` before writing sectors 0 and 1 (data disks
write the same data-disk `BOOT` stub into both).

> Note: `boot4.asm` is `*GET`-included in the middle of `lowcore.asm`. It
> contains **two** independent 256-byte regions: `LBOOT`/loader code
> (in the page-2 sector, after the DCBs) and `BOOT` (page 3 sector,
> `ORG 4300H`). The `CORE$ DEFL $ / ORG 4300H / ORG CORE$+256` pair
> reserves 256 bytes at `$0300` for the code that executes at `$4300`.

## 5. Boot sequence

### 5.1 Stage 0: Model 4 boot ROM (`MODEL4.HEX` `$3401-$34CC`)

1. `IM 1`, `SP = $407D`; initialize the CRTC (`$88/$89`); `OUT ($E4),A`;
   enable high speed via `$EC`.
2. Select drive 0, **double density** (`OUT ($F4),81H`: bit 7 = DDEN,
   bit 0 = drive 0); issue FDC **restore** (`$0B`) and wait for the head
   at track 0.
3. Set FDC sector register = **1**, issue FDC **read sector** `80H`, and
   read 256 bytes into **`$4300`** with `INI` (NMI/INTRQ ends the read;
   NMI vector at `$4049` -> `$34B8`).
4. If status `AND 1CH` = 0, `JP $4300`; otherwise it retries or displays
   an error. (The ROM does **not** use the directory or any filesystem.)

Consequence: **cylinder 0, side 0, DDEN, sector ID 1** must contain valid
boot code. Sector 0 is never executed.

### 5.2 Stage 1: `BOOT` at `$4300` (`boot4.asm`, sector 1)

1. `DI`; `OUT ($84),86H` and `LD (OPREG$),A` (bring up all-RAM map; keyboard
   at `$F400`, video at `$F800`); clear video RAM with spaces.
2. Set NMI vector (`$66`) to `NMIRET`; put `RET` (`C9`) at `$38`.
3. Read **16 sectors** of track 0 (sector IDs 0-15, DDEN, drive select
   `81H`) into pages `$02`..`$11` (`RDSEQ`, 5 retries each). Sector 0 lands
   at `$0200`, so the DCBs, `LBOOT`, SYSINFO and the drivers are now in
   place.
4. `INITCRTC` programs the 80x24 CRTC (register table in the sector).
5. Read the directory cylinder from `DIRTRK` (`CP nn` operand, offset 2),
   copy it to `DCT$+9`, read **directory sector 0** (GAT) into
   `BUFFER = $1200` and copy GAT bit 5 of `+0CDH` (two-sided) into the DCT
   so `RDSECT`/`GETEXT` know sectors/cylinder.
6. Read directory sector **4** (= `SYS0/SYS` at DEC 2, record 0). If its
   attribute bit 4 (in use) is clear -> print **"No system"** and halt.
7. Copy the first four extents of `SYS0/SYS` (8 bytes at record offset
   22-29) to `BOOTBUF = $43F6` (backwards, `LDDR`), point `IX` at them, and
   jump to `LBOOT`.

Error handling: any disk error after 5 retries prints "Disk error",
no-system prints "No system" at screen row 11, then `JR $` waits for RESET.

### 5.3 Stage 2: `LBOOT` loader (also `boot4.asm`)

`LBOOT` is a tiny **load-module reader** for `SYS0/SYS`:

* sets `IY = DCT$` and `DCT$+5` (current cylinder) = directory cylinder;
  `FLGTAB$+'R'` (retries) = 4; `FDDINT$ = C9H` (no interrupts in the
  driver); sectors/cylinder = 18 (x2 if two-sided); sectors/granule = 6;
* `RDBYTE` returns the next byte of the file; it reads each new sector with
  driver function 9 via `CALL DCT$` (`B = 9`, `HL` buffer, `D` cyl,
  `E` sector), advances `E`, wraps at sectors/cylinder, and steps to the
  next of the four extents (`GETEXT`: start cylinder, start granule x
  sectors/granule, count x sectors/granule);
* record parser (`LOAD`):
  * type `01` (load block): `len` byte, 16-bit address, `len-2` data bytes,
    stored to memory (a stored length of 0/1/2 means 256/255/254);
  * type `02` (transfer): `len` byte, 16-bit address -> `HL`; the loader
    then sets `DISKEI = FBH` (EI) and **`JP (HL)`**;
  * any other type is a comment: `len` byte then that many bytes skipped.

Constraints this imposes on `SYS0/SYS`:
* must be a standard `.CMD` stream (section 8) fully contained in its first
  **four extents** (up to 4 x 32 granules);
* records must not overwrite what the loader is still using: `$0200-$12FF`
  (DCBs, loader, drivers, DCT at `$0470`) and `$4300-$43FF` (the boot
  sector copy and `BOOTBUF`). Image check: real `SYS0/SYS` places only
  small patch blocks in page 0/1 (`$0000-$00FF`, `$0100`) and the rest at
  `$1300-$21FF`, `$0380` (stack page patch), `$F80D-$FCFF` (video-window
  code). Its transfer address is **`$1E00`** (`SYSINIT4`).

### 5.4 After boot (`SYSINIT4` at `$1E00`)

`SYSINIT4` (still inside `SYS0/SYS`) resets the NMI vector, sets `IM 1` and
the stack (`STACK$ = $0380`), probes for extended RAM (initializes `BAR$`/
`BUR$` for 64K or 128K), programs `$EC` (speed), `$E0` (RTC), `$84`, `$FE`,
loads configuration (`CONFIG/SYS` if SYSGENed), prompts date/time per the
SYSINFO bytes, then runs the `AUTO` command from SYSINFO. This is LS-DOS
specific and not part of the disk format.

## 6. SYSINFO sector (cylinder 0 sector 2, page `$0400`)

Written by FORMAT with all zeros except: `RLS` release at offset 0, `0DH`
at offset `$20` (empty AUTO). `BACKUP`/`FORMAT` later fill the pack name and
date. Layout (source `lowcore.asm` page 4, verified in the image):

| Off | Size | Field |
|---:|---:|---|
| `00` | 1 | OS version used to format (`63H`) |
| `01` | 1 | `ZERO$`: `C9` = disk not SYSGENed (no `CONFIG/SYS`), `00` otherwise (at boot SYSINIT4 reads and zeroes it) |
| `02-0D` | 12 | `MAXDAY$` table: days per month (`1F 1C 1F 1E ...`; Feb stored as 28) |
| `0E-0F` | 2 | `HIGH$` highest available memory |
| `10-17` | 8 | `PAKNAM$` disk pack name (template text `LS-DOS63`) |
| `18-1F` | 8 | pack date / release text (`Level-1`...) |
| `20-6F` | 80 | AUTO command buffer, terminated by `0DH`; also the system input buffer `INBUF$` (`$0420`) |
| `70-BF` | 80 | **DCT records**, 8 drives x 10 bytes (see 6.1) |
| `C0` | 1 | `DSKTYP$`: `FF` = system disk, `00` = data disk |
| `C1` | 1 | reserved |
| `C2` | 1 | `DTPMT$`: 0 = prompt for date at boot |
| `C3` | 1 | `TMPMT$`: 0 = prompt for time at boot |
| `C4` | 1 | `RSTOR$`: suppress floppy restore at boot |
| `C5` | 1 | unknown |
| `C6` | 1 | backup limit count (6.3) |
| `C7-DB` | 21 | day names `SunMonTueWedThuFriSat` |
| `DC-FF` | 36 | month names `JanFeb...Dec` |

(The 6.2 manual lists the pack name/date at `10-1F`; image: bytes `10-17` =
`L631BOOT` / `LSDOS631`, `18-1F` = `Level-1L` template, and the formatter
puts `MM/DD/YY` in the GAT, not here.)

### 6.1 Drive Code Table (DCT) entry, 10 bytes

| Off | Field |
|---:|---|
| 0-2 | Vector: `C3 lo hi` (JP driver) = enabled, `C9 ..` = disabled |
| 3 | FLAG-1: bit 7 software write protect; bit 6 DDEN; bit 5 8"; bit 4 side select; bit 3 hard disk; bit 2 motor delay; bits 1-0 step rate |
| 4 | FLAG-2: bit 7 inhibit CKDRV; bit 6 DD capable; bit 5 two-sided; bit 4 alien controller; bits 3-0 drive select code |
| 5 | CURCYL: current head cylinder |
| 6 | MAXCYL: highest cylinder number |
| 7 | bits 7-5 = heads - 1; bits 4-0 = highest sector number |
| 8 | bits 7-5 = granules per track - 1; bits 4-0 = sectors per granule - 1 |
| 9 | DIRCYL: directory cylinder |

Default drive 0 entry (image/source): `C3 xx xx 44 C1 00 27 11 45 14`:
FLAG-1 `44` = DDEN + step bits, FLAG-2 `C1`, MAXCYL 39, `11` = sectors 0-17,
`45` = 3 granules/track, 6 sectors/granule, DIRCYL 20.

## 7. Disk driver primitive interface

Entry `FDCDVR`; `B` = function, `C` = drive, `D` = cylinder, `E` = logical
sector, `HL` = buffer, `IY` = DCT entry.

| B | Function | B | Function |
|---:|---|---:|---|
| 0 | status/NOP | 8 | read address (header) |
| 1 | select drive | 9 | **read sector** |
| 2 | initialize | 10 | verify sector |
| 3 | reset | 11 | read track |
| 4 | restore | 12 | hard disk format |
| 5 | step in | 13 | **write sector** (DAM `FB`) |
| 6 | seek | 14 | **write system sector** (DAM `F8`) |
| 7 | reselect | 15 | write track |

I/O ports (Model 4): `$F0` FDC command/status, `$F1` track, `$F2` sector,
`$F3` data, `$F4` drive-select/side/density/precomp/wait-state-gen
(bit 7 = DDEN, bit 6 = WSGEN, bit 5 = precomp, bit 4 = side 1,
bits 3-0 = drive), `$E4` NMI mask (`$C0` enables INTRQ + timeout).
Reads with `INI` wait on DRQ; the driver re-selects the drive to generate
wait states. On record-not-found it flips density (automatic SDEN/DDEN
recognition) and retries.

## 8. Load module (`.CMD`) format

Record stream: `type`, `length`, then `length` bytes.

| Type | Meaning |
|---:|---|
| `01` | Load block: 2-byte address then data; `length` includes the address, so data bytes = `length - 2`; `length` 0, 1, 2 mean 254, 255, 256 data bytes |
| `02` | Transfer (entry) address: length byte (2) then 16-bit address; ends the module |
| `05` | Header (module name) |
| `06` | PDS header |
| `1F` | Copyright block |
| `04, 07, 08, 0A, 0C, 0E, 10` | defined by LS-DOS, skipped by the boot loader |

The boot loader and the general loader both treat unknown types as
"length byte + skip".

## 9. Boot-time memory map (low 8 KB)

| Range | Content |
|---|---|
| `$0000-$00FF` | Page 0: RST vectors, flag table (`FLGTAB$` at `$6A`), `DATE$` at `$33` |
| `$0100-$01FF` | SVC table |
| `$0200-$02FF` | BUR/BAR/LBANK, DCBs, `LBOOT` |
| `$0300-$03FF` | Boot sector copy (page 3); stack = `$0380` downward |
| `$0400-$04FF` | SYSINFO (`INBUF$ $420`, `DCT$ $470`) |
| `$0500-$12FF` | I/O drivers (`DVREND$` <= `$1200`) |
| `$1200-$12FF` | boot sector buffer (`BUFFER`) |
| `$1300-$1DFF` | `SYSRES` |
| `$1E00-$23FF` | `SYSINIT4` / system overlay region (SOR) |
| `$2400-$2FFF` | library overlay region |
| `$3000-` | user program area; `$4300` = ROM-loaded boot sector scratch |
| `$F400`, `$F800-$FFFF` | keyboard matrix, video RAM (80x24) |

## 10. FORMAT summary (what a fresh disk contains)

Order of writes (`format.asm` `GENSYS`... `GSYS3`):

1. Format all tracks per `D5TBL` (interleave 2, skew per 1.2), verify.
2. Choose the directory cylinder: `DIR=` parameter, else
   `(MAXCYL + 1) / 2`; if that cylinder is locked out, search outward with
   an expanding binary search (odd steps up, even steps down).
3. Patch `BOOT+2` (directory cylinder) and the step-rate byte at
   `BOOT+$9D`, write the data-disk `BOOT` stub to cylinder 0 sectors 0 and 1.
4. Build GAT: version, cylinder excess `MAXCYL - 34`, config byte
   `CD`, media data block at `GAT+$F5`; mark cyl 0 granule 0 and the
   directory cylinder in use.
5. SYSINFO sector (cyl 0 sector 2): zeros, release byte, `0DH` at `+20H`.
6. Write the GAT (dir sector 0, DAM `F8`), HIT (dir sector 1 with
   `A2`, `C4`), directory sector 2 with the `BOOT/SYS` record, sector 3
   with `DIR/SYS`, remaining sectors zeroed. All via `WRDIR` (DAM `F8`).
7. A **system disk** is then produced by copying `BOOT/SYS` (full 16-sector
   image) and `SYS0/SYS`..`SYS13/SYS` onto the disk; they land at the
   reserved DECs.

A data-disk `BOOT` stub (sectors 0 and 1) just prints "Cannot boot, DATA
DISK!" (`NOP / CP dircyl / DI`, then video text copy).

## 11. DMK container (for image generation)

From `xtrs-tm/trs_disk.c` (`DMK_*` constants; `L631BOOT.dsk` is one):

| Offset | Size | Field |
|---:|---:|---|
| 0 | 1 | write protect (`FF` = protected) |
| 1 | 1 | number of tracks (per side) |
| 2-3 | 2 | track length in bytes (little endian; `$1900` = 6400 for 5.25") |
| 4 | 1 | options: bit 4 = single sided, bit 6 = single density only, bit 7 = ignore density |
| 5-11 | 7 | reserved (0) |
| 12-15 | 4 | 0 for a native image |

Then for each track, side 0 then side 1: a `$80`-byte table of up to 64
little-endian 16-bit IDAM offsets (bit 15 = double density, offsets from
the start of the track record including the table, first IDAM at `$00AF`
in the images), followed by `tracklen - $80` bytes of raw track data in the
layout of section 1.4 (DD bytes stored once).

## 12. Differences between the LDOS 6.2 manual and the 6.3.1 source

| Item | Manual (6.2) | 6.3.1 source/image |
|---|---|---|
| Boot sector read by ROM | "sector 0 or 1" | ROM reads **sector ID 1** to `$4300` |
| Boot track | `BOOT/SYS` = 16 sectors | same; sector 0 is the page-2 image (DCBs + `LBOOT`), sector 1 the ROM boot code |
| GAT `$CD` bit 3/4 | not described | bit 3 = new date format, bit 4 = backup-limited |
| GAT `$F5-$FF` | 6.2: `03 'LSI'` + DCT | FORMAT 6.3.1 writes `03 '631'` + DCT |
| Directory record offsets 18-19 | user password | 6.3: also used as date/time field; `4296H` kept in `DIR/SYS` |
| SYSINFO pack name/date | `10-17` / `18-1F` | pack name `10-17`; `18-1F` is the date template text; GAT holds the authoritative name/date |
| DCT vector | `C3` | `C3 xx xx` (enabled) or `C9` + 2-byte word (disabled) |
