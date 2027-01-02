#!/bin/bash
# ti.sh run [PROGRAM]                      the kit's MAME in a window: TI-99/4A + 32K, the program started
# ti.sh shot [PROGRAM] [KEYS] [MS]         without a window: MS milliseconds (default 5000) after the program's
#                                          start, then KEYS (tools/tikeys.py), then build/shot.png + build/shot.txt
# ti.sh mcp [PROGRAM]                      as run, with the remote control for tools/ti_mcp.py; MCP_HIDDEN=1: no window
# PROGRAM is a cartridge (.rpk) or the first of the EA5 program files (GAME1).
# TIPI=1 (in the environment): with a TIPI, its service on this PC (tools/tipi.sh, started here when it does not
# run). TIPI=host or host:port: a TIPI somewhere else, e.g. a real Raspberry Pi in emulation mode.
# MAME is the kit's own (opt/mame) and keeps everything in build/mame: no file of an installed MAME or
# of ~/.mame is read or written.
set -euo pipefail
KIT=$(cd "$(dirname "$0")/.." && pwd)
mode=${1:?run, mcp or shot}; prog=${2:-}; keys=${3:-}; ms=${4:-5000}
H=$KIT/build/mame; mkdir -p "$H/ini"
[ -x "$KIT/opt/mame/ti99" ] || { echo "no MAME: run tools/setup-$([ "$(uname)" = Darwin ] && echo macos || echo linux).sh"; exit 1; }
[ -s "$KIT/roms/ti99_4a.zip" ] || { echo "no console ROMs: tools/roms.py FOLDER-WITH-YOUR-ROM-FILES"; exit 1; }
opts=(-inipath "$H/ini" -homepath "$H" -rompath "$KIT/roms" -cfg_directory "$H/cfg" -nvram_directory "$H/nvram"
      -state_directory "$H/sta" -diff_directory "$H/diff" -comment_directory "$H/comments" -input_directory "$H/inp"
      -share_directory "$H/share" -pluginspath "$H/plugins" -hashpath "$H/hash" -skip_gameinfo
      -autoboot_script "$KIT/tools/ti.lua")
machine=(ti99_4a -ioport peb -ioport:peb:slot2 32kmem)
if [ -n "$prog" ]; then
    [ -f "$prog" ] || { echo "no file $prog"; exit 1; }
    case $prog in *.rpk) ;; *) python3 -I "$KIT/tools/ea5.py" cart "$prog" "$KIT/build/ea5.rpk"; prog=$KIT/build/ea5.rpk ;; esac
    machine+=(-cart "$(realpath "$prog")"); export TI_START=1
fi
# without a window nobody reads the events SDL makes of Ctrl-C and kill: leave these signals alone
if [ "$mode" = shot ] || [ -n "${MCP_HIDDEN:-}" ]; then
    export SDL_NO_SIGNAL_HANDLERS=1
    # macOS: no icon in the Dock either (the variable's name in SDL3, and in SDL2)
    if [ "$(uname)" = Darwin ]; then export SDL_VIDEO_DRIVER=dummy SDL_VIDEODRIVER=dummy; fi
fi
cd "$H"
service=
if [ -n "${TIPI:-}" ] && [ "$TIPI" != 0 ]; then
    [ -s "$KIT/roms/ti99_tipi.zip" ] || { echo "no TIPI: run tools/setup-tipi.sh"; exit 1; }
    [ "$TIPI" != 1 ] || TIPI=localhost
    [[ $TIPI =~ ^[A-Za-z0-9.-]+(:[0-9]+)?$ ]] || { echo "TIPI=$TIPI: 1, or the name or address of a TIPI"; exit 1; }
    machine+=(-ioport:peb:slot4 tipi -conn "rpi.$TIPI"); touch "$H/rpi.$TIPI"      # MAME wants a file of that name
    listens() { (exec 3<>/dev/tcp/127.0.0.1/9901) 2>/dev/null; }
    if [ "$TIPI" = localhost ] && ! listens; then
        "$KIT/tools/tipi.sh" > "$KIT/build/tipi.log" 2>&1 & service=$!
        trap 'kill "$service" 2>/dev/null || true; wait "$service" 2>/dev/null || true' EXIT
        for ((i = 0; i < 100; i++)); do listens && break; sleep 0.1; done
        listens || { echo "TIPI's service does not start: see build/tipi.log"; tail -3 "$KIT/build/tipi.log"; exit 1; }
    fi
fi
case $mode in
run)
    # The TIPI's ROM is newer than the one MAME knows: it would stop at a red warning until somebody presses a key.
    # MAME leaves the warning out when its debugger is on; "none" is a debugger that never stops.
    [ -z "${TIPI:-}" ] || [ "$TIPI" = 0 ] || opts+=(-debug -debugger none)
    "$KIT/opt/mame/ti99" "${machine[@]}" "${opts[@]}" -snapshot_directory "$H/snap" -window
    ;;
mcp)
    # the socket lies in a folder only its owner can enter
    mkdir -p -m 700 "$H/ctl"; chmod 700 "$H/ctl"
    if python3 "$KIT/tools/ti_mcp.py" --running; then echo "make mcp runs already"; exit 1; fi
    rm -f "$H"/ctl/*
    export TI_CONTROL=$KIT/tools/ti_control.lua
    opts+=(-debug -debugger none -snapshot_directory "$H")
    echo "MAME starts for MCP (control socket build/mame/ctl/ti.sock); close it with its window or the quit tool"
    if [ -n "${MCP_HIDDEN:-}" ]; then
        "$KIT/opt/mame/ti99" "${machine[@]}" "${opts[@]}" -video none -sound none > "$KIT/build/mame-mcp.log" 2>&1
    else
        "$KIT/opt/mame/ti99" "${machine[@]}" "${opts[@]}" -window
    fi
    ;;
shot)
    out=$KIT/build; rm -f "$out/shot.png" "$out/shot.txt"
    python3 -I "$KIT/tools/tikeys.py" "wait ${ms}ms; $keys" > "$out/shot-script.txt"
    # macOS has no timeout of its own: Homebrew's coreutils call it gtimeout
    stop=$(command -v timeout || command -v gtimeout) || { echo "no timeout: brew install coreutils"; exit 1; }
    # -seconds_to_run: an end in any case, should the script stop
    limit=$(( ms / 1000 + 60 + ${#keys} ))
    TI_SCRIPT=$out/shot-script.txt TI_TEXT=$out/shot.txt "$stop" -k 5 $(( limit + 60 )) \
        "$KIT/opt/mame/ti99" "${machine[@]}" "${opts[@]}" -snapshot_directory "$out" -snapname shot \
        -video none -sound none -nothrottle -seconds_to_run $limit > "$out/shot.log" 2>&1 || true
    [ -s "$out/shot.png" ] && [ -s "$out/shot.txt" ] || { echo "no screenshot: see build/shot.log"; tail -5 "$out/shot.log"; exit 1; }
    echo "build/shot.png, build/shot.txt:"
    sed -e '/^$/d' "$out/shot.txt"
    ;;
*)  echo "usage: ti.sh run|mcp|shot [PROGRAM] [KEYS] [MS]"; exit 1 ;;
esac
