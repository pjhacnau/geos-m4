# GEOS cross-device initialization for TRS-80 targets

## Status and scope

This specification defines the hardware-profiled bootstrap between the
standalone GEOS stage-2 loader and the converted GEOS `_ResetHandle`.

The initial supported target remains the TRS-80 Model 4 with 128K RAM and
high-resolution graphics. Model 4P and Model 3 behavior is defined so that
the bootstrap does not apply an invalid ROM or memory-map operation when the
same image is inspected or extended for another device.

Statements marked **[Evidence]** are established by repository sources.
Statements marked **[Proposal]** are GEOS implementation decisions.

## 1. Design constraints

**[Evidence]** The standalone boot image starts from the Model 4 ROM, loads
the boot sector at `$4300`, and then loads the GEOS image through the
stage-2 loader. The boot sector first selects the Model 4 all-RAM mapping with
`OUT ($84),$86`.

**[Evidence]** The existing GEOS memory proposal requires common executable
memory below `$8000`, bank 0 as the normal mapping, and explicit access to
alternate 32K banks through the Model 4 memory-management port `$84`.

**[Evidence]** xtrs models Model 3 map 0 with ROM below `$3800` and RAM
starting at `$4000`. xtrs models Model 4 map 0 with ROM below the configured
ROM size and banked RAM for addresses at or above `$4000`.

**[Evidence]** The 4P ROM source uses port `$9C`: writing `1` maps in the ROM
and writing `0` disables it before jumping to the RAM boot sector.

**[Proposal]** ROM removal is a hardware-profile operation. It must not be a
generic instruction shared by Model 3, Model 4, and Model 4P.

## 2. Bootstrap location and contract

The stage-2 loader shall place `CrossDeviceInit` in RAM at `$4300` or another
profile-approved address available before the final memory configuration.
The bootstrap must not require code at `$0000-$3FFF`, because that area may
still be ROM during startup.

Inputs:

* stage-2 loader has loaded the GEOS image;
* interrupts are disabled;
* the temporary loader stack is valid;
* the current machine profile is unknown or only partially known.

Outputs on success:

* the selected hardware profile is stored in common RAM;
* the final executable mapping is active;
* bank 0 is selected;
* reset, IRQ, and NMI vectors point to common-memory GEOS handlers;
* device ownership and initialization state are recorded;
* the temporary bootstrap may transfer to `_ResetHandle`.

Outputs on failure:

* interrupts remain disabled;
* no GEOS desktop entry is attempted;
* a profile-specific diagnostic is displayed through the safe boot output path,
  or the machine enters the existing boot-error loop when display output is
  unavailable.

## 3. Hardware profiles

| Profile | ROM behavior | RAM behavior | Initial support |
|---|---|---|---|
| `MODEL4` | Select the normal all-RAM map using `OUT ($84),$86` | Bank 0 plus optional banks 1 and 2 in the `$8000-$FFFF` window | Required |
| `MODEL4P` | Disable boot ROM with `OUT ($9C),0` after copying required state | Use the Model 4 memory-management contract | Defined, not required for first image |
| `MODEL3` | No Model 4P ROM-control operation; ROM remains below `$3800` | RAM begins at `$4000`; no Model 4 128K bank contract | Reject or separate relocated profile |

The final GEOS image shall select `MODEL4` explicitly. A detected Model 3
must not be allowed to continue using the Model 4 linker map.

If Model 3 support is later required, it needs a separate image or linker
profile with the reset vector, RST 40 call gate, stack, interrupt handlers,
bank manager replacement, and low-core GEOS ABI relocated into RAM at
`$4000+`. This is not a runtime shortcut.

## 4. Ordered initialization

### 4.1 Enter the bootstrap

1. Disable maskable interrupts and NMI handling.
2. Set a temporary stack in RAM that is not affected by the first mapping
   transition.
3. Preserve the current memory-control state and the stage-2 diagnostic
   status.
4. Ensure the bootstrap and its small data area do not overlap the temporary
   stack.

### 4.2 Identify the platform

Use a profile detector that combines:

* known boot/ROM signature bytes where readable;
* safe memory-control probes;
* verification that writes to the intended RAM area persist;
* a profile-specific capability table.

The detector must not infer Model 4 128K support merely because a write/read
test succeeds in bank 0. Alternate banks must be probed separately.

### 4.3 Establish the executable RAM map

For `MODEL4`:

```text
OUT ($84),$86
```

Then verify that the GEOS common-memory execution area is writable and that
the stage-2/bootstrap code remains accessible.

For `MODEL4P`:

1. Copy any required ROM vectors or constants into RAM.
2. Execute `OUT ($9C),0`.
3. Verify that the expected RAM image is now visible.

For `MODEL3`, do not execute the Model 4P operation. Either transfer to a
Model 3-specific relocated bootstrap or report unsupported hardware.

After the transition, copy any remaining bootstrap state from `$4300-$43FF`
before releasing that page for GEOS use.

### 4.4 Initialize memory and banks

1. Select bank 0.
2. Keep the stack and all interrupt-visible state in common memory or bank 0.
3. Probe alternate banks using a destructive test only in reserved startup
   addresses, preserving and restoring their original contents where
   required.
4. Record the available-bank mask.
5. Install the GEOS-owned bank manager; callers must not write `$84`
   directly.
6. Reject invalid bank counts rather than treating missing RAM as usable.

Every bank transition must preserve the prior bank and interrupt state,
execute from common memory, and restore bank 0 before callbacks, interrupts,
or ordinary GEOS returns.

### 4.5 Install vectors and interrupt ownership

1. Install the common-memory reset/call gate and GEOS RST 40 dispatch path.
2. Install the IM 1 `RST 38h` handler.
3. Install the NMI handler for the GEOS FDC/timeout path.
4. Clear pending device state and establish the interrupt mask image.
5. Keep interrupts disabled until all handlers and their state are valid.

The interrupt handlers must not run from an alternate bank and must not invoke
application callbacks or blocking GEOS services.

### 4.6 Initialize devices

Initialize devices in this order:

1. normal keyboard/video memory mapping;
2. high-resolution graphics profile and visible framebuffer;
3. floppy controller and GEOS disk-driver state;
4. serial mouse UART and receive path;
5. timer/tick source;
6. GEOS workspace, queues, and default desktop state.

Each device must be initialized behind its GEOS platform service. No device
driver may assume LS-DOS SVCs, DCBs, COM driver ownership, or LS-DOS
filesystem services at runtime.

The graphics initializer must select the validated 640x240 mode, clear the
visible surface, and leave the software sprite compositor hidden until the
desktop has drawn its initial contents.

The mouse initializer must leave the pointer hidden until its background has
been saved by the compositor.

### 4.7 Transfer to GEOS

1. Restore bank 0.
2. Select the final GEOS stack.
3. Enable interrupts only after the vectors, masks, and device state are
   consistent.
4. Jump to the converted `_ResetHandle`.

`_ResetHandle` continues the existing GEOS startup path through `FirstInit`,
device-independent GEOS initialization, and desktop entry. It must not repeat
ROM switching or hardware detection already completed by `CrossDeviceInit`.

## 5. Error handling

The bootstrap must distinguish:

* unsupported machine profile;
* failed RAM-map transition;
* insufficient or unavailable alternate RAM;
* vector installation failure;
* graphics initialization failure;
* disk-controller initialization failure;
* mouse/UART unavailable.

The first image may treat unsupported graphics or disk initialization as
fatal. Mouse unavailability should be non-fatal if the GEOS input layer can
publish an explicit unavailable state; it must not fabricate mouse events.

No failure path may leave interrupts enabled with a partially initialized
mapping, return with an alternate bank selected, or continue with a
success-shaped default configuration.

## 6. Memory ownership after startup

The bootstrap owns its code and scratch state until the transfer to
`_ResetHandle` completes. After all required values have been copied:

* `$4300-$43FF` may be returned to the GEOS allocator;
* the temporary stack may be discarded;
* profile data, bank availability, and device state remain in their documented
  GEOS/common-memory locations;
* no later service may depend on the Model 4 boot ROM being mapped.

## 7. Acceptance checks

1. A Model 4 boot reaches `CrossDeviceInit` from the RAM-loaded stage-2 image.
2. Model 4 initialization selects `OUT ($84),$86`, verifies RAM, selects bank
   0, and reaches `_ResetHandle`.
3. Model 4P initialization uses `$9C` only for the 4P profile and verifies the
   post-switch RAM image.
4. Model 3 initialization never issues the 4P ROM-control operation.
5. A Model 3 is rejected or transferred to a separately linked relocated
   profile before using Model 4 addresses.
6. Alternate-bank probing cannot corrupt the bootstrap, stack, vectors, or
   GEOS workspace.
7. Interrupts cannot execute while the active mapping hides their code or
   state.
8. The graphics, disk, keyboard, mouse, and timer services are initialized
   exactly once and own their hardware resources.
9. `_ResetHandle` starts with bank 0 and the final GEOS stack selected.
10. The bootstrap has no runtime dependency on LS-DOS SVCs or filesystem
    services.

## 8. Evidence and unresolved validation

The design is based on:

* `geos-conversion.md` — standalone Model 4 target, 128K RAM, graphics,
  mouse, and boot requirements;
* `generated-specs/geos-lsdos-boot-and-disk-layout.md` — boot chain and
  `$4300` stage-1 location;
* `generated-specs/geos-conversion-memory-model.md` — common memory, bank
  window, stack, and interrupt constraints;
* `generated-specs/trs80-model4-device-usage.md` — Model 4 memory control and
  device ownership;
* `TRS80_LSDOS631L/LSDOS631L/lsdos631/boot4.asm` — Model 4 all-RAM boot
  transition;
* `xtrs-tm/trs_memory.c` — Model 3, Model 4, and Model 4P memory maps;
* `xtrs-tm/xtrsrom4p.z80` — 4P ROM-control port `$9C`.

The exact hardware probe sequence, final GEOS linker addresses, Model 3
relocated ABI, graphics mode constants, and interrupt cadence still require
emulator or hardware validation.
