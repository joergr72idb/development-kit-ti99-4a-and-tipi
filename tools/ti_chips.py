"""What is in the TI's chips, with its meaning (ti_mcp.py's tool "chips").

The VDP's registers, the sound chip and the TMS9901 cannot be read back by a program: the values come from MAME, nothing in the
machine is touched. VDP registers: Beginning Assembly Language for the TI Home Computer, p. 100-110. The console's own places in the
scratch-pad RAM: Martin, TI-99/4A Intern (interrupt routine, p. 31-33; screen timeout p. 20), Beginning Assembly Language p. 84, 101."""

COLOURS = ("transparent", "black", "medium green", "light green", "dark blue", "light blue", "dark red", "cyan",
           "medium red", "light red", "dark yellow", "light yellow", "dark green", "magenta", "gray", "white")
RGB = (None, "#000000", "#21C842", "#5EDC78", "#5455ED", "#7D76FC", "#D4524D", "#42EBF5",
       "#FC5554", "#FF7978", "#D4C154", "#E6CE80", "#21B03B", "#C95BBA", "#CCCCCC", "#FFFFFF")
# address: (name, bytes)
VARS = {0x8375: ("the last key", 1), 0x8379: ("the picture counter", 1), 0x83C2: ("the interrupt switches", 1), 0x83C4: ("the user interrupt", 2),
        0x83CC: ("the sound list", 2), 0x83D4: ("the copy of VDP R1", 1), 0x83D6: ("the screen timeout", 2)}
PORTS = {0x8400: "the sound chip", 0x8800: "the VDP's memory (read)", 0x8802: "the VDP's status", 0x8C00: "the VDP's memory (write)",
         0x8C02: "the VDP's address and registers", 0x9800: "the GROMs (read)", 0x9802: "the GROMs' address (read)", 0x9C02: "the GROMs' address (write)"}
CLOCK = 3579545 / 32


def note(freq):
    names = ("C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B")
    import math
    n = round(69 + 12 * math.log2(freq / 440))
    return f"{names[n % 12]}{n // 12 - 1}"


def chips(v, peek):
    """v: the values from tools/ti_control.lua; peek(address, n) -> bytes"""
    r = [v[f"vdp{i}"] for i in range(8)]
    bitmap, text, multi = r[0] & 2, r[1] & 0x10, r[1] & 8
    mode = "text, 40 x 24" if text else "bitmap, 256 x 192" if bitmap else "multicolour, 64 x 48" if multi else "characters, 32 x 24"
    on = lambda bit, yes, no: yes if bit else no
    reg = lambda n, means, title, **more: {"name": f"R{n}", "address": f"R{n}", "value": f"${r[n]:02X}", "means": means,
                                          "title": title + ". A program writes the registers through >8C02: the value, then >80 + the number", **more}
    place = lambda a: f"at ${a:04X} in the VDP's memory"
    vdp = [reg(0, f"{mode}{', external video' if r[0] & 1 else ''}", "bit 1: bitmap mode, bit 0: external video"),
           reg(1, ", ".join([on(r[1] & 0x40, "picture on", "picture off"), on(r[1] & 0x20, "interrupt each picture", "no interrupt"),
                             f"sprites {16 if r[1] & 2 else 8} x {16 if r[1] & 2 else 8}" + on(r[1] & 1, ", doubled", "")]),
               "bit 6 the picture, 5 the interrupt, 4 text mode, 3 multicolour, 1 big sprites, 0 doubled sprites"),
           reg(2, "the screen " + place((r[2] & 15) * 0x400), "the name table: which character is where, in steps of $400"),
           reg(3, "the colours " + place((r[3] & 0x80) << 6 if bitmap else r[3] * 0x40), "the colour table, in steps of $40"),
           reg(4, "the characters' pictures " + place((r[4] & 4) * 0x800 if bitmap else (r[4] & 7) * 0x800), "the pattern table, in steps of $800"),
           reg(5, "the sprites " + place((r[5] & 127) * 0x80), "the sprite attribute table: four bytes a sprite, in steps of $80"),
           reg(6, "the sprites' pictures " + place((r[6] & 7) * 0x800), "the sprite pattern table, in steps of $800"),
           reg(7, (f"text {COLOURS[r[7] >> 4]}, " if text else "") + f"border {COLOURS[r[7] & 15]}", "the border and the background, in text mode also the characters' colour",
               **({"colour": RGB[r[7] & 15]} if r[7] & 15 else {}))]
    s = v["vdpstatus"]
    vdp += [{"name": "Status", "address": "$8802", "value": f"${s:02X}", "read": True, "title": "reading it clears it: the program itself does that, this look does not",
             "means": ", ".join([x for x in (s & 0x80 and "a picture is finished", s & 0x40 and f"a fifth sprite in one line: number {s & 31}", s & 0x20 and "two sprites touch") if x] or ["nothing new"])},
            {"name": "Address", "address": "$8C02", "value": f"${v['vdpaddr'] & 0x3FFF:04X}", "means": "where the VDP's memory is read or written next"
             + (" (one of its two bytes has arrived)" if v["vdplatch"] else ""), "title": "counts up with every byte"}]
    sound = []
    for i in range(3):
        n, vol = v[f"snd{2 * i}"] & 0x3FF, v[f"snd{2 * i + 1}"] & 15
        f = CLOCK / (n or 1024)
        sound.append({"name": f"Tone {i + 1}", "address": "$8400", "value": f"${n:03X}", "title": "111861 Hz divided by this number",
                      "means": f"{f:.0f} Hz ({note(f)}), " + ("silent" if vol == 15 else f"{2 * vol} dB below the loudest")})
    n, vol = v["snd6"], v["snd7"] & 15
    sound.append({"name": "Noise", "address": "$8400", "value": f"${n & 7:X}", "title": "bit 2: white or periodic; bits 0-1: its pitch, 3 = from tone 3",
                  "means": f"{'white' if n & 4 else 'periodic'}, {('high', 'middle', 'low', 'with tone 3')[n & 3]}, " + ("silent" if vol == 15 else f"{2 * vol} dB below the loudest")})

    def var(a, means, **more):
        name, size = VARS[a]
        x = int.from_bytes(peek(a, size), "big")
        return {"name": name[4:], "address": f"${a:04X}", **({"last": f"${a + size - 1:04X}"} if size > 1 else {}), "value": f"${x:0{2 * size}X}", "means": means(x),
                "title": "a place of the console's ROM in the scratch-pad RAM; a program that does not use the ROM may keep something else there", **more}
    rom = [var(0x8375, lambda x: "no key" if x == 0xFF else f"'{chr(x)}'" if 32 < x < 127 else f"key {x}"),
           var(0x8379, lambda x: "counted by the interrupt, 60 or 50 a second"),
           var(0x83C2, lambda x: ("everything off" if x & 0x80 else ", ".join([t for b, t in ((0x40, "sprite motion off"), (0x20, "sound list off"), (0x10, "QUIT key off")) if x & b] or ["everything on"]))),
           var(0x83C4, lambda x: f"calls ${x:04X}" if x else "none"),
           var(0x83CC, lambda x: "the next notes" if x else "none"),
           var(0x83D4, lambda x: "the key routine writes it into the VDP when it switches the picture on again"),
           var(0x83D6, lambda x: "counts up; at 0 the console switches the picture off")]
    return [{"name": "TMS9918A", "does": "the picture (VDP)", "registers": vdp}, {"name": "TMS9919", "does": "the sound", "registers": sound},
            {"name": "ROM", "does": "the console's own places", "registers": rom}]
