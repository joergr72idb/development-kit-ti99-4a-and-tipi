# TI-99/4A kit: GCC 14 for the TMS9900, libti99ALL, the kit's own MAME (TI-99 machines only).
#
#   tools/setup-linux.sh                     builds the tools into opt/ (once, more than an hour)
#   tools/roms.py FOLDER                     your own console ROMs -> roms/
#   make                                     the sample: build/samples/hello.rpk (cartridge) + HELLO1 (EA5)
#   make check                               is the kit ready? ok / MISSING + the fix
#   make run  [PROGRAM=/path/program.rpk]    MAME in a window, the program started; also EA5: PROGRAM=/path/GAME1
#   make shot [PROGRAM=...] [SHOT_MS=5000] [KEYS='type ABC; key ENTER; wait 500ms; joy up']
#                                            no window: the screen -> build/shot.png + build/shot.txt
#   make run TIPI=1, make shot TIPI=1        with a TIPI: tools/setup-tipi.sh once before (network, disk TIPI.)
#   make versions                            what is built here, for bug reports
#   tools/ticc.sh OUT.rpk "MENU NAME" a.c b.c   your own program, a cartridge
#   tools/ticc.sh GAME1 "NAME" a.c b.c         the same as EA5 program files GAME1, GAME2, ...
PROGRAM ?= $(CURDIR)/build/samples/hello.rpk
KEYS    ?=
SHOT_MS ?= 5000
ifneq ($(shell printf '%s' '$(SHOT_MS)' | grep -x '[0-9][0-9]*'),$(SHOT_MS))
$(error SHOT_MS=$(SHOT_MS): a number of milliseconds, e.g. SHOT_MS=5000)
endif
SAMPLE  := $(filter $(CURDIR)/build/samples/%,$(abspath $(PROGRAM)))

.PHONY: all run shot check versions clean
all: $(CURDIR)/build/samples/hello.rpk $(CURDIR)/build/samples/HELLO1

$(CURDIR)/build/samples/%.rpk: samples/%.c crt/header.asm tools/ticc.sh
	@mkdir -p $(@D)
	tools/ticc.sh $@ $* $<

$(CURDIR)/build/samples/HELLO1: samples/hello.c tools/ticc.sh tools/ea5.py
	@mkdir -p $(@D)
	tools/ticc.sh $@ HELLO $<

run: $(SAMPLE)
	tools/ti.sh run '$(PROGRAM)'

# KEYS goes through the environment, so that it may contain quotes
shot: export KEYS := $(KEYS)
export TIPI
shot: $(SAMPLE)
	@tools/ti.sh shot '$(PROGRAM)' "$$KEYS" $(SHOT_MS)

check:
	@ok=1; \
	need() { if [ -e "$$1" ]; then printf 'ok        %s\n' "$$2"; else printf 'MISSING   %s - tools/setup-linux.sh\n' "$$2"; ok=0; fi; }; \
	need opt/tms9900/bin/tms9900-gcc 'GCC for the TMS9900'; \
	need opt/tms9900/bin/elf2cart 'elf2cart'; \
	need opt/libti99/lib/libti99.a 'libti99ALL'; \
	need opt/mame/ti99 'MAME (TI-99 machines only)'; \
	python3 -I tools/roms.py || ok=0; \
	if [ -s roms/ti99_tipi.zip ] && [ -x opt/tipi/tipi/services/ENV/bin/python ]; then echo 'ok        TIPI'; \
	else echo 'optional  TIPI - tools/setup-tipi.sh'; fi; \
	if [ $$ok = 1 ]; then echo "the kit is ready"; else echo "the kit is NOT ready: see MISSING above"; exit 1; fi

versions:
	@tools/versions.sh 'gcc=opt/tms9900/bin/tms9900-gcc -dumpfullversion' 'mame=opt/mame/ti99 -version'

clean:
	rm -rf build/samples build/shot.png build/shot.txt build/shot.log build/shot-script.txt build/ea5.rpk build/ea5.bin build/tipi.log
