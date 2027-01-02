#!/bin/bash
# ticc.sh OUT.rpk MENU-NAME FILE.c ... [-Ifolder -Dname ...]
# ticc.sh GAME1   MENU-NAME FILE.c ... [-Ifolder -Dname ...]
# C files -> with .rpk a cartridge for MAME (OUT.rpk), the plain cartridge image (OUT.bin, 8 KB), a map (OUT.map);
# without .rpk EA5 program files (GAME1, GAME2, ...) for a disk or a TIPI, up to 24 KB.
# The code sits in the cartridge at >6000 (8 KB) or in the high part of the 32K card at >A000 (24 KB), data and
# bss in the low part of the 32K card, from >2080. OUT.lbl and OUT.lines: names and C lines for the inspector.
set -euo pipefail
KIT=$(cd "$(dirname "$0")/.." && pwd); B=$KIT/opt/tms9900/bin; L=$KIT/opt/libti99
[ $# -ge 3 ] || { sed -n 2,7p "$0"; exit 2; }
mkdir -p "$(dirname "$1")"; out=$(cd "$(dirname "$1")" && pwd -P)/$(basename "$1"); base=${out%.rpk}; shift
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
# This GCC cannot divide signed bytes ("internal compiler error ... gen_divmodqi4"), and -Os makes such divisions out
# of ordinary ones with small numbers ('0' + i % 10). Without two optimisations it does not: tried only then.
# The lines "tms9900_ok_for_sibcall" are a leftover of its makers, not a message about the program.
compile() {
    local err=$work/gcc.log ok=0
    local gcc=("$B/tms9900-gcc" -g -gno-variable-location-views -Os -std=c99 -Wall -DTI99 -fno-builtin -fno-function-cse
               -I"$KIT/include" -I"$L/include" ${flags[@]+"${flags[@]}"} -S "$1" -o "$2.s")
    "${gcc[@]}" > "$err" 2>&1 || ok=1
    if [ $ok = 1 ] && grep -q gen_divmodqi4 "$err"; then
        ok=0; "${gcc[@]}" -fno-tree-vrp -fno-tree-dominator-opts > "$err" 2>&1 || ok=1
        ! grep -q gen_divmodqi4 "$err" || echo "ticc: $1: this GCC cannot divide signed chars, use int" >&2
    fi
    grep -v '^tms9900_ok_for_sibcall' "$err" >&2 || true
    [ $ok = 0 ] || return 1
    # This assembler notes a C line (.loc) only when the next one comes, at that one's address, and never the last one.
    # Written twice, the first is noted where it belongs. No byte of the program depends on it.
    awk '{ print } $1 == ".loc" { print }' "$2.s" > "$2.twice.s"
    "$B/tms9900-as" "$2.twice.s" -o "$2"
}
objs=()
for s in "${src[@]}"; do
    o=$work/$(basename "${s%.c}").o
    compile "$s" "$o"
    objs+=("$o")
done
"$B/tms9900-ld" --section-start .text=$at --section-start .data=2080 ${head[@]+"${head[@]}"} "$L/lib/crt0_ea5.o" "${objs[@]}" \
    -L"$L/lib" -lti99 "$("$B/tms9900-gcc" -print-libgcc-file-name)" -Map="$base.map" -o "$base.elf" 2> "$work/ld.log" || {
    cat "$work/ld.log"; ! grep -qE 'wraps around|truncated to fit' "$work/ld.log" || echo "ticc: the program is too big"; exit 1; }
cat "$work/ld.log"
# for the inspector (tools/ti_mcp.py, Retro Workbench): the addresses of the C names, static ones too, and of the C lines
"$B/tms9900-nm" "$base.elf" | awk '$2 ~ /^[TtDdBb]$/ && $3 ~ /^[A-Za-z_][A-Za-z0-9_]*$/ && $3 !~ /^L(VL|BB|BE|BI|FB|FE|C|M|ASF|text|etext)?[0-9]+$/ { print "al " $1 " ._" $3 }' > "$base.lbl"
python3 -I "$KIT/tools/tilines.py" "$base.lines" "$B/tms9900-objdump" "$base.elf" "${src[@]}"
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
