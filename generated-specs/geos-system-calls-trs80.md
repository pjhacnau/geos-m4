# GEOS System-Call Specification for the TRS-80 Model 4

## Status and scope

This specification defines the system-call ABI for the GEOS conversion to the
TRS-80 Model 4. It preserves the observable GEOS API used by applications,
including the `R0`-`R15` workspace registers, global callback vectors,
descriptor formats, inline-data calls, and service-specific result
conventions. The implementation is new Z80 code; it is not required to
preserve the C64 kernel's internal implementation.

The target is a Model 4 with 128K RAM and a supported high-resolution graphics
card. Disk, keyboard, mouse, serial, banking, and interrupt implementations
are platform services behind this interface. The initial system is standalone
and does not require LSDOS to remain resident.

Source authority:

* `geos/inc/jumptab.inc` is the authoritative service order and compatibility
  list.
* `generated-specs/geos-calling-conventions.md` describes the existing
  application-facing 6502 conventions.
* `geotech.txt` and the GEOS Programmer's Reference Guide define individual
  call contracts.
* `geos-conversion.md` defines the conversion constraints, including use of
  `RST 40` and reuse of the GEOS call set.

Where an old GEOS description conflicts with an application or the checked-out
kernel sources, the checked-out GEOS version is authoritative.

## 1. Compatibility goals

The TRS-80 kernel shall:

1. Provide every non-optional service in the base portion of
   `geos/inc/jumptab.inc` with the same name, argument meaning, side effects,
   and result convention.
2. Keep the GEOS workspace layout and little-endian word representation.
3. Keep application descriptors and callback vectors binary-compatible at the
   GEOS data-structure level.
4. Preserve the distinction between ordinary calls and `i_` inline-data calls.
5. Preserve service-specific error signaling. A caller must not need a new
   generic error protocol merely because the processor changed.
6. Permit the implementation to use Z80 registers, bank switching, and TRS-80
   hardware internally, provided those details are not visible through the
   GEOS ABI.

The GEOS API is the compatibility boundary. TRS-80 SVC numbers, interrupt
vectors, UART ports, video addresses, and bank-register values are
implementation details unless exposed by a documented GEOS service.

## 2. Memory and workspace ABI

### 2.1 GEOS workspace

The kernel reserves a permanently addressable low-memory workspace containing
the standard GEOS symbols. The first 32 bytes are sixteen little-endian word
registers:

| Symbol | Address | Bytes |
|---|---:|---|
| `R0` | `$02` | `R0L=$02`, `R0H=$03` |
| `R1` | `$04` | `R1L=$04`, `R1H=$05` |
| ... | ... | ... |
| `R15` | `$20` | `R15L=$20`, `R15H=$21` |

The exact addresses shall continue to come from the converted GEOS symbol
definitions. The table above is the compatibility layout, not a suggestion to
move these registers into the Z80 stack or a banked page.

Application-private persistent zero-page state begins at the existing
application-private boundary (normally `$80` in the C64 source). The TRS-80
kernel must not use application-private locations for hidden kernel state.

### 2.2 Z80 register mapping

The call gate presents the following compatibility mapping at service entry:

| GEOS concept | Z80 entry representation |
|---|---|
| Accumulator `A` | Z80 `A` |
| Index `X` | Z80 `B` |
| Index `Y` | Z80 `C` |
| GEOS word registers | Fixed `R0`-`R15` workspace |
| 6502 stack return state | Z80 call-gate return frame |
| Carry and zero results | Z80 `F` (`C` and `Z` preserved when specified) |

The mapping of `X` and `Y` is an implementation convention for translated
code and service shims. A service may use all Z80 registers internally.
Unless a particular service documents preservation, callers must assume that
`AF`, `BC`, `DE`, `HL`, `IX`, `IY`, and scratch workspace are clobbered.
Arguments that must survive a call must be saved in the documented workspace
or reloaded.

### 2.3 Addressing and banking

Pointers passed through `R0`-`R15` are 16-bit GEOS logical addresses. In the
initial Model 4 implementation, all pointers visible to a service must be
valid in the currently selected address space. A banked object must not be
passed as a raw pointer unless that service explicitly defines the bank and
selection lifetime.

The kernel may temporarily switch banks while servicing a call, but it must
restore the caller-visible bank selection before returning unless the service
contract explicitly changes it. Interrupt handlers must use the kernel's
bank-save mechanism and must never return with an application bank selected by
accident.

## 3. RST 40 call gate

### 3.1 Calling sequence

Every translated GEOS system call is entered through the Model 4 GEOS call
gate:

```asm
        ; GEOS arguments are prepared in R0-R15 and documented registers.
        ld      a,GEOS_SVC_<name>
        rst     40h
        ; service-specific result is now available
```

`RST 40h` is the platform call entry required by `geos-conversion.md`.
`GEOS_SVC_<name>` is the internal selector assigned from the ordered service
list in `geos/inc/jumptab.inc`; selectors are not GEOS application data and
must not be confused with LSDOS SVC numbers.

The gate shall:

1. Save the caller return address and any machine state needed by the
   dispatcher.
2. Decode the selector in `A`.
3. Dispatch to the converted implementation or compatibility shim.
4. Restore the caller-visible bank and interrupt state.
5. Return with the service's documented registers, flags, workspace values,
   and callback state.

The selector is consumed by the gate. Services that require the GEOS
accumulator as an input shall receive that value through the service's
documented workspace/register argument or through a generated wrapper that
saves the value before loading the selector. A service must never interpret
the selector as an application argument.

### 3.2 Selector table

Selectors are assigned consecutively, starting at zero, in the exact order of
the base jump table in `geos/inc/jumptab.inc`. The generated Z80 include file
shall define both names and values, for example:

```asm
GEOS_SVC_InterruptMain   EQU 0
GEOS_SVC_InitProcesses   EQU 1
GEOS_SVC_RestartProcess  EQU 2
; ...
```

The selector include must be generated or checked against the source jump
table so that inserting a service cannot silently renumber an existing
service. If stable external selectors are required later, append new services
or introduce an explicit versioned table rather than reordering this one.

The original C64 addresses (`$C100`, `$C103`, ...) are link-time addresses for
the 6502 kernel and are not TRS-80 call-gate addresses. They remain useful as
the source ordering and compatibility reference only.

### 3.3 Unknown services

An unimplemented or unknown selector shall fail explicitly. The initial
implementation should return the GEOS-equivalent unsupported/error result and
set the documented failure flags; it must not return success-shaped zeros or
silently jump through an arbitrary address.

Optional GEOS 128 and Wheels-only services shall be identified in the selector
include and either implemented, rejected with an explicit unsupported result,
or excluded from the target profile at link time. Base GEOS selectors must not
be repurposed for optional services.

## 4. Result, error, and re-entrancy rules

### 4.1 Service-specific results

There is no universal GEOS return type. The conversion shall preserve the
individual contract:

* values may be returned in `A`, `X`/`Y` compatibility registers, `R0`-`R15`,
  or documented global variables;
* some calls signal success or failure with `Z` or `C`;
* file and printer operations may report an error in the compatibility `X`
  register;
* `GetNextChar` returns `$00` in `A` when the keyboard queue is empty;
* `ChkDkGEOS` uses its documented combination of `Z`, `A`, and `isGEOS`;
* a callback or vector may be the result of an asynchronous operation.

The wrapper or caller must test the result immediately after the call when
the contract requires flags or volatile registers. The dispatcher must not
normalize all failures into one invented status code.

### 4.2 Interrupt state

Calls that manipulate the display, disk, bank registers, or shared vectors
must use kernel critical sections. The implementation shall preserve the
caller-visible interrupt enable state unless the service explicitly documents
otherwise.

An interrupt handler may call only services marked interrupt-safe. In
particular, it must not call disk allocation, dialog, overlay loading, or
blocking input services. Keyboard and mouse interrupt paths shall enqueue
state for `MainLoop` or a process routine to consume.

### 4.3 Callbacks and vectors

Callback vectors remain two-byte addresses in the GEOS workspace. Important
vectors include `appMain`, `mouseVector`, `keyVector`, `inputVector`,
`mouseFaultVec`, `otherPressVec`, `StringFaultVec`, and `RecoverVector`.

A callback:

* is entered with shared GEOS state populated, not with a new stack-based
  argument format;
* may use the documented workspace and application-private state;
* must return through the normal Z80 callback return path;
* must not assume that an interrupted caller's Z80 registers are available;
* must restore or clear the vector when its operation ends.

The kernel owns the actual TRS-80 interrupt vectors. GEOS callback vectors are
logical dispatch targets and must not be confused with the Model 4 interrupt
table.

## 5. Inline-data calls

The following services have `i_` forms:

`i_Rectangle`, `i_FrameRectangle`, `i_RecoverRectangle`,
`i_GraphicsString`, `i_BitmapUp`, `i_PutString`, `i_FillRam`,
`i_MoveData`, and `i_ImprintRectangle`.

Their call sequence is:

```asm
        ld      a,GEOS_SVC_i_GraphicsString
        rst     40h
        ; inline GEOS command/data bytes follow according to the call format
```

The converted gate must preserve the inline-data contract. It shall recover
the caller's post-data return address, expose it to the service as the
equivalent of GEOS `returnAddress`, and return execution after the inline
table. An ordinary `RET` from the implementation is not sufficient if it
would return to the first inline byte.

Inline data is part of the call ABI. It must not be relocated, bank-switched
away, or interpreted as Z80 instructions by the dispatcher. Length and
descriptor formats remain those defined by the original GEOS service.

## 6. Timed processes

`InitProcesses` receives a table of `(routine address, divisor)` word pairs
through the documented GEOS arguments and an entry count in `A`. Process
routines are selected and controlled by `RestartProcess`, `EnableProcess`,
`BlockProcess`, `UnblockProcess`, `FreezeProcess`, and `UnfreezeProcess`.

The TRS-80 scheduler shall:

* invoke process callbacks with the GEOS shared state available;
* preserve the callback's return protocol;
* prevent a process from running concurrently with itself;
* avoid running process code while the corresponding application overlay is
  absent;
* make blocking and freezing observable with the same semantics as GEOS.

Process timing may use the Model 4 timer or interrupt cadence. Exact tick
frequency is platform-specific unless an application-visible GEOS contract
defines it.

## 7. Base service catalog

The following names and order are the required base compatibility surface.
The authoritative argument and result contracts are the GEOS documentation
and the checked-out application usage; this catalog prevents omission during
implementation.

### 7.1 Processes and graphics

`InterruptMain`, `InitProcesses`, `RestartProcess`, `EnableProcess`,
`BlockProcess`, `UnblockProcess`, `FreezeProcess`, `UnfreezeProcess`,
`HorizontalLine`, `InvertLine`, `RecoverLine`, `VerticalLine`, `Rectangle`,
`FrameRectangle`, `InvertRectangle`, `RecoverRectangle`, `DrawLine`,
`DrawPoint`, `GraphicsString`, `SetPattern`, `GetScanLine`, `TestPoint`,
`BitmapUp`, `PutChar`, `PutString`, `UseSystemFont`, `StartMouseMode`,
`DoMenu`, `RecoverMenu`, `RecoverAllMenus`, `DoIcons`.

Graphics calls operate on the logical GEOS graphics surface. The Model 4
graphics backend shall translate coordinates, raster operations, patterns,
bitmaps, and clipping to the selected high-resolution card without exposing
card-specific addresses to applications.

### 7.2 Arithmetic, memory, and utility services

`DShiftLeft`, `BBMult`, `BMult`, `DMult`, `Ddiv`, `DSdiv`, `Dabs`, `Dnegate`,
`Ddec`, `ClearRam`, `FillRam`, `MoveData`, `InitRam`, `PutDecimal`,
`GetRandom`, `MouseUp`, `MouseOff`, `DoPreviousMenu`, `ReDoMenu`,
`GetSerialNumber`, `Sleep`, and `ClearMouseMode`.

These calls preserve GEOS operand widths, signedness, carry behavior, and
workspace usage. Z80 arithmetic is an implementation detail; changing a
6502-width operation to a native 16-bit operation is not valid unless the
documented GEOS result is identical.

### 7.3 Inline and text services

`i_Rectangle`, `i_FrameRectangle`, `i_RecoverRectangle`,
`i_GraphicsString`, `i_BitmapUp`, `i_PutString`, `GetRealSize`,
`i_FillRam`, `i_MoveData`, `GetString`, `GotoFirstMenu`, `InitTextPrompt`,
`MainLoop`, `DrawSprite`, `GetCharWidth`, `LoadCharSet`, `PosSprite`,
`EnablSprite`, `DisablSprite`, and `CallRoutine`.

`GetString` remains asynchronous. It installs or uses `keyVector`, returns
after input setup, and completes through the documented callback path.
`MainLoop` is the normal event dispatcher and must service keyboard, mouse,
timed processes, display recovery, and pending callbacks.

### 7.4 Disk, file, application, and desktop services

`CalcBlksFree`, `ChkDkGEOS`, `NewDisk`, `GetBlock`, `PutBlock`,
`SetGEOSDisk`, `SaveFile`, `SetGDirEntry`, `BldGDirEntry`, `GetFreeDirBlk`,
`WriteFile`, `BlkAlloc`, `ReadFile`, `SmallPutChar`, `FollowChain`,
`GetFile`, `FindFile`, `CRC`, `LdFile`, `EnterTurbo`, `LdDeskAcc`,
`ReadBlock`, `LdApplic`, `WriteBlock`, `VerWriteBlock`, `FreeFile`,
`GetFHdrInfo`, `EnterDeskTop`, `StartAppl`, `ExitTurbo`, `PurgeTurbo`,
`DeleteFile`, `FindFTypes`, `RstrAppl`, `ToBASIC`, `FastDelFile`,
`GetDirHead`, `PutDirHead`, `NxtBlkAlloc`.

The initial standalone target may implement these over a GEOS disk format and
the Model 4 floppy controller rather than over LSDOS. Calls must nevertheless
retain GEOS track/sector, directory, file-header, VLIR, overlay, and error
semantics. `EnterDeskTop` is the normal application termination path; an
application must not use an arbitrary `RET` to leave the system.

### 7.5 Dialog, string, device, and RAM services

`ImprintRectangle`, `i_ImprintRectangle`, `DoDlgBox`, `RenameFile`,
`InitForIO`, `DoneWithIO`, `DShiftRight`, `CopyString`, `CopyFString`,
`CmpString`, `CmpFString`, `FirstInit`, `OpenRecordFile`,
`CloseRecordFile`, `NextRecord`, `PreviousRecord`, `PointRecord`,
`DeleteRecord`, `InsertRecord`, `AppendRecord`, `ReadRecord`, `WriteRecord`,
`SetNextFree`, `UpdateRecordFile`, `GetPtrCurDkNm`, `PromptOn`, `PromptOff`,
`OpenDisk`, `DoInlineReturn`, `GetNextChar`, `BitmapClip`, `FindBAMBit`,
`SetDevice`, `IsMseInRegion`, `ReadByte`, `FreeBlock`, `ChangeDiskDevice`,
`RstrFrmDialogue`, `Panic`, `BitOtherClip`, `StashRAM`, `FetchRAM`,
`SwapRAM`, `VerifyRAM`, and `DoRAMOp`.

`DoDlgBox` and menu/icon services remain descriptor- and callback-driven.
`DoInlineReturn` is the common return helper for inline services. `StashRAM`,
`FetchRAM`, `SwapRAM`, `VerifyRAM`, and `DoRAMOp` are the approved interface
for operations involving non-current RAM; they must coordinate with the
Model 4 bank manager rather than directly changing a bank register behind the
kernel's back.

## 8. Optional service profiles

The jump table also identifies services that were only present in later GEOS
variants:

* GEOS 128: `TempHideMouse`, `SetMsePic`, `SetNewMode`, `NormalizeX`,
  `MoveBData`, `SwapBData`, `VerifyBData`, `DoBOp`, `AccessCache`,
  `HideOnlyMouse`, `SetColorMode`, `ColorCard`, `ColorRectangle`.
* Wheels: `InitMachine`, `GEOSOptimize`, `DEFOptimize`, `DoOptimize`,
  `NFindFTypes`, `ReadXYPot`, `MainIRQ`, `ColorRectangle_W`,
  `i_ColorRectangle`, `SaveColor`, `RstrColor`, and `ConvToCards`.

The Model 4 base profile shall not claim these calls unless their semantics
are implemented. A future profile may implement them using Model 4 banking
and graphics, but it must retain the original selector names and contracts.

## 9. Device-specific boundaries

### Keyboard

Keyboard input is represented through the GEOS queue and `GetNextChar`,
`GetString`, `keyVector`, and `MainLoop`. The keyboard driver may use a TRS-80
interrupt or polling implementation, but applications must not depend on raw
keyboard matrix addresses.

### Mouse

Mouse state is represented through GEOS mouse state, vectors, and
`StartMouseMode`/`ClearMouseMode`/`MouseOff`/`MouseUp`. The Model 4 serial mouse
driver described by `generated-specs/MOUSE_driver_spec.md` owns the UART and
interrupt hook. GEOS code consumes the logical position and button results;
it must not issue UART I/O directly.

### Disk

Disk services own controller access, buffering, allocation, and GEOS disk
structures. LSDOS source and hardware descriptions may be used as evidence for
the controller and interrupt implementation, but LSDOS SVC numbers are not
part of this GEOS ABI.

### Display and sound

Graphics services own the high-resolution card. Sound-related behavior is
exposed only through the GEOS service that defines it; no application may
assume a C64 SID register exists. Unsupported C64-only effects must fail
explicitly or degrade according to a documented GEOS-compatible result.

## 10. Versioning and validation

The implementation shall provide:

1. A generated selector include checked against `geos/inc/jumptab.inc`.
2. A call-gate unit test for selector dispatch, unknown-service failure,
   register/flag preservation rules, and bank restoration.
3. Focused compatibility tests for `R0`-`R15`, inline-data return handling,
   callback installation/restoration, `GetNextChar`, `GetString`, process
   control, and representative graphics and file calls.
4. Assembly and link checks using the project versions of `zmac` and `ld80`.
5. A smoke test that boots the standalone image, initializes the workspace,
   enters the desktop, and proves that a minimal application can issue a
   call through `RST 40h`.

The compatibility tests should compare observable results with the documented
GEOS contract, not with the internal instruction sequence of the C64 kernel.

## 11. Known limits and open decisions

The following items require confirmation during implementation rather than
being guessed in application code:

* the final low-memory reservation and exact TRS-80 boot layout;
* the concrete Z80 selector encoding and generated selector-file format;
* the Model 4 high-resolution card's raster-operation implementation;
* GEOS disk layout and boot-sector integration for the standalone image;
* interrupt cadence and timer source for timed processes;
* the complete error-number mapping for disk and application services;
* whether optional GEOS 128/Wheels services are included in the first target.

These decisions may change internal code but must not change the base GEOS
service names, workspace semantics, callback model, inline-data behavior, or
documented results without an explicit ABI version change.
