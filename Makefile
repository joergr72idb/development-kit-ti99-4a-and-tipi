# TI-99/4A kit: GCC 14 for the TMS9900, libti99ALL, the kit's own MAME (TI-99 machines only).
#
#   tools/setup-linux.sh                     builds the tools into opt/, once (macOS: tools/setup-macos.sh)
#   tools/roms.py FOLDER                     your own console ROMs -> roms/
#   make                                     the sample: build/samples/hello.rpk (cartridge) + HELLO1 (EA5)
#   make check                               is the kit ready? ok / MISSING + the fix
#   make run  [PROGRAM=/path/program.rpk]    MAME in a window, the program started; also EA5: PROGRAM=/path/GAME1
#   make shot [PROGRAM=...] [SHOT_MS=5000] [KEYS='type ABC; key ENTER; wait 500ms; joy up']
#                                            no window: the screen -> build/shot.png + build/shot.txt
#   make run TIPI=1, make shot TIPI=1        with a TIPI: tools/setup-tipi.sh once before (network, disk TIPI.)
#   make mcp [PROGRAM=...] [TIPI=1]          MAME for an AI agent or the Retro Workbench's inspector (tools/ti_mcp.py);
#                                            MCP_HIDDEN=1: no window
#   make versions                            what is built here, for bug reports
#   make disk PROGRAM=/path/GAME1            the program files on a disk image (IMAGE=path, default GAME1.dsk)
#   make new DIR=../my-game   a new C project from template/: my-game/core/ (the program, shared by the kits) +
#                            my-game/platforms/ti99-4a/ (this machine's layer + Makefile); NAME=name for the program
#                            (default: the folder's name). Another kit's make new adds its machine.
#   tools/ticc.sh OUT.rpk "MENU NAME" a.c b.c   your own program, a cartridge
#   tools/ticc.sh GAME1 "NAME" a.c b.c         the same as EA5 program files GAME1, GAME2, ...
PROGRAM ?= $(CURDIR)/build/samples/hello.rpk
KEYS    ?=
SHOT_MS ?= 5000
ifneq ($(shell printf '%s' '$(SHOT_MS)' | grep -x '[0-9][0-9]*'),$(SHOT_MS))
$(error SHOT_MS=$(SHOT_MS): a number of milliseconds, e.g. SHOT_MS=5000)
endif
SETUP   := tools/setup-$(if $(filter Darwin,$(shell uname -s)),macos,linux).sh
SAMPLE  := $(filter $(CURDIR)/build/samples/%,$(abspath $(PROGRAM)))

.PHONY: all run mcp shot check versions clean new disk
all: $(CURDIR)/build/samples/hello.rpk $(CURDIR)/build/samples/HELLO1

$(CURDIR)/build/samples/%.rpk: samples/%.c crt/header.asm tools/ticc.sh
	@mkdir -p $(@D)
	tools/ticc.sh $@ $* $<

$(CURDIR)/build/samples/HELLO1: samples/hello.c tools/ticc.sh tools/ea5.py
	@mkdir -p $(@D)
	tools/ticc.sh $@ HELLO $<

run: $(SAMPLE)
	tools/ti.sh run '$(PROGRAM)'

MCP_HIDDEN ?=
mcp: $(SAMPLE)
	@MCP_HIDDEN=$(MCP_HIDDEN) tools/ti.sh mcp '$(PROGRAM)'

# KEYS goes through the environment, so that it may contain quotes
shot: export KEYS := $(KEYS)
export TIPI
shot: $(SAMPLE)
	@tools/ti.sh shot '$(PROGRAM)' "$$KEYS" $(SHOT_MS)

check:
	@ok=1; \
	need() { if [ -e "$$1" ]; then printf 'ok        %s\n' "$$2"; else printf 'MISSING   %s - $(SETUP)\n' "$$2"; ok=0; fi; }; \
	need opt/tms9900/bin/tms9900-gcc 'GCC for the TMS9900'; \
	need opt/tms9900/bin/elf2cart 'elf2cart'; \
	need opt/libti99/lib/libti99.a 'libti99ALL'; \
	need opt/mame/ti99 'MAME (TI-99 machines only)'; \
	python3 -I tools/roms.py || ok=0; \
	if [ -s roms/ti99_tipi.zip ] && [ -x opt/tipi/tipi/services/ENV/bin/python ]; then echo 'ok        TIPI'; \
	else echo 'optional  TIPI - tools/setup-tipi.sh'; fi; \
	if [ -e opt/fujinet-network-ti99-4a/src/fujinet-network.c ]; then echo 'ok        network library (rp_net.h)'; \
	else echo 'optional  network library (rp_net.h) - $(SETUP)'; fi; \
	if [ $$ok = 1 ]; then echo "the kit is ready"; else echo "the kit is NOT ready: see MISSING above"; exit 1; fi

versions:
	@{ tools/versions.sh 'gcc=opt/tms9900/bin/tms9900-gcc -dumpfullversion' 'mame=opt/mame/ti99 -version'; \
	  cat opt/*/VERSION 2>/dev/null; \
	  d=opt/fujinet-network-ti99-4a; [ ! -e $$d/.git ] || echo "fujinet-network-ti99-4a: $$(git -C $$d describe --tags --always)"; \
	  for d in tipi xdt99; do [ ! -e opt/tipi/$$d/.git ] || echo "$$d: $$(git -C opt/tipi/$$d describe --tags --always)"; done; } \
	  | sed 's/\.tar\.[a-z0-9]*$$//' | awk -F: '!seen[$$1]++'

# make disk: the program files on a disk image of their own, 90 KB, for a TIPI, a Gotek or another emulator.
# It does not start by itself: option 5 of the Editor/Assembler cartridge, DSK1.GAME1
IMAGE   ?= $(PROGRAM).dsk
disk:
	@[ -f '$(PROGRAM)' ] || { echo "make disk: PROGRAM=file is missing or does not exist"; exit 2; }
	@[ '$(suffix $(PROGRAM))' != .rpk ] || { echo "make disk: a cartridge does not go on a disk, give EA5 program files (GAME1)"; exit 2; }
	@mkdir -p '$(dir $(IMAGE))'
	@if [ '$(suffix $(PROGRAM))' = .dsk ]; then [ '$(abspath $(PROGRAM))' = '$(abspath $(IMAGE))' ] || cp '$(PROGRAM)' '$(IMAGE)'; else \
	  python3 -I tools/ea5.py disk '$(PROGRAM)' '$(IMAGE)' >/dev/null; fi
	@echo "disk image: $(IMAGE)"

# make new: core/ only where a file is missing (a second kit keeps the project's own program);
# DIR and NAME only from the command line (WSL sets NAME in the environment: the computer's name)
NEW_MACHINE := ti99-4a
NEW_NAME     = $(shell printf %s '$(if $(filter command line,$(origin NAME)),$(NAME),$(notdir $(abspath $(DIR))))' | tr A-Z a-z | tr -cd a-z0-9)
new:
	@[ '$(origin DIR)' = 'command line' ] || { echo 'usage: make new DIR=../my-game [NAME=mygame]'; exit 2; }
	@[ ! -e '$(DIR)/platforms/$(NEW_MACHINE)' ] || { echo '$(DIR)/platforms/$(NEW_MACHINE) exists already'; exit 1; }
	@n='$(NEW_NAME)'; n=$${n:-hello}; t='$(DIR)/platforms/$(NEW_MACHINE)'; \
	mkdir -p '$(DIR)/core' "$$t" || exit 1; \
	sh template/update-core.sh '$(DIR)/core' || exit 1; \
	for f in template/core/*; do \
	    if cmp -s "$$f" '$(DIR)/core/'$${f##*/}; then :; \
	    elif [ -e '$(DIR)/core/'$${f##*/} ]; then echo "$(DIR)/core/$${f##*/} is there already: kept"; \
	    else cp "$$f" '$(DIR)/core/' || exit 1; fi; done; \
	for f in template/platforms/$(NEW_MACHINE)/* template/platforms/$(NEW_MACHINE)/.gitignore; do \
	    sed "s/@NAME@/$$n/g" "$$f" > "$$t/$${f##*/}" || exit 1; done; \
	echo "$$t: $$n for the $(NEW_MACHINE) - next: cd $$t && make run"; \
	case '$(abspath $(DIR))' in '$(abspath ..)'/*) ;; *) \
	    echo "(the project is not next to this kit: build there with make DEV=$(CURDIR))";; esac

clean:
	rm -rf build/samples build/shot.png build/shot.txt build/shot.log build/shot-script.txt build/ea5.rpk build/ea5.bin build/tipi.log build/mame-mcp.log build/mcp-shot.png build/mcp-freeze.mame
