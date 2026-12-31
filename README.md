# Development kit for the TI-99/4A and TIPI

> **Made with AI:** most of this project was built together with Claude, Anthropic's AI assistant:
> much of the code, the documentation and the texts. The idea, the testing and the decisions about
> what goes in are mine. If you'd rather not spend your time on AI-assisted work, that's completely
> fine - thanks for stopping by!

C programs for the **Texas Instruments TI-99/4A** with the 32K memory expansion, and an emulated TI to run
them on, on Linux.

![The sample program in the kit's MAME](docs/screenshot.png)

**First version, 2026-12-31. What it can't do yet:**

- It has only been tried in the emulator, never on a real TI-99/4A.
- A program is a cartridge of 8 KB or an EA5 program of 24 KB; its variables go into the 32K card, up to 7 KB.
- Linux only.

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

**One repair:** libti99ALL's `memcpy` and `memset` leave out the last byte when the address is even and the length
odd ([details and test](docs/libti99all-memcpy/README.md)). The setup puts the kit's own versions into the library (`crt/str_memcpy.c`, `crt/str_memset.c`). The kit also adds a
`stdint.h`.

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

## TIPI: network and disk

```sh
tools/setup-tipi.sh                       # once, under a minute: TIPI's service and the ROM of its card
make run TIPI=1                           # the TI has a TIPI
make shot TIPI=1 PROGRAM=/path/to/GAME1
```

The service that normally runs on the Raspberry Pi then runs on this PC, for as long as the emulator does, and can be
reached from this PC only. To keep it running, start `tools/tipi.sh` in another terminal. `TIPI=host` uses a TIPI on
another computer.

- `tipi/tipi_disk/` is the TI's disk `TIPI.` Copy EA5 files there and start them in TI BASIC, as on a real TI with a
  TIPI: `CALL TIPI("TIPI.GAME1")` (`make run TIPI=1 PROGRAM=` starts without a program).
- `tipi/tipi_disk/NET/TELNET` is TIPI's telnet program: `make run TIPI=1 PROGRAM=tipi/tipi_disk/NET/TELNET`
- MAME says that the TIPI ROM has a wrong checksum: it is newer than the one MAME knows, and works.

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
MAME GPL-2 or later as a whole, TIPI's service and xdt99 GPL-3.
