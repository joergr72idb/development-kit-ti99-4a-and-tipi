#!/bin/bash
# Builds the kit's tools into opt/ on macOS with Homebrew (Linux: setup-linux.sh, the same versions). Tested on macOS 27
# with an Apple chip, 2027-01-02. Sources go to src/ (downloads in src/dl/), logs to build/logs/.
#   tools/setup-macos.sh               everything that is missing
#   tools/setup-macos.sh mame ...      (re)build only the named parts: gcc libti99 mame
#
#   gcc       GCC 14.2 + binutils 2.44 for the TMS9900: opt/tms9900
#   libti99   Tursi's libti99ALL for the TI: opt/libti99
#   mame      MAME 0.289 with the TI-99 machines only: opt/mame; an installed MAME stays as it is
#   roms/     your own console ROMs: tools/roms.py FOLDER (they are copyrighted, the kit has none)
# The TIPI is an extra, as on Linux: tools/setup-tipi.sh.
# This script runs in macOS's own bash, version 3.2.
set -euo pipefail

# the same versions as setup-linux.sh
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
SRC=$KIT/src; DL=$SRC/dl; OPT=$KIT/opt; LOGS=$KIT/build/logs; BIN=$KIT/build/setup-bin
mkdir -p "$DL" "$OPT" "$LOGS" "$BIN"
JOBS=${JOBS:-$(sysctl -n hw.ncpu)}

prereqs() {
    command -v brew >/dev/null || { echo "Homebrew is missing: https://brew.sh"; exit 1; }
    # coreutils: gtimeout for make shot; gpatch: GNU patch for the big patches of GCC and binutils
    brew install bison flex gpatch coreutils pkgconf sdl3
}
helpers() {   # what tms9900-gcc's install.sh calls and macOS has not, or has in another version: only for this script
    printf '#!/bin/sh\necho %s\n' "$JOBS" > "$BIN/nproc"; chmod +x "$BIN/nproc"
    ln -sf "$(command -v gpatch)" "$BIN/patch"
    PATH=$BIN:$(brew --prefix bison)/bin:$(brew --prefix flex)/bin:$PATH; export PATH
}

# opt/.NAME-unfinished is there until a part is done: when a run was stopped or failed halfway, the next one removes
# the part's folders and begins again. Half a build would stop every later run, or pass for a finished one
part() {   # NAME FUNCTION FOLDERS
    local name=$1 build=$2; shift 2
    if [ -e "$OPT/.$name-unfinished" ]; then
        echo "$name was not finished last time: once more from the beginning"; rm -rf "$@"
    fi
    : > "$OPT/.$name-unfinished"
    $build
    rm -f "$OPT/.$name-unfinished"
}
part_gcc()     { part gcc build_gcc "$SRC/tms9900-gcc" "$OPT/tms9900"; }
part_libti99() { part libti99 build_libti99 "$SRC/libTi99All" "$OPT/libti99"; }
part_mame()    { part mame build_mame "$SRC/mame-$MAME" "$OPT/mame"; }
ready() { [ -s "$2" ] && [ ! -e "$OPT/.$1-unfinished" ]; }   # NAME FILE

fetch() {   # URL FILE SHA256
    [ -s "$DL/$2" ] || { echo "download $2"; curl -sSLf -o "$DL/$2.tmp" "$1"; mv "$DL/$2.tmp" "$DL/$2"; }
    [ "$(shasum -a 256 "$DL/$2" | cut -d' ' -f1)" = "$3" ] || { echo "$DL/$2 is not the file the kit was tested with"; exit 1; }
}
checkout() {   # URL FOLDER REV
    [ -d "$SRC/$2/.git" ] || git clone -q "$1" "$SRC/$2"
    git -C "$SRC/$2" checkout -q "$3"
}
built() {   # FOLDER OF opt/, then "name: version" lines: for make versions, also when src/ is gone
    local d=$OPT/$1; shift; printf '%s\n' "$@" > "$d/VERSION"
}
failed() { echo "failed: see build/logs/$1.log"; tail -5 "$LOGS/$1.log"; exit 1; }

build_gcc() {
    checkout https://github.com/mburkley/tms9900-gcc.git tms9900-gcc "$GCC_REV"
    fetch "https://ftp.gnu.org/gnu/binutils/$BINUTILS" "$BINUTILS" "$BINUTILS_SHA"
    fetch "https://ftp.gnu.org/gnu/gcc/gcc-14.2.0/$GCC" "$GCC" "$GCC_SHA"
    ln -sf "../dl/$BINUTILS" "../dl/$GCC" "$SRC/tms9900-gcc/"
    # Two changes to its install.sh: macOS's own zlib, because the old one inside GCC and binutils redefines fdopen on
    # a Mac, and the newer system headers then do not compile. And no zstd, which configure would take from Homebrew.
    sed -e 's/--disable-build-warnings$/--disable-build-warnings --with-system-zlib --without-zstd/' \
        -e 's/GCC_CONFIGURE_EXTRA="--disable-gcov"/GCC_CONFIGURE_EXTRA="--disable-gcov --with-system-zlib --without-zstd"/' \
        "$SRC/tms9900-gcc/install.sh" > "$SRC/tms9900-gcc/install-macos.sh"
    [ "$(grep -c -e '--with-system-zlib' "$SRC/tms9900-gcc/install-macos.sh")" = 2 ] ||
        { echo "tms9900-gcc's install.sh has changed: see build_gcc in tools/setup-macos.sh"; exit 1; }
    echo "build GCC for the TMS9900 (long): build/logs/gcc.log"
    (cd "$SRC/tms9900-gcc" && sh ./install-macos.sh "$OPT/tms9900" 2) > "$LOGS/gcc.log" 2>&1 || failed gcc
    [ -x "$OPT/tms9900/bin/elf2cart" ] && [ -x "$OPT/tms9900/bin/tms9900-gcc" ] || failed gcc
    built tms9900 "tms9900-gcc: $(echo "$GCC_REV" | cut -c1-7)" "binutils: 2.44"
}

build_libti99() {
    checkout https://github.com/tursilion/libTi99All.git libTi99All "$LIBTI99_REV"
    echo "build libti99ALL: build/logs/libti99.log"
    make -C "$SRC/libTi99All/buildti" -f ../Makefile.ti99 -j"$JOBS" library crt0_ea5.o \
        TMS9900_DIR="$OPT/tms9900/bin" ELF2EA5_DIR="$OPT/tms9900/bin" > "$LOGS/libti99.log" 2>&1 || failed libti99
    mkdir -p "$OPT/libti99/include" "$OPT/libti99/lib"
    cp "$SRC"/libTi99All/*.h "$OPT/libti99/include/"
    cp "$SRC/libTi99All/buildti/crt0_ea5.o" "$SRC/libTi99All/buildti/libti99.a" "$OPT/libti99/lib/"
    built libti99 "libTi99All: $(echo "$LIBTI99_REV" | cut -c1-7)"
}
kit_functions() {   # the kit's memcpy and memset instead of the library's, which have a bug: see crt/str_memcpy.c; and what it lacks
    local f
    for f in str_memcpy str_memset strncmp strcat strchr; do
        "$OPT/tms9900/bin/tms9900-gcc" -Os -std=c99 -fno-builtin -fno-strict-aliasing -c "$KIT/crt/$f.c" -o "$KIT/build/$f.o"
        "$OPT/tms9900/bin/tms9900-ar" r "$OPT/libti99/lib/libti99.a" "$KIT/build/$f.o"
    done
}

build_mame() {
    fetch "https://github.com/mamedev/mame/archive/refs/tags/$MAME.tar.gz" "$MAME.tar.gz" "$MAME_SHA"
    [ -d "$SRC/mame-$MAME" ] || tar xzf "$DL/$MAME.tar.gz" -C "$SRC"
    echo "build MAME, the TI-99 machines only (long): build/logs/mame.log"
    # SDL3 from Homebrew (found by pkg-config), as Homebrew's own MAME does it on macOS
    make -C "$SRC/mame-$MAME" -j"$JOBS" SUBTARGET=ti99 SOURCES=src/mame/ti/ti99_4x.cpp REGENIE=1 OSD=sdl3 USE_LIBSDL=1 \
        NO_USE_PORTAUDIO=1 NO_USE_MIDI=1 NOWERROR=1 TOOLS=0 > "$LOGS/mame.log" 2>&1 || failed mame
    mkdir -p "$OPT/mame"
    cp "$SRC/mame-$MAME/ti99" "$OPT/mame/ti99.new" && mv "$OPT/mame/ti99.new" "$OPT/mame/ti99"
}

for p in "$@"; do case $p in gcc|libti99|mame) ;; *) echo "unknown part: $p (gcc libti99 mame)"; exit 1 ;; esac; done
prereqs
helpers
if [ $# = 0 ]; then
    ready gcc     "$OPT/tms9900/bin/elf2cart"   || part_gcc
    ready libti99 "$OPT/libti99/lib/libti99.a"  || part_libti99
    ready mame    "$OPT/mame/ti99"              || part_mame
else
    for p in "$@"; do : > "$OPT/.$p-unfinished"; "part_$p"; done        # named: from the beginning
fi
if [ -s "$OPT/libti99/lib/libti99.a" ] && [ -x "$OPT/tms9900/bin/tms9900-gcc" ]; then kit_functions; fi
# ---- the network library for programs with rp_net.h (GPL-3) ---
NETLIB=fujinet-network-ti99-4a
case "$(git -C "$OPT/$NETLIB" rev-parse HEAD 2>/dev/null)" in
"$NETLIB_REV"*) ;;
*)  echo "fetch $NETLIB (GPL-3: a program with the network is GPL-3 too when you pass it on)"
    [ -d "$OPT/$NETLIB/.git" ] || git clone -q "https://github.com/joergr72idb/$NETLIB.git" "$OPT/$NETLIB"
    git -C "$OPT/$NETLIB" fetch -q && git -C "$OPT/$NETLIB" checkout -q "$NETLIB_REV" ;;
esac

make -C "$KIT" --no-print-directory check || true
