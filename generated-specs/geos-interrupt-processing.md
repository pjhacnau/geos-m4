# GEOS interrupt processing for the TRS-80 Model 4

## Status and scope

This is the proposed interrupt architecture for the standalone Z80 GEOS
conversion. It preserves the observable GEOS timer, keyboard, mouse, and
process behavior while using the Model 4 interrupt conventions where the
6502 implementation cannot be translated directly.

Sources:

* `geos/kernal/irq/irq.s` — the 6502 GEOS interrupt responsibilities:
  save context, scan keyboard, process mouse, run interrupt vectors, update
  timing state, and restore context.
* `geos/kernal/mainloop/mainloop1.s` — GEOS main-loop processing of buttons,
  timed processes, delays, clock updates, and application callbacks.
* `geotech.txt` — GEOS `InterruptMain`, timers, and logical interrupt vectors.
* `TRS80_LSDOS631L/LSDOS631L/lsdos631/tasker.asm` — Model 4 IM 1 `RST 38h`
  dispatch, interrupt-latch masking, bank restoration, task table, and RTC
  task conventions.
* `TRS80_LSDOS631L/LSDOS631L/lsdos631/sysinit4.asm` — IM 1, stack, `$E0`
  interrupt-mask initialization, `$E4` NMI masking, and startup ordering.
* `TRS80_LSDOS631L/LSDOS631L/lsdos631/fdcdvr.asm` — FDC ports and NMI
  timeout/write path.
* `generated-specs/MOUSE_driver_spec.md` — serial receive interrupt ownership.
* `generated-specs/geos-conversion-memory-model.md` — common-memory stack,
  bank 0 ownership, and bank-safe interrupt requirements.

Facts, strong inferences, and target-specific proposals are identified below.

## 1. Interrupt ownership model

The standalone GEOS kernel owns:

* the Z80 interrupt mode and vectors;
* the maskable interrupt entry at `0038h` (`RST 38h`);
* the NMI entry at `0066h`;
* the Model 4 interrupt mask/latch images;
* the active memory configuration and bank restoration;
* the device dispatch table and interrupt-visible queues.

No application, GEOS desk accessory, or device driver may replace the
hardware vectors directly. GEOS logical vectors such as `intTopVector`,
`intBotVector`, `keyVector`, `mouseVector`, and `inputVector` remain data
callbacks owned by the kernel. A driver registers a bounded device hook with
the kernel; it does not patch `0038h` or `0066h`.

There are two interrupt classes:

| Class | Entry | Initial owner | Purpose |
|---|---|---|---|
| Maskable | `0038h`, IM 1 | GEOS `RST38` dispatcher | RTC/tick, keyboard scan scheduling, serial receive, device task flags |
| Non-maskable | `0066h` | GEOS NMI dispatcher | FDC data/timeout/write completion only |

NMI has higher priority by hardware. It must remain short and must not call the
maskable dispatcher or any blocking GEOS service.

## 2. IM 1 and `RST 38h` dispatcher

### 2.1 Initialization

During standalone startup:

1. Disable interrupts.
2. Set the active stack to common memory below `$8000`.
3. Install a common-memory jump at `0038h` to `geos_rst38`.
4. Install a common-memory NMI entry at `0066h`.
5. Initialize IM 1.
6. Clear the interrupt latch/mask images.
7. Enable only the validated RTC and required serial receive sources.
8. Enable interrupts after device queues, bank state, and `MainLoop` state are
   initialized.

This follows the LS-DOS sequence of selecting IM 1, setting a safe stack,
initializing `$E0` and `$E4`, and enabling interrupts only after system state
is valid. Exact mask bits remain a hardware-profile constant; do not infer
undocumented bits from a GEOS application.

### 2.2 Entry and context save

`geos_rst38` shall be entirely reachable in common memory and shall:

1. Enter with maskable interrupts disabled by Z80 hardware.
2. Save `AF`, `BC`, `DE`, `HL`, `IX`, `IY`, and the alternate register set
   before using them.
3. Save the current `SP`, logical bank number, memory-configuration image, and
   any device-dispatch scratch in common memory.
4. Set an `irq_in_handler` guard and a tasker/status flag.
5. Select the common/regular mapping required to access the kernel's
   interrupt state, analogous to LS-DOS `TASKER` bringing up regular 64K.

The active stack and the save frame must never reside in the banked
`$8000-$FFFF` window. If the interrupted code selected bank 1 or 2, the
dispatcher records that bank and restores it only after all common-memory
dispatch is complete. It must not access bank-specific application state
after selecting bank 0 unless a device explicitly owns and safely maps that
state.

### 2.3 Source sampling and priority

After the context is safe, sample the Model 4 interrupt latch using the
LS-DOS convention: read the latch at the configured interrupt-latch port,
invert it if required by the Model 4 hardware, and AND it with the enabled
mask image. The latch port and polarity shall be isolated in the hardware
profile; the LS-DOS default is the `$E0` interrupt-mask/latch path.

Dispatch sources in this order:

1. **FDC/NMI state already latched** — only if the platform exposes a
   maskable FDC completion indication; otherwise FDC remains NMI-only.
2. **RTC/tick source** — acknowledge the clock source and increment the
   common `geos_tick_count`.
3. **Serial receive** — let the mouse driver drain available UART bytes into
   its bounded packet buffer.
4. **Keyboard schedule** — run or schedule one bounded matrix scan.
5. **Other registered device hooks** — in fixed table order.

Process every active source indicated by the sampled mask, not just the first
one, while enforcing a fixed maximum service budget. If the budget is
exceeded, leave a pending bit for the next interrupt and return; never loop
indefinitely because a device latch is stuck.

The exact bit assignment for RTC and other Model 4 sources must come from the
selected LS-DOS/hardware profile. The serial receive bit is bit 5 of `$E0` in
the existing `MOUSE+` design. Do not enable the serial error bit unless the
driver implements and clears its error condition.

## 3. RTC, timing, and GEOS work scheduling

### 3.1 Tick source

Use the Model 4 RTC interrupt as the GEOS heartbeat. LS-DOS `TASKER` clears or
acknowledges the RTC source through the Model 4 clock interface and schedules
its clock tasks from that event. Define `GEOS_TICK_HZ` in the hardware profile:

* default target: 60 Hz when the Model 4 clock is configured accordingly;
* alternate profile: 50 Hz where the installed clock/emulator reports 50 Hz.

Do not hard-code C64 60 Hz semantics into Z80 hardware code. Convert the
hardware tick into GEOS timer units through a fixed accumulator so timed
processes and delays remain stable at either cadence.

### 3.2 Work split

The maskable handler performs only:

* hardware acknowledgement;
* `geos_tick_count` and timer-decrement updates;
* bounded keyboard scan scheduling;
* serial/mouse byte ingestion;
* setting pending flags for `MainLoop`;
* optional invocation of explicitly registered interrupt-safe hooks.

`MainLoop` performs:

* GEOS `DoCheckButtons`/mouse event dispatch;
* GEOS timed-process callbacks;
* delay callbacks and clock display updates;
* `intTopVector`/`intBotVector` logical callbacks that are not explicitly
  interrupt-safe;
* application `appMain` and other ordinary GEOS callbacks.

This retains GEOS's observable run-loop behavior while avoiding arbitrary Z80
code, graphics operations, disk I/O, or banked application code in the ISR.
The `InterruptMain` compatibility service shall mark pending interrupt work
and optionally run only the documented interrupt-safe portion; it must not
silently execute a full application callback at interrupt level.

## 4. Keyboard and serial integration

### 4.1 Keyboard

The RTC path invokes the keyboard scanner at the configured scan cadence or
sets `keyboard_scan_pending` for the next safe dispatch. It uses the scanner
and queue defined by `generated-specs/geos-keyboard-setup.md`.

The ISR may write translated bytes to the common GEOS keyboard ring, but it
must not invoke `keyVector`. `MainLoop` transfers the first byte to `keyData`
and dispatches the logical callback. A scan already in progress is skipped
using the keyboard re-entrancy guard.

### 4.2 Serial mouse

The serial mouse driver described in
`generated-specs/geos-mouse-setup.md` is the exclusive owner of `$E8-$EB` and
receive-mask bit 5 at `$E0` while enabled. The COM driver, terminal code, and
applications must not share those resources. Enable/disable operations update
the ownership record and interrupt mask atomically.

The ISR calls only the mouse driver's bounded byte-receive routine. It must
not perform packet-to-GEOS coordinate callbacks, graphics pointer movement,
or UART reconfiguration. Packet decoding publishes common-memory state for
`MainLoop`; the GEOS mouse vectors and software pointer are updated only
after the state snapshot is stable.

The existing driver evidence uses UART ports `$E8-$EB`, enables receive
interrupt bit 5 through `$E0`, and is dispatched by the LS-DOS tasker model.
The standalone GEOS implementation may reuse those hardware conventions but
must register through the GEOS interrupt owner and restore the interrupt mask
when the mouse driver is disabled.

## 5. NMI and floppy-controller integration

### 5.1 NMI contract

Use NMI only for FDC events that cannot safely be handled through the
maskable path, especially write-sector timeout/data handling. The FDC source
uses:

| Resource | Model 4 convention |
|---|---|
| FDC command/status | `$F0` |
| FDC track | `$F1` |
| FDC sector | `$F2` |
| FDC data | `$F3` |
| Drive select | `$F4` |
| NMI mask | `$E4` |

The NMI handler shall:

1. Save only the registers needed for the bounded FDC operation in common
   memory.
2. Read/clear the FDC/NMI condition and disable the relevant `$E4` source.
3. Update common FDC completion, timeout, or error state.
4. Set `disk_nmi_pending` for the disk service.
5. Restore the saved context and return with the Z80 NMI return instruction.

It must not switch to an application bank, call `MainLoop`, invoke a GEOS
callback, or perform a potentially blocking retry. The disk service consumes
`disk_nmi_pending` after the controller is idle.

### 5.2 Maskable/NMI exclusion

FDC operations must not depend on both handlers mutating the same controller
state concurrently. The disk driver owns a common-memory FDC state record and
uses a short critical section when changing `$E4`, controller commands, or
transfer pointers. A maskable interrupt may set a pending flag, but it must
not alter the active transfer buffer while NMI owns the transfer.

The LS-DOS source uses `RET` in some resident NMI helper paths; the standalone
Z80 kernel shall use the architecturally correct NMI return sequence and
validate it against the Model 4 emulator/ROM before enabling FDC NMI service.

## 6. Bank safety and critical sections

The dispatcher follows the GEOS memory model:

* common lower memory contains vectors, ISR/NMI code, the active stack, saved
  context, device state, tick counters, and pending flags;
* bank 0 contains ordinary GEOS variables and buffers;
* banks 1 and 2 are never assumed visible to an interrupt;
* bank switching is disabled or guarded while `$84` and its saved image are
  being changed;
* the dispatcher restores the interrupted memory configuration before return;
* no callback or `EI` occurs while a temporary bank or keyboard/video mapping
  is active.

If a device needs a banked buffer, it must copy data to a common/bank-0 queue
before re-enabling ordinary GEOS execution. A device handler that cannot meet
this rule is not interrupt-safe and must be polled from `MainLoop`.

## 7. Logical vectors and registration

Maintain a common-memory interrupt registration table containing:

* device source mask;
* acknowledge routine;
* bounded service routine;
* pending flag;
* enable/disable callback;
* interrupt-safe declaration.

`intTopVector` and `intBotVector` remain GEOS logical hooks. They are called
from `MainLoop` unless explicitly registered as safe, preserving the 6502
concept without allowing arbitrary application code at interrupt level.

Registration and mask changes run with interrupts disabled. The update is
atomic: write the table entry first, then update the hardware mask, and clear
the source before enabling it. Removal disables the source before clearing the
entry, matching the serial mouse driver's enable/remove lifecycle.

## 8. Startup and shutdown

Startup order:

1. `DI`; set the common stack and common interrupt/NMI vectors.
2. Select IM 1 and initialize the memory-configuration image.
3. Clear pending flags, tick counters, registration tables, and saved context.
4. Disable FDC NMI and all maskable device sources.
5. Initialize the RTC/tick source and its profile cadence.
6. Initialize keyboard scanning and the serial mouse buffer/driver.
7. Initialize the disk driver and enable FDC NMI only while a transfer needs it.
8. Enable RTC and serial receive masks.
9. `EI`; enter the GEOS initialization path and then `MainLoop`.

Shutdown/reset:

1. `DI`.
2. Disable maskable sources and `$E4` NMI sources.
3. Wait for or abort an active FDC transfer using the disk service contract.
4. Restore the pre-GEOS interrupt masks, vectors, memory mapping, and stack if
   the boot environment requires it.
5. Clear GEOS pending state without clearing application logical vectors
   belonging to a still-live caller.

## 9. Acceptance checks

1. IM 1 vectors every maskable interrupt through common `RST 38h` code.
2. The dispatcher preserves all Z80 registers, bank selection, memory mapping,
   stack, and return state.
3. RTC ticks advance at the selected 50/60 Hz profile and drive keyboard/timer
   pending work without executing arbitrary application code in the ISR.
4. Serial mouse receive bytes are buffered without graphics or callbacks in
   interrupt context.
5. FDC NMI completion/timeout updates disk state and never corrupts GEOS stack
   or bank state.
6. A stuck or repeated source cannot hang the dispatcher; pending work is
   bounded and retried.
7. Disabling/removing a device restores its mask and leaves no stale handler.
8. Main-loop dispatch produces the expected GEOS keyboard, mouse, timer,
   process, and logical-vector behavior.
9. Interrupts cannot observe a partially switched `$84` bank configuration.
10. A full-screen graphics, disk, or bank operation cannot be re-entered by an
    unsafe interrupt callback.

## 10. Confidence and unresolved points

**Observed:** GEOS 6502 IRQ responsibilities, Model 4 IM 1 and `RST 38h`
tasker structure, RTC task scheduling, serial receive interrupt bit 5,
`$E0`/`$E4` device-control roles, FDC NMI use, and bank restoration needs.

**Strongly supported:** one common-memory dispatcher, deferred application
callbacks, common-memory interrupt state, and NMI separation for FDC work.

**Requires validation:** exact RTC latch bit and acknowledgement sequence,
50 versus 60 Hz configuration, all `$E0` source bit assignments, FDC NMI
polarity/return behavior on the target emulator, and the maximum safe ISR
service budget.
