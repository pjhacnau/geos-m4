# GEOS bank manager and extended-RAM services (Model 4)

Implements the contract in
[`geos-conversion-memory-model.md`](geos-conversion-memory-model.md) sections
1, 3 and 4. Code: `geos-m4/src/kernel/bank.asm`. Test: `make -C geos-m4
banktest` (xtrs, `-DBANK_SELFTEST`).

## 1. Hardware bank selection (corrected)

Port `$84` bits 5-4 select the bank visible at `$8000-$FFFF`; the low bits
(value 6) keep the 64K RAM map. Verified against LS-DOS `@BANK`
(`clocks.asm`: banks 0/1/2 map to `0,2,3` in bits 5-4) and xtrs `mem_bank`:

| Bank | `$84` value | Constant |
|---|---:|---|
| 0 (normal GEOS map) | `$86` | `MODEL4_BANK0` |
| 1 | `$A6` | `MODEL4_BANK1` |
| 2 | `$B6` | `MODEL4_BANK2` |

The earlier values `$96`/`$A6` were wrong (`$96` is an unknown command in
xtrs). `CurrentMemConfig` is updated with every `OUT`, so the IM 1 handler,
which forces bank 0 and restores `CurrentMemConfig` on exit, always agrees
with the hardware.

## 2. Probing

`ProbeBanks` (called from `InitBankManager`) tags `$8000` in each bank and
proves independence: the bank 0 sentinel `$5A` must survive writes to banks 1
and 2, and bank 1's tag must survive the bank 2 write. Aliasing (a 64K
machine) leaves the bit clear. `GEOS_BANK_MASK` (`$8491`): bit n = bank n
usable (`$07` on a 128K machine). The original bank 0 byte at `$8000` is
restored.

## 3. The 64K GEOS RAM bank

GEOS-facing storage is **one 64K RAM bank, R3L = 0**: addresses
`$0000-$7FFF` are offsets in hardware bank 1 and `$8000-$FFFF` are offsets in
hardware bank 2. Other R3L values return `RAM_ERR_NOBANK`. Callers never see
a pointer into an alternate bank.

| Service | ID | Input | Output |
|---|---:|---|---|
| `StashRAM` | 4 | R0 main addr, R1 RAM-bank addr, R2 count, R3L=0 | A=0 carry clear, or carry set with A=`RAM_ERR_*` |
| `FetchRAM` | 5 | same | same |
| `SwapRAM` | 6 | same | same |
| `VerifyRAM` | 7 | same | `RAM_ERR_VERIFY` on mismatch |
| `DoRAMOp` | 8 | B = 0 stash, 1 fetch, 2 swap, 3 verify, plus the above | same |
| `AllocRAM` | 67 | B = pages (256 bytes each) | R1 = address; `RAM_ERR_NOSPACE`/`RAM_ERR_RANGE` |
| `FreeRAM` | 68 | R1 = address from AllocRAM, B = pages | `RAM_ERR_RANGE` if not allocated |
| `GetRAMInfo` | 69 | - | A = bank mask, R0 = free pages |

Error codes: 1 no bank, 2 range (also a zero-page request), 3 verify, 4 bad
op, 5 no space. Errors also set `GEOS_ERROR_CODE`. R0-R3 are preserved. The
REU contract's X/Y registers are replaced by B/A/carry because the call gate
clobbers A and carry. Count 0 succeeds; an operation may end exactly at 64K.

## 4. Transfer algorithm and atomicity

Each operation is split into chunks of at most 128 bytes that never cross the
32K hardware-bank boundary. Per chunk:

1. save interrupt state (`LD A,I`) and `DI`;
2. with bank 0 selected, copy main memory to half of `RAM_BOUNCE`
   (`$7F80-$7FFF`, common memory, two 64-byte halves);
3. select the hardware bank, `LDIR` between window and bounce buffer, select
   bank 0;
4. copy the bounce half back to main memory (fetch/swap) or compare (verify);
5. restore interrupt state.

All code, the stack and the bounce buffer are below `$8000`, so a main
buffer in `$8000-$FFFF` is only touched with bank 0 mapped. Verify mismatch
and every other exit restore interrupt state and bank 0. The `DI` window is
about 3K T-states per chunk.

## 5. Allocation policy

`RAM_PAGEMAP` (`$F000`, 256 bytes, one per 256-byte page): 0 free, 1 used,
`$FF` absent (set from the bank mask). `AllocRAM` is first-fit for a
contiguous run; `FreeRAM` requires the whole span to be allocated. Overlays
load into the application area (`$0400-$5FFF`); RAM-bank pages may serve as a
cache through Stash/Fetch.

## 6. Memory map

The authoritative map is in `geos-memory-map.md`. The bank-related parts:
`RAM_BOUNCE` is `$7F80-$7FFF`, the common core holding `BankXfer`,
`BankPeek`, `BankPoke` and `CurrentMemConfig` is `$7F40-$7F7F`, stacks are in
upper memory (`$8200`/`$8300`), the kernel image starts at `$B000`, and
`RAM_PAGEMAP` is `$F000`. The `$1300` conflict with the GEOS application
area is resolved there.

## 7. Not done

* Overlay loader and banked application records; `GetFile`/`LdFile` now
  support sequential files and VLIR record 0, but not arbitrary records.
* Remaining jump-table services (menus, dialogs, process calls).
* Real-hardware verification; xtrs models banks 1-2 as plain RAM.
* `banktest` is separate from the full disk/graphics/input `selftest`.
