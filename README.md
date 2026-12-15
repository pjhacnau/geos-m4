# GEOS Model 4 port

This directory is a Z80 implementation of the GEOS conversion target described
by `../geos-conversion.md`. It is based on the original GEOS source tree
(https://github.com/mist64/geos) making heavy use of github copilot.

The port is organized around the generated specifications:

* `generated-specs/geos-conversion-memory-model.md`
* `generated-specs/geos-system-calls-trs80.md`
* `generated-specs/geos-cross-device-initialization.md`
* `generated-specs/geos-screen-graphics-setup.md`

## Current build

The first milestone builds a Z80 GEOS kernel CMD image and a DMK container.
The kernel contains the common-memory bootstrap, Model 4 RAM/bank setup,
interrupt vectors, RST 40 service dispatch, GEOS workspace initialization,
and graphics initialization entry points. Device and filesystem services are
added behind the same platform interfaces as their specifications are
implemented.

Build with:

```sh
make
```

The output is written to `build/`:

* `geos-m4.cmd` - standalone GEOS Z80 CMD image;
* `geos-m4.dmk` - bootable DMK: the LS-DOS boot track is kept and `SYS0/SYS`
  is replaced by the GEOS CMD (GAT, directory entry and sector CRCs updated),
  so LS-DOS `LBOOT` loads it and jumps to the `$B000` bootstrap.

`make check` parses the DMK the way `LBOOT` does and verifies extents, GAT,
load addresses and the transfer address. The image is 40-cylinder,
double-sided, with its directory on cylinder 20. The default boot source is
`disk/boot-template.dmk`; its 16 `BOOT/SYS` sectors are retained byte-for-byte
from `LD4-631.DSK`.

The included template is a 40-cylinder, double-sided DMK containing only
those boot sectors; all other sector data is zero and track gaps are freshly
formatted. It is a build input, not a standalone bootable system disk. The
builder creates fresh directory metadata and GEOS files. Set `BOOT_IMAGE` to
use a different compatible 40-cylinder LS-DOS DMK source.

## LS-DOS boot code and redistribution

The boot template and generated DMK contain the 16 sectors of
`BOOT/SYS` from `TRS80_LSDOS631L/LSDOS631L/LD4-631.DSK`, unchanged. The
ROM loads its boot sector; the LS-DOS loader then loads the GEOS kernel from
`SYS0/SYS`. GEOS does not use the LS-DOS filesystem at runtime. `DIR/SYS` is
newly generated disk metadata, not copied executable code. Other files and
unused data from the source disk are not copied.

The local `BOOT/SYS` differs from the disk in Tim Mann's
[LS-DOS 6.3.1H archive](https://www.tim-mann.org/trs80/ld4-631.zip) in ten
bytes of its SYSINFO sector; the other 15 sectors match. The archive carries
the following notice, reproduced in full. Its BASIC and MODELA/III exceptions
describe the upstream distribution; those files are not included here.

> LS-DOS 6.3.1 copyright permission statement
>
> Except as noted below, Roy Soltoff and/or William Schroeder hold
> copyright and/or distribution rights to the software and documentation
> in this ZIP archive.  Roy Soltoff and William Schroeder each
> individually grant free permission to everyone to download and use
> this software and documentation and to redistribute it to others,
> provided this notice is retained.  All other rights are reserved.
>
> This distribution is an exact image of the final version of LS-DOS
> sold by Misosys, version 6.3, level 1H.
>
> The Basic here is an enhanced version of Microsoft Model 4 Basic.  The
> enhancements are provided under the copyright permission statement
> above.  A complete Basic is provided instead of an enhancement patch
> as a convenience to users.  The original Basic, copyright Microsoft,
> is available on TRSDOS 6 disks from Tandy Software Replacement for $5,
> and was also bundled with every Model 4.
>
> The MODELA/III file here includes improved device driver and booting
> code written and copyrighted by Frank Durda IV.  He has given
> permission to retain that code in this free LS-DOS 6.3.1 distribution.
> MODELA/III also includes Microsoft Model III Basic, and it may or may
> not include portions of the Tandy device driver and booting code from
> the original Tandy MODELA/III file.  Again, a complete MODELA/III file
> is provided as a convenience to users.  The original Tandy version is
> available on TRSDOS 6 (and several other) disks from Tandy Software
> Replacement for $5, and was also bundled with every Model 4P.  A still
> newer version of MODELA/III with further improvements is available for
> sale from M.A.D. Software; contact Frank Durda IV for information.

## GEOS Fonts and redistribution

The BSW/9 font from the original GEOS system is included here. It was
extracted from https://github.com/mist64/geos. The original GEOS download at
https://cbmfiles.com/geos/index.php indicates that "The printer drivers and
fonts may also be freely passed around"; whether this covers this particular
source font is not completely clear. I am happy to replace it if requested.

The build uses two byte-for-byte data extracts in `resources/`, rather than
requiring a separate GEOS source checkout:

* `bsw9-font.bin` contains the bytes from the `.else` (original BSW/9) branch
  of `kernal/bswfont/bswfont.s`.
* `geos-patterns.bin` contains the 34 eight-byte patterns from
  `kernal/patterns/patterns.s`.

Both were extracted from the GEOS source at revision
`617efdc7191eda14eaf699d317e66d5bda68c039`. The font and pattern generators
turn these resources into `src/kernel/font.inc` and `patterns.inc`; the
graphics self-test uses the same resources. The font redistribution
qualification above still applies; no separate redistribution permission for
the patterns has been established here.

## Hardware scope

The initial runtime profile is `MODEL4`: 128K RAM, Model 4 bank switching,
and the common `$80-$83` high-resolution graphics interface. Model 3 and 4P
profile handling is kept in the bootstrap contract, but the first executable
image rejects profiles that do not satisfy the Model 4 memory contract.


## Disk layer and tests

`src/kernel/disk.asm` implements the GEOS block driver (see
`generated-specs/geos-disk-setup.md`). `build_dmk.py` creates directory
entries for `BOOT/SYS`, `DIR/SYS` and `SYS0/SYS` (the GEOS CMD), and creates
the GEOS header, BAM and directory on logical track 2.

The desktop starts with a volume folder icon. Press `Enter` or double-click it
to open the read-only folder window, which displays the volume name and the
free-block count reported by the cached BAM. Press `Escape` or the title-bar
`X` to return to the desktop; reopening preserves the current page and
selection. The folder is only a UI metaphor: the GEOS volume still has one
flat directory, with no nested directories. `N` and `P` move between pages
when more than six entries are present; they do not change a one-page listing.
Press `R` to reopen the disk and rebuild the current listing; arrow keys and
the mouse select entries. Before launching, the desktop rereads the directory
and compares the complete 32-byte entry with the cached selection, refusing
launch if it changed or disappeared.

File icons come from each file's GEOS information sector. The desktop validates
the sector link and 24-by-21 literal-bitmap header before caching the icon for
the current page. Missing, invalid or unreadable headers use a built-in
document icon; the status line distinguishes a read error from a fallback.
Refresh reloads the icons. As with directory entries, an unnoticed media swap
can leave the displayed icon stale until refresh. The demo files use a
project-created document icon.

Open a type-zero sequential file with `Enter` or a double-click to view it as
plain text. The built-in viewer uses this project's byte-count size field and
supports at most 254 bytes in one block; it is intended for the demo files,
not GEOS documents or arbitrary Commodore disk formats. Unsupported lengths
and chains, and disk read errors, are reported. Non-printable bytes are shown
as dots; CR and LF start new lines. Use `N`/`P` for viewer pages and `Enter`
or `Escape` to close it. The displayed bytes are cached until the viewer is
closed; as with launch, entry revalidation cannot detect every media swap.
In xtrs, use `Shift+Esc` for `Escape`.

With the folder open, press `M` or click `MENU [M]` for the read-only menu.
Choose `I` for file information or `R` to refresh; `Escape` cancels. `I` also
opens file information directly. The dialog shows the selected filename, GEOS
type and raw directory size field (type and size are hexadecimal). The image
builder records bytes in the size field, whereas original GEOS specifies blocks,
so its units are not assumed for arbitrary files.
It revalidates the directory entry before displaying it; an empty selection is
reported explicitly. Press `Enter` or `Escape`, or click, to close the dialog.
On the Model 4 keyboard, `Escape` is Shift+Break. These controls are a project
UI, not a claim of original deskTop compatibility.

BAM validation checks disk geometry, reserved GEOS blocks, the LS-DOS directory
cylinder, unused track records and invalid high bits. A malformed BAM leaves
directory browsing available but suppresses the free-block count; this is not
a complete allocation/file-chain consistency check. The directory-entry check
is not a unique disk fingerprint: a replacement disk with identical relevant
metadata and entry contents cannot be distinguished automatically.

* `make check` - static checks of the CMD, boot chain and GEOS volume.
* `make diskopentest` - boots copies with valid and invalid GEOS headers and
  checks the disk state and cached metadata.
* `make desktoppagingtest` - boots disposable images to check paging, selection
  restoration, folder open/close, icon pixels and fallback, live disk refresh,
  stale-launch refusal, directory errors and BAM validation/free-space
  reporting.
* `make viewertest` - checks the demo files, viewer paging, error handling and
  stale-entry refusal in xtrs.
* `make utiltest` - boots a `UTIL_SELFTEST` image and checks the memory,
  math and `PutDecimal` services through the `CALL $0040` gate.
* `make filetest` - boots sequential and VLIR fixture files, then checks
  `GetFile`/`LdFile`, header reads and multi-block payload loading.
* `make selftest` - boots a `DISK_SELFTEST` build in xtrs (see
  `.github/skills/xtrs-debugging`) and verifies a write/read round trip.
  Override the emulator with `XTRS=` and `XTRS_ROM=`.

`src/kernel/util.asm` implements services 77-88: `MoveData`, `FillRam`,
`i_MoveData`, `i_FillRam`, `BBMult`, `BMult`, `DMult`, `Ddiv`, `Ddec`,
`DShiftRight`, `PutDecimal` and `CallRoutine`. The math calls take zero-page
addresses in B (X) and C (Y); `DShiftRight`'s count is the value in C.
Because the gate consumes A, `PutDecimal`'s control byte is passed in B and
`CallRoutine`'s vector in BC. `Ddiv` leaves the remainder in R8 and returns
quotient `$FFFF` for a zero divisor. The utilities are only in the production
(loadable-desktop) kernel; the legacy in-kernel-desktop test builds have no
room and use the 77-service table.

`src/kernel/filesystem.asm` implements `GetFile` (service 70) and `LdFile`
(service 71). `GetFile` searches the 16-byte padded name at `R6`; `LdFile`
uses the directory entry at `R9` and loads sequential data or VLIR record 0
to `R7` or the file-header start address. Both leave the file header in
`FILE_HEADER`; application launch and overlay-record selection remain future
work.

## Interrupts

`src/kernel/interrupt.asm`: IM 1 RST 38h dispatcher (RTC tick -> `GeosTick`,
deferred work in `MainLoop`), NMI stub at `$0066`, and service 15 `GetTick`.
`make selftest` also builds with `-DINT_SELFTEST` to verify register
preservation, tick advance and deferred work in xtrs.

## Graphics

`src/kernel/graphics.asm`: 640x240 backend plus logical 320x200 primitives
(services 16-25). Accumulator/pen arguments are passed in B. `make selftest`
compares the readback screen with `tools/gfx_model.py`.

`src/kernel/screen.asm` provides `GetScanLine`, rectangle imprint/recovery,
and whole-screen save/recovery. The front and back stores are 40-byte by
200-row logical buffers at `$9000` and `$6000`; the framebuffer backend
expands their pixels onto the 640x240 display. `src/kernel/bitmap.asm`
implements GEOS packet-decoded `BitmapUp`, clipping, and inline rectangle and
bitmap calls (services 39-51). The graphics self-test covers scanline access,
imprint/recovery, compressed bitmap runs, clipping, and inline `i_BitmapUp`.

`src/kernel/sprites.asm` implements eight software sprite slots (services
52-55), with 24x21 native-pixel, one-bit images, transparent zero bits,
screen-edge clipping, and saved-background restoration. Sprite compositing is
integrated with mouse pointer show/hide. The self-test checks a bottom-right
edge pixel and verifies that disabling the sprite restores the original byte.

The callback-based `BitOtherClip` path and whole-screen save/recovery still
need dedicated emulator tests. Sprite overlap/movement and invalid-index
behavior have not yet had focused emulator coverage.

## Keyboard

`src/kernel/keyboard.asm`: matrix scanner (from the RTC interrupt), translator,
15-key queue, `GetNextChar` service and `MainLoop` `keyVector` dispatch. The
`-DKBD_SELFTEST` build (part of `make selftest`) injects matrix samples and checks
the codes, repeat and queue capacity.

## Mouse
`src/kernel/mouse.asm`: Microsoft serial mouse on the UART (IRQ mask bit 5),
event queue, GEOS mouse services 26-31 and a software pointer. Coordinates are
logical 320x200. `make selftest` drives it through an xtrs `-serial` pty.

## Text and fonts

`src/kernel/text.asm` implements GEOS text services 32-38, using the BSW/9
system font in `src/kernel/font.inc`. Glyphs, text styles, clipping, and string
control codes use the logical 320x200 coordinate space and the graphics
backend's 640x240 mapping. Underline, reverse, bold, and italic render; outline
state is accepted but not drawn. `make selftest` checks text rendering,
clipping, style combinations, string controls, and font metrics against the
Python screen model.
