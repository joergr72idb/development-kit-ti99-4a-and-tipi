#!/bin/bash
# ticc.sh OUT.rpk MENU-NAME FILE.c ... [-Ifolder -Dname ...]
# ticc.sh GAME1   MENU-NAME FILE.c ... [-Ifolder -Dname ...]
# C files -> with .rpk a cartridge for MAME (OUT.rpk), the plain cartridge image (OUT.bin, 8 KB), a map (OUT.map);
# without .rpk EA5 program files (GAME1, GAME2, ...) for a disk or a TIPI, up to 24 KB.
# The code sits in the cartridge at >6000 (8 KB) or in the high part of the 32K card at >A000 (24 KB), data and
# bss in the low part of the 32K card, from >2080.
set -euo pipefail
KIT=$(cd "$(dirname "$0")/.." && pwd); B=$KIT/opt/tms9900/bin; L=$KIT/opt/libti99
[ $# -ge 3 ] || { sed -n 2,7p "$0"; exit 2; }
out=$(realpath -m "$1"); base=${out%.rpk}; shift
name=$(printf %s "$1" | tr a-z A-Z | tr -cd 'A-Z0-9 .-' | cut -c1-20); shift
[ -n "$name" ] || { echo "ticc: the menu needs a name"; exit 2; }
case $out in *.rpk) at=6000 ;; *) at=A000 ;; esac
work=$base.o.d; mkdir -p "$work"; rm -f "$out"
src=(); flags=()
for a in "$@"; do case $a in *.c) src+=("$a") ;; *) flags+=("$a") ;; esac; done
head=()
if [ $at = 6000 ]; then
    sed "s/@NAME@/$name/" "$KIT/crt/header.asm" > "$work/header.asm"
    "$B/tms9900-as" "$work/header.asm" -o "$work/header.o"
    head=("$work/header.o")
fi
objs=()
for s in "${src[@]}"; do
    o=$work/$(basename "${s%.c}").o
    "$B/tms9900-gcc" -Os -std=c99 -Wall -DTI99 -fno-builtin -fno-function-cse -I"$KIT/include" -I"$L/include" "${flags[@]}" -c "$s" -o "$o"
    objs+=("$o")
done
"$B/tms9900-ld" --section-start .text=$at --section-start .data=2080 "${head[@]}" "$L/lib/crt0_ea5.o" "${objs[@]}" \
    -L"$L/lib" -lti99 "$("$B/tms9900-gcc" -print-libgcc-file-name)" -Map="$base.map" -o "$base.elf" 2> "$work/ld.log" || {
    cat "$work/ld.log"; ! grep -q 'wraps around\|truncated to fit' "$work/ld.log" || echo "ticc: the program is too big"; exit 1; }
cat "$work/ld.log"
read -r text data bss _ < <("$B/tms9900-size" "$base.elf" | tail -1)
rom=$((text + data))
if [ $at = 6000 ] && [ $rom -gt 8192 ]; then echo "ticc: $rom bytes, a cartridge has 8192 (an EA5 program 24576: give a name without .rpk)"; rm -f "$out" "$base.bin"; exit 1; fi
# the stack comes down from >4000 in the same 8 KB: 1 KB is kept for it
if [ $((data + bss)) -gt 7040 ]; then echo "ticc: $((data + bss)) bytes of data, there is room for 7040 (and 1 KB of stack)"; rm -f "$out" "$base.bin"; exit 1; fi
if [ $at = A000 ]; then
    rm -f "$out"
    python3 -I "$KIT/tools/ea5.py" make "$base.elf" "$out"
    echo "$((data + bss)) bytes of data"
    exit
fi
"$B/elf2cart" "$base.elf" "$base.bin" > "$work/elf2cart.log"
python3 -I - "$base.bin" "$out" <<'P'
import sys, zipfile
with zipfile.ZipFile(sys.argv[2], "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("layout.xml", '<?xml version="1.0" encoding="utf-8"?>\n<romset version="1.0"><resources>'
               '<rom id="romimage" file="program.bin"/></resources><configuration><pcb type="standard">'
               '<socket id="rom_socket" uses="romimage"/></pcb></configuration></romset>\n')
    z.write(sys.argv[1], "program.bin")
P
echo "$(basename "$out"): $rom of 8192 bytes in the cartridge, $((data + bss)) bytes of data"
