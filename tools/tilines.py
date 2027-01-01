#!/usr/bin/env python3
"""tilines.py OUT OBJDUMP PROGRAM.elf SOURCE...   the C line of each address (OUT, build/NAME.lines) for the inspector

The work is done by tools/clines.py, the same file in every kit. This GCC and its assembler write the line table's
version number with its two bytes swapped (0300h for 3) and everything else right; objdump then refuses the whole
table. So it gets a copy of the program with that number put right. Never stops a build."""
import os
import struct
import subprocess
import sys
import tempfile


def corrected(elf):
    d = bytearray(elf)
    if d[:6] != b"\x7fELF\x01\x02":
        raise ValueError("no 32-bit big-endian ELF file")
    table, = struct.unpack_from(">I", d, 32)
    size, count, names = struct.unpack_from(">HHH", d, 46)
    heads = [struct.unpack_from(">IIIIII", d, table + i * size) for i in range(count)]
    strings = heads[names][4]
    for name, _, _, _, at, length in heads:
        if d[strings + name:].split(b"\0", 1)[0] != b".debug_line":
            continue
        i, end = at, at + length
        while i + 6 <= end:
            n, = struct.unpack_from(">I", d, i)
            if d[i + 5] == 0 and 2 <= d[i + 4] <= 5:
                d[i + 4:i + 6] = d[i + 4:i + 6][::-1]
            i += 4 + n
    return bytes(d)


def main():
    if len(sys.argv) < 5:
        sys.exit(__doc__)
    out, objdump, program, *sources = sys.argv[1:]
    if os.path.exists(out):
        os.remove(out)
    try:
        with tempfile.TemporaryDirectory() as t:
            copy = os.path.join(t, "program.elf")
            with open(program, "rb") as f, open(copy, "wb") as g:
                g.write(corrected(f.read()))
            subprocess.run([sys.executable, "-I", os.path.join(os.path.dirname(os.path.abspath(__file__)), "clines.py"),
                            "gcc", out, objdump, copy, *sources])
    except Exception as e:                                   # the program is built, only this is missing
        print(f"no C lines for the inspector: {e}", file=sys.stderr)


main()
