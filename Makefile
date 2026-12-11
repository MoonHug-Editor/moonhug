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
# make setup COACD=1 also builds CoACD, which only computing hull files needs.
# make build PROF=zones (or all) builds with the Tracy profiler, also for run
# and debug (docs/core/Profiling.md).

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

# mh imports the prebuild's gen_core for source paths, libs/runnable and libs/wgsl, so they count too.
$(MH_BIN): $(wildcard tools/mh/*.odin) $(wildcard moonhug/prebuild/gen_core/*.odin) $(wildcard moonhug/libs/runnable/*.odin) $(wildcard moonhug/libs/wgsl/*.odin) $(ODIN_STAMP)
	@$(TOOLS_DIR) && odin build tools/mh -out:$@


.PHONY: help setup run debug build check-noplugins check-web play test test-scenarios prebuild deps shaders docs mcp clean distclean projects projects-new projects-add projects-remove projects-config projects-engine projects-open engines hub hub-install hub-remove

help:      $(MH_BIN) ; @$(MH) help
setup:     $(MH_BIN) ; @$(MH) setup $(if $(FORCE),--force,) $(if $(COACD),--coacd,)
run:       $(MH_BIN) ; @$(MH) run $(if $(NOPLUGINS),--no-plugins,) $(if $(PROF),--prof=$(PROF),) $(if $(OPT),--opt=$(OPT),)
debug:     $(MH_BIN) ; @$(MH) debug $(if $(NOPLUGINS),--no-plugins,) $(if $(PROF),--prof=$(PROF),) $(if $(OPT),--opt=$(OPT),)
build:     $(MH_BIN) ; @$(MH) build $(if $(DEBUG),--debug,) $(if $(NOPLUGINS),--no-plugins,) $(if $(PROF),--prof=$(PROF),) $(if $(OPT),--opt=$(OPT),)
check-noplugins: $(MH_BIN) ; @$(MH) check-noplugins
check-web: $(MH_BIN) ; @$(MH) check-web
play:      $(MH_BIN) ; @$(MH) play $(PKG) $(FLAGS) $(if $(OPT),--opt=$(OPT),)
prebuild:  $(MH_BIN) ; @$(MH) prebuild
deps:      $(MH_BIN) ; @$(MH) deps $(NAME)
shaders:   $(MH_BIN) ; @$(MH) shaders
# make cannot take --open itself, so `make docs OPEN=1` serves and opens.
docs:      $(MH_BIN) ; @$(MH) docs $(if $(OPEN),--open,)
mcp:       $(MH_BIN) ; @$(MH) mcp
clean:     $(MH_BIN) ; @$(MH) clean
distclean: $(MH_BIN) ; @$(MH) clean --all
# Projects (docs/core/Projects.md): make projects-new DIR=<folder> TEMPLATE=<name>
# ENGINE=<checkout>, make projects-add DIR=<folder>, make projects-remove NAME=<name or folder>,
# make projects-open NAME=<name or folder>, make projects-engine NAME=<name or folder>
# ENGINE=<checkout> (VERSION=<tag or commit> changes the pin, neither uses the pinned
# engine), make engines PRUNE=1 PRUNE_EXTERNAL=1.
projects-new: $(MH_BIN) ; @$(MH) projects-new $(DIR) $(if $(TEMPLATE),--template=$(TEMPLATE),) $(if $(ENGINE),--engine=$(ENGINE),)
projects-add: $(MH_BIN) ; @$(MH) projects-add $(DIR)
projects-remove: $(MH_BIN) ; @$(MH) projects-remove $(NAME)
projects:  $(MH_BIN) ; @$(MH) projects
projects-config: $(MH_BIN) ; @$(MH) projects-config $(NAME) $(if $(COMMAND),--command="$(COMMAND)",) $(if $(TERMINAL),--terminal=$(TERMINAL),)
projects-engine: $(MH_BIN) ; @$(MH) projects-engine $(NAME) $(if $(ENGINE),$(ENGINE),$(if $(VERSION),--version=$(VERSION),--pinned))
engines:   $(MH_BIN) ; @$(MH) engines $(if $(PRUNE),--prune,) $(if $(PRUNE_EXTERNAL),--prune-external,)
projects-open: $(MH_BIN) ; @$(MH) projects-open $(NAME)
hub:       $(MH_BIN) ; @$(MH) hub
hub-install: $(MH_BIN) ; @$(MH) hub-install
hub-remove: $(MH_BIN) ; @$(MH) hub-remove
test:      $(MH_BIN) ; @$(MH) test $(if $(NAME),--name=$(NAME),)
test-asan: $(MH_BIN) ; @$(MH) test-asan $(if $(NAME),--name=$(NAME),)
# make test-scenarios NAME=<test> runs one scenario, JOBS=<n> runs n at once
# (4 by default), SHOW=1 gives the editor a window on screen, SOAK=1 runs the
# soak alone, which takes minutes.
test-scenarios: $(MH_BIN) ; @$(MH) test-scenarios $(if $(NAME),--name=$(NAME),) $(if $(JOBS),--jobs=$(JOBS),) $(if $(SHOW),--show,) $(if $(SOAK),--soak,)
