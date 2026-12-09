# GEOS deskTop port: drives, disks and media changes

Status: **proposed design specification**. Exact presentation and supported
drive operations depend on observations recorded under
`geos-desktop-reference-specification.md`.

## 1. Scope and current state

Present available Model 4 drives and their mounted GEOS volumes through a
deskTop-compatible disk/window model. A volume window may resemble a folder,
but the initial GEOS volume model is a flat directory; this proposal does not
add nested directories. Multiple drives and multiple windows are separate
concerns: their exact original presentation must be verified before claiming
compatibility.

Currently `disk.asm` hardcodes `FDC_SELECT_DRIVE0`, and `OpenDisk` populates
one global disk header/BAM cache and disk state. The filesystem directory
cursor and scratch buffers are also global. The desktop pages through six
entries at a time on the currently accessible volume. Existing DMKs use the
project's logical-sector mapping and reserved LS-DOS boot/metadata regions;
they are not demonstrated to be original C64 disk images.

## 2. Drive and media model

Define a stable logical drive identifier and a platform-specific mapping to
FDC drive-select lines. Detect or configure only hardware that can be safely
addressed; absence must not look like a valid empty disk. Document drive count,
geometry, stepping and density capabilities and how they are selected on
Model 4 hardware and xtrs. Do not infer the physical drive from an unverified
UI label.

Track separately for each drive: present/unknown status, selected geometry,
media state, last reported error, validated volume identity, cached header and
BAM validity, and head-position knowledge. Keep shared-controller and
per-operation FDC state separate. Select the intended drive explicitly for
every operation and force recalibration when head position is unknown.
Serialize controller operations and preserve interrupt/NMI and bank contracts.

A media generation is a runtime epoch for cache and handle validity, not proof
of a unique physical disk. The identity mechanism and hardware change
detection must be verified; volume names and identical headers alone do not
prove that a disk has not changed. If reliable detection is unavailable,
require a user-confirmed refresh/change workflow and revalidation at the
documented points, especially before writes. Do not claim automatic swap
detection where the hardware cannot provide it.

## 3. Lifecycle and cache invariants

Opening a volume selects the drive, reads and validates its header, geometry,
directory and allocation metadata, and publishes a usable state only on
success. Cache and cursor data are tagged to the drive and media generation.
Switching drives must not reuse another volume's header, BAM, directory cursor,
file handle or selected entry.

On confirmed or detected media change, invalidate all dependent caches,
directory cursors, selections and open handles before accessing the new media.
Do not write a dirty cache to newly inserted media. Define explicit flush,
failure and user-recovery rules before a swap or drive switch with outstanding
changes; never silently discard dirty metadata. If identity cannot be verified
after a failure, block further mutation and report the uncertain state.

Read-only browsing must distinguish empty directory, unavailable drive,
invalid/non-GEOS disk, changed media and I/O error. Directory iteration must
not convert a failed read into end-of-directory. Preserve the original GEOS
error where known and present a user-visible error rather than showing an
empty window as success.

## 4. Window and operation integration

Each visible disk context records its drive, validated media generation,
directory position, view mode and selection. Open/close, refresh, drive
switching and file operations use that context rather than a global implicit
volume. Closing or switching follows the reference behavior where established.
If the selected file no longer exists after refresh, drop or re-resolve the
selection; never launch a cached entry from a different media generation.

Read-only listing is the first milestone. Add create, delete, rename and copy
only after the filesystem service specification defines their failure and
allocation behavior. Cross-disk copy must validate both media, reserve and
write destination data before publishing a complete entry, and report partial
failure without claiming success. Do not assume a single-drive disk-swap
workflow until the necessary staging, identity and recovery behavior has
been specified and tested.

Maintain the existing boot-disk and LS-DOS reservations in the image builder
and BAM. A multi-drive port must not overwrite LS-DOS metadata or boot files,
including when writing a non-boot data disk. Physical GEOS media compatibility
is a separate format/driver requirement, not a consequence of this UI.

## 5. Acceptance

Use independent scratch images with distinct names and content. In xtrs test
one-drive operation, two drives where supported, alternating reads, empty and
invalid media, absent and write-protected drives, swaps and refresh, read and
write errors, and prevention of stale-cache writes across disks. Verify BAM,
directory and file data after every mutating test and verify the untouched
source image. Exercise startup and application return with each supported
configuration. Hardware validation must separately establish FDC selection,
media-change behavior and timing; emulator results alone do not prove them.
