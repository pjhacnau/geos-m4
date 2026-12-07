# GEOS program calling conventions

This summary is derived from the reverse-engineered geoWrite 2.1 source in
this directory and the accompanying GEOS Programmer's Reference Guide
(`geotech.txt`). It describes the 6502/C64 GEOS ABI used by geoWrite, not a
new TRS-80 calling convention.

## 1. Application entry and lifetime

GEOS applications are normally loaded from a GEOS file header. geoWrite
declares itself as an `APPLICATION` with `VLIR` structure; its header gives a
load range of `$0400-$03ff` and an initialization address of `appInit`
(`geoWrite-fhdr.s:20-29`). The apparent wrap in the header is part of the
reconstructed source and should be checked against the generated file if
implementing a new linker.

The application is split into a resident record and overlays:

* Record 0 is resident code at `$0400` and contains `appInit`.
* Records 1-7 are loaded into the common overlay area at `$3244`.
* Record 8 is loaded at `$0680`.
* The linker configuration makes each record a separate output image
  (`geoWrite.cfg:3-12`).

`appInit` is therefore the first application entry point. It finds the
application file, opens its VLIR record file, copies the record index, loads
record 1, installs the key and mouse-related vectors, and jumps to the loaded
record (`geoWrite-0.s:5950-5999`). Record 1 performs one-time initialization
and then returns into the resident application flow; its source explicitly
describes it as being run once after startup (`geoWrite-1.s:1-10`).

An application that is finished should transfer control to GEOS/Desktop rather
than return to an arbitrary caller. The kernel entry for this is
`EnterDesktop` (`geotech.txt:3000-3020`). Returning with `RTS` is appropriate
for ordinary subroutines, callbacks, and overlay routines, not for terminating
the application.

## 2. Kernel calls

GEOS services are called with `JSR` through the fixed kernel jump table. The
symbol definitions in `jumptab.inc` are the ABI names; examples include
`InitProcesses`, `GetString`, `DoDlgBox`, `ReadRecord`, `WriteRecord`, and
`EnterDesktop` (`jumptab.inc:1-160`).

The caller loads the documented input registers or zero-page locations before
the `JSR`. Results are returned in documented registers, zero-page locations,
flags, or global variables. For example:

* `GetNextChar` returns a character in `A`, or `$00` when the keyboard queue is
  empty (`geotech.txt:887-897`).
* `GetString` takes the buffer in `R0`, maximum length in `R2L`, screen
  position in `R1H`/`R11`, and uses `keyVector` for asynchronous completion
  (`geotech.txt:909-940`).
* `GetRealSize` returns underline position in `A`, width in `Y`, and height in
  `X`; `GetCharWidth` returns width in `A` (`geotech.txt:1035-1058`).
* `FindFTypes` takes `R6`, `R7`, and `R10` as its search/output parameters and
  returns the unfilled count in `R7H` (`geotech.txt:1630-1665`).
* `GetFile` takes a 16-byte padded filename pointer in `R6`. The current
  standalone implementation returns the directory entry in `FS_ENTRY`/`R5`,
  the 256-byte header in `FILE_HEADER`, and loads sequential data or VLIR
  record 0 to `R7` or the header start address. `LdFile` takes a directory
  entry pointer in `R9` (zero selects `FS_ENTRY`). It does not launch the
  application or desk accessory; those higher-level policies remain pending.

Do not assume that a kernel call preserves `A`, `X`, `Y`, the status flags, or
temporary zero-page registers unless the routine's contract says so. geoWrite
frequently reloads registers after calls and uses its own zero-page state for
long-lived values. The source's `bnex` helper explicitly treats a non-zero
`X` register as an error (`geosmac.inc:298-301`), matching geoWrite's handling
of file/printer operations (`geoWrite-1.s:635-644`).

## 3. Zero-page ABI

The first 32 bytes of GEOS application zero page are sixteen little-endian
word registers:

| Register | Address | Normal use |
|---|---:|---|
| `R0`-`R15` | `$02-$21` | General argument/result pointers and words |

Each word has low/high aliases, for example `R0L=$02`, `R0H=$03`, and
`R15L=$20`, `R15H=$21` (`sym.inc:7-70`). The standard GEOS roles documented
by the source are:

* `R0`: primary pointer or word argument.
* `R1`: secondary pointer/word; often row/position or a length.
* `R2`: length, data pointer, or result.
* `R3`/`R4`: additional word arguments; `R4` is also used for callback
  vectors by text input.
* `R5`: directory-entry pointer or track/sector data.
* `R6`: filename or source-buffer pointer.
* `R7`: file type/count or load address.
* `R10`: class-string pointer or disk-directory parameter.
* `R11`: screen column.

The exact meaning is service-specific; the table above is a convention, not a
universal type signature. `sym.inc` also names shared GEOS state such as
`string`, font metrics, mouse state, and `returnAddress`
(`sym.inc:72-75`, `sym.inc:128-139`).

Application-private zero page begins at `$80`. geoWrite declares its private
variables there, including cursor records, page state, filename arguments,
dirty state, and document-drive state (`zeropage.inc:1-20`,
`zeropage.inc:50-75`). A routine should not use the GEOS-owned locations for
private persistent state.

## 4. Inline-data calls

Several kernel routines have an `i_` form. The call is immediately followed by
the data table, and control returns after that table. For example:

```asm
        jsr     i_GraphicsString
                ; inline graphics command bytes
```

`i_MoveData`, `i_FillRam`, `i_Rectangle`, `i_BitmapUp`, `i_PutString`, and
`i_GraphicsString` are used this way throughout geoWrite
(`geoWrite-0.s:97-103`, `geoWrite-1.s:82-95`, `geoWrite-5.s:992-1000`).
The kernel implements this using the inline-return pointer at `$3D-$3E`;
`DoInlineReturn` expects that pointer and an `A`-supplied table length
(`geotech.txt:3030-3050`). Inline data must therefore be part of the call
protocol and must not be skipped by an ordinary `RTS`.

## 5. Vectors and callbacks

GEOS communicates with applications through global two-byte vectors rather
than by passing arguments on a conventional stack. The important vectors are:

| Vector | Address | Meaning |
|---|---:|---|
| `appMain` | `$849B` | Optional routine called from `MainLoop` |
| `mouseVector` | `$84A1` | Mouse button change |
| `keyVector` | `$84A3` | Key/return processing |
| `inputVector` | `$84A5` | Mouse direction/input change |
| `mouseFaultVec` | `$84A7` | Menu/mouse fault handling |
| `otherPressVec` | `$84A9` | General button/press callback |
| `StringFaultVec` | `$84AB` | Text right-margin overflow |
| `RecoverVector` | `$84B1` | Menu/window screen recovery |

These addresses are defined in `sym.inc:128-139`. Callback routines normally
read shared GEOS state and finish with `RTS`. geoWrite installs its key and
press handlers in the resident record (`geoWrite-0.s:1700-1708`,
`geoWrite-0.s:5530-5540`), and its handlers inspect `keyData`, `mouseData`,
and other shared state rather than receiving explicit arguments
(`geoWrite-2.s:299-323`, `geoWrite-2.s:1598-1613`).

`GetString` is asynchronous: it returns after setting up input, and the
installed `keyVector` is invoked when Return is entered. The vector is cleared
when input completes (`geotech.txt:909-940`). Applications must preserve or
restore vectors when temporarily taking control, as geoWrite does for print
dialogs and ruler editing (`geoWrite-4.s:80-90`, `geoWrite-8.s:505-512`).

## 6. Timed processes

Recurring work is registered with a table of `(routine address, divisor)`
word pairs. Load `R0` with the table address, `A` with the number of entries,
call `InitProcesses`, then select individual entries with `X` and call
`RestartProcess` (`geotech.txt:3145-3200`).

geoWrite's resident table contains four process routines and starts the
side-flipping process after initialization (`geoWrite-0.s:4814-4823`,
`geoWrite-1.s:60-68`). Overlay code uses the same convention for selection,
printing, and navigation processes (`geoWrite-7.s:392-400`).

Process routines are called by GEOS without an application-supplied argument
list. They should use shared/private state, do bounded work, and return with
`RTS`. Use `BlockProcess`, `FreezeProcess`, `UnblockProcess`, or
`UnfreezeProcess` rather than corrupting the process table.

## 7. Menus, dialogs, and graphics

These are descriptor-driven calls, not stack-based APIs:

* `DoMenu`: put the menu descriptor in `R0`, select the initial item in `A`,
  and return to the caller after menu setup/selection (`geotech.txt:2575-2630`).
* `DoIcons`: put the click-box table in `R0`; each entry contains graphics,
  position, dimensions, and a callback address (`geotech.txt:2640-2688`).
* `DoDlgBox`: put the window descriptor in `R0`. The closing command is
  returned in `R0L` and `sysDBData`; user click-box routines must set
  `sysDBData` if they close the window (`geotech.txt:2690-2845`).
* `RstrFrmDialogue` restores the saved state and returns to the caller
  (`geotech.txt:2848-2860`).
* `GraphicsString` takes a command-table pointer in `R0`; `i_GraphicsString`
  supplies that pointer inline (`geotech.txt:2070-2145`).

## 8. Error and status conventions

GEOS uses several different result conventions. A routine may return an error
number in `X`, set/clear `Z` or `C`, update a documented global, or branch
through an application vector. For example, `ChkDkGEOS` reports its result in
`Z`, `A`, and `isGEOS`, while `GetNextChar` uses `A=$00` for “no key”
(`geotech.txt:1490-1510`, `geotech.txt:887-897`).

Consequently, callers must test the result convention for each service
immediately after the call. geoWrite's `bnex` macro is a useful local idiom
for routines whose contract returns an error in `X`; it is not a universal
GEOS error rule (`geosmac.inc:298-301`).

## 9. Practical rules for a new GEOS program

1. Use the GEOS file header's load and initialization addresses; make the
   initialization entry perform setup, then enter the application's normal
   event flow.
2. Treat `R0`-`R15`, shared GEOS variables, and vectors as an ABI. Allocate
   persistent private state in the application-owned zero-page area or other
   documented application memory.
3. Load every documented argument before `JSR`, and save/reload values that
   are needed after the call.
4. Use `i_` routines only with their inline data immediately following the
   call.
5. Install callback vectors deliberately, restore them when the operation
   ends, and have callbacks return with `RTS`.
6. Register recurring work through `InitProcesses`/`RestartProcess`; do not
   busy-loop in the main application.
7. Check each service's specific result convention and route fatal/application
   exit through `EnterDesktop`.

## Evidence and limits

The source is a reverse-engineered geoWrite implementation and is strongest
evidence for the conventions that geoWrite actually uses. `geotech.txt`
provides the broader kernel contracts, but some descriptions are historical
and may not cover GEOS variants such as GEOS 128, Wheels, or later patched
kernels. A program targeting a different GEOS version should verify jump-table
addresses, reserved zero-page locations, and vector semantics against that
kernel's documentation or binary.
