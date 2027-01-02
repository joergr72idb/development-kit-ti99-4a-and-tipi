# CLAUDE.md - Development kit for the TI-99/4A and TIPI

Toolchain only - real programs live in their own project folders and point to this kit.

- `tools/ticc.sh` compiles everything in one go (`-Os -std=c99`); the file name decides: `.rpk` = cartridge, 8 KB of code;
  `GAME1` = EA5 program files, 24 KB. Data and stack: 8 KB from >2000.
- `tools/ti.sh` runs MAME, `tools/ti.lua` inside it starts the program and plays the keys. A shot's time is emulated time
  after the program's start, and it runs as fast as the PC can: with a network the other side still takes real time.
- `make shot` writes to `build/shot.*`, and TIPI=1 uses port 9901: two shots at once disturb each other.
- `shot.txt`: characters above 127 are compared with the pictures of the ordinary ones (coloured text of make new's layer),
  else `#`. Bitmap mode gives no text.
- `template/core/` is a copy of the Retro Workbench's `template/core/` (its `tools/sync-template.sh`): change it there.
- `template/platforms/ti99-4a/platform.c`: the video interrupt may come at any time; only the two bytes of a video address
  need it kept out (vaddr, vread). KSCAN and the interrupt routine share registers: interrupts off around it.
- inline assembly: a label needs a line of its own, start the text with `\n`.
- macOS: `tools/setup-macos.sh` runs in bash 3.2 (empty arrays with `set -u`, no `realpath -m`, no `timeout`: `gtimeout`). GCC and
  binutils need `--with-system-zlib` there, MAME `OSD=sdl3`. Hidden starts use SDL's dummy driver. TIPI takes Homebrew's Python 3.14.
  TIPI and the network (rp_net.h) checked there 2027-01-02.
- No ROMs in git (`roms/` is ignored), nothing from books or other people's programs without a licence.

## Remote control (make mcp)

- `tools/ti_control.lua` runs inside MAME, `tools/ti_mcp.py` is the MCP server, `tools/ti_chips.py` the chips' meaning.
- Start MAME with `MCP_HIDDEN=1` unless the user wants to see it: a window takes their keyboard focus.
- `-debugger none` lets a stopped machine run on when the Lua callback returns: `hold()` keeps the stop.
- `debug:bpset(addr)` with one argument crashes MAME 0.289: always give condition and action ("").
- MAME's debugger clears the even byte when it writes the odd one: write words.
- At a stop the next instruction is decoded already: `fetch()` after a new PC or a changed instruction there.
- This assembler notes `.loc` too late and swaps the line table's version number: `ticc.sh` writes each `.loc` twice,
  `tools/tilines.py` repairs the number. `tools/clines.py` is the same file in every kit: do not change it here.
