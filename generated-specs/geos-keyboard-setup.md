# GEOS keyboard setup for the TRS-80 Model 4

## Status and scope

This is the proposed keyboard design for the standalone GEOS conversion
described by `geos-conversion.md`. It replaces the C64 keyboard implementation
while preserving the GEOS input-facing behavior used by `GetNextChar`,
`GetString`, `keyVector`, and `MainLoop`.

The design is based on:

* `TRS80_LSDOS631L/LSDOS631L/lsdos631/kidvr.asm`, which defines the Model 4
  row addresses, matrix-change scan, modifiers, special keys, repeat timing,
  and translation tables.
* `generated-specs/trs80-model4-device-usage.md`, section 2, which records the
  hardware boundary and rejects LS-DOS keyboard buffers as a GEOS interface.
* `geos/kernal/keyboard/keyboard3.s`, which defines the GEOS queue and the
  `$00` empty result from `GetNextChar`.
* `geos/kernal/vars/vars.s`, which reserves `KbdQueHead`, `KbdQueTail`,
  `KbdQueFlag`, and a 16-byte `KbdQueue`.
* `geos/kernal/mainloop/mainloop1.s`, which drives application work from the
  main loop.
* `geotech.txt` and `generated-specs/geos-calling-conventions.md`, which define
  `keyVector` and asynchronous `GetString` behavior.

Facts extracted from the sources are separated from implementation choices
below. The exact final key table still requires emulator or hardware
validation.

## 1. Hardware-facing scanner

### 1.1 Row addresses

Use the Model 4 keyboard matrix addresses from `kidvr.asm`:

| Matrix row | Address |
|---:|---:|
| 0 | `$F401` |
| 1 | `$F402` |
| 2 | `$F404` |
| 3 | `$F408` |
| 4 | `$F410` |
| 5 | `$F420` |
| 6 | `$F440` |
| 7 and modifier state | `$F480` |

These are memory-mapped keyboard rows, not serial or floppy ports. Before
accessing `$F4xx`, enter the normal keyboard/video RAM mapping using the
platform's protected mapping helper and restore the prior mapping afterward.
The scanner must not assume that keyboard rows are visible while an alternate
128K bank is selected.

### 1.2 Matrix-change algorithm

Maintain an eight-byte `kbd_matrix_previous` image. On each scan:

1. Read all eight rows into a current image.
2. Compare each current row with its previous row.
3. Treat a transition into the active-bit state as a key press, subject to
   confirmation of polarity in the emulator or hardware.
4. Update the saved image even when no event is emitted.
5. Translate only a bounded number of new transitions per scan; defer the rest.

Do not rescan or mutate the matrix image recursively from a key callback.
`kbd_scan_busy` must guard both interrupt and main-loop entry. A second entry
returns without changing queue state.

## 2. Translation and modifier state

### 2.1 Translation table

Create a source-controlled table indexed by `(row, column, modifier state)`.
It must cover printable characters, Enter, line feed where required, Delete,
Insert, arrows, Break, function keys, Control-letter values `$01`-`$1A`,
shifted punctuation, and the Model 4 Clear/Caps behavior.

`kidvr.asm` supplies the starting evidence through `KBTBL` and `SPCLTB`, and
contains special handling for Shift, Control, Clear, Break, arrows, Enter,
function keys, and caps state. Do not copy those tables blindly into GEOS:
the output must be the GEOS key-code values expected by converted
applications. geoWrite treats values below `$20` as control keys, treats
Return and Tab as text input, and treats the high-bit shortcut range
separately (`geowrite/geoWrite-2.s`, `processKbdQueue`).

Keep the table separate from the scanner so a later keyboard variant can
replace mappings without changing queue or callback logic.

### 2.2 Modifier semantics

Sample modifier state from the same matrix read as the key event. Define these
states explicitly:

| State | Required behavior |
|---|---|
| Shift | Select shifted printable/special mapping. |
| Control | Select control-letter mapping in the GEOS control-code range. |
| Clear/Caps | Apply the target case rule and preserve an explicit Clear result where needed. |
| Break | Generate the configured Break event without invoking callbacks in the scanner. |

When multiple modifiers are down, use deterministic precedence documented in
the table: Control combination first, then Clear/Caps and Shift adjustments.
Do not silently conflate Clear/Caps with Shift.

## 3. Debounce, repeat, and queue

`kidvr.asm` records a first repeat delay of approximately 0.75 seconds and a
repeat interval of approximately 0.067 seconds. Use these as the initial
profile, subject to validation.

Maintain per-held-key state containing translated identity, debounce state,
repeat deadline, and repeatability. Generate one press after debounce, then
repeats after the initial delay. Do not repeat Break, modifier-only
transitions, or function keys unless explicitly enabled. Release events remain
internal scanner state and are not placed in the GEOS character queue.

Use the existing GEOS queue contract:

* `KbdQueHead` is the next byte to consume.
* `KbdQueTail` is the next byte to write.
* `KbdQueue` remains a 16-byte ring.
* Updates are atomic with respect to scanning and `GetNextChar`.
* A full queue drops the newest translated event and sets a diagnostic
  overflow flag; it never overwrites unread input.
* `GetNextChar` returns the next byte or `$00` when the queue is empty.

The queue contains translated GEOS bytes, never matrix coordinates or
LS-DOS-specific status values. LS-DOS's `$FF80` type-ahead buffer and `@CTL`
functions are not reused.

## 4. Main-loop and callback integration

The scanner/queue producer must never call `keyVector` directly from an
interrupt. The GEOS event layer shall remove one queued byte, store it in
`keyData`, set the key-press state, and invoke the logical `keyVector` if it
is non-zero. Remaining bytes stay queued for subsequent `GetNextChar` calls.

This preserves the existing GEOS pattern in which an application callback
receives the first key through `keyData` and drains the queue with
`GetNextChar`. geoWrite's `processKbdQueue` handles Delete/Insert specially,
accepts Return and Tab as text, stops on control codes, and continues reading
until `GetNextChar` returns `$00`.

`keyVector` at `$84A3-$84A4` is a logical GEOS vector, not the Z80 hardware
interrupt vector. The kernel owns hardware interrupt dispatch and validates
that a logical callback is non-zero before calling it.

Preserve asynchronous `GetString` behavior: Return completes text input,
Break/Escape follows the documented cancellation path, and completion clears
or restores `keyVector` without leaving a stale callback installed.

## 5. Polling and interrupt ownership

Prefer a periodic interrupt-driven scan feeding the queue, with `MainLoop`
responsible for callback dispatch. If the first standalone boot lacks a stable
periodic interrupt, call the same scanner from `MainLoop` and retain identical
queue and translation behavior.

Both modes share one scanner entry point and `kbd_scan_busy` guard. Switching
modes must not reset queued characters, repeat deadlines, or modifier state.
Keyboard work is bounded and must not perform disk I/O, bank allocation,
graphics calls, dialogs, or blocking waits.

On interrupt entry and exit, preserve the active GEOS bank and restore bank 0
before normal callbacks, save all registers used by the interrupt path, and
restore the caller-visible interrupt state and memory mapping.

## 6. Startup and shutdown

After common RAM/bank setup and before the first desktop `MainLoop` iteration:

1. Select protected normal keyboard/video RAM mapping.
2. Store the initial eight-row image so held keys do not create phantom presses.
3. Clear the GEOS queue and reset head, tail, overflow, repeat, and busy state.
4. Install the periodic hook, or enable main-loop polling.
5. Leave `keyVector` under its normal GEOS owner; initialization must not
   overwrite an application callback.

Shutdown disables the scan source, restores prior interrupt/mapping state, and
clears only keyboard-owned state. It must not clear an application-installed
`keyVector` without following GEOS vector ownership.

## 7. Acceptance checks

1. Every matrix row produces its expected unshifted and shifted character.
2. Control letters, Clear/Caps, Break, Enter, arrows, Delete/Insert, and
   function keys match the checked-in translation table.
3. Repeatable keys produce one press, then the configured delay and period;
   non-repeatable keys do not repeat.
4. Debounce prevents duplicate press events.
5. Empty, one-byte, wraparound, and full-queue cases preserve `GetNextChar`.
6. `keyVector` receives the first key through `keyData`, and applications can
   drain subsequent keys with `GetNextChar`.
7. `GetString` completes on Return and cancels cleanly on Break/Escape.
8. Scanning is bank-safe and works in both interrupt and polling modes.

## 8. Confidence and unresolved points

**Observed:** Model 4 row addresses, LS-DOS matrix-delta scanning, special-key
categories, approximate repeat timing, GEOS queue size and empty value, the
`keyVector` address, and geoWrite's queue-draining pattern.

**Proposed:** GEOS-owned queue, scanner/translator separation, main-loop
callback dispatch, bounded non-blocking scanning, and shared polling/interrupt
implementation.

**Requires validation:** matrix active-bit polarity, every row/column's final
translation, exact Clear/Caps and Break behavior, repeatability of
function/navigation keys, and the periodic interrupt cadence of the standalone
boot image.
