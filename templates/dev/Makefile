# Every command runs the engine's mh on this project: make run, make test,
# make play, and the rest that `make help` lists.
ENGINE_MAKE = @MH_PROJECT="$(CURDIR)" $(MAKE) --no-print-directory -C engine

help:
	$(ENGINE_MAKE) help

Makefile: ;

%:
	$(ENGINE_MAKE) $@
