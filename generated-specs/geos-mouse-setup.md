# GEOS mouse setup for the TRS-80 Model 4

## Status and scope

This specification extends `geos-interrupt-processing.md` to resolve the
standalone GEOS mouse setup. The mouse driver exclusively owns the Model 4
UART while enabled. It uses the hardware and packet evidence from
`generated-specs/MOUSE_driver_spec.md`, but exposes the GEOS mouse ABI rather
than LS-DOS SVC 120 or resident-module hooks.

The design follows the same decision order as the interrupt and API/ABI
specifications:

1. preserve the observable GEOS contract;
2. assign one owner to hardware vectors, ports, buffers, and lifecycle;
3. keep hardware-specific work behind a kernel service boundary;
4. perform only bounded, interrupt-safe work in the ISR;
5. defer callbacks, graphics, and application-visible effects to `MainLoop`;
6. report unsupported, unavailable, or invalid states explicitly.

## 1. Ownership and compatibility boundary

### 1.1 Exclusive UART ownership

When the mouse is enabled, the GEOS mouse driver owns:

| Resource | Ownership |
|---|---|
| `$E8` | UART reset/modem-control access |
| `$E9` | Baud-rate generator |
| `$EA` | UART control/status |
| `$EB` | Receive/transmit data |
| `$E0` bit 5 | Serial receive interrupt enable |
| `0038h` | GEOS interrupt owner remains authoritative; mouse registers a bounded hook |
| Receive packet buffer | Mouse driver |

The COM driver, terminal protocol, arbitrary serial I/O, and application code
must not use these resources while the mouse is enabled. A request to enable
the mouse while another UART owner is active fails explicitly with a device
busy/unavailable result. The driver must not silently reconfigure a terminal
or steal an unknown interrupt hook.

The driver may restore a previous UART configuration and receive mask only if
it saved a valid GEOS-owned configuration at enable time. Otherwise disable
leaves the UART disabled and reports that restoration is unavailable.

### 1.2 GEOS-visible boundary

Applications see only the existing GEOS mouse state and calls:

* `mouseXPos`, `mouseYPos`, and `mouseData`;
* `StartMouseMode`, `ClearMouseMode`, `MouseOff`, and `MouseUp`;
* `mouseVector`, `inputVector`, `mouseFaultVec`, and `otherPressVec`;
* `DoCheckButtons`/`MainLoop` event behavior;
* `IsMseInRegion` and related coordinate services.

Applications do not see UART ports, packet phases, raw deltas, receive
interrupt masks, or packet buffers. The driver must not add an LS-DOS-style
SVC 120 dependency to the GEOS ABI.

## 2. UART configuration

The initial target is the two-button serial mouse and the documented
Microsoft-compatible packet path:

* baud: 1200;
* format: 8 data bits, no parity, 1 stop bit;
* baud-register image: `$77`;
* UART control image: `$6C`;
* receive interrupt: `$E0` bit 5.

Enable sequence:

1. Disable maskable interrupts and mark the UART owner as `MOUSE`.
2. Save the GEOS UART ownership/configuration and `$E0` mask image.
3. Reset the UART through `$E8` using a hardware-profile reset value.
4. Program `$E9 = $77` and `$EA = $6C`.
5. Clear stale receive/status state by reading the status and draining only
   bytes that are known to belong to the newly enabled mouse session.
6. Register the mouse receive hook with the GEOS IM 1 dispatcher.
7. Set `$E0` bit 5 and clear any stale mouse packet state.
8. Re-enable interrupts.

The reset value written to `$E8` is not established by the disassembly and
must remain a profile constant validated on the emulator or hardware. Do not
copy an arbitrary accumulator value into a claimed protocol guarantee.

Disable sequence:

1. Disable `$E0` bit 5 before removing the receive hook.
2. Mark the UART owner inactive so a late handler cannot enqueue bytes.
3. Preserve or discard the partial packet according to the lifecycle request.
4. Reset/disable the UART if required by the hardware profile.
5. Restore only the saved GEOS UART/mask state that is still owned by GEOS.
6. Clear mouse pending flags and release mouse-owned buffers.

Enabling, disabling, and changing settings are serialized with the interrupt
dispatcher. The ISR cannot observe a half-updated owner record.

## 3. Packet decoding and normalized state

### 3.1 Two-button packet

Use the Microsoft-compatible three-byte packet documented by `MOUSE+`:

```text
byte 1: 1 L R Y7 Y6 X7 X6
byte 2: 0 X5 X4 X3 X2 X1 X0
byte 3: 0 Y5 Y4 Y3 Y2 Y1 Y0
```

The first byte is a synchronization/header byte. The high X/Y bits and
button bits are captured from it; the next two bytes provide signed six-bit
deltas. X increases right and Y increases down in the GEOS coordinate system.

The decoder shall:

1. search for a valid header;
2. collect exactly two data bytes;
3. reject invalid data bytes and return to header search;
4. apply signed deltas to internal position counters;
5. clamp counters to the configured physical/compatibility range;
6. publish a complete state snapshot to the GEOS event layer.

The active-low button convention is normalized before publishing:

| Physical bit | Meaning | GEOS state |
|---:|---|---|
| 2 | Left; `0` pressed | Left button state |
| 1 | Middle; `0` pressed | Middle button state |
| 0 | Right; `0` pressed | Right button state |

`$07` means no button is pressed. The GEOS-facing `mouseData` format shall
follow the checked-out GEOS convention; packet polarity must not leak into
application code.

### 3.2 Optional three-button path

The Mouse Systems five-byte protocol described in `MOUSE_driver_spec.md` is
not required for the initial target, which specifies a two-button mouse. The
driver may reserve a protocol-profile entry for it, but enabling that profile
requires an explicit build/runtime selection and packet tests. An unsupported
three-button request returns an explicit unsupported result and leaves the
two-button owner/configuration unchanged.

### 3.3 Position units

Keep raw signed deltas and normalized absolute counters in the driver state,
but publish coordinates in the active GEOS physical coordinate space:

* X: `0..639`;
* Y: `0..239`.

The graphics backend's compatibility transform is applied only when GEOS
logical 320x200 hit regions or legacy APIs require it. The mouse driver does
not know about graphics sprites or screen scaling. This prevents packet
decoding from becoming coupled to the graphics implementation.

Sensitivity is a driver setting applied to deltas before clamping. The first
profile may reuse `MOUSE+`'s additive sensitivity rule, but the setting and
its range must be explicit and must not cause 16-bit overflow. A malformed
setting returns an invalid-parameter result without changing the prior
configuration.

## 4. Interrupt path and buffering

### 4.1 ISR responsibilities

The mouse receive hook registered with `geos_rst38` may:

* test `$EA` receive-ready status;
* read one or a bounded number of bytes from `$EB`;
* advance packet phase and decode packet-local state;
* update a common-memory raw packet/state buffer;
* set `mouse_packet_pending`, `mouse_input_pending`, or `mouse_fault_pending`.

It must not:

* call `mouseVector`, `inputVector`, `mouseFaultVec`, or `otherPressVec`;
* move or redraw the software pointer;
* call graphics, disk, bank, dialog, or blocking services;
* change UART configuration;
* access buffers in banks 1 or 2;
* wait for another byte or spin on UART status.

This is the mouse-specific application of the interrupt decision that arbitrary
GEOS callbacks execute from `MainLoop`, not interrupt context.

### 4.2 Buffer design

Use common-memory, bounded storage:

* a small raw receive ring for UART bytes;
* packet phase and header/data scratch;
* one latest complete position/button snapshot;
* sticky fault bits and an overrun counter.

The ISR drops the newest byte or packet when the raw ring is full and sets a
visible fault/overrun flag. It must not overwrite unread bytes or corrupt the
phase state. `MainLoop` drains the ring and consumes complete snapshots.

If motion arrives faster than `MainLoop`, coalesce complete snapshots while
preserving button transitions. A button press/release transition must not be
lost merely because multiple motion packets were coalesced. If the bounded
transition queue overflows, set a mouse fault and retain the most recent
stable button state.

UART status errors are handled explicitly:

* overrun, framing, or parity error: clear/acknowledge the documented UART
  status, discard the partial packet, set a fault bit, and resume header search;
* no receive-ready bit: return immediately;
* unexpected header/data byte: discard the incomplete packet and resynchronize;
* raw-ring overflow: set overflow state and continue without blocking.

The initial target may leave the UART error interrupt disabled as in `MOUSE+`,
but receive-status errors must still be detected when the status register
exposes them during a receive operation.

## 5. GEOS event and vector integration

### 5.1 Main-loop processing

`MainLoop` consumes pending mouse state in this order:

1. acknowledge and snapshot the latest complete driver state;
2. clamp to the active GEOS mouse region;
3. compare position and buttons with the previous published state;
4. update `mouseXPos`, `mouseYPos`, and `mouseData`;
5. hide, move, and redraw the software pointer using the graphics compositor;
6. set the appropriate GEOS press flags;
7. dispatch `inputVector` for movement and `mouseVector` for button changes;
8. dispatch `mouseFaultVec` once for newly reported fault state;
9. clear only faults that have been observed and acknowledged.

This matches the existing GEOS `ProcessMouse`/`DoCheckButtons` split: device
state is updated before logical callbacks, and callback dispatch is separate
from pointer drawing. A callback sees a stable pointer position and button
state.

### 5.2 Mouse modes

Preserve the GEOS lifecycle:

* `StartMouseMode` enables logical mouse operation, initializes or preserves
  the requested position, installs the normal mouse/input vectors, and
  enables the UART driver if this is the first owner.
* `MouseUp` marks the pointer active without taking UART ownership twice.
* `MouseOff` stops pointer/event publication but may leave the UART receiving
  if a kernel policy requires state retention; the default profile disables
  receive interrupts to reduce work.
* `ClearMouseMode` disables publication, hides the pointer, removes the
  vectors owned by GEOS, and disables the UART when no other mouse client
  exists.

If an application has replaced a vector, shutdown restores the saved vector
only when it is still the vector installed by the mouse mode. It must not
overwrite a newer application owner.

### 5.3 Region and coordinate policy

The active mouse region is physical `0..639` by `0..239`. Legacy logical
320x200 regions are transformed by the centralized graphics compatibility
mapping before comparison. `IsMseInRegion`, menu bounds, dialogs, and pointer
clamping must use the same normalized coordinate space.

At display edges, clamp the pointer origin so the fixed-size pointer bitmap is
clipped by the graphics compositor rather than scaled. A position update that
does not change the clamped coordinate produces no movement callback.

## 6. ABI and error behavior

The UART and packet protocol are implementation details. The GEOS API/ABI
remains the only application boundary:

* preserve GEOS register/workspace and flag conventions for mouse calls;
* keep callbacks as logical two-byte vectors;
* do not expose LS-DOS SVC numbers, `@GTMOD`, `HIGH$`, `0048h`, or `$MOUSE`;
* return the GEOS-equivalent unsupported/invalid/busy result for unavailable
  protocol profiles, invalid settings, or an occupied UART;
* never return success with stale or fabricated position data.

The call gate must serialize mouse lifecycle calls with interrupt dispatch,
restore the prior interrupt-enable state, and return with the configured
mouse mode and vectors consistent even after a failure.

## 7. Bank safety and critical sections

All UART owner state, receive rings, packet scratch, normalized snapshots,
fault bits, and saved mask images live in common memory or bank 0. The ISR
never selects bank 1 or 2. A GEOS RAM service cannot switch banks while a
mouse snapshot is being copied or while the owner/mask record is updated.

Use short `DI`/`EI` critical sections for:

* registering/removing the receive hook;
* changing `$E0` bit 5;
* swapping the published snapshot;
* changing protocol, sensitivity, or coordinate-range settings.

Do not hold interrupts disabled while waiting for UART data or drawing the
pointer. Pointer rendering occurs in `MainLoop` through the software sprite
compositor, not in the UART handler.

## 8. Startup, disable, and failure recovery

Startup sequence:

1. Confirm the selected mouse profile and UART is not owned.
2. Reserve common-memory state and clear packet/ring/fault state.
3. Save GEOS UART/mask ownership state.
4. Configure the UART and register the GEOS receive hook.
5. Enable receive interrupts and begin header synchronization.
6. Keep the pointer hidden until the first valid state is available or the
   configured startup position is explicitly accepted.

Failure recovery:

* If no valid packet arrives within a configurable timeout, report mouse
  unavailable but keep the driver installed and resynchronizing.
* If repeated UART errors exceed the fault threshold, disable receive
  interrupts, preserve the last valid position, and report a sticky fault.
* Re-enable retries only through an explicit mouse enable/reset operation;
  never reset the UART from the ISR.
* If another owner is detected during enable, leave all prior UART state
  unchanged and return busy.

## 9. Acceptance checks

1. Enabling the mouse exclusively owns `$E8-$EB` and `$E0` bit 5.
2. The UART is configured for the validated 1200 baud, 8N1 profile.
3. A two-button packet updates X/Y and active-low button state correctly,
   including negative deltas, resynchronization, and clamping.
4. UART overrun/framing/parity errors and raw-ring overflow are explicit
   faults, not silent success.
5. The ISR performs no graphics, disk, bank-switch, blocking, or callback work.
6. `MainLoop` publishes stable GEOS state before moving the pointer or
   invoking logical vectors.
7. `StartMouseMode`, `MouseOff`, `MouseUp`, and `ClearMouseMode` preserve
   vector ownership and do not double-enable or leak the UART owner.
8. Legacy 320x200 hit regions and native 640x240 regions agree with the
   graphics transform.
9. An occupied UART or unsupported protocol returns an explicit failure and
   does not alter the existing owner.
10. Disabling the mouse restores the saved GEOS UART/mask state when valid and
    otherwise leaves the UART safely disabled.

## 10. Confidence and unresolved points

**Observed:** UART ports `$E8-$EB`, receive mask bit 5 at `$E0`, the 1200/8N1
configuration, two-button packet structure, active-low button encoding,
`MOUSE+` range/sensitivity behavior, and GEOS logical mouse vectors.

**Strongly supported decisions:** exclusive UART ownership, bounded ISR packet
ingestion, common-memory buffering, deferred pointer/callback work, and
explicit lifecycle/error results.

**Requires validation:** the UART reset value at `$E8`, exact Model 4 status
error-clearing sequence, the chosen raw-to-640x240 sensitivity profile,
timeout thresholds, and whether the target emulator exposes the same receive
interrupt latch polarity as LS-DOS.
