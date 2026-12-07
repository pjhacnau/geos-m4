# GEOS-M4 filesystem implementation

This document records the first standalone filesystem implementation above
the Model 4 block driver.

## Implemented services

`geos-m4/src/kernel/filesystem.asm` adds call-gate services 56-66:

| Service | Function |
|---:|---|
| 56 | `FindBAMBit` |
| 57 | `FreeBlock` |
| 58 | `BlkAlloc` |
| 59 | `NxtBlkAlloc` |
| 60-61 | Directory entry iteration |
| 62 | 16-byte padded-name lookup |
| 63-64 | Sequential 254-byte-chain read/write |
| 65 | Chain expansion into a track/sector table |
| 66 | Delete an entry and release its header/data chains |
| 70 | `GetFile`: find by the 16-byte padded name at `R6`, then load via `LdFile` |
| 71 | `LdFile`: load a sequential file or VLIR record 0 from an entry at `R9` |

The cached BAM uses five bytes per logical track, with one bit per sector.
`FindBAMBit` returns `A=0` for free and `A=1` for allocated. Allocation
starts at logical track 1 and therefore naturally skips the reserved blocks
written by the DMK builder. `Get1stDirEntry` and `GetNextDirEntry` follow the
GEOS two-byte directory-block link and copy entries into `FS_ENTRY`.

Sequential file services follow the GEOS two-byte block link and copy only the
254-byte payload, preserving the link bytes. `DeleteFile` releases the header
and data chains and writes the modified directory block.

`GetFile` calls the existing `FindFile` using the padded filename at `R6`.
`LdFile` copies the 32-byte directory entry pointed to by `R9` (or uses
`FS_ENTRY` when `R9` is zero), reads its header block to `FILE_HEADER`
(`FS_HEADER`, `$8D00`), and loads data to the load address in `R7` or the
header's start address at offset 71. A sequential file follows the entry's
data-chain pointer; a VLIR file reads its index block and loads record 0.
The entry remains at `FS_ENTRY` and is returned through `R5`; the header
remains in `FILE_HEADER`. This implementation loads data but does not transfer
control to the header's init vector or implement application/desk-accessory
launch policy.

`ReadFile` treats `R2=$FFFF` as “read to the end of the chain”; other lengths
must be satisfied exactly. It copies at most 254 payload bytes per sector,
detects premature chain termination and address wrap. `LdFile` additionally
restricts destinations to `$0400-$5FFF` and fails rather than crossing into
the back buffer or kernel areas. Sequential and VLIR data chains end with the
GEOS null link `$0000`.

## Bootstrap boundary

`CrossDeviceInit` calls `OpenDisk` before the self-tests and
`GEOSResetHandle`. A successful open caches the header and both BAM blocks
and sets `GEOS_DISK_STATE` to 1. An I/O or signature error leaves it at 0
and records the error in `GEOS_DISK_ERROR`; bootstrap continues.

The earlier suspected FDC handoff stall was a loader-memory collision:
the larger CMD image overwrote LBOOT's stack near `$4080` before transfer.
The image now loads only at `$7F40-$7F7F` and `$8000-$EFFF` (see
`geos-memory-map.md`), installs GEOS vectors only after transfer, and
validates CMD load ranges on every build.

The implementation does not yet provide full VLIR record insertion/deletion,
directory creation, transactional metadata flushing, or hardware FDC timing
validation. Those remain the next filesystem substage.

## Validation

`make -C geos-m4 clean all check` assembles the new call-gate services,
validates CMD load ranges and LS-DOS extents, and checks the GEOS signature,
geometry, reserved metadata blocks, directory terminator, and BAM free-block
count with `tools/check_geos_fs.py`. `make -C geos-m4 diskopentest` boots
copies with valid and invalid GEOS signatures, checks disk state and cached
blocks, and leaves the original image unchanged.
`make -C geos-m4 filetest` boots a fixture with two-block sequential data and
a VLIR record-0 chain; it checks filename lookup, header loading, the
cross-block copy, and both load destinations in xtrs.
