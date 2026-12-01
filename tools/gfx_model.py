#!/usr/bin/env python3
"""Reference model + test scene for the GEOS graphics services.

`gfx_model.py asm OUT.inc` writes the scene as Z80 data; the xtrs selftest
reads the physical screen back and run_selftest.py compares it with render().
Logical 320x200 -> physical 640x240: x -> 2x..2x+1, row y -> y+y//5 ..
(y+1)+(y+1)//5-1.
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import cursor_shape
import gen_font

root = Path(__file__).resolve().parents[2]
PATS = [int(l.split("%")[1][:8], 2) for l in
        (root / "geos/kernal/patterns/patterns.s").read_text().splitlines() if ".byte" in l and "%" in l]

SETPAT, RECT, FRAME, INVRECT, HLINE, INVLINE, VLINE, LINE, POINT, END, TEST, MPOS, MOFF, MREF, MPHYS, TXMODE, TXPOS, PCHAR, TXWIN, PSTR, TXSZ = range(21)
FONT = gen_font.load()
F_BASE, F_SET, F_H = FONT[0], FONT[1] | FONT[2] << 8, FONT[3]
F_IDX, F_CARD = FONT[4] | FONT[5] << 8, FONT[6] | FONT[7] << 8
# String used by PSTR (offset in p2): control codes, GOTOXY arguments, styles.
TEST_STR = (b"A\rB\x0e_u\x0f \x12r\x13 \x18b\x1bp\x16" + (170).to_bytes(2, "little")
            + bytes([160]) + b"G\x19i\x0b!\x00")


def fidx(n):
    return FONT[F_IDX + 2 * n] | FONT[F_IDX + 2 * n + 1] << 8


def fwidth(c):
    n = c - 32
    return fidx(n + 1) - fidx(n)


# (op, a, p0, p1, p2, p3): see tests; p0/p1 are bytes, p2/p3 words.
SCENE = [
    (SETPAT, 1, 0, 0, 0, 0),
    (RECT, 0, 0, 199, 0, 319),                 # solid whole screen
    (SETPAT, 2, 0, 0, 0, 0),
    (RECT, 0, 0, 199, 0, 319),                 # clear to a pattern
    (SETPAT, 0, 0, 0, 0, 0),
    (RECT, 0, 0, 199, 0, 319),                 # clear
    (SETPAT, 9, 0, 0, 0, 0),
    (RECT, 0, 10, 60, 5, 100),                 # patterned, unaligned edges
    (SETPAT, 17, 0, 0, 0, 0),
    (RECT, 0, 0, 3, 0, 319),                   # top edge row
    (RECT, 0, 196, 199, 0, 319),               # bottom edge row
    (RECT, 0, 70, 90, 313, 400),               # right edge, clamps
    (INVRECT, 0, 20, 40, 3, 50),
    (FRAME, 0xFF, 100, 150, 120, 200),
    (FRAME, 0xAA, 105, 145, 125, 195),
    (HLINE, 0xF0, 160, 0, 7, 300),
    (INVLINE, 0, 160, 0, 100, 200),
    (VLINE, 0xCC, 0, 0, 10 | 199 << 8, 319),
    (VLINE, 0xFF, 0, 0, 0 | 199 << 8, 0),
    (LINE, 1, 0, 199, 0, 319),
    (LINE, 1, 199, 0, 0, 319),
    (LINE, 1, 100, 20, 200, 10),
    (LINE, 1, 50, 150, 280, 150),
    (LINE, 0, 20, 180, 20, 60),
    (POINT, 1, 120, 0, 250, 0),
    (POINT, 0, 125, 0, 251, 0),
    (POINT, 1, 199, 0, 319, 0),
    (TEST, 1, 120, 0, 250, 0),
    (TEST, 0, 5, 0, 313, 0),
    (TXWIN, 0, 0, 199, 0, 319),
    (TXMODE, 0, 0, 0, 0, 0),
    (TXPOS, 0, 30, 0, 10, 0),
    *[(PCHAR, ord(c), 0, 0, 0, 0) for c in "Hello GEOS, jgy {}~"],
    (TXMODE, 0x40, 0, 0, 0, 0),
    (TXPOS, 0, 45, 0, 10, 0),
    *[(PCHAR, ord(c), 0, 0, 0, 0) for c in "Bold Wm"],
    (TXMODE, 0x10, 0, 0, 0, 0),
    (TXPOS, 0, 60, 0, 10, 0),
    *[(PCHAR, ord(c), 0, 0, 0, 0) for c in "Italic Wj"],
    (TXMODE, 0x80, 0, 0, 0, 0),
    (TXPOS, 0, 75, 0, 10, 0),
    *[(PCHAR, ord(c), 0, 0, 0, 0) for c in "Underline"],
    (TXMODE, 0x20, 0, 0, 0, 0),
    (TXPOS, 0, 90, 0, 10, 0),
    *[(PCHAR, ord(c), 0, 0, 0, 0) for c in "Reverse"],
    (TXMODE, 0xD0, 0, 0, 0, 0),
    (TXPOS, 0, 105, 0, 10, 0),
    *[(PCHAR, ord(c), 0, 0, 0, 0) for c in "All Gy"],
    (TXWIN, 0, 130, 138, 40, 90),              # clip: window and margins
    (TXMODE, 0, 0, 0, 0, 0),
    (TXPOS, 0, 134, 0, 30, 0),
    *[(PCHAR, ord(c), 0, 0, 0, 0) for c in "ABCDEFGHIJKL"],
    (TXWIN, 0, 0, 199, 0, 319),
    (TXMODE, 0, 0, 0, 0, 0),
    (TXPOS, 0, 150, 0, 200, 0),
    (PSTR, 0, 0, 0, 0, 0),                     # control codes and GOTOXY
    (TXPOS, 0, 190, 0, 100, 0),
    *[(PCHAR, ord(c), 0, 0, 0, 0) for c in "abc"],
    (PCHAR, 8, 0, 0, 0, 0),                    # backspace clears 'c'
    (TXSZ, ord("W"), fwidth(ord("W")), 0x40, fwidth(ord("W")) + 1, F_H),
    (TXSZ, ord("i"), fwidth(ord("i")), 0, fwidth(ord("i")), F_H),
    (TXSZ, 5, 0, 0, 0, F_H),
    (MPOS, 0, 110, 0, 150, 0),                 # pointer over the frame
    (SETPAT, 4, 0, 0, 0, 0),
    (RECT, 0, 105, 115, 140, 160),             # drawing hides the pointer
    (MREF, 0, 0, 0, 0, 0),                     # ... and a refresh redraws it
    (MPOS, 0, 199, 0, 319, 0),                 # bottom right corner
    (MPOS, 0, 0, 0, 0, 0),                     # top left corner
    (MPOS, 0, 30, 0, 60, 0),                   # logical move
    (MOFF, 0, 0, 0, 0, 0),                     # off: no pointer
    (MPHYS, 0, 238, 0, 639, 0),                # physical edge, shift 7, clipped
    (MPHYS, 0, 3, 0, 5, 0),
    (MPHYS, 0, 101, 0, 307, 0),                # left visible, shift 3
    (END, 0, 0, 0, 0, 0),
]


def ystart(y):
    return y + y // 5


class Screen:
    def __init__(self):
        self.px = [[0] * 640 for _ in range(240)]

    def lp(self, x, y, v, invert=False):
        x = min(max(x, 0), 319) if x < 0x8000 else 0
        y = min(y, 199)
        for py in range(ystart(y), ystart(y + 1)):
            for px in (2 * x, 2 * x + 1):
                self.px[py][px] = self.px[py][px] ^ 1 if invert else v

    def box(self, t, b, l, r, patfn, invert=False):
        cl = lambda x: 0 if x >= 0x8000 else min(x, 319)
        l, r, t, b = cl(l), cl(r), min(t, 199), min(b, 199)
        if r < l or b < t:
            return
        for y in range(t, b + 1):
            for x in range(l, r + 1):
                self.lp(x, y, patfn(x, y), invert)

    def test(self, x, y):
        x = 0 if x >= 0x8000 else min(x, 319)
        return self.px[ystart(min(y, 199))][2 * x]

    def fill(self, t, b, l, r, val):
        # TxFill: clip to the text window/margins, then a solid box.
        t, b = max(t, self.win[0]), min(b, self.win[1])
        l, r = max(l, self.win[2]), min(r, self.win[3])
        if b < t or r < l:
            return
        self.box(t, b, l, r, lambda x, y: val)

    def put_char(self, c):
        st = self.tx
        if c < 32:
            self.control(c)
            return
        n = c - 32
        w = fwidth(c)
        bold = 1 if st["mode"] & 0x40 else 0
        adv = w + bold
        x, y = st["x"], st["y"]
        if x + adv - 1 > self.win[3]:
            return
        if x >= self.win[2] and adv:
            top = y - F_BASE
            rev = bool(st["mode"] & 0x20)
            ink, bg = (0, 1) if rev else (1, 0)
            self.fill(top, top + F_H - 1, x, x + adv - 1, bg)
            for row in range(F_H):
                sh = ((F_H - 1 - row) >> 2) if st["mode"] & 0x10 else 0
                pix = [FONT[F_CARD + row * F_SET + ((fidx(n) + j) >> 3)] >> (7 - ((fidx(n) + j) & 7)) & 1
                       for j in range(w)]
                j = 0
                while j < w:
                    if pix[j]:
                        k = j
                        while k < w and pix[k]:
                            k += 1
                        self.fill(top + row, top + row, x + sh + j, x + sh + k - 1 + bold, ink)
                        j = k
                    else:
                        j += 1
            if st["mode"] & 0x80:
                self.fill(y + 1, y + 1, x, x + adv - 1, ink)
        st["x"] = x + adv
        st["pw"] = adv

    def control(self, c):
        st = self.tx
        if c == 8:
            st["x"] -= st["pw"]
            top = st["y"] - F_BASE
            self.fill(top, top + F_H - 1, st["x"], st["x"] + st["pw"] - 1, 0)
        elif c == 10:
            st["y"] = (st["y"] + F_H + 1) & 255
        elif c == 11:
            st["x"], st["y"] = 0, 0
        elif c == 12:
            st["y"] = (st["y"] - F_H) & 255
        elif c == 13:
            st["x"] = self.win[2]
            self.control(10)
        elif c in (14, 15):
            st["mode"] = st["mode"] & 0x7F | (0x80 if c == 14 else 0)
        elif c in (18, 19):
            st["mode"] = st["mode"] & 0xDF | (0x20 if c == 18 else 0)
        elif c == 24:
            st["mode"] |= 0x40
        elif c == 25:
            st["mode"] |= 0x10
        elif c == 26:
            st["mode"] |= 0x08
        elif c == 27:
            st["mode"] = 0

    def put_string(self, data):
        i = 0
        while data[i]:
            c = data[i]
            if c in (20, 22):
                self.tx["x"] = data[i + 1] | data[i + 2] << 8
                i += 2
            if c in (21, 22):
                self.tx["y"] = data[i + 1]
                i += 1
            if c == 23:
                i += 3
            if c not in (20, 21, 22):
                self.put_char(c)
            i += 1

    def run(self, scene):
        cur = 1
        self.tx = {"mode": 0, "x": 0, "y": 0, "pw": 0}
        self.win = [0, 199, 0, 319]
        self.on = self.shown = False
        self.pos = (0, 0)
        for op, a, p0, p1, p2, p3 in scene:
            if op in (MPOS, MPHYS, MREF, MOFF):
                if op == MPOS:
                    self.pos = (2 * min(p2, 319), ystart(min(p0, 199)))
                elif op == MPHYS:
                    self.pos = (p2, p0)
                self.on = op != MOFF and (self.on or op != MREF)
                self.shown = self.on
                continue
            if op == TXMODE:
                self.tx["mode"] = a
                continue
            if op == TXPOS:
                self.tx["x"], self.tx["y"] = p2, p0
                continue
            if op == TXWIN:
                self.win = [p0, p1, p2, p3]
                continue
            if op == TXSZ:
                continue
            if op == PCHAR:
                self.shown = False
                self.put_char(a)
                continue
            if op == PSTR:
                self.shown = False
                self.put_string(TEST_STR[p2:])
                continue
            if op not in (SETPAT, END):
                self.shown = False
            cp = lambda x, y: cpat[cur][y & 7] >> (7 - (x & 7)) & 1
            if op == SETPAT:
                cur = min(a, 33)
            elif op == RECT:
                self.box(p0, p1, p2, p3, cp)
            elif op == INVRECT:
                self.box(p0, p1, p2, p3, cp, True)
            elif op == HLINE:
                self.box(p0, p0, p2, p3, lambda x, y: a >> (7 - (x & 7)) & 1)
            elif op == INVLINE:
                self.box(p0, p0, p2, p3, lambda x, y: 1, True)
            elif op == VLINE:
                top, bot = p2 & 255, p2 >> 8
                for y in range(top, min(bot, 199) + 1):
                    self.box(y, y, p3, p3, lambda x, yy: a >> (7 - (yy & 7)) & 1)
            elif op == FRAME:
                h = lambda x, y: a >> (7 - (x & 7)) & 1
                self.box(p0, p0, p2, p3, h)
                self.box(p1, p1, p2, p3, h)
                for x in (p2, p3):
                    for y in range(p0, p1 + 1):
                        self.box(y, y, x, x, lambda xx, yy: a >> (7 - (yy & 7)) & 1)
            elif op == LINE:
                x0, y0, x1, y1 = p2, p0, p3, p1
                dx, dy = abs(x1 - x0), -abs(y1 - y0)
                sx, sy = (1 if x0 < x1 else -1), (1 if y0 < y1 else -1)
                err = dx + dy
                while True:
                    self.lp(x0, y0, 1 if a else 0)
                    if x0 == x1 and y0 == y1:
                        break
                    e2 = 2 * err
                    if e2 >= dy:
                        err += dy
                        x0 += sx
                    if e2 <= dx:
                        err += dx
                        y0 += sy
            elif op == POINT:
                self.lp(p2, p0, 1 if a else 0)

    def overlay(self):
        px = [r[:] for r in self.px]
        if self.shown:
            x0, y0 = self.pos
            for r, (mask, img) in enumerate(cursor_shape.rows()):
                for i in range(16):
                    x, y = x0 + i, y0 + r
                    if x < 640 and y < 240:
                        bit = 15 - i
                        if mask >> bit & 1:
                            px[y][x] = 0
                        if img >> bit & 1:
                            px[y][x] = 1
        return px

    def bytes(self):
        out = bytearray()
        for row in self.overlay():
            for c in range(80):
                v = 0
                for b in range(8):
                    v = v << 1 | row[c * 8 + b]
                out.append(v)
        return bytes(out)


cpat = [PATS[i * 8:i * 8 + 8] for i in range(len(PATS) // 8)]


def render():
    s = Screen()
    s.run([r for r in SCENE if r[0] != TEST])
    return s


def expected_tests():
    s = render()
    return [(r, s.test(r[4], r[2])) for r in SCENE if r[0] == TEST]


def emit(path):
    lines = ["; Generated by tools/gfx_model.py", "GfxScene:"]
    for op, a, p0, p1, p2, p3 in SCENE:
        lines.append(f"        DB      {op},{a},{p0},{p1}\n        DW      {p2},{p3}")
    lines.append("GfxStStr:\n        DB      " + ",".join(map(str, TEST_STR)))
    Path(path).write_text("\n".join(lines) + "\n")


if __name__ == "__main__":
    if sys.argv[1] == "asm":
        emit(sys.argv[2])
    else:
        s = render()
        print(sum(map(sum, s.px)), "pixels set;", expected_tests())
