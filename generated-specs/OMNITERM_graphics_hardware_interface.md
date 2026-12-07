# OMNITERM.CMD graphics hardware interface

## Scope and evidence

`OMNITERM.CMD` is an LDOS/LS-DOS Model 4 program with execution address
`3000h`.  Its CMD file contains two filename records followed by load records
covering `3000h–7F1Ah`, with holes between some of the later data blocks.  The
load records are not one flat file image: the first 75 records are mostly
`252` bytes at successive addresses, followed by smaller and discontinuous
records near `77BCh–7F1Ah`.

The conclusions below are based on the address-aware load map, Z80 decoding of
the display-transition routines, `HiRes/ports.doc.txt`, and
`HiRes/GrafyxSolution.txt`.  The target specification in `geos-conversion.md`
requires the Radio Shack and Grafyx interfaces to be treated as identical and
specifically excludes the Radio Shack board's extra ports from the GEOS
implementation.

## File and record map

| Record | File range / address | Meaning |
|---|---|---|
| `05 09` | offsets `0000h` and `000Bh` | Two 9-byte filename/metadata records |
| `01 FE` | `3000h–76FFh`, normally in `252`-byte blocks | Main program and data |
| `01 DD` | `6C0Ch`, 219 bytes | Short load block within the main image |
| additional `01` records | `77BCh–7F1Ah` | Non-contiguous tables, data, and mutable state |
| `02 02 00 30` | offset `4FEAh` | Start address `3000h` |

There are no load records at the graphics I/O ports themselves; the file
contains program/data bytes loaded into RAM, not a graphics-board ROM image.

## HiRes board interface from the two documents

Both documents agree on the fundamental Model 4 interface:

| Port | Register | Access and meaning |
|---|---|---|
| `80h` (`128`) | X | Write the byte-column address |
| `81h` (`129`) | Y | Write the row address |
| `82h` (`130`) | graphics data | Read/write the packed 8-pixel byte |
| `83h` (`131`) | mode/status | Select display mode and address-counter behavior |

The graphics memory is `128 × 256` addressable bytes (`32 KiB`).  The normal
Model 4 visible area is `80 × 240` bytes, or `640 × 240` pixels.  The MSB of
the data byte is the leftmost pixel and the LSB is the rightmost pixel.  A
pixel operation therefore uses:

```asm
        out     (80h),a       ; X byte column = pixel_x / 8
        out     (81h),a       ; Y row
        in      a,(82h)       ; read packed pixels
        ; merge or replace the selected bit
        out     (82h),a       ; write packed pixels
```

For pixel `x`, the bit mask is `1 << (7 - (x MOD 8))`.  The board does not
address individual pixels through an I/O port.

### Port 83h behavior

The documents agree that bits 2–7 control automatic X/Y counter clocking:

* bits 2 and 3 select increment versus decrement for X and Y;
* bits 4 and 5 control X/Y clocking after reads;
* bits 6 and 7 control X/Y clocking after writes;
* a zero in the clock-control bit enables clocking and a one disables it.

They do **not** give identical descriptions for bits 0 and 1:

* `HiRes/ports.doc.txt` describes bit 0 as graphics screen on/off and bit 1
  as video-wait enable.
* `HiRes/GrafyxSolution.txt` describes bit 0 as graphics/alpha selection and
  bit 1 as 640×240 versus 512×192 selection.  It gives `FCh` for normal
  display, `FDh` for 640×240 with text overlay, and `FFh` for 640×240 with
  the text screen disabled.

This is a documentation conflict, not evidence that the X/Y/DATA port map is
different.  Treat the mode-byte values as board/firmware-specific until
verified on the target hardware or emulator.  Do not substitute `E0h` for
`83h`.

The board's address counters can cover off-screen RAM (`X=0..127`,
`Y=0..255`), while only `X=0..79`, `Y=0..239` is normally visible.  The
`ports.doc.txt` document also describes Radio Shack-specific extra ports:

| Port | Function |
|---|---|
| `8Ch` (`140`) | Horizontal display-memory scroll origin |
| `8Dh` (`141`) | Vertical display-memory scroll origin |
| `8Eh` (`142`) | Mixed text/graphics mode; `1` enables, `0` disables |

These ports affect the displayed window or text overlay, not X/Y addressing
through `80h/81h`.  They are outside the GEOS target contract in
`geos-conversion.md` and must not be required by the common backend.

## What OMNITERM actually executes

The binary contains no decoded or byte-aligned occurrences of:

* `OUT (80h),A`, `OUT (81h),A`, `OUT (82h),A`, or `OUT (83h),A`;
* `IN A,(82h)`;
* `OUT (8Ch),A`, `OUT (8Dh),A`, or `OUT (8Eh),A`.

Consequently, OMNITERM is not itself a direct pixel renderer using the
documented four-port interface.  It may rely on another resident module,
external display routines, or a separate memory/display mechanism, but this
binary alone does not identify such a component.

The relevant display transition at `3039h–3041h` is:

```asm
        ld      hl,0080h
        set     5,(hl)
        ld      a,(hl)        ; prior value with bit 5 set
        out     (0E0h),a
```

The corresponding transition at `4751h–4759h` is:

```asm
        ld      hl,0080h
        res     5,(hl)
        ld      a,(hl)        ; prior value with bit 5 cleared
        out     (0E0h),a
```

`E0h` is therefore an observed Model 4/LDOS display-control output used by
OMNITERM to select or leave a display state.  Neither HiRes document maps
`E0h` to the graphics board's X, Y, DATA, or mode registers.  The safest
interpretation is that it is a separate system display latch or control
interface.  The binary does not establish the exact signal name, polarity,
or relationship between `E0h` bit 5 and the board mode byte.

OMNITERM also accesses `E8h–EBh` in communication polling and transmit
routines, for example around `33D4h–33E7h`, `3927h–392Eh`, and
`6453h–645Bh`.  Those are serial/communication-device operations, not the
HiRes four-port interface.

The program uses RAM at `8000h` and nearby addresses for terminal buffers, but
its visible load image ends at `7F1Ah`.  Those buffer references are ordinary
memory operations and do not prove that the graphics board is memory-mapped
there.

## GEOS implementation boundary

For the common Model 4 GEOS graphics backend:

1. Use the configured four-port board base, normally `80h`; do not assume a
   different base without hardware evidence.
2. Write the byte column to `base+0`, the row to `base+1`, and packed pixel data
   to `base+2`.
3. Use `base+3` for the board mode byte and X/Y auto-clocking.
4. Keep visible coordinates within `X=0..79`, `Y=0..239`; use the larger
   `128 × 256` address space only deliberately.
5. Pack pixels MSB-first: the leftmost pixel in a byte is bit 7.
6. Resolve the bit-0/bit-1 mode-byte conflict against the selected board
   revision or emulator.  Do not assume the Radio Shack `8Ch–8Eh` extensions.
7. Treat OMNITERM's `OUT (E0h),A` display transition as separate until the
   Model 4 system-latch behavior is independently documented.

## Confidence and gaps

**Observed facts:** the CMD starts at `3000h`; it loads through `7F1Ah`; it
does not issue direct I/O to `80h–83h` or `8Ch–8Eh`; it writes values with bit
5 set/cleared to `E0h` at `3039h–3041h` and `4751h–4759h`; and it uses
`E8h–EBh` for communications.

**Strongly supported hardware facts:** `80h–83h` are the four-port X/Y/DATA
and mode interface; graphics data is an MSB-first packed byte; the addressable
RAM is `128 × 256` bytes and the normal Model 4 display is `640 × 240`.

**Unresolved:** whether OMNITERM calls a resident graphics driver, whether its
`E0h` writes select a system video latch or another board-specific function,
and which interpretation of port `83h` bits 0 and 1 applies to the installed
hardware.  A resident-module image, emulator trace, or hardware test is needed
to resolve those points.
