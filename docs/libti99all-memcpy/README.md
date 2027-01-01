# The memcpy and memset bug in libti99ALL

libti99ALL is Tursi's C library for the TI-99/4A. Two of its functions have a small bug. This page says what goes wrong,
why, how the kit repairs it and how to test it.

| | |
|---|---|
| Affected | `memcpy`, `memset`, and `memmove` because it calls `memcpy` |
| Version | revision `866e3c0` (18 December 2026), the newest one on 31 December 2026 |
| In this kit | repaired: the setup puts the kit's own versions into the library |
| Reported to the author | 1 January 2027: [issue 4](https://github.com/tursilion/libTi99All/issues/4) |
| Tested | in MAME, not on a real console |

## What goes wrong

**1. The last byte is missing.** This happens when the address is even (for `memcpy`: both addresses) and the length is
odd, from 3 bytes up. The last byte is not written and keeps its old value.

```c
char a[4] = "ABC", b[4] = "...";   /* both at even addresses */
memcpy(b, a, 3);                   /* b is "AB.", expected "ABC" */
```

There is no error message. In a program it looks like a wrong last letter or a stray byte at the end of a buffer, and
it comes and goes when a variable moves to another address.

**2. `memset` with a negative value.** At an even address the even bytes can be filled wrongly: `memset(p, -2, 4)` gives
FF FE FF FE instead of FE FE FE FE.

## Why

The TMS9900 moves 16 bits at a time, but only at even addresses. So both functions first copy whole words, then the
rest byte by byte. Shortened, `memcpy` does this:

```c
unsigned int *d = dest, *s = src;      /* words: these pointers move on */
while (cnt > 1) { *d++ = *s++; cnt -= 2; }

char *d = dest, *s = src;              /* bytes: from the start again */
while (cnt > 0) { *d++ = *s++; --cnt; }
```

With 3 bytes, one byte is left after the word loop. The second loop begins at the start again, so it copies byte 1 a
second time and never reaches byte 3. With one byte the start is the right place, and with an even length nothing is
left. At an odd address there is no word loop. All these cases work.

The second bug is in `src | (src<<8)`, which builds a word from the value: the upper half of a negative value is not
cleared first.

## The repair in the kit

`crt/str_memcpy.c` and `crt/str_memset.c` are the kit's own versions. `tools/setup-linux.sh` compiles them and puts them
into `opt/libti99/lib/libti99.a` in place of the originals. The author's source files are not changed. When a newer
library has the repair, the two files and the loop in the setup script can go.

[memcpy-memset.patch](memcpy-memset.patch) is the smallest change to the author's own files. The kit does not use it;
it is part of the report.

## Test

[memtest.c](memtest.c) tries 1400 combinations of offsets and lengths from 0 to 13, for `memset` 140 with each of four
values. From the kit's folder:

```
tools/ticc.sh build/memtest.rpk MEMTEST docs/libti99all-memcpy/memtest.c
make shot PROGRAM=build/memtest.rpk SHOT_MS=30000
cat build/shot.txt
```

It takes about 12 seconds. To test other versions, add their `.c` files to the `ticc.sh` line: they come before the
library's.

Wrong cases:

| | Original | With the patch | The kit's versions |
|---|---|---|---|
| `memcpy` | 120 | 0 | 0 |
| `memmove` | 70 | 0 | 0 |
| `memset`, value 99 | 30 | 0 | 0 |
| `memset`, value 0x141 | 30 | 0 | 0 |
| `memset`, value -2 | 60 | 0 | 0 |
| `memset`, value 0 | 30 | 0 | 0 |
