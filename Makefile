SHELL := /bin/bash

HOST ?=
HOST_NAME ?=
DRY_RUN ?= 0
PRUNE ?= 0
ARCHIVE_AFTER_REFRESH ?= 0

.PHONY: help check deploy refresh deploy-named refresh-named archive-snapshots smoke git-status

help:
	@echo "Targets:"
	@echo "  make check                      - syntax-check shell and python files"
	@echo "  make smoke                      - run repo smoke tests"
	@echo "  make deploy HOST=pv1            - sync tracked files to a host"
	@echo "  make refresh HOST=pv1           - pull live files back into the repo working tree"
	@echo "  make deploy-named HOST_NAME=pv1 - deploy using .local/hosts.env profile"
	@echo "  make refresh-named HOST_NAME=pv1- refresh using .local/hosts.env profile"
	@echo "  make archive-snapshots          - archive ignored live snapshots locally"
	@echo "  make git-status                 - short git status"

check:
	@bash -lc 'set -euo pipefail; \
	find scripts deploy web -maxdepth 1 -type f | while read -r f; do \
	  first_line=$$(head -n 1 "$$f" || true); \
	  if [[ "$$first_line" == *python3* ]]; then python3 -m py_compile "$$f"; \
	  elif [[ "$$first_line" == *bash* ]]; then bash -n "$$f"; fi; \
	done; \
	echo "checks passed"'

deploy:
	@test -n "$(HOST)" || (echo "HOST is required, e.g. make deploy HOST=pv1" >&2; exit 1)
	@DRY_RUN=$(DRY_RUN) PRUNE=$(PRUNE) TARGET_HOST=$(HOST) ./deploy/deploy.sh

refresh:
	@test -n "$(HOST)" || (echo "HOST is required, e.g. make refresh HOST=pv1" >&2; exit 1)
	@DRY_RUN=$(DRY_RUN) ARCHIVE_AFTER_REFRESH=$(ARCHIVE_AFTER_REFRESH) TARGET_HOST=$(HOST) ./deploy/refresh-from-host.sh

deploy-named:
	@test -n "$(HOST_NAME)" || (echo "HOST_NAME is required, e.g. make deploy-named HOST_NAME=pv1" >&2; exit 1)
	@bash -lc 'set -euo pipefail; source ./deploy/hosts.sh; resolve_host_profile "$(HOST_NAME)"; DRY_RUN=$(DRY_RUN) PRUNE=$(PRUNE) ./deploy/deploy.sh'

refresh-named:
	@test -n "$(HOST_NAME)" || (echo "HOST_NAME is required, e.g. make refresh-named HOST_NAME=pv1" >&2; exit 1)
	@bash -lc 'set -euo pipefail; source ./deploy/hosts.sh; resolve_host_profile "$(HOST_NAME)"; DRY_RUN=$(DRY_RUN) ARCHIVE_AFTER_REFRESH=$(ARCHIVE_AFTER_REFRESH) ./deploy/refresh-from-host.sh'

archive-snapshots:
	@./deploy/archive-live-snapshots.sh

smoke:
	@python3 tests/smoke_test.py

git-status:
	@git status --short
