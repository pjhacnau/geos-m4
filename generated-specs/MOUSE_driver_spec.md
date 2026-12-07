# MOUSE+ 1.2 – Serial Mouse Driver for the TRS-80 Model 4 (LS-DOS 6)

Specification derived from `MOUSE.CMD` / `MOUSE.bin` ("MOUSE+ 1.2: Model 4 Driver
for 2 or 3 button serial mouse", © 1991 David Goben).  Companion to
`../MTK/MTK_mouse_interface.md`: MTK is a *client* of the `$MOUSE` module and
never touches the hardware; **this** is the module that does.  Cross-references:
`M4TechReference.pdf` §9 (RS-232C board), LS-DOS 6.3.1 sources in
`../TRS80_LSDOS631L` (SVC dispatcher, task processor, `@GTMOD`, flag table),
`MTEST1.ASM` (author's demo client).

**Note on `MOUSE.bin`.** `MOUSE.bin` is a *truncated copy* of `MOUSE.CMD`
(2199 of 2304 bytes; it stops inside the last load record, so the tail of the
resident module is missing).  Everything below comes from the load records of
the complete `MOUSE.CMD`, assembled at their real addresses `2600h–2E2Eh`
(2095 bytes), entry `2600h`.  Layout:

| Range | Contents |
|-------|----------|
| `2600–2898` | transient installer / command processor |
| `2899–2C2A` | message strings, relocation table (`2BEA`, 31 words, `0000`‑terminated) |
| `2C2A–2C5F` | `@PARAM` table |
| `2C60–2E2E` | **resident module** `$MOUSE`, `1CFh` (463) bytes – copied to high memory |

## 1. Architecture

```
 Serial mouse --RS-232C, 1200 baud--> UART (ports E8-EB)
                                         | RS-232 receive interrupt (E0 bit 5)
                                         v   vector word at 0048h (INTVC$ slot 5)
                          $MOUSE ISR: decode packet -> X/Y counters, buttons
                                         ^
                                         | SVC 120 (78h), function in B
                 application / MTK  ---->+   (position, buttons, range, sensitivity)
```

- Interrupt driven: all UART work is in the ISR; clients only read the
  accumulated state through SVC 120.
- The driver is a standard LS-DOS memory module (header `JR`, end pointer,
  length/name) found with `@GTMOD`, allocated at the top of memory by lowering
  `HIGH$` by `1CFh`.
- Two hardware/OS hooks are replaced when installed (old values are saved in
  the module header and restored by `REMOVE`): the **SVC 120 vector** (low byte
  `F0h` = 120×2 in the SVC table page `(IY+1Ah)`) and the **interrupt vector
  word at `0048h`**.

## 2. Command line (`MOUSE [(param,…)]`)

| Parameter | Type | Effect |
|-----------|------|--------|
| *(none)* | | Install (or re-install in place) as **3-button**, sensitivity 0, full range. |
| `B2` | switch | Configure for a **2-button** (Microsoft-protocol) mouse. Default without it is 3-button. |
| `SENSE=n` | value 0–3 | Movement sensitivity (§5.4). Higher value → larger steps. |
| `XSIZE=nn` | value | X report range (§5.5). `0` = raw range. Must be `< 1280` (2-btn) / `< 1920` (3-btn). |
| `YSIZE=nn` | value | Y report range. `0` = raw range. Must be `< 960` (2-btn) / `< 1440` (3-btn). |
| `QUERY` | switch | Print current settings of the resident driver. |
| `REMOVE` | switch | Unhook the driver and free its memory if it is still the top allocation. |
| `?` | | Print usage. |

(Usage text prints 0–1280/0–960 and 0–1920/0–1440 as the ranges; the code
validates strictly *below* those limits.)  A wrong-form or out-of-range
parameter, or any unknown parameter, beeps (`@SOUND`, B=3), prints
`Parameter error` + usage and exits with `HL=FFFFh`.

Installation sequence (`2600h–2776h`):

1. Banner `MOUSE+ 1.2: Model 4 Driver for 2 or 3 button serial mouse`.
2. `@PARAM` (SVC 17) parses the table at `2C2A`.  Each entry is
   `<flag|len><name>00<addr>`; the NUL after each name is overwritten by
   `@PARAM` with a "given" status (bit 6 for switches, bit 7 for values), the
   driver rejects the wrong form.  Responses are written straight into the
   immediates of later instructions (self-modifying: `2664`=QUERY, `2675`=REMOVE,
   `263A`=B2, `26A3`=SENSE, `26CC`=XSIZE, `26CF`=YSIZE).
3. B2 absent → model char `'3'` and `sub_284F` patches the 3-button variants
   into the module image (§4.3); B2 present → `'2'`.
4. `sub_2DBA` (the SVC function 4 code, §3) validates/stores SENSE/XSIZE/YSIZE
   in the *image*, and the range text is built with `@HEXDEC` (SVC 97).
5. `@GTMOD "$MOUSE"`:
   * **not resident** → save current SVC‑120 vector (`2C6B`) and `0048h` vector
     (`2C6D`) into the image header, `@HIGH$` (SVC 100, B=0) read, store old
     `HIGH$` as the end pointer (`2C62`), set `HIGH$ -= 1CFh`; module base =
     new `HIGH$ + 1`.
   * **already resident** → copy the first 0Fh header bytes (saved vectors, end
     pointer) from the resident copy so the saved originals survive, and reuse
     its address (settings are replaced in place).
6. Relocate the 31 absolute words listed at `2BEA` by (base − `2C60h`), `LDIR`
   the 1CFh‑byte image to its base, store `base+0EAh` (= SVC entry, §3) in the
   SVC‑120 vector, call the *enable* routine (§5.1).
7. Print `SVC 120 set aside for mouse usage.`, `n-Button model mouse configured.`,
   `Sensitivity factoring set at n.`, `X report range 0 to nnnnn.`,
   `Y report range 0 to nnnnn.`

`sub_2776` (entry/exit guard) clears the BREAK latch `KFLAG$` bit 0
(`(IY+0Ah)`), `@PAUSE`s (SVC 16, BC=`0B00h`) until it stays clear, then spins on
`@KBD` until no key is pressed – so the BREAK/ENTER used to start the command is
not seen by the next program.

`REMOVE` (`27FA`): requires `@GTMOD` success **and** `(0048h)` still equal to the
module base (else `Mouse driver not found`).  It clears bit 5 of `WRINT$`
(`(IY+16h)`) and writes it to port `E0h`, restores the saved `0048h` and
SVC‑120 vectors, and if `HIGH$+1 == module base` sets `HIGH$` back to the end
pointer and prints `Mouse Driver successfully removed`; otherwise it prints
`Cannot recover high memory` (the module stays but is unhooked).

`QUERY` (`2793`): prints `Current mouse statistics:` plus the lines in step 7,
read from the resident copy.

## 3. SVC 120 programming interface

`LD A,120 : RST 28H`.  The LS-DOS dispatcher (`ERRSVC` in `LOADER/ASM`) loads
`A ← C` before entering an SVC routine, so **A inside the routine = caller's C**.
Function number in **B**.  Entry code (resident offset `+0EAh`, `2D4Ah`) is a
chain of `DEC B / JR Z`.

| B | Name | In | Out |
|---|------|----|-----|
| 1 | Get status | – | `HL` = X, `DE` = Y (report units), `A` = button byte, **Z** |
| 2 | Set position | `HL` = X, `DE` = Y (report units) | `A`,Z (no meaning) |
| 3 | Get settings | – | `A` = sensitivity 0–3, `HL` = XSIZE, `DE` = YSIZE (0 = raw) |
| 4 | Set settings | `C` = sensitivity 0–3, `HL` = XSIZE, `DE` = YSIZE | `A=0`,Z ok; `A=2Bh`,NZ if C ≥ 4 or XSIZE/YSIZE ≥ limit |
| 5 | Model | – | `A` = 1 if 3-button model, 0 if 2-button |
| 6 | Enable | – | Reset UART, program 1200 baud 8N1, hook `0048h`, enable RS-232 RX interrupt |
| 7 | Disable hook | – | Restore saved `0048h` vector only (E0 mask left unchanged) |
| other | | | `A=2Bh` (43), NZ |

**Button byte** (B=1; use only `A AND 07h`; the upper bits are junk, initial
byte `37h`): `bit2` = Left, `bit1` = Middle, `bit0` = Right; **0 = pressed**,
1 = released (`07h` = none).  Same encoding as the Mouse Systems header byte.

**Coordinates.**  X increases right, Y increases down.  Internally the driver
keeps unsigned 16-bit counters in "raw units" clamped to
`0 … Xmax / 0 … Ymax`:

| Model | Xmax | Ymax |
|-------|------|------|
| 2-button | 1280 (`0500h`) | 960 (`03C0h`) |
| 3-button | 1920 (`0780h`) | 1440 (`05A0h`) |

B=1 reports `counter / divisor` (X and Y separately; divisor `0` = report the raw
counter).  B=2 stores `value × divisor`; the value is **not** clamped until the
next movement (MTEST1 sets 2047,2047 which exceeds the 2-button maxima).

**Range / divisor (B=4).**  For each axis with size `S` and raw maximum `M`:
if `S=0` divisor 0 and clamp = `M`; otherwise
`div = ⌊M/S⌋ + 1 + (M mod S ≠ 0)` and clamp = `div × S` (≥ M), so the reported
value runs exactly `0 … S`.  Examples (2-button): MTK's 80×24 → X div 17,
clamp 1360; Y div 41, clamp 984.  B=4 does not reset the counters, and `S` must
be `< M`.  *(MTK's "function 3 value kept in C" is this sensitivity byte;
MTK's own comments inferred it only from usage.)*

**Detecting the driver** (as `MTEST1` does): `@GTMOD "$MOUSE"` succeeds and the
first byte of the code at the SVC‑120 vector is not `3Eh` (the unassigned-SVC
stub is `LD A,n`; this driver's entry starts with `DEC B` = `05h`).

## 4. Module image (base `2C60h`; offsets relative to base)

| Addr | Off | Contents |
|------|-----|----------|
| 2C60 | 00 | `JR +0Eh` (→ `2C70`, the ISR) – mandatory `18h` module header |
| 2C62 | 02 | end pointer = `HIGH$` before install (used by REMOVE) |
| 2C64 | 04 | `06 "$MOUSE"` |
| 2C6B | 0B | saved previous SVC‑120 vector |
| 2C6D | 0D | saved previous `0048h` vector |
| 2C6F | 0F | model char `'2'` / `'3'` |
| 2C70 | 10 | interrupt service routine (§5) |
| 2C8A | 2A | packet-phase byte (`AAh` after each sync byte, rotated each data byte) |
| 2D14 | B4 | `sub_2D14`: delta × sensitivity helper |
| 2D26 | C6 | enable routine (B=6) |
| 2D41 | E1 | disable hook (B=7) |
| 2D4A | EA | **SVC 120 entry** (B dispatch) |
| 2DFC / 2E1B | | divide-limit helper / multiply helper |

Self-modified state (immediates inside the code):

| Addr | Meaning |
|------|---------|
| 2D16 | sensitivity (`ld a,n` operand) |
| 2D63 / 2D76 | X / Y raw counter |
| 2D66 / 2D79 | X / Y divisor |
| 2DB4 / 2DB7 | stored XSIZE / YSIZE |
| 2D8B | button state (`ld a,37h` operand) |
| 2DAB | model byte: `30h` (2-btn) / `07h` (3-btn); B=5 returns it `AND 1` |
| 2CD8 / 2D05 | X / Y clamp |
| 2DBF / 2DE9, 2DCA | X / Y raw maxima used by B=4 |
| 2C7C, 2C7E, 2C83 | sync mask, sync value, data mask |
| 2CC0, 2CEB | X7:6 / Y7:6 bits of current packet (2-button) |
| 2CEE, 2CF0, 2CFE | Y direction patch |

### 4.3 3-button patch (`sub_284F`)

Turns the 2-button image into the 3-button one:

* sync test `AND 40h / CP 40h` → `AND F8h / CP 80h`;
* data mask `AND 3Fh` → `AND FFh` (full 8-bit deltas);
* Y sign handling swapped (`JR Z`→`JR NZ`, `NEG` moved), because the two
  protocols have opposite Y polarity;
* model byte `2DAB` and button state → `07h`;
* limits `0500/03C0` → `0780/05A0` at `26E2 26F2 27CE 27DD 2CD8 2D05 2DBF 2DCA 2DE9`.

## 5. Hardware side (RS-232C board, `M4TechReference.pdf` §9)

### 5.1 Enable (SVC 120 B=6, also called at install) – `2D26h`

```
OUT (E8h),A      ; master reset (value of A not explicitly loaded)
OUT (E9h),77h    ; baud generator: RX and TX nibble 7 = 1200 baud
OUT (EAh),6Ch    ; control: even/odd n/a, D6:D5=11 -> 8 data bits, D4=0 -> 1 stop,
                 ;          D3=1 -> parity inhibited, D2=1 (no break), D1 DTR=0, D0 RTS=0
(0048h) <- module base            ; RS-232 RX interrupt vector
WRINT$ (IY+16h) bit 5 set -> OUT (E0h),A   ; enable RS-232 receive-data interrupt
```

**1200 baud, 8 data bits, no parity, 1 stop bit.**  DTR and RTS are written as 0
and never changed; the driver does not read the modem status port (`E8h`) or
send any command to the mouse.  The error interrupt (E0 bit 6) is not enabled and
overrun/framing/parity bits are never examined.  The OS task processor
(`TASKER/ASM`, `RST 38`) dispatches interrupt bit 5 through `INTVC$+10 = 0048h`,
runs the routine with registers `AF BC DE HL IX` saved and interrupts disabled,
and the routine ends with a plain `RET`.

### 5.2 Interrupt routine (`2C70h`)

```
IN A,(EAh) ; AND 80h ; RET Z        ; no byte received -> not ours
IN A,(EBh)                          ; D = received byte
if (D & syncmask) == syncvalue  -> SYNC byte (header)
else                            -> DATA byte
```

#### 2-button mode: Microsoft serial-mouse, 3-byte packets

```
byte1: 1  L  R  Y7 Y6 X7 X6        (bit6 = 1 => sync; bit7 is the UART's stop bit)
byte2: 0  X5 X4 X3 X2 X1 X0
byte3: 0  Y5 Y4 Y3 Y2 Y1 Y0
```

*Sync byte:* phase byte ← `AAh`; stores `(byte AND 03h)<<6` as X high bits
(`2CC0`), `(byte AND 0Ch)<<4` as Y high bits (`2CEB`); builds the button byte
from bits 5 (L) and 4 (R):

| L R | stored `A AND 7` |
|-----|------------------|
| neither | `7` |
| L only | `3` (bit2=0) |
| R only | `6` (bit0=0) |
| both | `5` (bit1=0): **L+R chord = Middle** |

*Data bytes:* `data = byte AND 3Fh`; the phase byte is `RLC`‑rotated: a carry
selects **X** (data byte #1, #3…), no carry selects **Y** (#2, #4…).  Signed
delta = `highbits OR data` (8-bit two's complement).

#### 3-button mode: Mouse Systems, 5-byte packets

```
byte1: 1 0 0 0 0 L M R   (sync = (byte AND F8h) = 80h; active-low, 0 = pressed)
byte2: X1   byte3: Y1   byte4: X2   byte5: Y2      (signed 8-bit deltas)
```

Sync byte: button state = `byte AND 07h` (already in driver encoding).  Data
bytes alternate X, Y, X, Y; every delta is applied as it arrives (so the pair
X1/X2 sums).  Y polarity is inverted relative to the 2-button case (Mouse
Systems Y positive = up; the driver still reports Y increasing downward).
Byte value 0 (high bits in the `OR 0` immediates) is never patched in this mode.

#### Applying a delta (`2CBC` X, `2CE7` Y)

```
mag = |delta|;  step = mag + 2*SENSE          ; sub_2D14: SENSE 0..3 adds 0,2,4,6
negative: counter = max(counter - step, 0)
positive: counter = min(counter + step, clamp)   ; clamp = 2CD8 / 2D05
```

The counters live only in the driver; sensitivity therefore adds a constant
offset to every non-zero packet delta (it does not scale large moves).

Buttons update only on sync (first) bytes; there is no debouncing or timeout and
a lost byte resynchronises at the next header byte (bit 6 / `F8h` pattern).

### 5.3 Port summary

| Port | Use |
|------|-----|
| `E0h` W | interrupt mask image `WRINT$` – bit 5 (RX data) set on enable, cleared by REMOVE |
| `E8h` W | UART master reset |
| `E9h` W | baud rate `77h` (1200/1200) |
| `EAh` | W: control `6Ch`; R: bit 7 = data received (only bit tested) |
| `EBh` R | receiver holding register |

### 5.4 / 5.5 Sensitivity and range recap

* `SENSE`: 0–3, adds `2×SENSE` raw counts to every X and Y delta (default 0).
* `XSIZE` / `YSIZE`: reporting range per §3 (default 0 = raw `0…Xmax`, `0…Ymax`).

## 6. Client usage example (from `MTEST1.ASM`)

```
LD  DE,$MOUSE ; SVC 83 ; JR NZ,notin           ; @GTMOD
SVC 101 ; LD H,(IY+26) ; LD L,120*2 ; LD E,(HL) ; INC HL ; LD D,(HL)
LD  A,(DE) ; CP 3Eh ; JR Z,notin               ; unassigned-SVC stub?
LD  B,3 ; SVC 120   -> A=sens, HL=XSIZE, DE=YSIZE   ; save
LD  C,A ; LD HL,0 ; LD DE,0 ; LD B,4 ; SVC 120      ; raw range, same sensitivity
LD  HL,x ; LD DE,y ; LD B,2 ; SVC 120               ; centre
loop: LD B,1 ; SVC 120   -> HL=X, DE=Y, A=buttons (bit2 L, bit1 M, bit0 R, 0=down)
```

MTEST1's header says "0–4095"; with this driver version the raw range is
0–1280×0–960 (2-button) or 0–1920×0–1440 (3-button).

## 7. Relation to MTK and open points

* MTK calls B=1 (poll), B=2 (re-centre), B=3 (read sens) and B=4 (set `WIDTH×HEIGHT`
  = 80×24) exactly as defined above; its 80×24 grid gives divisors 17/41.
* Not determinable from the code: which physical mouse brands were tested; the value
  in `A` for the `OUT (E8h),A` reset (the control-register enable bit D1 of that
  write, per the Technical Reference, is whatever `A` happens to hold – the
  driver evidently works with it); whether RTS/DTR polarity powers a bus mouse
  on the board (RTS/DTR are written 0).
