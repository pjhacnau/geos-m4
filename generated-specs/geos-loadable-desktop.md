# GEOS-M4 loadable desktop design

Status: **implemented for the existing prototype**. The desktop now pages six
items at a time; it is not a complete behavioral reimplementation of deskTop.

## Purpose and constraints

Desktop code and its ordinary working state belong in the application area,
not the resident kernel. The Model 4 kernel remains responsible for boot,
loading, error recovery, device services and application lifecycle. The
resident code must remain below the `$F000` page map. The actual build
listing is authoritative for the current memory budget.

The application/overlay area is `$0400-$5FFF`. The desktop image, including
initialized and zero-initialized state, must fit in this range. Its stack,
kernel, page map, screen buffers and common bank-switch code remain in their
existing reserved ranges. Enforce all boundaries at build time and reject
an oversized or malformed disk image at runtime. Start with one fixed-address
desktop image; do not require relocation or overlays for the first milestone.

## Image and build

Build the kernel and desktop for the same set of assembly flags and kernel
interfaces. The desktop currently calls internal kernel labels directly, so
its binary is tied to that kernel build; it is not an independently portable
GEOS executable. A build must either use an explicitly versioned stable
interface or generate and verify the desktop's kernel bindings from the same
kernel build. Reject mismatched kernel/desktop pairs before executing them.
Do not silently rely on addresses from a previous build.

The boot volume stores the desktop as a project-private sequential system
file named `GEOS DESKTOP`, GEOS type `$80`, in the eighth slot of the first
directory block. The resident manager directly reads this reserved slot,
avoiding unbounded directory traversal during boot. The desktop hides type
`$80` entries, and `DeleteFile` rejects them. This is not block-level write
protection: low-level disk calls can still overwrite the file. The file header
and data chain are allocated in the BAM. Its payload starts with a 20-byte
descriptor followed by the raw desktop image:

| Offset | Size | Meaning |
|---|---:|---|
| 0 | 4 | ASCII `G4DT` |
| 4 | 1 | descriptor version, 1 |
| 5 | 1 | flags, zero |
| 6 | 2 | image length, little-endian |
| 8 | 2 | entry offset within image, little-endian; initially zero |
| 10 | 2 | CRC-16/CCITT-FALSE of the image, little-endian |
| 12 | 8 | build identity |

Build the kernel and desktop in the same assembly. Derive the build identity
from the first eight bytes of SHA-256 over the kernel load records and desktop
image, with the reserved kernel identity, length and CRC fields zeroed; patch
the kernel fields and descriptor after assembly. The manager compares the
identity, length and CRC against its own paired values before loading. This
identifies a build, not a cryptographic authenticity guarantee. It also checks
the magic, version, flags, nonzero length, entry offset and `$0400-$5FFF`
bounds, then computes and checks the image CRC before transferring control.

The image builder and checker must verify the descriptor, chain and allocated
blocks. The loader must bound traversal by the descriptor length, require
exactly the expected number of 254-byte payload blocks and require the final
link to be `$00/$00`; a short or longer chain is an error. A disk without the
desktop, or with an incompatible, truncated, cyclic, corrupt or unreadable
desktop file, must not execute it. The existing unbounded sequential loader
alone does not establish those properties.

The normal build packages `build/geos-m4.cmd` and `build/desktop.sys` from one
joint assembly and installs them on `build/geos-m4.dmk`. The optional
`make desktopimage` target extracts the raw application image for inspection;
it zero-fills assembler-reserved bytes and checks bounds and record overlap.
The combined `desktop-layout.cmd` is an intermediate, not a bootable kernel.

## Boot and recovery

Boot initializes devices and opens the boot volume as today. A resident
desktop manager locates and validates the desktop file, loads it into the
application area and transfers to its entry only after a complete successful
load. The manager owns the entry point recorded in `GEOS_DESKTOP_ENTRY`;
it must never leave a pointer to an overwritten desktop image there.

The production fallback is a resident recovery screen, rather than a second
copy of the prototype. It displays the numeric error and permits retry with
`R`; it does not display files when the desktop is unavailable. The legacy
resident desktop remains available in the test build (`LEGACY_DESKTOP=1`).
Recovery works without an opened GEOS volume and never jumps to a partially
loaded application image.

## Launch and return

Loading another application overwrites the desktop. Therefore
`EnterDesktop` invokes the resident manager, which reopens/revalidates the
boot volume as appropriate, reloads the desktop and rebuilds its directory
and input state. It must not jump directly to the desktop's old application
address. Preserve the current explicit `EnterDesktop` exit contract:
returning from application initialization still enters `MainLoop`.

The selected filename and any other state that must survive application
loading belong in resident manager state, not the overwritten desktop image.
Restore a selection only after resolving it against the newly read directory;
do not treat a cached entry as proof of media identity.

An application load can overwrite the desktop *before* failing. The resident
launch trampoline handles failure without returning to overwritten desktop
instructions. It reloads the desktop and reports the original error; if
reload also fails, recovery displays the reload error and retains the launch
error in `DesktopPendingError`.
An accessory instead uses the existing 243-page snapshot/restore policy;
its snapshot must include the desktop application area and manager state.
Maintain the existing interrupt, stack, input-vector and bank invariants.

## Validation

Test a production-like build and disposable images for boot, visible demo
files, input selection, application launch and explicit exit, selection
restoration, accessory return and application-load failure after partial
overwrite. Prove the desktop is reloaded, rather than merely still present,
by overwriting its application memory before `EnterDesktop`. Test missing,
wrong-build, truncated, cyclic and corrupt desktop images and unavailable or
invalid media: no case may execute incomplete code or claim success.
Check allocation and on-disk contents independently, run relevant existing
regressions, and record the production kernel and desktop memory bounds.
Visual and real-hardware verification are separate from xtrs debugger checks.

`loadabletest` covers application init-return and exit, overwrite and reload,
partial-load failure, accessory snapshot restoration and invalid images.
`productiondesktop` checks the uninstrumented boot and main-loop milestone.
`filetest`, `desktoplaunch`, and `directorytest` still exercise the legacy
resident desktop test build; they are not substitutes for `loadabletest`.
