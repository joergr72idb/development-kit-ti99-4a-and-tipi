# Development kit for the TI-99/4A and TIPI

> **Made with AI:** most of this project was built together with Claude, Anthropic's AI assistant:
> much of the code, the documentation and the texts. The idea, the testing and the decisions about
> what goes in are mine. If you'd rather not spend your time on AI-assisted work, that's completely
> fine - thanks for stopping by!

C programs for the **Texas Instruments TI-99/4A** with the 32K memory expansion, and an emulated TI to run
them on, on Linux and macOS.

![The sample program in the kit's MAME](docs/screenshot.png)

**First version, 2026-12-31. What it can't do yet:**

- It has only been tried in the emulator, never on a real TI-99/4A.
- A program is a cartridge of 8 KB or an EA5 program of 24 KB; its variables go into the 32K card, up to 7 KB.
- On macOS it has been tried on one Mac with an Apple chip (macOS 27).

| Part | What it is |
|---|---|
| [tms9900-gcc](https://github.com/mburkley/tms9900-gcc) by Mark Burkley, insomnia and others | GCC 14.2 and binutils 2.44 for the TMS9900 |
| [libti99ALL](https://github.com/tursilion/libTi99All) by Tursi (Mike Brent) | the C library: screen, sprites, sound, keyboard, files; public domain |
| [TIPI](https://github.com/jedimatt42/tipi) by Matthew Splett (jedimatt42) and others | network and disk through a Raspberry Pi; here its service runs on the PC, for the emulator (optional) |
| [MAME](https://www.mamedev.org/) 0.289 | the emulator, built with the TI-99 machines only |

## Setup (Debian/Ubuntu)

```sh
tools/setup-linux.sh
tools/roms.py /folder/with/your/rom/files
make check
```

The setup builds everything from source at fixed versions into `opt/`. On a PC with 4 cores GCC takes about 30 minutes
and MAME about 40; everything together needs about 7.5 GB, of which `src/` (6 GB) can be deleted afterwards. Missing system packages are
listed with the `sudo apt install` line to run yourself.

## Setup (macOS)

```sh
tools/setup-macos.sh
tools/roms.py /folder/with/your/rom/files
make check
```

The same versions, built with Apple's command line tools and [Homebrew](https://brew.sh), which also installs the few packages the
setup needs. On a Mac with an Apple chip and 10 cores it took 7 minutes and 4.6 GB. The sample program comes out byte for byte the same as
on Linux. If the setup was stopped halfway, the next start builds the unfinished part again from the beginning.

## About both setups

**One repair:** libti99ALL's `memcpy` and `memset` leave out the last byte when the address is even and the length
odd ([details and test](docs/libti99all-memcpy/README.md)). The setup puts the kit's own versions into the library (`crt/str_memcpy.c`, `crt/str_memset.c`). The kit also adds
what the library lacks: `strcat`, `strchr`, `strncmp`, a `stdint.h` and a small `stdlib.h`.

**MAME is the kit's own.** It lives in `opt/mame` and keeps its settings in `build/mame`. A MAME you have
installed, and your `~/.mame`, are neither used nor changed.

**The console's ROMs are copyrighted, so the kit has none.** `tools/roms.py` looks through your own files, whatever
their names are, also inside zips, finds the right parts by their checksums and writes them to `roms/`. It understands
single chips, one 8 KB console ROM and one 24 KB GROM file. Your files are only read, and git ignores `roms/`.

## Use

```sh
make                                      # the sample -> build/samples/hello.rpk and HELLO1
make run                                  # MAME in a window, the program starts by itself
make run PROGRAM=/path/to/program.rpk     # another program
make run PROGRAM=/path/to/GAME1           # EA5 program files: the first one
make shot                                 # no window: the screen -> build/shot.png and build/shot.txt
make shot SHOT_MS=2000 KEYS='type Hello; key ENTER; wait 500ms; key UP'
make versions                             # what is built here, for bug reports
```

The setups build pinned versions only: sources by commit or checksum, TIPI's Python packages by number. `make versions` lists
what the kit has built on this computer, with the kit's own commit.

Tags (`v1.0`, ...) mark tested sets: the kit with exactly the versions its setups pin. `git checkout v1.0` gives the kit as it
was tested, and the tag's message lists the versions (`git show v1.0`). `main` may be newer and not tested yet.

`SHOT_MS` is the time after the program's start, then `KEYS` are pressed, separated by `;`: `wait Nms`, `type TEXT` (`\n` is
ENTER, `\;` a semicolon), `key NAME` (RETURN ENTER SPACE UP DOWN LEFT RIGHT ESC DEL or one character) and
`joy DIR` (up down left right fire). The arrow keys are FCTN + E X S D, ESC is FCTN + 9.

Your own program:

```sh
tools/ticc.sh game.rpk "MY GAME" main.c more.c
```

This makes `game.rpk` for MAME, `game.bin` (the plain 8 KB cartridge image) and `game.map`. "MY GAME" is the name in the
console's menu. It stops with a message when the program is too big.

**Bigger programs: EA5 files.** Give a name without `.rpk`:

```sh
tools/ticc.sh GAME1 "MY GAME" main.c more.c
```

This makes program files as a TI loads them from a disk or a TIPI ("EA5", option 5 of the Editor/Assembler cartridge):
`GAME1`, and `GAME2`, `GAME3` when it needs them, together up to 24 KB. Copy all of them. A name is 1 to 10 of
`A`-`Z` and `0`-`9`, and its last character counts up. The files have a TIFILES header.

For the emulator, `tools/ea5.py` puts such files into a cartridge that copies them into the 32K card and starts them;
`make run` and `make shot` do that by themselves, also with EA5 programs from other people. They also load from the disk of an
emulated TIPI with TIPI's own loader (below); an Editor/Assembler cartridge has not been tried.

**A disk image:** `make disk PROGRAM=/path/to/GAME1` puts the program files on a 90 KB disk image, `GAME1.dsk`, for a
Gotek, a TIPI or another emulator. Checked with xdt99's disk manager, not yet tried on a TI.

**When GCC stops with "internal compiler error ... gen_divmodqi4":** this GCC cannot divide signed bytes, and its
optimiser makes such divisions out of harmless ones like `'0' + i % 10`. `tools/ticc.sh` then compiles that file again
without the two optimisations that do it. Only a `signed char` that is divided in the source still fails: use `int` there.

## A new project

```sh
make new DIR=../my-game                   # my-game/core/ and my-game/platforms/ti99-4a/
cd ../my-game/platforms/ti99-4a
make run
```

`core/` is C that runs on all machines of the sister kits; `platforms/ti99-4a/` holds this machine's layer: text, colours,
own characters, sound, clock, keys and joystick (the calls are explained in `core/retro_platform.h`). Another kit's
`make new` adds its machine beside it. The [Retro Workbench](https://github.com/joergr72idb/retro-workbench) does the same
with "New project" and builds, runs and compares all machines; it reads this kit's `retrokit.json`.

On the TI the layer uses the 32 columns of TI BASIC's screen:

- White text is always there. Coloured and own characters share 128 places, eight of one colour each; when a screen needs more
  different ones, the rest appears white.
- `rp_clock` counts 60 a second on a PAL console, too. Notes below the sound chip's lowest (110 Hz) come from its noise
  generator: right in pitch, thinner in sound.
- The joystick needs ALPHA LOCK up on a real TI. ESC is FCTN + 9, delete FCTN + 1, and FCTN + = leaves the program.
- The network (`rp_net.h`) needs [fujinet-network-ti99-4a](https://github.com/joergr72idb/fujinet-network-ti99-4a),
  which the setup fetches into `opt/`, and `tools/setup-tipi.sh` once. `make run` and `make shot` then use the TIPI. **On a real TIPI copy
  the library's `plugin/26.py` to its disk as `PLUGINS/26.py`**: without it the TI doesn't notice that a web server has
  finished, and `rp_net_get` reports no answer.

## TIPI: network and disk

```sh
tools/setup-tipi.sh                       # once, a few minutes: TIPI's service and the ROM of its card
make run TIPI=1                           # the TI has a TIPI
make shot TIPI=1 PROGRAM=/path/to/GAME1
```

The service that normally runs on the Raspberry Pi then runs on this PC, for as long as the emulator does, and can be
reached from this PC only. To keep it running, start `tools/tipi.sh` in another terminal. `TIPI=host` uses a TIPI on
another computer.

- `tipi/tipi_disk/` is the TI's disk `TIPI.` Copy EA5 files there and start them in TI BASIC, as on a real TI with a
  TIPI: `CALL TIPI("TIPI.GAME1")` (`make run TIPI=1 PROGRAM=` starts without a program).
- `tipi/tipi_disk/NET/TELNET` is TIPI's telnet program: `make run TIPI=1 PROGRAM=tipi/tipi_disk/NET/TELNET`
- MAME says in the terminal that the TIPI ROM has a wrong checksum: it is newer than the one MAME knows, and works. In a
  window MAME would wait for a key there; `make run` turns on MAME's debugger without a window (`-debugger none`), which
  leaves that out.

## Debugging: the inspector and AI agents (MCP)

`tools/ti_mcp.py` is an [MCP](https://modelcontextprotocol.io) server (stdio, Python standard library only). With it the
Retro Workbench's inspector, or an AI agent such as Claude Code, drives the running TI and debugs a program in it.

```sh
make mcp PROGRAM=$PWD/build/samples/HELLO1                # MAME in a window
make mcp PROGRAM=$PWD/build/samples/HELLO1 MCP_HIDDEN=1   # no window: nothing takes the focus
```

The kit's `.mcp.json` registers the server as `ti99-4a` for Claude Code started in this folder. MAME has to be running
(`make mcp`) before the tools are used.

| Tools | |
|---|---|
| `screen_text`, `screenshot`, `type_text`, `press_key`, `joystick`, `run_frames`, `reset`, `quit` | the TI as a user sees it |
| `registers`, `set_register`, `read_memory`, `write_memory`, `disassemble` | addresses as `>A000`, `$A000`, `0xA000`, `40960` or a C name; `space` = `vdp` reads the VDP's own 16 KB. Looking at the chips' addresses changes nothing |
| `breakpoint`, `wait_for_stop`, `pause`, `continue`, `step`, `history` | `condition` in the syntax of MAME's debugger, numbers are hex (`r1==5`, `w@2080>64`); `watch` stops at a read or write (`write:score`, `read:$2080-$2083`, `write:R1` = the VDP's register 1) and names the instruction; `step` with `mode` `over` or `out` |
| `chips` | the VDP's registers and the sound chip, which a program cannot read back, and the console's own places in the RAM, with their meaning |
| `freeze`, `restore` | the whole TI into a file and back, also in a MAME started later with the same program; not in it: a TIPI's connections |
| `load_map`, `status` | C names from `NAME.lbl` or `NAME.map` |

`tools/ticc.sh` writes `NAME.lbl` (the C names, static ones too) and `NAME.lines` (the C line of each address) beside the
map. The program itself stays the same, byte for byte. At a stop the keys wait: `continue` first.

## Memory

| Address | What |
|---|---|
| `>2000`-`>3FFF` | 32K card, low part: the program's variables from `>2080` (up to 7040 bytes), the stack down from `>4000` |
| `>6000`-`>7FFF` | the cartridge: the program (`.rpk`) |
| `>8300`-`>83FF` | the console's only normal RAM, 256 bytes: registers, used by the library and the console |
| `>A000`-`>FFFF` | 32K card, high part, 24 KB: the program (EA5), free with a `.rpk` |

The 16 KB of screen memory belong to the video chip and are reached through its ports only.

## Licence

The kit's own files: MIT, see [LICENSE](LICENSE). The tools it builds have their own licences: GCC and binutils GPL-3,
MAME GPL-2 or later as a whole, TIPI's service and xdt99 GPL-3. The network library is GPL-3 too, so a program with
`rp_net.h` has to be GPL-3 when you pass it on.
