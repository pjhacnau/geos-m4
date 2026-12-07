# GEOS deskTop port: kernel service dependencies

Status: **proposed implementation specification**, pending the reference
inventory in `geos-desktop-reference-specification.md`. The actual required
service set and exact GEOS semantics must be derived from the chosen deskTop
version; the categories below are a planning baseline, not a claim that every
listed operation is used by that version.

## 1. Current boundary

`geos-m4/src/kernel/geos_m4.asm` publishes a Z80 call-gate service table.
Graphics primitives, bitmap/text services, keyboard and mouse dispatch,
directory iteration, basic block and sequential I/O, RAM-bank services, and
file/application/accessory loading exist. `ReadRecord` selects VLIR records
0-126; this supersedes older documents describing record 0 as the only
supported record. `geos-m4/src/kernel/desktop.asm` implements its own grid,
selection and hit-testing, not the original GEOS menu/icon/dialog services.

Directory iteration requires an open disk and returns `FS_ERR_FILE_NOT_FOUND`
for end-of-directory while propagating disk-read errors. `FindFile` also
propagates those errors. The loadable desktop reports empty directories and
disk errors separately, but stops scanning after detecting a seventh item;
it cannot report errors later in a longer chain. The iterator now copies the
30-byte entry payload at each 32-byte slot, padding the in-memory result to
32 bytes, so it does not read beyond the eighth entry. Directory chains are
not cycle-bounded. Directory mutation still needs review: `FsStoreCurrentDir`
currently copies from the block into `FS_ENTRY`, rather than the reverse.
File mutation and BAM handling are incomplete; their existence is not evidence
that copy, rename, delete, VLIR mutation or error recovery is production-safe.
The Model 4 disk format and file conventions are a project-specific design;
interchangeability with original Commodore disks is not established.

## 2. Service inventory and ABI

For each service used by the reference, create a traceable row containing the
original name and behavior, source evidence, Z80 selector and arguments,
outputs, clobbers, errors, workspace, interrupt/bank requirements, current
implementation, missing work, and tests. Distinguish behavioral compatibility
from binary compatibility: a native Z80 call gate cannot execute unmodified
6502 instructions. Do not assign new selector numbers until checked against
the existing table and published includes.

Unsupported calls shall return an explicit failure, not silently report
success. Specify the state and error contract for each successful and failed
operation, including whether arguments, callbacks and interrupt state survive.
Keep interrupt handlers bounded: UI, disk and application callbacks run in
the main-loop context, not in the interrupt path.

## 3. GUI services

Implement, as required by the reference inventory:

* Icon-table drawing and hit-testing with callback dispatch, enable/disable,
  ordering, clipping, and pointer-safe redraw. Support required file-header
  icon resources and a documented fallback for missing or invalid icons.
* Menu tables, item selection, enabled/disabled state, nested menus if
  required, dismissal and keyboard interaction.
* Dialog composition and modal input, text entry, default/cancel actions,
  error messages, and screen restoration. Preserve device vectors and input
  ownership across a modal operation.
* Any window, scrolling, screen-save or process/timer behavior the reference
  actually uses. Reuse existing graphics, bitmap, font, pointer and
  front/back-buffer services, verifying their contracts first.

The current renderer maps a logical 320x200 surface to 640x240 physical
pixels; it scales logical pixels (see `graphics.asm`). The earlier
`geos-screen-graphics-setup.md` proposes native-sized assets, which is not
the same as the current implementation. Select and document a rendering
profile deliberately; input coordinates, clipping and hit regions must use
the same transform as the visible elements.

## 4. Filesystem and loading services

Implement and validate the operations actually needed for file information,
creation, renaming, copying, deletion, directory expansion, allocation and
metadata persistence. Distinguish normal end-of-directory from I/O, malformed
chain and unavailable-media errors, without breaking existing callers.
Bound and validate chains, indices, names and destination addresses. Define
flush ordering, failed-write behavior and recovery before enabling mutations;
do not free or overwrite referenced blocks on an incomplete operation.

Support both sequential and VLIR files to the extent required by the reference,
including header, icon, index and record semantics. Existing `LdFile` and
`ReadRecord` can load into `$0400-$5FFF`; they are not a complete relocation,
file-editing or record-management system. Preserve the existing application
init-return and `EnterDesktop` contracts in
`geos-application-return-cleanup.md`.

## 5. Resource and compatibility constraints

Honor `geos-memory-map.md`: applications/overlays use `$0400-$5FFF`; kernel,
screen buffers, stacks, common bank-switch code and page map must not collide.
Check the current build listing rather than relying on historical end
addresses: the resident kernel has little room below `$F000`. Prefer
loadable or overlay code for deskTop-specific functionality, with a measured
memory budget and build-time bounds checks.

The current desk-accessory snapshot allocates 243 contiguous 256-byte
extended-RAM pages. Any new desktop state, shared buffers or bank allocations
must coexist with that requirement, be restored when necessary, and report
allocation failures explicitly. Review snapshot coverage whenever kernel or
input state changes.

## 6. Acceptance

Each added service needs focused ABI, success, error, boundary, callback and
bank/interrupt tests as applicable. Run the existing relevant `filetest`,
`desktoplaunch`, `productionlaunch`, `selftest`, `banktest`, `diskopentest`
and production build/check targets when affected. Demonstrate icon/menu/dialog
interactions and disk operations in xtrs with disposable fixtures, and keep a
reference-to-implementation matrix showing which original services are still
unsupported. A passing build alone is not deskTop compatibility.
