#!/bin/bash
# The TIPI for the emulator (optional, a few minutes): TIPI's own service, which normally runs on the Raspberry
# Pi, for this PC (opt/tipi), and the ROM of the TIPI card, built from its source (roms/ti99_tipi.zip).
# Run it after tools/setup-linux.sh or tools/setup-macos.sh. No sudo: on Linux missing packages are listed, on macOS
# Homebrew installs Python 3.14 (Apple's own is too old for the packages below).
#
#   opt/tipi/tipi    github.com/jedimatt42/tipi (service GPL-3, card UNLICENSE)
#   opt/tipi/xdt99   github.com/endlos99/xdt99 (GPL-3): the assembler for the ROM; TIPI uses it for BASIC files
#   tipi/            what is /home/tipi on the Raspberry Pi: tipi/tipi_disk is the TI's disk TIPI.
set -euo pipefail
TIPI_REV=b813d19e78371f015d1c3a97e5eac1c8fc65e2f7
XDT99_REV=a77bd3183ff64baacc490dc9cd80b6c7552037ec
SHA1_REV=d65181228274bca116b64bc740d371214abfe124

if [ "$(id -u)" = 0 ] && [ "${RETRO_ALLOW_ROOT:-}" != 1 ]; then
    echo "Please run this as your normal user, not as root or with sudo." >&2; exit 1
fi
KIT=$(cd "$(dirname "$0")/.." && pwd); T=$KIT/opt/tipi; LOG=$KIT/build/logs/tipi.log
mkdir -p "$T" "$KIT/build/logs" "$KIT/roms"
PY=python3
if [ "$(uname)" = Darwin ]; then
    command -v brew >/dev/null || { echo "Homebrew is missing: https://brew.sh"; exit 1; }
    brew install python@3.14
    PY=$(brew --prefix python@3.14)/bin/python3.14
else
need=()
for p in python3-venv python3-dev; do
    dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "install ok installed" || need+=("$p")
done
command -v curl-config >/dev/null || need+=(libcurl4-openssl-dev)
for t in gcc git; do command -v "$t" >/dev/null || need+=("$t"); done
if [ ${#need[@]} -gt 0 ]; then
    echo "Missing packages. Run this yourself, then this script again:"; echo "  sudo apt install ${need[*]}"; exit 1
fi
fi
checkout() {   # URL FOLDER REV
    [ -d "$2/.git" ] || { echo "download ${2#"$KIT/"}"; git clone -q "$1" "$2"; }
    git -C "$2" checkout -q "$3"
}
checkout https://github.com/jedimatt42/tipi.git "$T/tipi" "$TIPI_REV"
checkout https://github.com/endlos99/xdt99.git "$T/xdt99" "$XDT99_REV"
checkout https://github.com/clibs/sha1.git "$T/tipi/services/libtipi_web/sha1" "$SHA1_REV"

echo "build TIPI's service: build/logs/tipi.log"
(cd "$T/tipi/services" && rm -rf ENV && "$PY" -m venv ENV && . ENV/bin/activate &&
    pip install setuptools==84.2.1 wheel==0.48.0 packaging==26.4 && pip install --no-build-isolation ./libtipi_web &&
    pip install crccheck==0.6 netifaces==0.10.6 pycurl==7.49.1 Unidecode==1.4.0 jmespath==1.1.0 PyYAML==6.0.5
) > "$LOG" 2>&1 || { echo "failed: see build/logs/tipi.log"; exit 1; }

echo "build the card's ROM"
# the ROM contains a date: always the one of TIPI's revision, so that the ROM is the same every time
date=$(git -C "$T/tipi" log -1 --format=%cI)
(cd "$T/tipi/hardware/dsr" && printf '\tTEXT\t"%s"\n\tBYTE\t0\n\tEVEN\n' "$date" > timestamp.gen &&
    "$PY" "$T/xdt99/xas99.py" -R -b -L tipi.list -o tipi.bin rom.a99
) >> "$LOG" 2>&1 || { echo "failed: see build/logs/tipi.log"; exit 1; }
"$PY" -I - "$T/tipi/hardware/dsr/tipi.bin" "$KIT/roms/ti99_tipi.zip" <<'P'
import sys, zipfile
with open(sys.argv[1], "rb+") as f:         # the chip has 32 KB
    f.truncate(32768)
with zipfile.ZipFile(sys.argv[2], "w", zipfile.ZIP_DEFLATED) as z:
    z.write(sys.argv[1], "tipidsr_2025.u2")
P
make -C "$KIT" --no-print-directory check || true
