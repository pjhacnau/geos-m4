# GEOS Disk Setup and LS-DOS Block Mapping

Status: design specification. This defines the standalone GEOS disk service
for the TRS-80 Model 4. The GEOS filesystem remains the application-visible
filesystem; LS-DOS supplies only the boot container, physical geometry, and
low-level floppy-controller conventions.

## 1. Decisions

1. GEOS file, directory, VLIR, header, BAM, and error semantics are retained.
   Applications do not see LS-DOS filenames, extents, GAT/HIT records, SVCs,
   or granules.
2. The runtime disk driver replaces the resident LS-DOS filesystem driver
   after stage 2. It may use the resident sector-transfer routine during
   early boot, but normal GEOS calls use the converted GEOS disk driver.
3. One GEOS logical block is one 256-byte LS-DOS physical sector. There is no
   1.5 KB granule translation in the GEOS layer.
4. GEOS allocation metadata is authoritative for GEOS files. The LS-DOS GAT
   and directory are authoritative only for the LS-DOS boot files and the
   reserved system cylinder.
5. The initial media profile is a 40-cylinder, two-sided, 18-sector-per-side
   DD disk. The driver rejects other geometry rather than silently applying
   a different map.

This makes LS-DOS blocks a storage substrate, not a second filesystem.

## 2. Logical GEOS volume

The GEOS driver exposes a virtual 40-track by 36-sector volume:

| GEOS logical item | Value |
|---|---:|
| Tracks | 40, numbered 1-40 |
| Sectors per track | 36, numbered 0-35 |
| Block size | 256 bytes |
| Directory/BAM track | 2 |
| Physical LS-DOS directory cylinder | 20 (`$14`) |

GEOS track 2 is the directory/BAM track and maps to physical cylinder 1.
The first fixed blocks on that track contain the GEOS directory header and
BAM; the remaining blocks are ordinary GEOS data subject to the BAM. The
entire physical LS-DOS directory cylinder (cylinder 20, GEOS track 21) is
reserved and contains only LS-DOS GAT, HIT, and directory metadata. This
avoids overwriting any LS-DOS metadata: the directory cylinder has no
unallocated slack sectors suitable for a second filesystem.

The existing GEOS `DIR_TRACK` constant must therefore be set to 2 in the
TRS-80 profile. Code must not assume the C64 directory track value of 18.

## 3. GEOS block to LS-DOS physical-sector mapping

For a GEOS logical track `T` and sector `S`:

```text
physical cylinder = T - 1
physical logical sector = S
```

The LS-DOS sector adapter converts the physical logical sector to FDC
head/sector values:

```text
if S < 18:
    head = 0
    FDC sector ID = S
else:
    head = 1
    FDC sector ID = S - 18
```

The selected drive, cylinder, head, and sector are then passed to the
low-level FDC routine described in `trs80-model4-device-usage.md`. Physical
sector order on a track follows LS-DOS interleave and skew; it does not
change the GEOS logical sector number.

The mapping is direct but not every logical block is allocatable:

| GEOS logical track | Physical cylinder | Runtime use |
|---:|---:|---|
| 1 | 0 | Reserved for boot track, stage-2 data, and boot workspace |
| 2 | 1 | GEOS directory/BAM metadata and GEOS data |
| 3-20 | 2-19 | GEOS volume blocks, subject to GEOS BAM |
| 21 | 20 | Entirely reserved for LS-DOS GAT/HIT/directory metadata |
| 22-40 | 21-39 | GEOS volume blocks, subject to GEOS BAM |

The GEOS BAM marks every reserved block unavailable, including unused space
on track 1, all blocks occupied by the LS-DOS boot files, all LS-DOS
directory-cylinder metadata blocks, and any bad or absent physical sectors.
`BlkAlloc`, `FreeBlock`, `FindBAMBit`, and `NxtBlkAlloc` operate on this
logical GEOS BAM and never consult the LS-DOS GAT.

## 4. Directory and file representation

Use the existing GEOS filesystem above `ReadBlock` and `WriteBlock`:

* GEOS directory entries remain 30-byte entries with GEOS file type,
  application type, header block, and VLIR index fields.
* GEOS data blocks retain their two-byte link convention and 254-byte
  payload.
* Info blocks, VLIR index blocks, overlays, desktop files, desk accessories,
  and auto-exec files retain their GEOS formats.
* `GetDirHead` and `PutDirHead` read and update the GEOS directory header and
  BAM through the configured directory track.
* File lookup, allocation, deletion, chain following, and VLIR handling never
  call LS-DOS directory or allocation services.

The GEOS directory header and BAM are placed at fixed blocks on logical track
2 by the image builder. Their exact block numbers are constants in the
TRS-80 disk-driver profile, not values inferred from an LS-DOS directory
entry. The driver validates the signature, version, directory track, and
geometry before exposing the volume as a GEOS disk.

Directory/BAM updates are transactional at the service level: update the
in-memory copy, write changed metadata blocks, verify them when requested,
and only then publish the updated allocation state. A failed metadata write
returns the GEOS disk error and leaves the in-memory volume marked dirty;
it must not report a successful create/delete with stale BAM state.

## 5. Boot and LS-DOS compatibility

The image builder creates a valid LS-DOS system disk so the Model 4 ROM and
stage-1 boot code can locate `SYS0/SYS`. LS-DOS-visible files are limited to
the boot chain and any explicitly required recovery files:

* `BOOT/SYS` remains in the LS-DOS boot sectors.
* `SYS0/SYS` remains a valid LS-DOS `.CMD` file and loads stage 2.
* Stage 2 locates the GEOS image using a fixed image descriptor containing
  its starting logical GEOS block and block count, not an LS-DOS file search.
* After the GEOS disk driver is initialized, LS-DOS directory visibility is
  irrelevant to GEOS file operations.

The GEOS image may be stored in blocks marked allocated in the LS-DOS GAT,
but its internal files are described only by the GEOS directory/BAM. The
builder must reserve those physical blocks in both allocation systems so
that an LS-DOS repair or file-copy operation cannot overwrite the GEOS
volume. Runtime GEOS allocation must likewise exclude the boot image.

## 6. I/O and ABI behavior

`ReadBlock` and `WriteBlock` accept GEOS logical track/sector values and a
caller-visible 256-byte buffer. They:

1. validate drive, track, sector, buffer, and current GEOS disk state;
2. reject reserved or invalid blocks when the operation is an allocation
   or filesystem metadata operation;
3. translate the logical block using the table above;
4. perform the FDC transfer with interrupts and bank selection protected;
5. restore the caller-visible mapping and return the GEOS-standard result.

Raw block reads needed by boot or diagnostics may read reserved blocks, but
they use a separate internal entry point and are not exposed as a way for
applications to bypass the GEOS filesystem. Disk I/O is synchronous from the
GEOS caller's perspective and is never performed from an interrupt handler.
The interrupt path only records FDC completion, timeout, or error state for
the disk service to consume.

Controller errors such as record-not-found, CRC, lost data, write-protect,
timeout, and invalid media are mapped to the existing GEOS disk error
conventions. No LS-DOS SVC number or raw FDC status byte is exposed through
the GEOS ABI.

## 7. Initialization and media checks

`NewDisk`/`OpenDisk` performs the following checks before accepting the disk:

1. verify the Model 4 DD geometry and selected drive;
2. locate and validate the GEOS directory header on logical track 2;
3. validate the GEOS BAM size, reserved-block mask, and directory chain;
4. verify that the boot/system reservations do not overlap allocatable GEOS
   blocks;
5. load the directory and BAM into bank-0 disk state;
6. publish the GEOS disk as current only after all checks succeed.

`ChkDkGEOS` returns a failure result for an LS-DOS data disk, a disk with only
an LS-DOS directory, an unsupported geometry, a corrupt GEOS header/BAM, or
an overlap between reserved and allocatable blocks. It must not treat a
valid LS-DOS system disk as a valid GEOS disk without the GEOS metadata.

`SetGEOSDisk` changes the current GEOS volume only after flushing dirty
metadata and invalidating cached blocks. `ChangeDiskDevice` changes the
physical drive, not the GEOS filesystem format.

## 8. Validation

The disk builder and emulator tests shall verify:

* every GEOS logical block maps to the expected cylinder, head, and sector ID;
* sector interleave/skew is handled only by the physical adapter;
* track 1 boot reservations and physical cylinder 20 LS-DOS metadata are
  never returned by GEOS allocation;
* GEOS directory, BAM, VLIR, and 254-byte chains survive read/write cycles;
* failed writes leave dirty/error state and do not publish false success;
* a valid LS-DOS boot chain still starts stage 2;
* GEOS files remain usable even though they have no LS-DOS directory entry;
* bank selection and FDC completion restore the caller-visible mapping.

## 9. Resolved decisions from the boot/layout proposal

This specification resolves the former open questions in
`geos-lsdos-boot-and-disk-layout.md`:

* use the direct one-GEOS-block-to-one-LS-DOS-sector mapping above;
* use GEOS logical track 2 for GEOS directory/BAM metadata, leaving logical
  track 21 entirely reserved for LS-DOS metadata;
* keep the LS-DOS directory and GAT intact and separate from GEOS metadata;
* keep GEOS files out of the LS-DOS directory at runtime;
* locate the boot image by the stage-2 image descriptor, then use the GEOS
  directory for all application and desktop files;
* replace the resident LS-DOS filesystem access with the standalone GEOS
  disk driver after boot.
