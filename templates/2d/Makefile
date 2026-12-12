# Every command runs the engine's mh on this project: make run, make test,
# make play, and the rest that `make help` lists.
ENGINE_MAKE = @MH_PROJECT="$(CURDIR)" $(MAKE) --no-print-directory -C engine

# `engine` is a link git ignores. When it is missing, as after a clone, the
# version ProjectSettings/engine.json names is installed into this machine's
# engine store and linked, its submodules read from the store's copies when it
# has them. An install the store already has for this folder is used again.
# mh projects-config --engine=pinned and mh-hub do the same and more.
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
	worktree=""; \
	for record in "$(ENGINES)"/worktrees/*.project; do \
		if test -f "$$record" && test "$$(cat "$$record")" = "$(CURDIR)" && test -d "$${record%.project}"; then worktree="$${record%.project}"; fi; \
	done; \
	test -n "$$worktree" || worktree="$(ENGINES)/worktrees/$(notdir $(CURDIR))-$$(printf %s "$(CURDIR)" | cksum | cut -d" " -f1)"; \
	git -C "$$repo" worktree prune; \
	if test -d "$$worktree"; then git -C "$$worktree" checkout -q --detach "$$version"; \
	else echo "installing the engine $$version"; git -C "$$repo" worktree add -q --detach "$$worktree" "$$version"; fi; \
	printf %s "$(CURDIR)" > "$$worktree.project"; \
	for name in odin-imgui; do \
		sub="moonhug/external/$$name"; shared="$(ENGINES)/external/git/$$name.git"; \
		commit=$$(git -C "$$worktree" rev-parse "HEAD:$$sub"); \
		if git -C "$$shared" cat-file -e "$$commit^{commit}" 2>/dev/null; then \
			key=$$(git -C "$$worktree" config -f .gitmodules --get-regexp '\.path$$' | awk -v p="$$sub" '$$2 == p { print $$1 }' | sed 's/^submodule\.//; s/\.path$$//'); \
			git -C "$$worktree" submodule --quiet init "$$sub"; \
			git -C "$$worktree" config "submodule.$$key.url" "$$shared"; \
			git -C "$$worktree" -c protocol.file.allow=always submodule --quiet update "$$sub"; \
		else git -C "$$worktree" submodule update --init -q "$$sub"; fi; \
	done; \
	ln -s "$$worktree" engine; \
	echo "the engine is installed. make setup builds what it needs once per machine, then make run"
