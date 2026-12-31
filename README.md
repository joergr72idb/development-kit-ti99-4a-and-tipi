# Development kit for the TI-99/4A

> **Made with AI:** most of this project was built together with Claude, Anthropic's AI assistant:
> much of the code, the documentation and the texts. The idea, the testing and the decisions about
> what goes in are mine. If you'd rather not spend your time on AI-assisted work, that's completely
> fine - thanks for stopping by!

C programs for the **Texas Instruments TI-99/4A** with the 32K memory expansion, and an emulated TI to run
them on, on Linux.

![The sample program in the kit's MAME](docs/screenshot.png)

**First version, 2026-12-31. What it can't do yet:**

- It has only been tried in the emulator, never on a real TI-99/4A.
- No network yet.
- A program is one cartridge of 8 KB, and its data goes into the 32K card. No bigger cartridges, no disk or tape.
- Linux only.

| Part | What it is |
|---|---|
| [tms9900-gcc](https://github.com/mburkley/tms9900-gcc) by Mark Burkley, insomnia and others | GCC 14.2 and binutils 2.44 for the TMS9900 |
| [libti99ALL](https://github.com/tursilion/libTi99All) by Tursi (Mike Brent) | the C library: screen, sprites, sound, keyboard, files; public domain |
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

**MAME is the kit's own.** It lives in `opt/mame` and keeps its settings in `build/mame`. A MAME you have
installed, and your `~/.mame`, are neither used nor changed.

**The console's ROMs are copyrighted, so the kit has none.** `tools/roms.py` looks through your own files, whatever
their names are, also inside zips, finds the right parts by their checksums and writes them to `roms/`. It understands
single chips, one 8 KB console ROM and one 24 KB GROM file. Your files are only read, and git ignores `roms/`.

## Use

```sh
make                                      # the sample -> build/samples/hello.rpk
make run                                  # MAME in a window, the program starts by itself
make run PROGRAM=/path/to/program.rpk     # another program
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

## Memory

| Address | What |
|---|---|
| `>2000`-`>3FFF` | 32K card, low part: the program's variables from `>2080` (up to 7040 bytes), the stack down from `>4000` |
| `>6000`-`>7FFF` | the cartridge: the program |
| `>8300`-`>83FF` | the console's only normal RAM, 256 bytes: registers, used by the library and the console |
| `>A000`-`>FFFF` | 32K card, high part, 24 KB: free |

The 16 KB of screen memory belong to the video chip and are reached through its ports only.

## Licence

The kit's own files: MIT, see [LICENSE](LICENSE). The tools it builds have their own licences: GCC and binutils GPL-3,
MAME GPL-2 or later as a whole.
