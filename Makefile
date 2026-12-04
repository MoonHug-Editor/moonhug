# Shortcuts for tools/mh. This file FORWARDS ONLY — every build decision lives
# in tools/mh, so there is one definition of how this repo builds and nothing
# here can drift from it.
#
# make is optional. Without it, run the same commands directly:
#
#   odin run tools/mh -- <command>
#
# make play PKG=app:run FLAGS=--build-only runs a run configuration (PKG defaults to the one package shipping them).
# make test NAME=pkg.test_name runs a single test. make deps NAME=<plugin>
# gathers one plugin's dependencies. make build DEBUG=1 builds with -debug,
# make setup FORCE=1 rebuilds vendored libraries that are already built.
# make build PROF=zones (or all) builds with the Tracy profiler, also for run
# and debug (docs/core/Profiling.md). make run RELOAD=1 (also debug and build)
# runs the editor as a library under a loader, where Relaunch reloads it inside
# the running process (docs/general/InstallBuildAndRun.md, "Reload").

# mh itself is compiled once into builds/tools/ and rebuilt when its sources
# change (Odin has no build cache, `odin run` recompiled it on every make), or
# when the Odin installation changes: ODIN_STAMP holds `odin root` and is
# rewritten only when that differs, so an upgrade rebuilds mh and mh rebuilds
# its tools (tools/mh/tools_cache.odin).
ODIN_STAMP := builds/tools/.odin-root

# The few shell commands this file runs, per platform. On Windows make picks
# sh.exe when one is on PATH and cmd.exe otherwise, so cmd.exe is set here to
# get the same shell on every machine.
ifeq ($(OS),Windows_NT)
SHELL := cmd.exe
MH_BIN := builds/tools/mh.exe
MH := $(subst /,\,$(MH_BIN))
TOOLS_DIR := (if not exist builds\tools mkdir builds\tools)
READ_STAMP := type $(subst /,\,$(ODIN_STAMP)) 2>nul
WRITE_STAMP := odin root > $(subst /,\,$(ODIN_STAMP))
else
MH_BIN := builds/tools/mh
MH := $(MH_BIN)
TOOLS_DIR := mkdir -p builds/tools
READ_STAMP := cat $(ODIN_STAMP) 2>/dev/null
WRITE_STAMP := odin root > $(ODIN_STAMP)
endif

# Checked when make reads this file, not as a target: make 3.81, the one macOS
# ships, takes a target with a FORCE prerequisite as changed even when its
# file was not rewritten, which rebuilt mh on every make.
ODIN_ROOT := $(shell odin root)
ifneq ($(ODIN_ROOT),$(shell $(READ_STAMP)))
$(shell $(TOOLS_DIR) && $(WRITE_STAMP))
endif

$(MH_BIN): $(wildcard tools/mh/*.odin) $(ODIN_STAMP)
	@$(TOOLS_DIR) && odin build tools/mh -out:$@


.PHONY: help setup run debug build check-noplugins play test scenarios prebuild deps shaders docs mcp clean distclean

help:      $(MH_BIN) ; @$(MH) help
setup:     $(MH_BIN) ; @$(MH) setup $(if $(FORCE),--force,)
run:       $(MH_BIN) ; @$(MH) run $(if $(PROF),--prof=$(PROF),) $(if $(OPT),--opt=$(OPT),) $(if $(RELOAD),--reload,)
debug:     $(MH_BIN) ; @$(MH) debug $(if $(PROF),--prof=$(PROF),) $(if $(OPT),--opt=$(OPT),) $(if $(RELOAD),--reload,)
build:     $(MH_BIN) ; @$(MH) build $(if $(DEBUG),--debug,) $(if $(NOPLUGINS),--no-plugins,) $(if $(PROF),--prof=$(PROF),) $(if $(OPT),--opt=$(OPT),) $(if $(RELOAD),--reload,)
check-noplugins: $(MH_BIN) ; @$(MH) check-noplugins
play:      $(MH_BIN) ; @$(MH) play $(PKG) $(FLAGS) $(if $(OPT),--opt=$(OPT),)
prebuild:  $(MH_BIN) ; @$(MH) prebuild
deps:      $(MH_BIN) ; @$(MH) deps $(NAME)
shaders:   $(MH_BIN) ; @$(MH) shaders
# make cannot take --open itself, so `make docs OPEN=1` serves and opens.
docs:      $(MH_BIN) ; @$(MH) docs $(if $(OPEN),--open,)
mcp:       $(MH_BIN) ; @$(MH) mcp
clean:     $(MH_BIN) ; @$(MH) clean
distclean: $(MH_BIN) ; @$(MH) clean --all
test:      $(MH_BIN) ; @$(MH) test $(if $(NAME),--name=$(NAME),)
test-asan: $(MH_BIN) ; @$(MH) test-asan $(if $(NAME),--name=$(NAME),)
# make scenarios NAME=<test> runs one scenario, SHOW=1 gives the editor a
# window on screen.
scenarios: $(MH_BIN) ; @$(MH) scenarios $(if $(NAME),--name=$(NAME),) $(if $(SHOW),--show,)
