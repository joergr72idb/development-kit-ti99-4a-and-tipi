#!/bin/bash
# tipi.sh   TIPI's service for the kit's MAME (what the Raspberry Pi does), until Ctrl-C. `make run TIPI=1` and
#           `make shot TIPI=1` start it by themselves when it does not run; with your own, connections stay the same
#           from one run to the next.
# Reachable from this PC only (port 9901). Its files are in tipi/: tipi/tipi_disk is the TI's disk TIPI.,
# tipi/tipi_disk/PLUGINS its plugins, tipi/log its log.
KIT=$(cd "$(dirname "$0")/.." && pwd)
[ -x "$KIT/opt/tipi/tipi/services/ENV/bin/python" ] || { echo "no TIPI: run tools/setup-tipi.sh"; exit 1; }
export TIPI_HOME=${TIPI_HOME:-$KIT/tipi}
export TIPI_REPO=$KIT/opt/tipi/tipi TIPI_XDT99=$KIT/opt/tipi/xdt99 TIPI_TMP=$TIPI_HOME/tmp
export TIPI_BIND_LOCAL=1 TIPI_NO_PDF=true TIPI_NO_PI=1 TIPI_WEBSOCK=$TIPI_REPO/htdocs PYTHONUNBUFFERED=1
mkdir -p "$TIPI_HOME"/{tipi_disk/PLUGINS,log,.tipivars,tmp}
[ -s "$TIPI_HOME/tipi.uuid" ] || python3 -c 'import uuid; print(uuid.uuid4())' > "$TIPI_HOME/tipi.uuid"
cp -Rn "$TIPI_REPO"/setup/bin/* "$TIPI_HOME/tipi_disk/" 2>/dev/null
cd "$TIPI_REPO/services" || exit 1
child=
trap '[ -z "$child" ] || kill "$child" 2>/dev/null; exit 0' INT TERM
fast=0
while :; do                                  # it ends by itself after an error: start it again
    t=$SECONDS
    ENV/bin/python ./TipiService.py & child=$!
    wait "$child"
    [ $((SECONDS - t)) -lt 3 ] && fast=$((fast + 1)) || fast=0
    [ $fast -lt 3 ] || { echo "TIPI's service does not start: see tipi/log/tipi.log"; exit 1; }
    sleep 1
done
