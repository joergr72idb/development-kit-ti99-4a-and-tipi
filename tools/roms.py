#!/usr/bin/env python3
"""roms.py [FOLDER ...]  your own TI-99/4A ROM files -> roms/*.zip as the kit's MAME wants them

Looks at every file (and inside every zip) of the folders, whatever the names are, for the parts by
their checksums: single chips, one 8 KB console ROM, one 24 KB GROM file, speech ROMs with the bits
the other way round. Your files are only read. Without a folder: only says what roms/ has."""
import re
import sys
import zipfile
import zlib
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "roms"
SETS = {   # zip: (needed?, what, {file: (size, crc)})
    "ti99_4a": (True, "console ROM and GROMs", {
        "994a_rom_hb.u610": (4096, 0xee859c5f), "994a_rom_lb.u611": (4096, 0x37859301),
        "994a_grom0.u500": (6144, 0x2445a5e8), "994a_grom1.u501": (6144, 0xb8f367ab),
        "994a_grom2.u502": (6144, 0xe0bb5341)}),
    "ti99_rs232": (False, "RS232 card", {"rs232pio_dsr.u1": (4096, 0xeab382fb)}),
    "ti99_speech": (False, "speech synthesizer", {
        "cd2325a.u2a": (16384, 0x1f58b571), "cd2326a.u2b": (16384, 0x65d00401)}),
}
REV = bytes(int(f"{i:08b}"[::-1], 2) for i in range(256))


def blobs(folders):
    for folder in folders:
        for f in sorted(p for p in Path(folder).rglob("*") if p.is_file() and p.stat().st_size < 4 << 20):
            if zipfile.is_zipfile(f):
                with zipfile.ZipFile(f) as z:
                    yield from (z.read(n) for n in z.namelist())
            else:
                yield f.read_bytes()


def pieces(b, size):
    for v in (b, b[0::2], b[1::2]):
        for at in range(0, len(v) - size + 1, 2048):
            yield v[at:at + size]


def complete(name):
    try:
        with zipfile.ZipFile(OUT / f"{name}.zip") as z:
            return all(zlib.crc32(z.read(f)) == crc for f, (_, crc) in SETS[name][2].items())
    except (OSError, KeyError, zipfile.BadZipFile):
        return False


def main():
    data = [b for b in blobs(sys.argv[1:]) if 4096 <= len(b) <= 1 << 18]
    for name, (_, _, files) in SETS.items():
        if complete(name):
            continue
        found = {}
        for f, (size, crc) in files.items():
            for b in data:
                hit = next((p for v in (b, b.translate(REV)) for p in pieces(v, size) if zlib.crc32(p) == crc), None)
                if hit:
                    found[f] = hit
                    break
        if len(found) == len(files):
            OUT.mkdir(exist_ok=True)
            with zipfile.ZipFile(OUT / f"{name}.zip", "w") as z:
                for f, b in found.items():
                    z.writestr(f, b)
    ready = True
    for name, (needed, what, _) in SETS.items():
        ok = complete(name)
        print("%-9s %s" % ("ok" if ok else "MISSING" if needed else "optional",
                           what + ("" if ok else " - tools/roms.py FOLDER-WITH-YOUR-ROM-FILES")))
        ready &= ok or not needed
    return 0 if ready else 1


if __name__ == "__main__":
    sys.exit(main())
