# GEOS-M4 application start, return and cleanup policy

Implemented in `geos-m4/src/kernel/launch.asm`. Derived from the original
`_StartAppl` (`geos/kernal/load/load1a.s`) and the desk accessory
save/restore logic (`RstrAppl`).

## Application start (`StartAppl`, service 75)

Input: `R7` = entry address. Applications reach it through `LdApplic`
(file types 6 and 14) with `R7` = the header init vector.

1. `R7` must lie in `$0400-$5FFF` (`FS_ERR_RANGE`, carry set otherwise).
2. `GEOS_LAUNCH_ENTRY` = entry, `GEOS_DA_ACTIVE` = 0 (a new application
   discards any desk accessory context), `GEOS_DESKTOP_ACTIVE` = 0 and
   `GEOS_LAUNCH_STATE` = 1.
3. Production builds execute `DI` and `LD SP,GEOS_STACK` so the new
   application starts on a clean stack, as the original does with `ldx #$FF/txs`.
4. `InitMachine` runs (below).
5. The entry is called with `StartApplReturn` pushed as the return address.
6. A return from the application enters `EI` + `JP MainLoop`. The original
   behaves the same (`_MNLP` calls the routine, then falls into `MainLoop`).

`GEOS_FILE_SELFTEST` builds skip step 3 and make `StartApplReturn` return to
the caller with carry clear, so the emulator test can inspect state.

## Desktop activation and exit

The desktop activates the selected file on Enter or a same-cell double-click
within 30 ticks after the first selection redraw. File types 6 and 14 use
`LdApplic`; type 5 uses `LdDeskAcc`. Unsupported types and loader failures
produce distinct on-screen messages and retain the error code in
`GEOS_ERROR_CODE`. A failed application launch restores desktop-active and
launch-state/type flags. A desk accessory returns to its saved desktop context.

An application init-vector return is **not** an exit: it enters `MainLoop`
with the application's vectors, as described above. An application exits by
calling `EnterDesktop`. The production desktop manager resets the stack and
input state, reopens the boot volume and reloads the paired desktop into the
application area before entering it. The desktop resets mouse, text and
graphics state, reloads the directory and redraws. The resident manager keeps
the launched file's name so selection can be restored if still visible;
otherwise it selects the first entry. A failed application load also reloads
the desktop before reporting the original error. If desktop loading fails,
resident recovery displays the error and allows retry. `DESKTOP_SELFTEST`
uses the legacy resident desktop for its existing fixture.

## `InitMachine`

Resets application-visible state only; keyboard, mouse, disk and graphics
device state are untouched:

- clears `MOUSEVECTOR`, `KEYVECTOR`, `INPUTVECTOR`, `MOUSEFAULTVEC` and
  `OTHERPRESSVEC` (`$84A1-$84AA`);
- calls `TextInit`: current mode, window, margins, `StringFaultVec` and the
  system font (the original `_UseSystemFont`).

## Desk accessories (`LdDeskAcc`, service 73)

`LdDeskAcc` is a nested call from the running application, so it never
resets the stack and always returns to its caller:

1. File type must be 5 (`FS_ERR_BAD_TYPE`). If `GEOS_DA_ACTIVE` is set the
   call fails with `FS_ERR_DA_BUSY` (16): accessories do not nest.
2. The stack pointer inside `DaSave` must be `$8100-$81FF`, in the reserved
   main-stack area; otherwise `FS_ERR_DA_STACK` (17) is returned before the
   load. The lower bound leaves room for nested loader and bank calls.
3. Allocate 243 contiguous 256-byte pages in the GEOS RAM bank. If unavailable,
   `AllocRAM` returns `RAM_ERR_NOSPACE` with carry set before the load. This
   requires sufficient free space in both hardware banks; no disk fallback
   exists. Already allocated RAM-bank pages are not overwritten.
4. Before loading, save `$0400-$7F3F` (application area and back buffer),
   the 8,000-byte logical front buffer, the entire 80-by-240-byte physical
   graphics RAM, the mouse-pointer and sprite compositor data, keyboard and
   mouse runtime state, text/font workspace, GEOS status bytes, disk caches,
   filesystem buffers and filesystem/disk runtime state. Keyboard and mouse
   state is copied with interrupts disabled. The physical snapshot includes
   visible sprites and the pointer. The ten input vector bytes, launch entry,
   type and state, desktop entry and desktop-active flag are saved separately.
5. Load the file and range-check the init vector. Set `GEOS_DA_ACTIVE`,
   launch type and entry, and call the accessory. `GEOS_DA_ACTIVE` is set
   before snapshotting, and remains set until restoration and free succeed.
6. On return, or if loading or target validation fails, restore the application
   memory, both logical buffers, physical display, compositor data, vectors and
   launch metadata and runtime contexts; then free the snapshot. The FDC
   cylinder is marked unknown and the disk-spun flag cleared because an
   accessory may have moved the physical head or changed motor state. A load
   or target error is returned unchanged. A restore/free error is returned
   instead and the accessory remains marked active; the caller must not assume
   restoration succeeded.

The filesystem runtime block is kept at `$84E9-$84FA` in unused GEOS workspace;
`FsInit` initializes its scanner and directory cursor. Its snapshot segment is
placed before the large disk and filesystem buffers. The disk FDC cylinder
and spin state are reinitialized rather than restored literally, since they
describe physical hardware state. An accessory must return normally and must
not free or overwrite RAM-bank pages allocated to the snapshot.

## Workspace additions

| Address | Name | Use |
|---|---|---|
| `$84DB-$84E4` | `GEOS_DA_SAVE` | saved vectors |
| `$84E5` | `GEOS_DA_ACTIVE` | non-zero while an accessory runs |
| `$84E6` | `GEOS_DA_TYPE` | caller's launch type |
| `$84E7-$84E8` | `GEOS_DA_ENTRY` | caller's launch entry |
| `$84E9-$84FA` | filesystem runtime state | scanner, directory cursor, and read state |

New error codes: `FS_ERR_DA_BUSY` = 16 and `FS_ERR_DA_STACK` = 17.

## Not implemented

- Saving menu, icon and process tables (they do not exist yet).
- `GetFile` auto-launch dispatch; desktop activation dispatches independently.
- Disk-backed snapshots or operation without enough contiguous extended RAM.
- Saving state for services that have not yet been implemented.

## Validation

`make -C geos-m4 filetest` exercises a caller whose code and keyboard, mouse,
text, disk and filesystem state are overwritten by the accessory. It checks
the application region, buffers, physical screen corners, visible pointer,
desktop context and filesystem header restoration, including after a
partial-load failure and an invalid entry vector. It also checks a
pre-existing RAM-bank allocation, snapshot release, insufficient memory, an
unsafe stack, nesting and launch metadata.
The production stack-reset and `MainLoop` path is covered by
`make -C geos-m4 productionlaunch`: its injected test application
records the entry stack pointer and IFF2, then returns. The test observes
`SP=$81FE` and interrupts disabled at app entry, and waits for the main-loop
tick worker after return to verify interrupts were re-enabled. This validates the disk-loaded production path through `FindFile`, `LdApplic`
and `StartAppl`. The test-only boot hook locates the synthetic `APPTEST` file;
the application code itself is loaded from its directory entry and file
header on disk.

`make -C geos-m4 desktoplaunch` uses production launch/return paths and
synthetic disk files to exercise error handling, double-click desk-accessory
activation, Enter application activation, initialization return, explicit
application exit, desktop selection/vector restoration and resumed interrupts.
