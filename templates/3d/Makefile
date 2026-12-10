# Every command runs the engine's mh on this project: make run, make test,
# make play, and the rest that `make help` lists.
ENGINE_MAKE = @MH_PROJECT="$(CURDIR)" $(MAKE) --no-print-directory -C engine

# `engine` is a link git ignores. When it is missing, as after a clone, the
# version ProjectSettings/engine.json names is installed into this machine's
# engine store and linked. mh projects-engine and mh-hub do the same and more.
ENGINES ?= $(HOME)/.moonhug/engines

help: | engine
	$(ENGINE_MAKE) help

Makefile: ;

%: | engine
	$(ENGINE_MAKE) $@

engine:
	@set -e; \
	field() { sed -n "s/.*\"$$1\": *\"\([^\"]*\)\".*/\1/p" ProjectSettings/engine.json; }; \
	version=$$(field version); url=$$(field url); \
	test -n "$$version" || { echo "ProjectSettings/engine.json names no engine version"; exit 1; }; \
	repo="$(ENGINES)/moonhug.git"; \
	test -d "$$repo" || { echo "cloning the engine into $$repo"; mkdir -p "$(ENGINES)"; git clone --bare -q "$$url" "$$repo"; }; \
	git -C "$$repo" rev-parse --verify -q "$$version^{commit}" >/dev/null || \
		git -C "$$repo" fetch -q "$$url" "+refs/heads/*:refs/remotes/origin/*" "+refs/tags/*:refs/tags/*"; \
	worktree="$(ENGINES)/worktrees/$(notdir $(CURDIR))-$$(printf %s "$(CURDIR)" | cksum | cut -d" " -f1)"; \
	git -C "$$repo" worktree prune; \
	test -d "$$worktree" || { echo "installing the engine $$version"; git -C "$$repo" worktree add -q --detach "$$worktree" "$$version"; }; \
	printf %s "$(CURDIR)" > "$$worktree.project"; \
	git -C "$$worktree" submodule update --init -q moonhug/external/odin-imgui moonhug/external/tracy; \
	ln -s "$$worktree" engine; \
	echo "the engine is installed: on macOS and Linux build its imgui library once, python3 build.py in engine/moonhug/external/odin-imgui"
