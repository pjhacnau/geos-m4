# GEOS deskTop port: reference and behavioral specification

Status: **proposed research and acceptance specification**. This document
defines how to establish the reference for a faithful Model 4 deskTop; it is
not evidence that the original application has already been translated.

Companions: `geos-desktop-kernel-services.md`,
`geos-desktop-disk-management.md`, and `geos-desktop-translation.md`.

## 1. Baseline and terminology

The local `geos/README.md` describes reverse-engineered GEOS 2.0 KERNAL and
driver source; it identifies deskTop as the shell and lists reverse-engineering
deskTop separately as future work. The tree provides kernel services such as
`geos/kernal/icon/icon1.s`, not a complete deskTop source listing. The current
`geos-m4/src/kernel/desktop.asm` is a new bounded-grid prototype.

The screenshot in
<https://c64os.com/post/utilities_menu> shows a GEOS disk-directory window in
list form, including a title, file names and metadata, free-space information,
and a scroll control. It does not by itself establish all disk and window
interactions. A disk presented as a folder-like window is a user-interface
metaphor, not evidence that the underlying disk has nested directories.

## 2. Establish the reference

1. Select and record a precise GEOS/deskTop version, machine model, disk
   drive configuration, input device, display mode and original media format.
   The initial candidate is GEOS 64 2.0; do not assume that C128 or later
   replacements have identical behavior.
2. Locate an appropriately authorized original deskTop source or binary and
   record its provenance, version, any permitted uses, hashes and required
   tools. Do not assume the reference screenshot supplies implementation
   details or rights to redistribute code, graphics or disk images.
3. If suitable source is available, map its modules, entry points, overlays,
   resources, kernel calls, persistent state and hardware dependencies. If
   only a binary is available, extract its file header, records and resources,
   and document observed behavior and disassembly separately from inference.
   Use original media only on disposable copies.
4. If neither source nor binary is available, specify and implement an
   independently derived behavioral recreation; do not call it a full
   translation or claim unverified compatibility.

Maintain a reference behavior matrix in `generated-specs` before implementing
the corresponding features. Each row shall identify the original version,
setup and input sequence, observable output and persistent disk changes,
source of evidence, Model 4 behavior, and whether it is verified, proposed,
different or unknown. Include screenshots or independently generated
framebuffer captures when available; distinguish actual observations from
descriptions.

## 3. Inventory to investigate

The inventory shall cover startup and disk/media presentation; open, close,
switch and refresh; directory and icon/list views; names, types, dates, sizes
and free-space calculations; navigation, scrolling, paging and selection;
mouse and keyboard actions; menus, dialogs and cancellation; file and disk
operations; application and desk-accessory launch and return; and errors.
Investigate empty, full, missing, invalid, write-protected and changed media,
multiple drives, and any original restrictions on file types or operations.
Record unsupported or hardware-specific behavior explicitly instead of
inventing a result.

Catalog the reference's disk and file layout separately from the Model 4
volume format. Verify the meaning and termination of directory blocks, file
header/icon data, block chains, VLIR records, sizes and allocation maps.
Do not treat the current image builder's synthetic files or its 2/3 directory
as proof of byte-for-byte compatibility with Commodore media.

## 4. Reference test method

Use reproducible emulator configurations and disposable disk copies. Prepare
fixtures for an empty disk, multiple pages of entries, representative file
types, non-GEOS files where supported, missing files, bad media, and
write-protected and full disks. Record initial/final disk hashes and compare
directory, allocation and data changes for mutating operations. Use a
controlled input sequence and capture screen/state after each milestone.
Record any untestable scenario and the reason.

Compare user-visible behavior and resulting file semantics rather than
requiring identical machine code or physical disk geometry. For pixels,
record the original image, the Model 4 coordinate/profile choice, and any
intentional scaling or layout differences.

## 5. Acceptance and dependencies

This stage is complete when the reference version and provenance are
identified, the behavior matrix covers the features selected for the port,
fixtures and reproduction commands are documented, and unknowns or justified
platform deviations are visible. Original source analysis, if available, must
identify the deskTop-specific kernel calls and overlays; it must not be
substituted by the kernel's own service descriptions.

Its results drive the remaining three specifications. An incomplete reference
may support incremental implementation, but it does not support a claim of
full deskTop equivalence.
