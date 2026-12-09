#!/usr/bin/env python3
"""Boot the DISK_SELFTEST DMK in xtrs and verify the disk driver round trip.

Runs xtrs with its zbx debugger, stops at GEOSResetHandle (reached after
OpenDisk and DiskSelfTest), dumps the GEOS workspace, then checks the written
test block directly in the modified image.
"""

import os
import re
import pty
import select
import shutil
import subprocess
import sys
import tempfile
import time
import tty
from pathlib import Path

from dmk import Dmk

XTRS = Path(os.environ.get("XTRS", "/usr/local/sbin/xtrs")).expanduser()
ROM = Path(os.environ.get("XTRS_ROM", "/usr/local/share/xtrs/rom/model4.rom")).expanduser()
LISTING = Path("build/geos-m4.lst")


def symbol(name):
    for line in LISTING.read_text().splitlines():
        m = re.match(rf"{name}\s+([0-9A-F]{{1,4}})\b", line)
        if m:
            return m.group(1).lower().zfill(4)
    raise SystemExit(f"{name} not found in {LISTING}")


def read_until(proc, marker, timeout):
    out = ""
    end = time.time() + timeout
    while marker not in out and time.time() < end:
        if select.select([proc.stdout], [], [], 1)[0]:
            chunk = os.read(proc.stdout.fileno(), 4096).decode(errors="replace")
            if not chunk:
                break
            out += chunk
    return out


def ms_packet(dx, dy, left=False, right=False):
    return bytes([0x40 | left << 5 | right << 4 | ((dy >> 6) & 3) << 2 | ((dx >> 6) & 3),
                  dx & 0x3F, dy & 0x3F])


MOUSE_STAGES = [
    [ms_packet(60, 40)],
    [ms_packet(0, 0, True), ms_packet(0, 0)],
    [ms_packet(0, 0, True), ms_packet(10, 5, True), ms_packet(0, 0)],
    [ms_packet(0, 0, False, True), ms_packet(0, 0)],
    [ms_packet(-127, 0)] * 6,
    [ms_packet(30, -100)],
    [ms_packet(0, -127)] * 3,
    [ms_packet(127, 127)] * 6,
    [b"\x15", b"\x40", ms_packet(-20, -10)],
]


def dump(proc, send, addr, n):
    send(f"{addr} / {n}")
    pat = re.compile(rf"^\s*0*{addr.lstrip('0') or '0'}:\s+((?:[0-9a-f]{{2}} ?){{{n}}})", re.M)
    out = ""
    end = time.time() + 20
    while time.time() < end:
        out += read_until(proc, "(zbx)", 2)
        m = pat.search(out)
        if m:
            return bytes.fromhex(m.group(1).replace(" ", ""))
    raise SystemExit(f"FAIL: no dump for {addr}:\n{out[-300:]}")


def run_mouse(proc, send, master):
    """Feed packets to the emulated UART in stages; return the final state."""
    for stage in MOUSE_STAGES:
        for pkt in stage:
            os.write(master, pkt)
        for _ in range(6 + 3 * len(stage)):
            send("cont")
            read_until(proc, "Stopped at", 60)
    state = {"pos": dump(proc, send, "0032", 3), "data": dump(proc, send, "8505", 1)}
    for name, n in (("MseLog", 4), ("MseCntMouse", 1), ("MseCntInput", 1),
                    ("MseFaultSeen", 1), ("MsFault", 1)):
        state[name] = dump(proc, send, symbol(name), n)
    return state


def main():
    image = Path(sys.argv[1])
    work = Path(tempfile.mkdtemp(prefix="geos-selftest-"))
    try:
        shutil.copy(image, work / "disk4-0")
        master, slave = pty.openpty()
        tty.setraw(slave)
        proc = subprocess.Popen(
            [str(XTRS), "-model", "4", "-microlabs", "-romfile3", str(ROM),
             "-diskdir", str(work), "-serial", os.ttyname(slave), "-debug"],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        send = lambda c: (proc.stdin.write((c + "\n").encode()), proc.stdin.flush())
        read_until(proc, "(zbx)", 20)
        send(f"break {symbol('GEOSResetHandle')}")
        send("run")
        out = read_until(proc, "Stopped at", 180)
        if "Stopped at" not in out:
            print(out[-800:])
            raise SystemExit("FAIL: GEOS never reached GEOSResetHandle")
        send("8492 / 8")
        out = read_until(proc, "8492:", 20) + read_until(proc, "(zbx)", 5)
        send("849a / 3")
        out2 = read_until(proc, "849a:", 20) + read_until(proc, "(zbx)", 5)
        send("849d / 1")
        out_g = read_until(proc, "849d:", 20) + read_until(proc, "(zbx)", 5)
        send("0400 / 19200")
        shot = read_until(proc, "4ef0:", 120) + read_until(proc, "(zbx)", 10)
        send("delete *")
        send(f"break {symbol('MainLoopTickWork')}")
        send("cont")
        out3 = read_until(proc, "Stopped at", 60)
        tick_ok = "Stopped at" in out3
        send(f"{symbol('GeosTick')} / 4")
        out4 = read_until(proc, f"{symbol('GeosTick')}:", 20) + read_until(proc, "(zbx)", 5)
        mouse = run_mouse(proc, send, master)
        send("quit")
        proc.wait(timeout=20)
        mi = re.search(r"849a:\s+([0-9a-f]{2}) ([0-9a-f]{2}) ([0-9a-f]{2})", out2)
        int_result = int(mi.group(1), 16) if mi else -1
        kbd_result = int(mi.group(2), 16) if mi else -1
        kbd_step = int(mi.group(3), 16) if mi else -1
        print(f"kbd_selftest={kbd_result} step={kbd_step}")
        mt = re.search(rf"{symbol('GeosTick')}:\s+((?:[0-9a-f]{{2}} ){{4}})", out4)
        ticks = int.from_bytes(bytes.fromhex(mt.group(1).replace(" ", "")), "little") if mt else 0
        print(f"int_selftest={int_result} deferred_work_ran={tick_ok} ticks={ticks}")
        m = re.search(r"8492:\s+((?:[0-9a-f]{2} ){8})", out)
        if not m:
            raise SystemExit(f"FAIL: could not read workspace:\n{out}")
        mem = bytes.fromhex(m.group(1).replace(" ", ""))
        # 8492 init, 8493 input, 8494 error, 8495 disk state, 8496 disk error,
        # 8497 unused, 8498 selftest, 8499 selftest I/O error
        disk_state, disk_error, result, io_error = mem[3], mem[4], mem[6], mem[7]
        print(f"disk_state={disk_state} disk_error={disk_error:#x} "
              f"selftest={result} io_error={io_error:#x}")
        expected = bytes((0x5A + 7 * i) & 0xFF for i in range(256))
        on_disk = Dmk((work / "disk4-0").read_bytes()).lread(1, 35)
        gm = re.search(r"849d:\s+([0-9a-f]{2})", out_g)
        test_status = int(gm.group(1), 16) if gm else -1
        chunks = {}
        for line in shot.splitlines():
            lm = re.match(r"\s*([0-9a-f]{4}):\s+((?:[0-9a-f]{2} ?)+)", line)
            if lm and 0x0400 <= int(lm.group(1), 16) < 0x0400 + 19200:
                chunks[int(lm.group(1), 16)] = bytes.fromhex(lm.group(2).replace(" ", ""))
        screen = b"".join(chunks[a] for a in sorted(chunks))
        import gfx_model
        want = gfx_model.render().bytes()
        gfx_ok = test_status == 0 and bytes(screen) == want
        bad = [i for i in range(min(len(screen), len(want))) if screen[i] != want[i]]
        print(f"gfx_testpoint={test_status} screen_bytes={len(screen)}/{len(want)} mismatches={len(bad)}")
        Path("build/screen.bin").write_bytes(bytes(screen))
        for i in bad[:12]:
            print(f"  y={i // 80} col={i % 80} got={screen[i]:02x} want={want[i]:02x}")
        mx = mouse["pos"][0] | mouse["pos"][1] << 8
        my = mouse["pos"][2]
        mlog = list(mouse["MseLog"][:4])
        print(f"mouse pos=({mx},{my}) data={mouse['data'][0]:02x} log={mlog} "
              f"events={mouse['MseCntMouse'][0]} input={mouse['MseCntInput'][0]} "
              f"faults={mouse['MseFaultSeen'][0]:02x} uart_fault={mouse['MsFault'][0]}")
        mouse_ok = ((mx, my) == (309, 191) and mouse["data"][0] == 0x80 and mlog == [0, 0x80, 0, 0x80]
                    and mouse["MseCntMouse"][0] == 4 and mouse["MseCntInput"][0] >= 1
                    and mouse["MseFaultSeen"][0] == 0xF0 and mouse["MsFault"][0] == 0)
        ok = mouse_ok and gfx_ok and int_result == 0 and kbd_result == 0 and tick_ok and ticks >= 3 and disk_state == 1 and disk_error == 0 and result == 0 and on_disk == expected
        print("PASS" if ok else "FAIL", "(block read-back and on-disk pattern)")
        return 0 if ok else 1
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
