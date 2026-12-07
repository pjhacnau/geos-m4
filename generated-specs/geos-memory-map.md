# GEOS-M4 memory map and application-area ownership

This specification records the final kernel/application memory split. It
resolves the conflict where the kernel image at `$1300-$4EA7` occupied the
original GEOS application area (`APP_RAM` `$0400`, overlay area `$3244`,
geoWrite record 8 at `$0680`). See `geos-conversion-memory-model.md` for the
compatibility reservations and `geos-bank-manager.md` for the RAM services.

## Decision

Everything below `$7F40` belongs to GEOS applications and the GEOS back
screen. The kernel image runs from upper memory, which is the part of the
Model 4 address space that the extra 32K banks replace, and only a 64-byte
code core plus a bounce buffer sit in common memory.

The alternative (moving the application base above the kernel) was rejected
because geoWrite and other converted applications depend on `$0400`,
`$0680` and `$3244`, and because overlays and application stacks need the
contiguous area `$0400-$5FFF`.

## Map (bank 0 selected, Model 4 map `$86`)

| Range | Owner | Notes |
|---|---|---|
| `$0000-$00FF` | GEOS low core | R0-R15 at `$02-$21`, RST 38/40 and NMI vectors (`InstallVectors`) |
| `$0100-$03FF` | reserved | zero-page extension and ABI growth |
| `$0400-$5FFF` | application / overlay area | `APP_AREA_BASE`-`APP_AREA_END`; kernel never writes it |
| `$6000-$7F3F` | graphics back buffer | `GFX_BACK` = original `BACK_SCR_BASE`, 8000 bytes |
| `$7F40-$7F7F` | common core | `common.asm`: `CurrentMemConfig`, `BankXfer`, `BankPeek`, `BankPoke` |
| `$7F80-$7FFF` | RAM bounce buffer | `RAM_BOUNCE`, two `RAM_CHUNK` (64-byte) halves |
| `$8000-$81FF` | main stack | `GEOS_STACK` = `$8200`, grows down |
| `$8200-$82FF` | interrupt stack | `GEOS_IRQ_STACK` = `$8300` |
| `$8490-$85FF` | kernel state and vectors | `GEOS_*`, `MOUSEVECTOR`, text workspace; filesystem runtime state at `$84E9-$84FA` |
| `$8600-$8FFF` | disk/BAM caches, filesystem buffers, scratch | |
| `$9000-$AF3F` | graphics front buffer | `GFX_SHADOW` |
| `$B000-$EFFF` | kernel image | `KERNEL_BASE`-`KERNEL_LIMIT`; currently ends near `$DC75` |
| `$F000-$F0FF` | RAM page map | `RAM_PAGEMAP` |
| `$F400-$FFFF` | memory-mapped keyboard and video | not RAM in map `$86` |

Only the common core and bounce buffer must remain visible while hardware
bank 1 or 2 replaces `$8000-$FFFF`. Stacks and ISR code live in upper memory
because interrupts are off, and the stack is not touched, between selecting
a bank and returning to bank 0. `BankXfer` loads its registers first, so the
`CALL`/`RET` pair always runs with bank 0 selected.

## Boot constraints

LBOOT still owns `$0200-$12FF` and `$4000-$43FF` while it loads the CMD, but
the kernel no longer loads any record there. The CMD has exactly two load
areas: the common core record at `$7F40` and the kernel at `$B000`. The
transfer address is `$B000`. `set_cmd_start.py`/`check_dmk.py` reject any
record outside `$7F40-$7F7F` and `$8000-$EFFF`
(`check_load_range`), which also keeps loaded code away from the application
area, the back buffer, the bounce buffer, the page map and the keyboard.
`InstallVectors` still writes low memory only after LBOOT has handed over.

Build-time asserts in `geos_m4.asm` fail the assembly if the kernel passes
`KERNEL_LIMIT` or the common core grows past `RAM_BOUNCE`. Bank access from
upper memory is only possible through the core; `ProbeBanks` and the window
helpers in `bank.asm` use `BankPeek`, `BankPoke` and `BankXfer`.

## Changes forced by the new map

* `GEOS_STACK`/`GEOS_IRQ_STACK` moved from `$7F00/$7F80` to `$8200/$8300`.
* `RAM_BOUNCE` moved from `$7700` (inside the new back buffer) to `$7F80` and
  shrank to 128 bytes, so `RAM_CHUNK` is 64 bytes (more `LDIR` chunks per
  RAM operation; correctness is unchanged).
* `RAM_PAGEMAP` moved from `$DC00` to `$F000`, clear of the kernel image.
* `GFX_BACK` moved from `$5600` to `$6000`.
* `GFX_TEST_CAPTURE` (self-test only, 19200 bytes) now uses `$0400`, because
  `$9000` would overlap the kernel image.
* `CurrentMemConfig` and the bank-select sequences moved into the common core.

## Verification

* `make check` runs `test_boot_ranges.py` (allowed and rejected load
  ranges) and `check_dmk.py`, which applies the same rule to the DMK image.
* `make banktest` builds with `-DBANK_SELFTEST -DAPP_AREA_TEST`. The kernel
  fills `$0400-$5FFF` with an address-dependent pattern at the start of boot,
  runs all initialization and the bank self-test, then checks the pattern;
  `GEOS_APPTEST` (`$849F`) must be 0. The xtrs result was bank mask `$07`,
  bank self-test 0, app area 0.
* `make selftest` (keyboard, interrupt, disk, graphics, mouse) and
  `make diskopentest` pass with the relocated image.

## Remaining work

* `GetFile`/`LdFile` can load sequential files and VLIR record 0 into
  `$0400+`. Selecting and loading arbitrary overlay records remains future
  work.
* Applications will need `$0100-$03FF` ownership defined when the GEOS ABI
  low-core variables are mapped.
* Real hardware confirmation of the `$B000` load and the common-core bank
  switching is still outstanding.
