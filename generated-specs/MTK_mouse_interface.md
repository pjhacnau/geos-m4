# MTK – Interface to the Mouse

Analysis of `MTK.bin` / `MTK.asm` (MTK 1.0.0, "Mouse To Keyboard conversion
interface", David Goben / Computer News 80, 1991) for the TRS-80 Model 4 under
LS-DOS/LDOS 6.  Cross-references: `M4TechReference.pdf` §9 (RS-232C board),
`LDOS6PM.pdf` (SVC conventions), `MTK.pdf` (user guide).

> **Note on the supplied disassembly.** `MTK.asm` was produced from the whole
> `.CMD` file (headers and load-block records included) at `org 100h`, so it is
> mostly unusable as code.  The addresses below come from re-assembling the
> load records of `MTK.CMD` at their real addresses (`2600h–315Dh`, entry
> `2600h`).  Addresses prefixed `2xxx` are the transient installer;
> `306E–315D` is the 240-byte (`0F0h`) resident driver that is copied to high
> memory.

## 1. Key finding: MTK never touches the serial port

The binary contains **no `IN`/`OUT` instructions** and no UART access at all.
The serial hardware (RS-232C board, ports `E8h–EBh`, see §5) is handled
entirely by a separate, previously-installed *mouse driver* (MOUSE+, the old
CN80 MOUSE driver, or MMOUSE – see `MTK.pdf`).  MTK talks to that driver
through a software interface only:

```
 Mouse --serial--> RS-232C UART (E8-EB) --> mouse driver ($MOUSE module)
                                                  |  SVC 120 (78h)
                                                  v
                                       MTK resident filter ($MTK)
                                                  |  hooks *KI driver
                                                  v
                          @KBD / @KEY / @GET *KI  ->  application
```

## 2. Mouse-driver interface: SVC 120 (`LD A,78h / RST 28h`)

SVC 120 is in the range left unassigned in the LDOS 6 manual's SVC table; it is
provided by the mouse driver.  It is selected by **B** (function):

| B | Direction | Registers | Meaning (as used by MTK) |
|---|-----------|-----------|--------------------------|
| 1 | read  | out: **A** = buttons, **HL** = X, **DE** = Y | Poll the mouse position and buttons. |
| 2 | write | in: **HL** = X, **DE** = Y | Place the mouse (logical position) at X,Y. |
| 3 | read  | out: **A** = value | Query a driver setting (MTK saves it in `C` and hands it back to function 4; probably the current mode/option byte). |
| 4 | write | in: **HL** = X range, **DE** = Y range, **C** = value from fn 3 | Set the coordinate grid (width / height) the driver reports in. |

(Functions 3 and 4 are inferred from usage only; MTK never interprets the
value returned by fn 3.)

**Coordinates.** The driver reports X and Y already scaled to the grid set by
function 4; MTK simply sets it to its `WIDTH`/`HEIGHT` parameters (defaults
80 × 24, i.e. the text screen; 160 × 72 for lo-res and 640 × 240 for hi-res
graphics per the manual).  X increases to the right, Y increases downward.

**Button byte (A, bits 2..0), active low.**

| Bit | Button | Notes |
|-----|--------|-------|
| 0 | Right  | `1` = released, `0` = pressed |
| 1 | Middle | |
| 2 | Left   | |

`07h` = no button pressed (MTK's initial "previous state").  `00h` (all three
down) is treated as "nothing" by MTK.  Only `A AND 07h` is used.

## 3. Driver discovery and installation (transient part, `2600h–2883h`)

1. `@FLAGS$` (SVC 101 = `3E 65 EF`) → `IY`.
2. Command line parsed with `@PARAM` (SVC 17h; parameter table at `2FD8h`).
3. **Mouse-driver check:** `@GTMOD` (SVC 53h) is called with `"$MOUSE"`
   (`29C7h`).  Not found → beep and `Mouse driver not found in memory`, exit
   `HL=FFFFh`.  MTK therefore must be loaded *after* the mouse driver.
4. `@GTMOD "$MTK"` – if MTK is already resident the existing settings
   (first `1Eh` bytes of the resident module) are loaded and updated in place
   (re-install); otherwise the module is installed:
   * `@HIGH$` (SVC 100 = `64h`) is lowered by `0F0h` and the resident code is
     copied there; a fix-up table at `3042h` (list of absolute-address words,
     `0000` terminated) is relocated by the load offset.
   * The *KI DCB driver vector* (word at `(IY+1Ah):xx10h`) is saved into the
     operand of the `CALL` at `3089h` (so MTK **chains to the original keyboard
     driver**) and replaced with the address of the resident module.
5. The mouse driver is configured with SVC 120:
   fn 3 (get → `C`), fn 4 (`HL`=width, `DE`=height), fn 2 (`HL`=width/2,
   `DE`=height/2, i.e. mouse centred).
6. Prints `MTK converter successfully installed` / `re-installed`.

Other commands: `QUERY` prints the settings (via `@DSPLY` and `@HEXDEC`);
`YANK` checks the *KI vector still points at a module whose header name is
`$MTK`, restores the saved vector, and returns `HIGH$` if MTK was the top
allocation (`Cannot recover high memory` otherwise); `OFF` overwrites the
opcode at resident offset `1Eh` (`308Ch`) with `C9h` (`RET`), making the
filter transparent until `MTK` is re-run.

Parameters (`MTK (name=value)`; value may be decimal, `"c"` or `X'hh'`; a value
of 0 disables that key): `UP`, `DOWN`, `LEFT`, `RIGHT`, `LB`, `MB`, `RB`,
`PAUSE`, `WIDTH`, `HEIGHT`, `QUERY`, `YANK`, `OFF`.

## 4. Resident filter operation (`306Eh–315Dh`)

### 4.1 Layout / settings block (resident offsets)

| Addr | Off | Size | Contents (default) |
|------|-----|------|--------------------|
| 306E | 00 | 2 | `JR 3089h` – skip header |
| 3070 | 02 | 2 | end-of-module pointer (patched on install) |
| 3072 | 04 | 5 | `04 "$MTK"` – LDOS module name header |
| 3077 | 09 | 1 | DOWN key code (`0Ah`) |
| 3078 | 0A | 1 | UP key code (`0Bh`) |
| 3079 | 0B | 1 | RIGHT key code (`09h`) |
| 307A | 0C | 1 | LEFT key code (`08h`) |
| 307B | 0D | 1 | Left-button code (`0Dh` CR) |
| 307C | 0E | 1 | Middle-button code (`0Dh` CR) |
| 307D | 0F | 1 | Right-button code (`20h` SP) |
| 307E | 10 | 1 | PAUSE – button repeat count (`40h` = 64) |
| 307F | 11 | 2 | WIDTH grid (`0050h` = 80) |
| 3081 | 13 | 2 | HEIGHT grid (`0018h` = 24) |
| 3083 | 15 | 2 | last X (state) |
| 3085 | 17 | 2 | last Y (state) |
| 3087 | 19 | 1 | previous button state (init `07h`) |
| 3088 | 1A | 1 | current button state |
| 3089 | 1B | 3 | `CALL <original *KI driver>` (patched) |
| 308C | 1E | 1 | `RET Z` (`C8h`); `RET` (`C9h`) = disabled / busy |

(The user guide's usage text says the HEIGHT default is 12 but the table
initialises it to 24, matching the guide's QUERY example.)

### 4.2 Hook behaviour

The *KI vector now enters at `306Eh`:

1. `CALL` the original keyboard driver.  If it returns **Z** (a real key was
   found) return immediately – real keys always win.
2. Otherwise save `HL,BC`, patch `308Ch` to `RET` (re-entrancy guard, because
   the poll uses an SVC), call the poll routine (`30A9h`), restore `RET Z`.
3. Poll result in `A`: non-zero → return `A = key`, **Z** set (as if the
   keyboard had returned that key); zero → return **NZ**, carry clear
   ("no key").

So the mouse is polled only when the keyboard is scanned and nothing was
typed (`@KBD`, `@KEY`, `@GET *KI`, BASIC `INKEY$`).  Programs that never
scan the keyboard through the `*KI` driver (e.g. SuperSCRIPSIT) do not see it.

### 4.3 The 3-phase poll (`30A9h`)

Each poll does `SVC 120, B=1`, remembers the raw `HL`/`DE`, and then runs one
phase of a rotating 3-step counter (self-modified `LD A,n` at `30BCh`).  At
most **one key is produced per poll**:

| Poll # | Phase | Action |
|--------|-------|--------|
| 1 | X | compare new X with last X (`3083h`): new > old → RIGHT code, new < old → LEFT code, equal → none; store new X. |
| 2 | Y | same for Y (`3085h`): new > old → DOWN, new < old → UP. |
| 3 | Buttons | see below. |

**Recentering / range guard** (runs after the X and Y phases): X is valid in
`1 … WIDTH-2`, Y in `1 … HEIGHT-2`.  If stored X is `0` or `≥ WIDTH-1`
(compared against the patched `LD BC,WIDTH` operand at `311Ch`), MTK sets
X = WIDTH/2 and writes it back with SVC 120 fn 2 (keeping the raw Y).  If Y is
`0` or `≥ HEIGHT-1`, Y is reset to HEIGHT/2 (keeping the raw X).  This keeps
the mouse from sitting at the edge of the grid, where no further motion could
be detected, giving the behaviour of an "endless" relative pad.

**Button phase.** `buttons = A AND 07h`.
* If the state changed from the previous poll: released-all (`07h`) or
  all-down (`00h`) → return "no key", clear the repeat counter; otherwise
  reload the repeat counter with `PAUSE` and return the code of the pressed
  button immediately.
* If unchanged and a button is held: decrement the repeat counter once per
  button-phase poll; when it underflows reload it with `PAUSE` and return the
  key again, otherwise return "no key".  (So `PAUSE = n` ⇒ repeat every
  *n+1* button phases.)
* Several buttons down: the lowest bit wins → Right, then Middle, then Left.

The key code returned for a button/direction is simply the configured byte;
`0` disables it.

## 5. Serial-port side (not implemented by MTK)

For completeness, the hardware the `$MOUSE` driver has to drive – from
`M4TechReference.pdf` §9.1–9.3 (pp. 87–90).  Nothing below is exercised by
`MTK.bin`.

| Port | Read | Write |
|------|------|-------|
| `E8h` | modem status: D7 CTS, D6 DSR, D5 CD, D4 RI, D0 receive input | master reset / enable UART control-register load |
| `E9h` | – | baud-rate generator: low nibble = receive rate, high nibble = transmit rate (e.g. `7` = 1200 baud, `5` = 300, `Eh` = 9600) |
| `EAh` | UART status: D7 data received, D6 THR empty, D5 overrun, D4 framing, D3 parity error | UART control: D7 even parity, D6/D5 word length, D4 two stop bits, D3 parity inhibit, D2 break, D1 DTR, D0 RTS |
| `EBh` | receiver holding register | transmitter holding register |

Interrupt enables/status are at port `E0h` (RS-232 receive/transmit/error
bits 5/4/6).  A serial mouse is typically powered from RTS/DTR and delivers
position-change packets that the `$MOUSE` driver accumulates into the absolute
(scaled) X/Y and button state returned by SVC 120 fn 1; the exact protocol
(baud rate, packet format) is defined by that driver and is **not** recoverable
from MTK.  To document it, disassemble MOUSE+ / MMOUSE.
