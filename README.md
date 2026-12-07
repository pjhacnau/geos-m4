# GEOS Model 4 port

This directory is the standalone Z80 implementation of the GEOS conversion
target described by `../geos-conversion.md`. The original `../geos` source
tree is intentionally not modified; it remains the 6502 compatibility
reference.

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
`LD4-631.DSK`; its 16 `BOOT/SYS` sectors are retained byte-for-byte.

The DMK builder requires a 40-cylinder LS-DOS DMK boot source. It constructs
fresh formatted tracks and directory metadata instead of retaining the
template's other files or unallocated data. Set `BOOT_IMAGE` to use a
different compatible source.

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

* `make check` - static checks of the CMD, boot chain and GEOS volume.
* `make diskopentest` - boots copies with valid and invalid GEOS headers and
  checks the disk state and cached metadata.
* `make filetest` - boots sequential and VLIR fixture files, then checks
  `GetFile`/`LdFile`, header reads and multi-block payload loading.
* `make selftest` - boots a `DISK_SELFTEST` build in xtrs (see
  `.github/skills/xtrs-debugging`) and verifies a write/read round trip.
  Override the emulator with `XTRS=` and `XTRS_ROM=`.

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
