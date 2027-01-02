#!/bin/bash
# Builds the kit's tools into opt/ - once, or again after deleting one folder of opt/.
# Sources go to src/ (downloads in src/dl/), logs to build/logs/. No sudo: missing system
# packages are listed with the apt line to run yourself, then the script stops.
#
#   opt/tms9900      GCC 14.2 + binutils 2.44 for the TMS9900 (about 30 minutes on 4 cores)
#   opt/libti99      Tursi's libti99ALL for the TI
#   opt/mame         MAME 0.289 with the TI-99 machines only (about 40 minutes); an installed MAME stays as it is
#   roms/            your own console ROMs: tools/roms.py FOLDER (they are copyrighted, the kit has none)
set -euo pipefail

MAME=mame0289
MAME_SHA=0929cc749afabcef892900e10dd90bd8b05f94a7dde8f367ac6a5d2082589f84
GCC_REV=8cb344841c2b6726cad884e65c7e2e1af3257f85
BINUTILS=binutils-2.44.tar.bz2
BINUTILS_SHA=f66390a661faa117d00fab2e79cf2dc9d097b42cc296bf3f8677d1e7b452dc3a
GCC=gcc-14.2.0.tar.gz
GCC_SHA=7d376d445f93126dc545e2c0086d0f647c3094aae081cdb78f42ce2bc25e7293
LIBTI99_REV=866e3c0180e008cebe457eaa3ff268ea78ab74c5
NETLIB_REV=98a7d28              # fujinet-network-ti99-4a

if [ "$(id -u)" = 0 ] && [ "${RETRO_ALLOW_ROOT:-}" != 1 ]; then
    echo "Please run this as your normal user, not as root or with sudo: files made as root block" >&2
    echo "every later run. (A container that only has root: RETRO_ALLOW_ROOT=1.)" >&2
    exit 1
fi
KIT=$(cd "$(dirname "$0")/.." && pwd)
SRC=$KIT/src; DL=$SRC/dl; OPT=$KIT/opt; LOGS=$KIT/build/logs
mkdir -p "$DL" "$OPT" "$LOGS"
JOBS=${JOBS:-$(nproc)}

need=()
for p in libgmp-dev libmpfr-dev libmpc-dev libsdl2-dev libsdl2-ttf-dev libfontconfig-dev libpulse-dev libasound2-dev \
         libx11-dev libxinerama-dev libxext-dev libxi-dev libgl-dev; do
    dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "install ok installed" || need+=("$p")
done
for t in gcc g++ make curl git python3 patch bzip2 pkg-config bison flex; do command -v "$t" >/dev/null || need+=("$t"); done
if [ ${#need[@]} -gt 0 ]; then
    echo "Missing packages. Run this yourself, then this script again:"
    echo "  sudo apt install ${need[*]}"
    exit 1
fi

fetch() {   # URL FILE SHA256
    [ -s "$DL/$2" ] || { echo "download $2"; curl -sSLf -o "$DL/$2.tmp" "$1"; mv "$DL/$2.tmp" "$DL/$2"; }
    echo "$3  $DL/$2" | sha256sum -c --quiet || { echo "$DL/$2 is not the file the kit was tested with"; exit 1; }
}
checkout() {   # URL FOLDER REV
    [ -d "$SRC/$2/.git" ] || git clone -q "$1" "$SRC/$2"
    git -C "$SRC/$2" checkout -q "$3"
}
built() {   # FOLDER OF opt/, then "name: version" lines: for make versions, also when src/ is gone
    local d=$OPT/$1; shift; printf '%s\n' "$@" > "$d/VERSION"
}

if [ ! -x "$OPT/tms9900/bin/elf2cart" ]; then
    checkout https://github.com/mburkley/tms9900-gcc.git tms9900-gcc "$GCC_REV"
    fetch "https://ftp.gnu.org/gnu/binutils/$BINUTILS" "$BINUTILS" "$BINUTILS_SHA"
    fetch "https://ftp.gnu.org/gnu/gcc/gcc-14.2.0/$GCC" "$GCC" "$GCC_SHA"
    ln -sf "../dl/$BINUTILS" "../dl/$GCC" "$SRC/tms9900-gcc/"
    echo "build GCC for the TMS9900 (long): build/logs/gcc.log"
    (cd "$SRC/tms9900-gcc" && sh ./install.sh "$OPT/tms9900" 2) > "$LOGS/gcc.log" 2>&1 ||
        { echo "failed: see build/logs/gcc.log"; exit 1; }
    [ -x "$OPT/tms9900/bin/elf2cart" ] || { echo "failed: see build/logs/gcc.log"; exit 1; }
    built tms9900 "tms9900-gcc: ${GCC_REV:0:7}" "binutils: 2.44"
fi

if [ ! -s "$OPT/libti99/lib/libti99.a" ]; then
    checkout https://github.com/tursilion/libTi99All.git libTi99All "$LIBTI99_REV"
    echo "build libti99ALL"
    make -C "$SRC/libTi99All/buildti" -f ../Makefile.ti99 -j"$JOBS" library crt0_ea5.o \
        TMS9900_DIR="$OPT/tms9900/bin" ELF2EA5_DIR="$OPT/tms9900/bin" > "$LOGS/libti99.log" 2>&1 ||
        { echo "failed: see build/logs/libti99.log"; exit 1; }
    mkdir -p "$OPT/libti99/include" "$OPT/libti99/lib"
    cp "$SRC"/libTi99All/*.h "$OPT/libti99/include/"
    cp "$SRC/libTi99All/buildti/crt0_ea5.o" "$SRC/libTi99All/buildti/libti99.a" "$OPT/libti99/lib/"
    built libti99 "libTi99All: ${LIBTI99_REV:0:7}"
fi

# the kit's memcpy and memset instead of the library's, which have a bug: see crt/str_memcpy.c; and what it lacks
for f in str_memcpy str_memset strncmp strcat strchr; do
    "$OPT/tms9900/bin/tms9900-gcc" -Os -std=c99 -fno-builtin -fno-strict-aliasing -c "$KIT/crt/$f.c" -o "$KIT/build/$f.o"
    "$OPT/tms9900/bin/tms9900-ar" r "$OPT/libti99/lib/libti99.a" "$KIT/build/$f.o"
done

if [ ! -x "$OPT/mame/ti99" ]; then
    fetch "https://github.com/mamedev/mame/archive/refs/tags/$MAME.tar.gz" "$MAME.tar.gz" "$MAME_SHA"
    [ -d "$SRC/mame-$MAME" ] || tar xzf "$DL/$MAME.tar.gz" -C "$SRC"
    echo "build MAME, the TI-99 machines only (long): build/logs/mame.log"
    make -C "$SRC/mame-$MAME" -j"$JOBS" SUBTARGET=ti99 SOURCES=src/mame/ti/ti99_4x.cpp REGENIE=1 USE_QTDEBUG=0 \
        NO_USE_PORTAUDIO=1 NO_USE_PIPEWIRE=1 NO_USE_MIDI=1 NOWERROR=1 TOOLS=0 > "$LOGS/mame.log" 2>&1 ||
        { echo "failed: see build/logs/mame.log"; exit 1; }
    mkdir -p "$OPT/mame"
    cp "$SRC/mame-$MAME/ti99" "$OPT/mame/ti99.new" && strip "$OPT/mame/ti99.new" && mv "$OPT/mame/ti99.new" "$OPT/mame/ti99"
fi

# ---- the network library for programs with rp_net.h (GPL-3) ---
NETLIB=fujinet-network-ti99-4a
case "$(git -C "$OPT/$NETLIB" rev-parse HEAD 2>/dev/null)" in
"$NETLIB_REV"*) ;;
*)  echo "fetch $NETLIB (GPL-3: a program with the network is GPL-3 too when you pass it on)"
    [ -d "$OPT/$NETLIB/.git" ] || git clone -q "https://github.com/joergr72idb/$NETLIB.git" "$OPT/$NETLIB"
    git -C "$OPT/$NETLIB" fetch -q && git -C "$OPT/$NETLIB" checkout -q "$NETLIB_REV" ;;
esac

make -C "$KIT" --no-print-directory check || true
