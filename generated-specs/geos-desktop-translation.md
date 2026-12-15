# GEOS deskTop port: application architecture and implementation

Status: **proposed design specification**. The selected direction is a
behavioral reimplementation, not a faithful translation. A full translation
or verified original-version compatibility would require a usable original
deskTop source or binary and the reference inventory in
`geos-desktop-reference-specification.md`.

Companion prerequisites: `geos-desktop-kernel-services.md` and
`geos-desktop-disk-management.md`. These can be developed incrementally, but
each desktop feature must wait for the services and drive semantics it uses.

## 1. Target and current implementation

The target is a defined behavioral recreation, with explicitly documented
Model 4 differences. The current loadable desktop starts with a volume icon;
`Enter` or a double-click opens its read-only folder-style window, with six
entries per page. `Escape` or the title-bar close control returns to the icon
without losing the current page or selection. The volume remains a flat
directory, not nested folders. `N` and `P` navigate pages when more than one
page exists; mouse or keyboard selects an entry, and application and accessory
types can be launched. The title includes the volume name and BAM-reported
free blocks. A read-only menu provides refresh and a file-information dialog
showing the revalidated name, GEOS type and raw directory size field.
Page icons are loaded from validated 24-by-21 file-header bitmaps; missing,
malformed or unreadable headers use a built-in document icon and report the
fallback or read error. The icons are cached until the page is reloaded or the
disk is refreshed, not automatically updated on an undetected media swap.
Opening a type-zero sequential entry invokes a read-only plain-text viewer.
It interprets the directory size as a byte count and accepts at most one
254-byte block with a zero link. It is for the project demo files, not a
general GEOS document decoder; invalid format, size and read errors are
reported. Contents are cached until close. `N`/`P` page, and Enter or Escape
closes the viewer.
These controls are a project-specific prototype, not verified original
deskTop behavior. File management, multi-drive support and verified
original-version compatibility remain unimplemented.

The current media-safety path supports explicit `R`/`r` refresh and revalidates
the selected 32-byte directory entry from disk before launching. A changed or
missing entry is refused. This comparison is not a unique physical-media
identity check: identical volume metadata and entry contents do not prove that
the same disk is still mounted.

The Model 4 uses a Z80, not a 6502. A translated application must contain Z80
code and use the project's Z80 ABI; original 6502 binaries do not run merely
because the GEOS file metadata can be read. Translating deskTop does not by
itself translate geoWrite or any other application.

## 2. Application, storage and lifecycle

The prototype now loads as an application, with a paired kernel, resident
loader, boot recovery and reload-on-return; see `geos-loadable-desktop.md`.
Future desktop features need a non-overlapping application/overlay memory
budget and may require overlays. Honor `$0400-$5FFF`, the current bank-switch
rules, and build-time collision checks. Check the actual kernel and desktop
build listings, especially for test variants.

The current fixed-address image has no relocation or overlays; its project
format, boot lookup and recovery contract are documented in
`geos-loadable-desktop.md`. Define any future overlay selection and relocation
rules before relying on them.

When launching an application, preserve or reconstruct only the deskTop
context that the reference and the Model 4 policy require. Application init
return enters the application main loop; exit uses `EnterDesktop`. On return,
reload deskTop and revalidate the disk and selection rather than assuming the
application area or a cached directory entry survived. Desk accessories use
the existing snapshot/restore policy; account for the 243-page allocation and
fail explicitly if the resources are unavailable. Do not silently drop
unsaved desktop or disk state.

## 3. Window, directory and interaction model

Implement the disk/window presentation documented by the reference matrix,
including the title and metadata, available view modes, controls and scrolling
or paging. Enumerate linked directory blocks without a six-file truncation;
bounded working buffers are acceptable if every entry can be reached.
Calculate file counts and free space from validated metadata, with consistent
units and explicit unavailable/error states.

Represent each displayed item with its drive and media generation, directory
identity, type and required metadata. Resolve or revalidate it before an
operation so that a swap, refresh or directory change cannot cause a stale
entry to act on a different file. Draw reference-compatible icons using
validated file-header data where supported; handle malformed or missing
resources safely. Match the reference's selection, mouse, keyboard, menu and
dialog behavior, including cancellation and double-click rules, rather than
assuming the prototype's timing or six-cell geometry is canonical.

## 4. File operations and portability

Implement the reference's required operations in stages: read-only browse and
file information; activation and return; then mutation (such as rename, copy,
delete and disk operations) only after their underlying kernel and recovery
contracts are complete. Document deviations, especially non-GEOS files,
disk-swap workflows, file associations and unsupported native applications.
No destructive operation may be enabled on an unvalidated or stale volume.

Specify conversion/import tooling separately if original Commodore files are
to be used. The existing Model 4 DMK builder's GEOS-like volume layout is not
proof that C64 directory entries, filesystem chains, disk geometry or 6502
executables are directly interchangeable.

## 5. Milestones and acceptance

1. **Reference and design:** complete the versioned behavior matrix, service
   dependency list, asset provenance and memory/overlay plan.
2. **Read-only shell:** boot a loadable deskTop, present a validated disk
   window and browse every entry, including an empty disk and a directory
   larger than one page; retain explicit disk errors.
3. **Interactive shell:** implement reference-backed input, selection,
   menus, dialogs, file information, application/accessory launch and return,
   and media revalidation. Test a translated Z80 application separately from
   the original 6502 material.
4. **File management:** enable each required operation only with tests for
   successful persistent results and disk-full, write-protected, malformed,
   interrupted and changed-media failures.
5. **Compatibility:** execute the reference behavior matrix in both systems,
   compare captures and disk outcomes, document deviations and test on real
   Model 4 hardware. Preserve existing emulator regression tests throughout.

Completion means every feature in the chosen version's agreed scope has
evidence-backed behavior and passing tests, and remaining differences are
explicit. It does not imply binary compatibility with unmodified 6502 code or
other deskTop versions.
