# GEOS conversion memory model for the TRS-80 Model 4

## Status and design intent

This is the GEOS-side memory layout and bank-use contract for the standalone
Model 4 conversion. It uses
[`trs80-model4-device-usage.md`](trs80-model4-device-usage.md) as the
hardware reference and preserves the existing GEOS workspace and application
addresses where those fit the Model 4's common address space.

The target is 128K RAM, but the memory is not one flat 128K address range.
LS-DOS source shows a normal 64K bank 0 plus two selectable 32K banks in
`$8000-$FFFF`. GEOS must treat those banks as explicit storage spaces, not as
additional linear addresses. The conversion remains standalone; none of the
LS-DOS SVCs, drivers, memory ownership state, or disk structures are part of
the GEOS runtime ABI.

## 1. Model 4 address-space contract

| Logical range | Visibility | GEOS use |
|---|---|---|
| `$0000-$7FFF` | Common across bank selections | Reset/call vectors, GEOS low-memory ABI, kernel entry and bank manager, active stack, common code, application/overlay area, and small transfer buffers |
| `$8000-$FFFF`, bank 0 | Normal GEOS mapping | GEOS variables and buffers that retain their existing addresses; normal application execution and data |
| `$8000-$FFFF`, bank 1 | Selected alternate 32K | Backing storage for explicit RAM operations or banked data |
| `$8000-$FFFF`, bank 2 | Selected alternate 32K | Backing storage for explicit RAM operations or banked data |

Selecting bank 1 or 2 replaces the visible upper 32K; it does not add a
new pointer range. A pointer in that window is meaningful only with its
bank selected. The lower 32K must contain all code needed to enter and leave
a banked operation, the bank-selection gate, and any handler that could run
while an alternate bank is selected.

The standalone implementation shall default to bank 0. Bank switching is
centralized in the GEOS RAM services and must preserve the prior mapping,
register state, stack, and interrupt state. Interrupts must not execute code
or access state in a bank that has been switched out. For operations that
select an alternate bank, either defer/disable interrupts for the critical
mapping interval or provide an interrupt path guaranteed to execute and use
state in common memory; restore bank 0 before returning to ordinary GEOS
execution.

## 2. GEOS compatibility reservations

### Workspace and low-memory ABI

Keep the GEOS word-register workspace at its current low addresses:

| Reservation | Address | Rule |
|---|---:|---|
| `R0-R15` | `$02-$21` | Sixteen little-endian 16-bit GEOS registers; fixed ABI |
| Application-private zero page | Starts at `$80` | Available to application state as defined by the checked-out GEOS sources; not for hidden kernel state |
| Application RAM base | `$0400` | Existing GEOS symbol `APP_RAM`; retained as a starting reservation |
| geoWrite resident record | `$0400` | Existing application entry/load location described by `geos-calling-conventions.md` |
| geoWrite records 1-7 | `$3244` | Common-memory overlay load area; only one such overlay is resident at a time |
| geoWrite record 8 | `$0680` | Existing special record location; preserve unless the converted file format explicitly relocates it |

The RST 40 call gate and its dispatch structures must remain reachable in
common memory. Keep GEOS callback vectors as GEOS logical vectors; do not
replace them with Model 4 interrupt vectors. Call-gate entry must preserve
the service-specific GEOS register, workspace, and flag results defined by
the system-call specification.

### Existing GEOS system data

The checked-out GEOS symbol definitions include the following addresses:

| Symbol | Address | Conversion constraint |
|---|---:|---|
| `BACK_SCR_BASE` | `$6000` | Fits in common `$0000-$7FFF`; retain if screen-buffer size fits |
| `PRINTBASE` | `$7900` | Fits in common memory; confirm its extent does not cross `$8000` |
| `OS_VARS` | `$8000` | Keep in bank 0, or relocate the complete GEOS variable block consistently |
| `diskBlkBuf` | `$8000` | Bank-0 buffer in current symbols; avoid sharing its bytes with generic alternate-bank data |
| `fileHeader` | `$8100` | Bank-0 GEOS buffer |
| `curDirHead` | `$8200` | Bank-0 GEOS buffer |
| `fileTrScTab` | `$8300` | Bank-0 GEOS buffer |
| `dirEntryBuf` | `$8400` | Bank-0 GEOS buffer |

These are source GEOS addresses, not Model 4 hardware registers. Any GEOS
symbols above `$7FFF` that remain fixed must be treated as bank-0-only
addresses. Do not access them while bank 1 or 2 is selected. If a data block
must be visible in every bank, explicitly relocate it into common memory and
update all references consistently; do not silently reuse the same numeric
address in multiple banks for supposedly shared kernel state.

## 3. Banked storage and GEOS RAM services

Bank 0 is the canonical execution space and contains the existing GEOS system
variables and buffers in `$8000-$FFFF`. Banks 1 and 2 are optional backing
spaces. They may hold cached records, large temporary data, or other
non-current data, but applications may not treat their addresses as ordinary
GEOS pointers.

Implement `StashRAM`, `FetchRAM`, `SwapRAM`, `VerifyRAM`, and `DoRAMOp` as
the only GEOS-facing path to alternate-bank contents. A service should:

1. Validate the requested bank and address range against detected RAM.
2. Save the current bank and interrupt state.
3. Use a common-memory routine and stack while selecting the requested bank.
4. Transfer or operate on bounded data, using a common-memory buffer when
   the source/destination cannot remain mapped.
5. Restore the original bank and interrupt state on every normal return.

The LS-DOS source's `@BANK` distinguishes bank select, availability, and
in-use operations and programs the memory configuration through port `$84`.
Use it as evidence for Model 4 hardware behavior only; implement a GEOS-owned
manager rather than importing its SVC number or `BAR$`/`BUR$` interface.

Do not assume the bank count. Probe or otherwise validate it at startup; on a
64K-only machine, bank 0 is the only usable space and alternate-bank services
must report the GEOS-appropriate failure. The target request specifies 128K,
but a clean unavailable-bank result prevents a damaged or misconfigured
system from treating nonexistent memory as valid.

## 4. Code, overlays, stack, and transfer rules

The common `$0000-$7FFF` range is the invariant execution area. Keep the
following there:

* reset and RST 40 entry code, dispatcher, bank-manager code, and code needed
  to restore bank 0;
* the active stack and interrupt/NMI entry/exit code;
* the GEOS workspace and any GEOS callback or transfer buffer that must be
  reached regardless of selected bank;
* resident application code or overlay staging code that must execute during
  a bank transfer.

The original GEOS application organization may continue to use its
`$0400` resident load area and `$3244` common overlay area when the converted
link map confirms that their sizes and lifetimes do not overlap other
reservations. Switching banks is not itself an overlay loader: load records
into the documented GEOS overlay area, or define a separate bank-aware record
format and loader. Keep only one record in the common overlay slot at a time
unless the linker and loader establish otherwise.

All normal GEOS service entry, callback, and return paths operate with bank 0
selected. An alternate bank is transiently mapped only inside a guarded RAM
service. Do not return to a caller, invoke an application callback, or enable
an interrupt while an unexpected alternate bank remains selected.

## 5. Storage and device buffer ownership

Keep active GEOS disk headers, directory state, sector/track tables, and file
buffers in bank 0 unless a disk service explicitly stages them through the
RAM service layer. The Model 4 FDC reads and writes caller-supplied memory;
it has no GEOS-aware concept of a bank number. Therefore, a disk transfer
buffer must be visible in the selected bank throughout the transfer, and a
bank switch must not occur until the controller is idle and the buffer is no
longer in use.

The same rule applies to the serial mouse driver: UART receive state and
interrupt-visible state must live in common memory or bank 0, not disappear
when another bank is selected. GEOS device drivers own their buffers and
interrupt hooks; application code must not directly map memory or access
device ports.

## 6. Source mapping and limits

This model is based on:

* `generated-specs/trs80-model4-device-usage.md` for the Model 4 bank window,
  bank manager constraints, device behavior, and interrupt considerations.
* `geos-conversion.md` for the 128K standalone target and the requirement to
  retain GEOS functionality rather than run on LS-DOS.
* `generated-specs/geos-calling-conventions.md` for application record
  locations, workspace conventions, and overlay behavior.
* `geos/inc/geossym.inc` and `geos/inc/kernal.inc` for existing GEOS symbols
  including `APP_RAM`, screen/print areas, `OS_VARS`, and disk buffers.
* `geotech.txt` for the original GEOS workspace and memory-map semantics.

The Model 4 sources establish how LS-DOS detects and selects its RAM banks;
they do not specify GEOS' final Z80 linker map, total kernel size, stack
depth, overlay record sizes, or the exact memory required by the graphics
backend. The addresses above are compatibility reservations, not proof that
all existing GEOS objects fit simultaneously. Final linker placement must
check each object extent and fail on overlap, especially around `$6000`,
`$7900`, `$8000`, and the banked upper-memory boundary.
