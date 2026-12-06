PREFIX ?= /usr/local
SCRIPTS := bin/sysguard lib/*.sh install.sh tests/run_tests.sh

.PHONY: help lint test install install-cron uninstall

help:
	@echo "make lint          run shellcheck on all scripts"
	@echo "make test          run the test suite (use sudo for backup tests)"
	@echo "make install       install with systemd timers (needs root)"
	@echo "make install-cron  install with a cron job instead (needs root)"
	@echo "make uninstall     remove sysguard (needs root)"

lint:
	shellcheck $(SCRIPTS)

test:
	bash tests/run_tests.sh

install:
	PREFIX=$(PREFIX) ./install.sh

install-cron:
	PREFIX=$(PREFIX) ./install.sh --cron

uninstall:
	PREFIX=$(PREFIX) ./install.sh --uninstall
