#!/usr/bin/env python3
"""MCP server (stdio) for the kit's TI-99/4A: lets an AI agent or the Retro Workbench drive and debug the running MAME.

    make mcp PROGRAM=...         MAME with its control socket build/mame/ctl/ti.sock (tools/ti_control.lua inside it)
    python3 tools/ti_mcp.py      this server; Claude Code starts it from .mcp.json

It presses keys, reads the screen as text, reads and writes memory, disassembles, and stops the TMS9900 at breakpoints
and watched addresses (MAME's own debugger) until `continue` or `step`. When this server ends, the breakpoints go and
a stopped TI runs on.

C names: the files tools/ticc.sh writes beside the program (GAME1.lbl, GAME1.map). The programs have no relocation, so
the addresses are fixed.

Standard library only. Protocol: MCP over stdio, one JSON-RPC message per line.
"""
import base64
import hashlib
import json
import os
import re
import shutil
import socket
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ti_chips  # noqa: E402  (what the chips' values mean)
from tikeys import JOY, NAMES  # noqa: E402  (the kit's key names)

KIT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CTL = os.path.join(KIT, "build", "mame", "ctl")
SOCK = os.path.join(CTL, "ti.sock")
REGS = ["pc", "wp", "st"] + [f"r{i}" for i in range(16)]
FLAGS = ((0x8000, "L>"), (0x4000, "A>"), (0x2000, "EQ"), (0x1000, "C"), (0x0800, "OV"), (0x0400, "OP"), (0x0200, "X"))
MAGIC = b"TI-99/4A kit, MAME state 1\n"


class ToolError(Exception):
    pass


def connect(path):
    """a path of more than about 100 characters does not fit into a socket's address: go through its folder"""
    s = socket.socket(socket.AF_UNIX)
    here = os.open(".", os.O_RDONLY)
    try:
        os.chdir(os.path.dirname(path))
        s.connect(os.path.basename(path))
    except OSError:
        s.close()
        raise
    finally:
        os.fchdir(here)
        os.close(here)
    return s


class Mame:
    def __init__(self):
        self.sock, self.rest = None, b""

    def open(self):
        for i in range(60):
            try:
                self.sock, self.rest = connect(SOCK), b""
                return
            except FileNotFoundError:
                if i == 0 and not os.path.isdir(CTL):
                    break
                if i > 20:                                       # MAME makes a new socket after the last client
                    break
            except OSError:
                if i in (0, 30):                                 # the last client did not say bye, or MAME is gone
                    with open(os.path.join(CTL, "again"), "w"):
                        pass
            time.sleep(0.05)
        raise ToolError("the TI is not running: start it with make mcp")

    def cmd(self, *words, timeout=60):
        line = "\t".join("" if w is None else str(w) for w in words)
        if "\n" in line:
            raise ToolError("one line, please")
        if self.sock is None:
            self.open()
        try:
            self.sock.settimeout(timeout)
            self.sock.sendall(line.encode("latin-1", "replace") + b"\n")
            while b"\n" not in self.rest:
                got = self.sock.recv(65536)
                if not got:
                    raise OSError
                self.rest += got
        except OSError as e:
            self.close()
            raise ToolError(f"no answer from MAME to {words[0]} within {timeout} s" if isinstance(e, TimeoutError)
                            else "lost the connection to MAME (has it been closed?)")
        reply, self.rest = self.rest.split(b"\n", 1)
        kind, _, text = reply.decode("latin-1").partition("\t")
        if kind != "ok":
            raise ToolError(f"{text} ({words[0]})")
        return text

    def close(self):
        if self.sock:
            self.sock.close()
        self.sock = None


def read_names(path):
    """{name: address} of a label file (al 00A000 ._name) or a map of GNU ld"""
    with open(path, errors="replace") as f:
        text = f.read()
    got = {n: int(a, 16) for a, n in re.findall(r"^al ([0-9A-Fa-f]+) \._(\w+)$", text, re.M)}
    if not got and "Linker script and memory map" in text:
        got = {n: int(a, 16) for a, n in re.findall(r"^ +0x([0-9a-f]+) {2,}([A-Za-z_]\w*)$",
                                                    text.split("Linker script and memory map")[1], re.M)}
    if not got:
        raise ToolError(f"no names in {path} (GAME1.lbl or GAME1.map, written by tools/ticc.sh)")
    return got


class Session:
    def __init__(self):
        self.ti = Mame()
        self.names, self.map_path = {}, None
        self.breaks = {}                 # MAME's id -> (address, condition)
        self.watches = {}                # MAME's id -> (read|write|access, first, last, condition, text)

    # -- addresses and names
    def addr(self, a):
        a = str(a).strip()
        m = re.fullmatch(r"(?:0x|\$|&|>)([0-9a-fA-F]{1,4})|([0-9a-fA-F]{1,4})h", a, re.I)
        if m:
            return int(m[1] or m[2], 16)
        if re.fullmatch(r"\d{1,5}", a) and int(a) < 0x10000:
            return int(a)
        m = re.fullmatch(r"_?([A-Za-z_]\w*)(?:\s*\+\s*(\d+))?", a)
        if m:
            for name in (m[1], "_" + m[1]):
                if name in self.names:
                    return self.names[name] + int(m[2] or 0)
        raise ToolError(f"unknown address {a!r} (>A000, $A000, 0xA000, 40960, or a name after load_map)")

    def even(self, a):
        a = self.addr(a)
        if a & 1:
            raise ToolError(f"${a:04X}: instructions begin at even addresses")
        return a

    def label(self, a, exact=False):
        best = max(((v, n) for n, v in self.names.items() if v <= a), default=None)
        if not best or a - best[0] >= 0x400 or exact and a != best[0]:
            return ""
        return best[1] + (f"+{a - best[0]}" if a != best[0] else "")

    def place(self, a):
        """an address in words"""
        name = self.label(a) or next((f"{n}" for v, (n, size) in ti_chips.VARS.items() if v <= a < v + size), "") or ti_chips.PORTS.get(a, "")
        return f"{name} (${a:04X})" if name else f"${a:04X}"

    # -- state
    def regs(self, text=None):
        r = dict(x.split("=") for x in (text or self.ti.cmd("regs")).split("\t"))
        st = int(r["st"], 16)
        out = {**r, "flags": " ".join(n for b, n in FLAGS if st & b) or "-", "interrupts": st & 15}
        at = self.label(int(r["pc"], 16))
        return {**out, "at": at} if at else out

    def status(self):
        how, reason, seconds, started, machine = self.ti.cmd("status").split("\t")
        return {"state": how, "reason": reason, "seconds": float(seconds), "started": started == "1", "machine": machine}

    def reason(self, text):
        """MAME's "Stopped at watchpoint 1 writing 0026 to 83D6 (PC=0A90)" in words"""
        m = re.match(r"Stopped at watchpoint (\w+) (writing|reading) (\w+) (?:to|from) (\w+) \(PC=(\w+)\)", text)
        if m:
            a, pc = int(m[4], 16), int(m[5], 16)
            w = self.watches.get(int(m[1], 16))
            what, value = self.place(a), m[3]
            if w and w[4]:                                      # a VDP register: what it holds now
                what, value = w[4], dict(x.split("=") for x in self.ti.cmd("chips").split("\t"))[f"vdp{w[4][-1]}"]
                value = f"{int(value):02X}"
            elif 0x8400 <= a < 0xA000:          # chips: one byte, in the upper half of the bus
                value = value.zfill(4)[:2]
            return {"watch": f"{what} is {'written' if m[2] == 'writing' else 'read'}: ${value}, by the instruction at ${self.before(pc):04X}"}
        m = re.match(r"Stopped at breakpoint (\w+)", text)
        return {"breakpoint": int(m[1], 16)} if m else {}

    def before(self, pc):
        """MAME stops behind the instruction that used a watched address: the last one that was executed"""
        ran = [a for a in self.ran(3) if a != pc]
        return ran[-1] if ran else pc

    def state(self):
        s = self.status()
        return {"state": "stopped", **self.reason(s["reason"]), **self.regs()} if s["state"] == "stopped" else {"state": "running"}

    def started(self):
        """keys have to wait until the kit has started the program from the console's menu"""
        end = time.time() + 30
        while True:
            s = self.status()
            if s["state"] == "stopped":
                raise ToolError("the TI stands still at a stop: continue first")
            if s["started"]:
                return
            if time.time() > end:
                raise ToolError("the program does not start")
            time.sleep(0.1)

    def file(self, name):
        with open(os.path.join(CTL, name), "rb") as f:
            return f.read()

    def fresh(self, name):
        try:
            os.remove(os.path.join(CTL, name))
        except FileNotFoundError:
            pass

    def peek(self, a, n, what="peek"):
        self.fresh("memory.bin")
        self.ti.cmd(what, f"{a:x}" if what == "peek" else a, f"{n:x}" if what == "peek" else n)
        return self.file("memory.bin")

    def dasm(self, a, count):
        self.fresh("dasm.txt")
        self.ti.cmd("dasm", f"{a:x}", f"{min(count * 6, 0x10000 - a):x}")
        rows = []
        for l in self.file("dasm.txt").decode("latin-1").splitlines():
            m = re.match(r"([0-9A-F]{4}): ((?:[0-9A-F]{4} )+)\s*(.*?)\s*$", l)
            if m:
                rows.append((int(m[1], 16), m[2].replace(" ", ""), re.sub(r"\s+", " ", m[3])))
        return rows[:count]

    # -- tools
    def t_status(self):
        s = self.status()
        return {**s, **self.regs(), "breakpoints": len(self.breaks) + len(self.watches), "names": self.map_path}

    def t_screen_text(self):
        self.fresh("screen.txt")
        self.ti.cmd("screen")
        return self.file("screen.txt").decode("latin-1").rstrip()

    def t_screenshot(self, path=None):
        path = os.path.abspath(path or os.path.join(KIT, "build", "mcp-shot.png"))
        if not os.path.isdir(os.path.dirname(path)):
            raise ToolError(f"the folder {os.path.dirname(path)} does not exist")
        self.fresh("shot.png")
        self.ti.cmd("shot")
        try:
            data = self.file("shot.png")
        except FileNotFoundError:
            raise ToolError("MAME wrote no picture")
        shutil.move(os.path.join(CTL, "shot.png"), path)
        return [{"type": "image", "data": base64.b64encode(data).decode(), "mimeType": "image/png"},
                {"type": "text", "text": f"saved as {path}"}]

    def key(self, key, seconds=0.08):
        k = str(key)
        if k.upper() in NAMES:
            self.ti.cmd("press", NAMES[k.upper()], seconds)
        elif k == "\n":
            self.ti.cmd("press", "Enter", seconds)
        elif k == " ":
            self.ti.cmd("press", "Space", seconds)
        elif len(k) == 1 and " " < k <= "~":
            self.ti.cmd("char", ord(k))
        elif re.fullmatch(r"(?i)(fctn|ctrl|shift)\+([a-z0-9=./,;]|space|enter)", k):
            a, b = k.split("+")
            self.ti.cmd("press", {"fctn": "FCTN", "ctrl": "CTRL", "shift": "SHIFT"}[a.lower()] + "+"
                        + {"space": "Space", "enter": "Enter"}.get(b.lower(), b.lower()), seconds)
        else:
            raise ToolError(f"no key {k!r}")

    def t_type_text(self, text):
        self.started()
        text = text.replace("\\n", "\n")
        bad = [c for c in text if c != "\n" and not " " <= c <= "~"]
        if bad:
            raise ToolError(f"no key for {bad[0]!r}")
        for c in text:
            self.key(c)
        return "typed"

    def t_press_key(self, key):
        self.started()
        self.key(key)
        return f"pressed {key}"

    def t_joystick(self, direction="none", fire=False, frames=10, port=1):
        self.started()
        if port not in (1, 2):
            raise ToolError("port: 1 or 2")
        parts = [d for d in direction.lower().split("+") if d not in ("none", "center", "")]
        if any(d not in JOY for d in parts):
            raise ToolError("direction: up, down, left, right, up+left ..., none")
        names = list(dict.fromkeys([JOY[d] for d in parts] + ([JOY["fire"]] if fire else [])))
        if not names:
            return "nothing pressed"
        self.ti.cmd("press", "+".join(names).replace("P1", f"P{port}"), max(1, int(frames)) / 60, timeout=int(frames) / 60 + 60)
        return f"joystick {port}: {direction}{' and fire' if fire else ''}, {frames} frames"

    def t_run_frames(self, frames=60):
        self.ti.cmd("run", int(frames), timeout=int(frames) / 50 + 60)
        return self.t_status()

    def t_registers(self):
        return self.regs()

    def t_set_register(self, name, value):
        name = str(name).lower()
        if name not in REGS:
            raise ToolError("name: pc, wp, st, r0 to r15")
        v = self.even(value) if name in ("pc", "wp") else self.addr(value)
        return {"state": "stopped", **self.regs(self.ti.cmd("set", name.upper(), v))}

    def t_read_memory(self, addr, length=64, space="cpu"):
        n = int(length)
        if space not in ("cpu", "vdp"):
            raise ToolError("space: cpu or vdp")
        a, top = self.addr(addr), 0x10000 if space == "cpu" else 0x4000
        if not (0 < n and a + n <= top):
            raise ToolError(f"length: 1 to {top - a} bytes from ${a:04X}" if a < top else f"the VDP's memory ends at ${top - 1:04X}")
        data = self.peek(a, n, "peek" if space == "cpu" else "vpeek")
        lines = []
        for i in range(0, len(data), 16):
            c = data[i:i + 16]
            lines.append(f"{a + i:04X}  {c.hex(' ').upper():<47}  {''.join(chr(b) if 32 <= b < 127 else '.' for b in c)}")
        return "\n".join(lines)

    def t_write_memory(self, addr, data):
        a = self.addr(addr)
        h = re.sub(r"[\s,]|0x|\$|>", "", str(data))
        if not h or len(h) % 2 or not re.fullmatch(r"[0-9A-Fa-f]+", h):
            raise ToolError("data: hex bytes, like 01 FF 2A")
        b = bytes.fromhex(h)
        if a + len(b) > 0x10000:
            raise ToolError("behind the end of the memory")
        first, last = a & ~1, (a + len(b) + 1) & ~1
        now = bytearray(self.peek(first, last - first))
        now[a - first:a - first + len(b)] = b
        for i in range(0, len(now), 1024):
            self.ti.cmd("poke", first + i, now[i:i + 1024].hex())
        if not (0x8000 <= a < 0xA000 and not 0x8000 <= a < 0x8400) and self.peek(a, len(b)) != b:
            raise ToolError(f"${a:04X} did not take the bytes: ROM, or no memory there")
        return f"wrote {len(b)} bytes at ${a:04X}"

    def t_disassemble(self, addr=None, count=12):
        a = self.even(addr) if addr is not None else int(self.regs()["pc"], 16)
        out = []
        for at, h, text in self.dasm(a, max(1, min(int(count), 400))):
            m = re.search(r"@?>([0-9a-f]{4})\b", text, re.I)
            name = self.label(int(m[1], 16), exact=True) if m else ""
            out.append(f"{at:04X}  {' '.join(re.findall('..', h)):<17}  {text}" + (f"   ; {name}" if name else ""))
        return "\n".join(out)

    def t_breakpoint(self, action, addr=None, condition=None, watch=None):
        if condition and not re.fullmatch(r"[\w\s@=!<>&|+\-*/()^~%.]{1,200}", condition):
            raise ToolError("condition: MAME's debugger syntax, e.g. r1==5 or w@2080>100 (numbers are hex)")
        if action == "clear":
            self.ti.cmd("clear")
            self.breaks.clear()
            self.watches.clear()
        elif action == "add" and watch is not None:
            self.add_watch(watch, condition)
        elif action == "remove" and watch is not None:
            kind, first, last, _, _ = self.watched(watch)
            ids = [i for i, w in self.watches.items() if w[:3] == (kind, first, last)]
            if not ids:
                raise ToolError(f"{watch} is not watched")
            for i in ids:
                self.ti.cmd("unwatch", i)
                del self.watches[i]
        elif action == "add" and addr is not None:
            a = self.even(addr)
            self.breaks[int(self.ti.cmd("add", a, condition))] = (a, condition)
        elif action == "remove" and addr is not None:
            a = self.addr(addr)
            ids = [i for i, b in self.breaks.items() if b[0] == a]
            if not ids:
                raise ToolError(f"no breakpoint at ${a:04X}")
            for i in ids:
                self.ti.cmd("remove", i)
                del self.breaks[i]
        elif action != "list":
            raise ToolError("action: add, remove, clear or list; add and remove with addr or watch")
        return [{"id": i, "addr": f"{a:04X}", "at": self.label(a), "condition": c} for i, (a, c) in self.breaks.items()] + [
                {"id": i, "watch": f"{k}:{f'{a:04X}' if a == b else f'{a:04X}-{b:04X}'}", "at": t or self.label(a), "condition": c}
                for i, (k, a, b, c, t) in self.watches.items()] or "no breakpoints"

    def watched(self, watch):
        m = re.match(r"\s*(read|write|access)\s*:\s*(.+?)\s*$", str(watch), re.I)
        if not m:
            raise ToolError("watch: read:ADDR, write:ADDR or access:ADDR (also FIRST-LAST; write:R1 is the VDP's register 1)")
        kind = m[1].lower()
        reg = re.fullmatch(r"R([0-7])", m[2])
        if reg:
            if kind == "read":
                raise ToolError("the VDP's registers can only be written")
            return "write", 0x8C02, 0x8C02, f"(wpdata & ff00)=={0x8000 | int(reg[1]) << 8:x}", f"VDP register {reg[1]}"
        two = re.fullmatch(r"(.+)-([$>][0-9A-Fa-f]+)", m[2])
        first = self.addr(two[1] if two else m[2])
        last = self.addr(two[2]) if two else first
        if not first <= last:
            raise ToolError("watch: a range, its first address first")
        return kind, first, last, None, None

    def add_watch(self, watch, condition):
        kind, first, last, own, text = self.watched(watch)
        if own and condition:
            raise ToolError("a VDP register is watched without a condition")
        i = self.ti.cmd("watch", {"read": "r", "write": "w", "access": "rw"}[kind], first, last - first + 1, own or condition, "register" if own else None)
        self.watches[int(i)] = (kind, first, last, condition, text)

    def t_wait_for_stop(self, timeout_ms=10000):
        end = time.time() + int(timeout_ms) / 1000
        while True:
            s = self.status()
            if s["state"] == "stopped":
                return {"stopped": True, **self.reason(s["reason"]), **self.regs()}
            if time.time() > end:
                return {"stopped": False, "note": "timed out; still running"}
            time.sleep(0.03)

    def t_pause(self):
        return {"stopped": True, **self.regs(self.ti.cmd("pause"))}

    def t_continue(self):
        self.ti.cmd("continue")
        return "running"

    def t_step(self, count=1, mode="into"):
        if mode not in ("into", "over", "out"):
            raise ToolError("mode: into, over or out")
        text = None
        for _ in range(1 if mode == "out" else max(1, min(int(count), 100000))):
            how, _, text = self.ti.cmd({"into": "step"}.get(mode, mode)).partition("\t")
            if how == "late":
                return {"note": "the call did not return within 5 s - paused", "stopped": True, **self.regs(text)}
            why = self.reason(self.status()["reason"])
            if why:
                return {"stopped": True, **why, **self.regs(text)}
        return {"stopped": True, **self.regs(text)}

    def ran(self, count, text=False):
        """the last executed instructions, oldest first: addresses, or (address, text)"""
        rows = [re.match(r"\s*([0-9A-F]{4,}): *(.*?)\s*$", l) for l in self.ti.cmd("history", f"{count:x}").split("\t")]
        rows = [(int(m[1], 16), re.sub(" +", " ", m[2])) for m in rows if m]
        return rows if text else [a for a, _ in rows]

    def t_history(self, count=40):
        return "\n".join(f".C:{a:04x}  {t}" for a, t in self.ran(max(1, min(int(count), 255)), True)) or "nothing yet"

    def t_chips(self):
        v = {k: int(x) for k, x in (p.split("=") for p in self.ti.cmd("chips").split("\t"))}
        return {"state": self.status()["state"], "chips": ti_chips.chips(v, lambda a, n: self.peek(a, n))}

    def state_file(self, path):
        if path and not os.path.isabs(path):
            raise ToolError("path: a full path, please")
        return path or os.path.join(KIT, "build", "mcp-freeze.mame")

    def t_freeze(self, path=None):
        path = self.state_file(path)
        if not os.path.isdir(os.path.dirname(path)):
            raise ToolError(f"the folder {os.path.dirname(path)} does not exist")
        self.fresh("state.bin")
        self.ti.cmd("freeze")
        data = self.file("state.bin")
        with open(path + ".new", "wb") as f:
            f.write(MAGIC + hashlib.sha256(data).digest() + data)
        os.replace(path + ".new", path)
        return {**self.state(), "saved": path, "bytes": os.path.getsize(path)}

    def t_restore(self, path=None):
        path = self.state_file(path)
        if not os.path.exists(path):
            raise ToolError(f"{path} does not exist: freeze first")
        with open(path, "rb") as f:
            d = f.read()
        head, data = d[:len(MAGIC) + 32], d[len(MAGIC) + 32:]
        if head != MAGIC + hashlib.sha256(data).digest():
            raise ToolError(f"{path} is no whole state file of this kit")
        with open(os.path.join(CTL, "state.bin"), "wb") as f:
            f.write(data)
        self.ti.cmd("restore")
        return {**self.state(), "restored": path}

    def t_load_map(self, map_path):
        self.names = read_names(map_path)
        self.map_path = os.path.abspath(map_path)
        return f"{len(self.names)} names from {map_path}"

    def t_reset(self):
        self.ti.cmd("reset")
        return "the TI starts again, and the program with it"

    def t_quit(self):
        try:
            self.ti.cmd("quit", timeout=5)
        except ToolError as e:
            if "not running" in str(e):
                raise
        self.ti.close()
        return "MAME is closing"


S, I = {"type": "string"}, {"type": "integer"}
def one_of(*names): return {"type": "string", "enum": list(names)}
STATE = {"path": {"type": "string", "description": "full path (default: the kit's build/mcp-freeze.mame)"}}
TOOLS = [
    ("status", "Running or stopped and why, the TI's time in seconds, the registers.", {}, []),
    ("screen_text", "The screen as text, 32 or 40 x 24; characters that are pictures show as #. Not in bitmap mode.", {}, []),
    ("screenshot", "The screen as a PNG image (also saved; default build/mcp-shot.png).", {"path": S}, []),
    ("type_text", "Types text, one key per character (\\n = ENTER).", {"text": S}, ["text"]),
    ("press_key", "One key: enter, space, esc (FCTN 9, BACK), del, up, down, left, right (FCTN E X S D), one character, or "
     "fctn+x, ctrl+x, shift+x.", {"key": S}, ["key"]),
    ("joystick", "Move a joystick (direction up/down/left/right/up+left/none) and/or press fire.",
     {"direction": S, "fire": {"type": "boolean"}, "frames": {"type": "integer", "description": "how long (10)"},
      "port": {"type": "integer", "description": "1 or 2"}}, []),
    ("run_frames", "Lets the TI run frames (60 = 1 second).", {"frames": I}, []),
    ("registers", "PC, WP, ST with its flags, R0-R15 (hex) and the function the PC is in.", {}, []),
    ("set_register", "Another value in a register while stopped; with pc the program goes on somewhere else.",
     {"name": one_of(*REGS), "value": S}, ["name", "value"]),
    ("read_memory", "Memory as a hex dump. addr: >A000, $A000, 0xA000, 40960 or a name (load_map first). space: cpu, or vdp for "
     "the VDP's own 16 KB. Looking at the chips' addresses changes nothing.",
     {"addr": S, "length": I, "space": one_of("cpu", "vdp")}, ["addr"]),
    ("write_memory", "Writes hex bytes at addr (the CPU's memory).", {"addr": S, "data": S}, ["addr", "data"]),
    ("disassemble", "TMS9900 code from addr (default: the PC), with names.", {"addr": S, "count": I}, []),
    ("breakpoint", "Breakpoints. addr stops before the instruction there; watch (read:ADDR, write:ADDR, access:ADDR; ADDR also "
     "FIRST-LAST, or write:R1 for the VDP's register 1) after one that reads or writes there; condition in the syntax of MAME's "
     "debugger, numbers are hex: r1==5, w@2080>64.", {"action": one_of("add", "remove", "clear", "list"), "addr": S, "condition": S, "watch": S}, ["action"]),
    ("wait_for_stop", "Waits until a breakpoint stops the TI (timeout_ms real time); returns the reason and the registers.", {"timeout_ms": I}, []),
    ("pause", "Stops before the next instruction; returns the registers.", {}, []),
    ("continue", "Runs on after a stop.", {}, []),
    ("step", "Executes count instructions while stopped. mode: into, over (a BL or BLWP runs to its return), out (until the "
     "function returns).", {"count": I, "mode": one_of("into", "over", "out")}, []),
    ("history", "The last instructions that were executed, oldest first.", {"count": I}, []),
    ("chips", "What the VDP's registers and the sound chip hold, with the meaning (JSON), and some places of the console's ROM. "
     "Changes nothing.", {}, []),
    ("freeze", "Saves the whole TI in a file: memory, registers, chips, the picture's position (not a TIPI's connections). It runs "
     "or stands still as before.", STATE, []),
    ("restore", "Brings back what freeze saved, also in a MAME started later with the same program. Breakpoints stay.", STATE, []),
    ("load_map", "Reads the C names of a program: build/samples/HELLO1.lbl (static ones too) or its .map.", {"map_path": S}, ["map_path"]),
    ("reset", "Resets the TI and starts the program again.", {}, []),
    ("quit", "Closes MAME (ends make mcp).", {}, []),
]


def answer(sess, method, params):
    if method == "initialize":
        return {"protocolVersion": params.get("protocolVersion", "2025-06-18"), "capabilities": {"tools": {}},
                "serverInfo": {"name": "ti99-4a", "version": "0.1"},
                "instructions": "The kit's TI-99/4A with 32K in MAME. Start it first with make mcp PROGRAM=... in the kit; the program "
                "starts by itself. For C names: load_map GAME1.lbl. Breakpoints stop the TI until continue or step."}
    if method == "ping":
        return {}
    if method == "tools/list":
        return {"tools": [{"name": n, "description": d, "inputSchema": {"type": "object", "properties": p, "required": r}} for n, d, p, r in TOOLS]}
    if method != "tools/call":
        return None
    try:
        name = params.get("name")
        if name not in [t[0] for t in TOOLS]:
            raise ToolError(f"no tool {name}")
        res = getattr(sess, "t_" + name)(**(params.get("arguments") or {}))
        if isinstance(res, list) and res and res[0].get("type") == "image":
            return {"content": res}
        return {"content": [{"type": "text", "text": res if isinstance(res, str) else json.dumps(res, indent=1)}]}
    except ToolError as e:
        return {"content": [{"type": "text", "text": str(e)}], "isError": True}
    except Exception as e:
        return {"content": [{"type": "text", "text": f"{type(e).__name__}: {e}"}], "isError": True}


def serve():
    sess = Session()
    try:
        for line in sys.stdin:
            try:
                req = json.loads(line)
            except ValueError:
                continue
            if not isinstance(req, dict) or req.get("id") is None:
                continue
            res = answer(sess, req.get("method"), req.get("params") or {})
            msg = {"result": res} if res is not None else {"error": {"code": -32601, "message": f"no method {req.get('method')}"}}
            sys.stdout.write(json.dumps({"jsonrpc": "2.0", "id": req["id"], **msg}) + "\n")
            sys.stdout.flush()
    finally:
        if sess.ti.sock:
            try:
                sess.ti.cmd("bye", timeout=3)
            except ToolError:
                pass


if __name__ == "__main__":
    if sys.argv[1:] == ["--running"]:                # for tools/ti.sh: is there a MAME that listens?
        try:
            connect(SOCK).close()
            with open(os.path.join(CTL, "again"), "w"):
                pass
        except OSError:
            sys.exit(1)
        sys.exit(0)
    serve()
