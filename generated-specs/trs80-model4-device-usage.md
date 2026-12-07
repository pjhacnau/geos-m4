# TRS-80 Model 4 device and memory reference for GEOS

## Scope and evidence

This specification extracts the Model 4 hardware-facing behavior used by the
LS-DOS 6.3.1L source. LS-DOS is a reference implementation, not a runtime
dependency: `geos-conversion.md` calls for a standalone GEOS image. Preserve
the hardware interface and relevant behavior, but do not depend on LS-DOS
SVCs, DCBs, resident drivers, or disk formats.

Primary source files are `TRS80_LSDOS631L/LSDOS631L/lsdos631/lowcore.asm`,
`sysinit4.asm`, `clocks.asm`, `kidvr.asm`, `iodvr.asm`, `fdcdvr.asm`, and
`utils/com.asm`. Symbols and behaviors below are attributed to these files;
where the source does not establish a hardware detail, it is identified as
unresolved.

## 1. Memory and 128K bank switching

### Hardware model

LS-DOS distinguishes bank 0 from banks 1 and 2. Bank 0 is the normal 64K
address space; when extended memory is detected, banks 1 and 2 provide two
additional 32K regions selected into the `$8000-$FFFF` window. The lower
`$0000-$7FFF` region remains the common execution area while those upper
regions are selected. Thus the 128K configuration is 64K + 32K + 32K, not
four interchangeable 32K banks.

`sysinit4.asm` probes for alternate RAM and initializes `BAR$`/`BUR$` for
either the 64K-only configuration or banks 0-2. `clocks.asm` implements
`@BANK`, which accepts bank numbers 0-2, checks availability and stack
placement, updates the memory configuration image (`OPREG$`), and writes the
Model 4 memory-management port `$84`. The low-core bank state is held in
`LBANK$`; `BAR$` and `BUR$` track available and in-use banks. Treat those
fields as LS-DOS bookkeeping, not as a required GEOS ABI.

Bank selection is not an ordinary pointer operation. A pointer in the
`$8000-$FFFF` window refers to whichever bank is currently selected. The
bank-switch routine must be callable from the common lower region, and a
stack used across a switch must remain below `$8000`. The LS-DOS routine
rejects a stack in the upper window and offers a bank-select-and-transfer
form; its exact SVC interface is OS-specific.

### GEOS requirements

Use bank 0 as the normal GEOS execution and data space. Keep the reset/call
gate, bank manager, interrupt-critical code, and active stack in common
memory below `$8000`. Banks 1 and 2 are backing stores for data or overlays
that are accessed through explicit copy/swap operations. Before returning to
normal GEOS code or enabling an interrupt, restore bank 0. Never retain a
plain 16-bit pointer into an alternate bank after switching away from it.

The Model 4 hardware mapping is separate from GEOS' `StashRAM`/`FetchRAM`/
`SwapRAM`/`DoRAMOp` contracts. Implement those services on top of one
centralized bank manager; do not let callers or device drivers write `$84`
directly. `geos-conversion.md` requires standalone operation, so the LS-DOS
`@BANK` SVC is a reference for the mechanism, not the call interface.

## 2. Keyboard

### Matrix and scan

The keyboard is read through memory-mapped row addresses, not through the
serial or floppy I/O ports. `kidvr.asm` scans eight addresses at bit-stepped
intervals; the final row at `$F480` also carries the shift/control state:

| Address | LS-DOS use |
|---|---|
| `$F401`, `$F402`, `$F404`, `$F408`, `$F410`, `$F420`, `$F440` | First seven matrix rows |
| `$F480` | Eighth matrix row and shift/control modifier state |

`KISCAN` reads the rows, compares them with a saved matrix image, identifies
new key presses, and converts the matrix position to a character or special
key. `SHIFT` is read separately; the driver handles shift, control, caps
lock, clear, break, arrows, enter, and F1-F3. The exact character conversion
tables are in `kidvr.asm` (`KBTBL` and `SPCLTB`).

Before reading keyboard or video RAM addresses, LS-DOS calls
`ENADIS_DO_RAM` to select the normal RAM mapping and preserve/restore the
prior mapping. GEOS should use a matching protected access path rather than
assuming that `$F4xx` always exposes the keyboard.

### Queue and input behavior

The LS-DOS driver keeps a type-ahead ring buffer at `$FF80`, with separate
on/off, put, and get positions and capacity for up to 80 characters. Its
type-ahead task scans in the background. `@KEY` checks the queue and then
scans the physical matrix if the queue is empty. `@CTL` function 3 clears
the queue; function 255 copies the raw eight-row matrix image to the caller's
buffer.

The conversion should provide its own GEOS input queue and event processing.
Map the resulting key events to GEOS `GetNextChar`, `GetString`, and
`keyVector`; do not expose LS-DOS' `$FF80` buffer or its `@CTL` values as
GEOS interfaces. The source's key codes include carriage return `$0D`,
line feed `$0A`, and break `$80`; translate special keys deliberately rather
than assuming the C64 keyboard matrix layout.

## 3. Serial port

`utils/com.asm` defines the Model 4 RS-232/UART I/O ports:

| Port | LS-DOS symbol | Access/use |
|---|---|---|
| `$E8` | `MASRES` / `MODSTAT` | UART reset and modem status |
| `$E9` | `BAUDSET` | Baud-rate generator |
| `$EA` | `UARTCTL` / `UARTST` | UART control and status |
| `$EB` | `DATAREG` | Receive/transmit data |
| `$E0` | `@WRINT` | Write receive-interrupt mask |

The COM driver initializes the UART and baud generator, polls transmitter
readiness for output, and receives characters using a receive interrupt.
Its default control image is `$A5` (documented in the source as 7E1), its
default baud setting is `$55` (300 baud), and `LBSETCOM` lists supported
rates from 50 through 19,200 baud. The receive path handles Return, Pause,
and the configured break character specially.

`COM/DVR` is a dynamically installed LS-DOS driver, not part of the GEOS
low-core keyboard/video/floppy driver set. The GEOS target specifies a
two-button serial mouse (`geos-conversion.md` and
`generated-specs/MOUSE_driver_spec.md`), so the GEOS serial/mouse implementation
must own the UART configuration and receive path while active. Do not install
or assume the LS-DOS COM driver, and coordinate baud rate, UART format,
interrupt ownership, and transmit use with the mouse protocol.

The source establishes the port addresses and LS-DOS usage, but does not
establish that every Model 4 serial adapter has identical electrical
signaling or that the mouse can share the UART with a terminal connection.

## 4. Floppy disk access

### Controller ports and primitive request

`fdcdvr.asm` provides the low-level floppy controller interface:

| Port | Symbol | Access |
|---|---|---|
| `$F0` | `FDCADR` / `FDCSTAT` | Write command / read status |
| `$F1` | `TRKREG` | Read or write track register |
| `$F2` | `SECREG` | Read or write sector register |
| `$F3` | `DATREG` | Read or write data |
| `$F4` | `DSELCT` | Drive selection/control |
| `$E4` | `WRNMIPORT` | NMI mask used by write handling |

The driver entry contract is `HL` = buffer address, `D` = track,
`E` = sector, `C` = drive, and `B` = primitive command. The source
selects the drive, positions the head, sets the sector/track registers,
issues controller commands, transfers data, checks status, and retries
selected errors. Reads use block input (`INI`); writes use block output and
the NMI mask/timeout path. Status handling distinguishes conditions such as
lost data, CRC, and record-not-found, and can retry using the alternate
density.

The source identifies an FDC register interface but does not establish the
controller chip model. Do not hard-code a controller part number based only
on these assembly files.

### Drive geometry and format boundary

`lowcore.asm` defines drive-control-table entries for the floppy driver.
The default entries include a last track value of 39 and 17 sectors per
track (a 40-track layout); density, side, and allocation parameters are
packed into other DCT fields. These are LS-DOS defaults, not a definition of
the GEOS disk format.

`geos-conversion.md` instead calls for a 5.25-inch, double-sided 360K image.
That target's track geometry must be configured and verified separately;
do not carry the source's 40-track defaults into the GEOS disk driver without
reconciling them. Keep the raw controller transfer layer distinct from GEOS
block allocation, directory, file-header, and VLIR semantics. The standalone
GEOS image must not depend on LS-DOS file-system SVCs or its on-disk format.

## 5. Interrupt and integration constraints

`sysinit4.asm` selects interrupt mode 1 and initializes Model 4 I/O state.
The system interrupt path is associated with `RST 38h`; the floppy driver's
write path also uses NMI handling. The serial driver installs a receive
interrupt handler and changes the write-interrupt mask through `$E0`.

The GEOS port needs a single owner for interrupt vectors, memory mapping,
and device masks. Preserve the active bank on interrupt entry and return;
do not run a handler from a bank that may have been switched out. Keep
bank-switching critical sections short, prevent interrupts from observing a
partially switched mapping, and restore the caller's mapping before resuming
GEOS. The exact timer cadence and interrupt-mask policy require separate
target implementation and validation.

## Source references

* `TRS80_LSDOS631L/LSDOS631L/lsdos631/lowcore.asm` — low-core assignments,
  device-control tables, default floppy geometry, and driver inclusion.
* `TRS80_LSDOS631L/LSDOS631L/lsdos631/sysinit4.asm` — memory probe, bank
  availability initialization, interrupt mode, and I/O initialization.
* `TRS80_LSDOS631L/LSDOS631L/lsdos631/clocks.asm` — `@BANK`,
  `$84` memory configuration, keyboard/video RAM mapping, and timer work.
* `TRS80_LSDOS631L/LSDOS631L/lsdos631/kidvr.asm` and `iodvr.asm` — keyboard
  matrix, type-ahead, character conversion, and device input path.
* `TRS80_LSDOS631L/LSDOS631L/lsdos631/fdcdvr.asm` — floppy controller ports,
  primitive request contract, data transfer, retries, and NMI write path.
* `TRS80_LSDOS631L/LSDOS631L/lsdos631/utils/com.asm` and
  `libcmds/lbsetcom.asm` — serial ports, interrupt-driven receive, defaults,
  and baud-rate choices.
* `geos-conversion.md` — standalone target, 128K RAM, serial mouse, and 360K
  disk-image requirements.
