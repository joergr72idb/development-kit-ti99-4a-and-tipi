#!/usr/bin/env python3
"""EA5 program files, the "memory image" files a TI-99/4A loads from a disk or a TIPI.

  ea5.py make PROGRAM.elf GAME1     a linked program (tools/ticc.sh) -> GAME1, GAME2, ... with TIFILES headers
  ea5.py cart GAME1 OUT.rpk         such files, from anyone -> a cartridge that loads and starts them
                                    (OUT.rpk for MAME, OUT.bin = the plain image, banks of 8 KB)
  ea5.py disk GAME1 OUT.dsk         such files on a disk image (90 KB, single sided, single density, the plain
                                    sectors), for a TIPI, a HxC or Gotek, other emulators

A file holds 6 bytes (>FFFF = another file follows, else 0; length; address) and up to 8186 bytes. The next
file has the same name with the last character one higher. The program starts at the first file's address.
"""
import os, re, struct, sys, zipfile

START, CHUNK, HIGH = 0xA000, 8186, 0x6000            # 24 KB in the high part of the 32K card
BANK, DATA = 0x2000, 0x80                            # every bank starts with the same 128 bytes: menu + loader


def fail(text):
    sys.exit("ea5: " + text)


def names(first):
    folder, name = os.path.split(first)
    while True:
        yield os.path.join(folder, name)
        name = name[:-1] + chr(ord(name[-1]) + 1)


def tifiles(data):
    data += bytes(-len(data) % 2)
    head = b"\x07TIFILES" + struct.pack(">HBBBBH", (len(data) + 255) // 256, 1, 0, len(data) % 256, 0, 0)
    return head.ljust(128, b"\0") + data + bytes(-len(data) % 256)


def elf(path):
    """text + data in one piece for START; the start-up code's table (_init_data) filled in"""
    e = open(path, "rb").read()
    if e[:6] != b"\x7fELF\x01\x02":
        fail(path + " is no program of this compiler")
    shoff, = struct.unpack_from(">I", e, 32)
    shentsize, shnum, shstrndx = struct.unpack_from(">HHH", e, 46)
    heads = [struct.unpack_from(">10I", e, shoff + i * shentsize) for i in range(shnum)]

    def text(table, at):
        at += heads[table][4]
        return e[at:e.index(b"\0", at)].decode()
    part = {}
    for h in heads:
        if h[2] & 2 and h[5]:                        # needs memory
            part[text(shstrndx, h[0])] = (h[3], h[5], e[h[4]:h[4] + h[5]] if h[1] != 8 else b"")
    if set(part) - {".text", ".data", ".bss"}:
        fail("unknown sections: " + " ".join(part))
    symbols = {}
    for h in heads:
        if h[1] == 2:
            for at in range(h[4], h[4] + h[5], h[9]):
                name, value = struct.unpack_from(">II", e, at)
                symbols[text(h[6], name)] = value
    if part[".text"][0] != START or symbols["_start"] != START:
        fail("the program does not start at >A000")
    code = bytearray(part[".text"][2])
    code += bytes(len(code) % 2)
    dat = part.get(".data", (0, 0, b""))
    bss = part.get(".bss", (0, 0, b""))
    even = lambda n: n + n % 2
    # to, from, length of the variables with a value; start, length of those that begin as 0
    struct.pack_into(">5H", code, symbols["_init_data"] - START,
                     dat[0], START + len(code), even(dat[1]), bss[0], even(bss[1]))
    return bytes(code) + dat[2] + bytes(dat[1] % 2)


def make(source, first):
    name = os.path.basename(first)
    if not re.fullmatch(r"[A-Z0-9]{1,10}", name):
        fail(f"{name}: a TI file name here is 1 to 10 of A-Z and 0-9, e.g. GAME1")
    image = elf(source)
    if len(image) > HIGH:
        fail(f"{len(image)} bytes, there is room for {HIGH}")
    parts = [image[i:i + CHUNK] for i in range(0, len(image), CHUNK)]
    if len(parts) > 1 and name[-1] in "YZ89":
        fail(f"{name}: {len(parts)} files, the last character counts up: end the name with 1 or A")
    at, made = START, []
    for i, (part, path) in enumerate(zip(parts, names(first))):
        with open(path, "wb") as f:
            f.write(tifiles(struct.pack(">HHH", 0xFFFF if i + 1 < len(parts) else 0, len(part), at) + part))
        at += len(part)
        made.append(os.path.basename(path))
    print(f"{' '.join(made)}: {len(image)} of {HIGH} bytes")


def read(first):
    """-> [(address, bytes)] from the files, with or without a TIFILES header"""
    parts = []
    for path in names(first):
        if not os.path.isfile(path):
            fail("no file " + path)
        d = open(path, "rb").read(20000)
        if d[:8] == b"\x07TIFILES":
            if not d[10] & 1:
                fail(path + " is a data file, not a program")
            d = d[128:]
        if len(d) < 8:
            fail(path + " is no EA5 program file")
        more, length, to = struct.unpack(">HHH", d[:6])
        body = d[6:6 + length]
        if more not in (0, 0xFFFF) or not length or len(body) < length:
            fail(path + " is no EA5 program file")
        if to & 1 or not (0x2000 <= to and to + length <= 0x4000 or 0xA000 <= to and to + length <= 0x10000):
            fail(f"{path} loads to >{to:04X}, outside the 32K card")
        parts.append((to, body + bytes(length % 2)))
        if not more:
            return parts
        if len(parts) == 16:
            fail("more than 16 files")


def disk(first, out):
    """Sector 0: name, size, which sectors are in use; 1: where the files' descriptions are, by name; then these, and
    from sector 34 on the files, each in one piece (reference: the TI disk controller's format, as xdm99 reads it)"""
    parts = len(read(first))
    files = []
    for path, _ in zip(names(first), range(parts)):
        name, d = os.path.basename(path).upper(), open(path, "rb").read()
        if not re.fullmatch(r"[A-Z0-9]{1,10}", name):
            fail(path + ": a name on a TI disk has 1 to 10 letters and digits")
        if d[:8] == b"\x07TIFILES":                 # its header knows the length: sectors, bytes in the last one
            count, last = struct.unpack(">H", d[8:10])[0], d[12]
            d = d[128:128 + count * 256 - (256 - last if last else 0)]
        files.append((name, d))
    image, at = bytearray(360 * 256), 34
    used = {0, 1}
    for n, (name, d) in enumerate(sorted(files)):
        count = (len(d) + 255) // 256
        if at + count > 360:
            fail("too big for a disk of 90 KB")
        struct.pack_into(">H", image, 256 + 2 * n, 2 + n)
        struct.pack_into(">10sHBBHBB", image, (2 + n) * 256, name.ljust(10).encode(), 0, 1, 0, count, len(d) % 256, 0)
        image[(2 + n) * 256 + 28:(2 + n) * 256 + 31] = bytes(
            (at & 255, at >> 8 | (count - 1 & 15) << 4, count - 1 >> 4))
        image[at * 256:at * 256 + len(d)] = d
        used |= {2 + n} | set(range(at, at + count))
        at += count
    title = sorted(files)[0][0]
    struct.pack_into(">10sHB3sBBBB", image, 0, title.ljust(10).encode(), 360, 9, b"DSK", 32, 40, 1, 1)
    image[56:256] = b"\xff" * 200                    # 1 = in use, also for sectors that do not exist
    for i in range(360):
        if i not in used:
            image[56 + i // 8] &= ~(1 << i % 8) & 255
    open(out, "wb").write(image)
    print(f"{os.path.basename(out)}: {' '.join(f[0] for f in files)}")


def cart(first, out):
    parts = read(first)
    title = re.sub(r"[^A-Z0-9 .-]", "", os.path.basename(first).upper())[:20] or "PROGRAM"
    loader = struct.pack(">24H",
        0x0300, 0,                                   # limi 0
        0x02E0, 0x8300,                              # lwpi >8300
        0x04E0, 0x6000,                              # clr @>6000      bank 0
        0x0201, 0x6002,                              # li r1,>6002     selects the next bank
        0x0202, 0x6000 + DATA,                       # bank: li r2,>6080
        0xC0F2, 0xC132,                              # part: mov *r2+,r3 (address); mov *r2+,r4 (length)
        0x1304,                                      # jeq end
        0xCCF2, 0x0644, 0x16FD,                      # copy: mov *r2+,*r3+; dect r4; jne copy
        0x10F9,                                      # jmp part
        0xC0C3, 0x1301, 0x0453,                      # end: mov r3,r3; jeq next; b *r3    starts the program
        0x04F1, 0x10F2,                              # next: clr *r1+; jmp bank
        0, 0)
    record = 16
    code = record + 5 + len(title) + (len(title) + 1) % 2
    head = struct.pack(">BBHHHHH", 0xAA, 1, 0, 0, 0x6000 + record, 0, 0).ljust(record, b"\0")
    head += struct.pack(">HHB", 0, 0x6000 + code, len(title)) + title.encode()
    head = (head.ljust(code, b"\0") + loader).ljust(DATA, b"\0")
    banks, now = [], b""
    for to, body in parts:
        while body:
            room = BANK - DATA - len(now) - 8        # 4 for this part's head, 4 for the end of the bank
            if room < 2:
                banks.append(now + bytes(4)); now = b""
                continue
            now += struct.pack(">HH", to, len(body[:room])) + body[:room]
            to += len(body[:room]); body = body[room:]
    banks.append(now + struct.pack(">HH", parts[0][0], 0))
    while len(banks) < 2 or len(banks) & (len(banks) - 1):
        banks.append(b"")
    image = b"".join((head + b).ljust(BANK, b"\0") for b in banks)
    with open(os.path.splitext(out)[0] + ".bin", "wb") as f:
        f.write(image)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("layout.xml", '<?xml version="1.0" encoding="utf-8"?>\n<romset version="1.0"><resources>'
                   '<rom id="romimage" file="program.bin"/></resources><configuration><pcb type="paged378">'
                   '<socket id="rom_socket" uses="romimage"/></pcb></configuration></romset>\n')
        z.writestr("program.bin", image)


if __name__ == "__main__":
    if len(sys.argv) != 4 or sys.argv[1] not in ("make", "cart", "disk"):
        sys.exit(__doc__)
    {"make": make, "cart": cart, "disk": disk}[sys.argv[1]](*sys.argv[2:])
