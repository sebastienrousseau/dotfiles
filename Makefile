# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# Makefile — developer tasks. Discoverable by convention; every target
# here is something CI also runs, so `make check` locally ≈ CI green.
#
# The Unix install contract (`make install` / `make uninstall`, PREFIX,
# DESTDIR, FHS paths) lives in GNUmakefile, which GNU make prefers over
# this file automatically and which includes it. Run `make help`.

SHELL := bash
BUILDDIR ?= build
FUZZTIME ?=

.DEFAULT_GOAL := help

.PHONY: help demo test test-unit test-integration test-quick examples \
        lint lint-shell lint-shell-all lint-docs lint-pins lint-copyright \
        lint-workflows lint-links lint-reuse lint-spdx \
        docs docs-serve manual-site manual-site-serve man completions generate check-drift verify-versions \
        audit-palettes colours check-colours sbom bench fuzz coverage proofs proof-check clean check

help: ## Show this help
	@awk 'BEGIN{FS=":.*## "} /^[a-zA-Z_-]+:.*## /{printf "  %-18s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

# ── Tests ──────────────────────────────────────────────────────────────
test: ## Full reliability audit (unit + regression + integration gates)
	bash ./scripts/qa/reliability-audit.sh

test-unit: ## Unit tests only
	bash ./scripts/qa/reliability-audit.sh --unit-only

test-integration: ## Unit + integration tests
	bash ./scripts/qa/reliability-audit.sh --with-integration

test-quick: ## The audit with only the tests of what you changed
	bash ./scripts/qa/reliability-audit.sh --quick

examples: ## Execute every example under examples/ (docs that run)
	bash ./scripts/qa/validate-examples.sh

demo: ## Re-render .github/demo.gif from .github/demo.tape (needs vhs)
	vhs .github/demo.tape

audit-palettes: ## Audit truecolor, xterm-256, contrast, and color-vision contracts
	python3 ./plugins/theme/libexec/audit-palettes.py

colours: ## Write the colours of lib/dot/colour/colours.toml into every program
	python3 ./lib/dot/colour/programs.py --write

check-colours: ## Fail if a colour cannot be read, or a file has one of its own
	python3 ./lib/dot/colour/programs.py
	python3 ./tools/ci/check-colour-literals.py

coverage: ## kcov/xtrace coverage report (MIN_COVERAGE_PCT gate, see coverage.yml)
	bash ./tools/ci/run-coverage.sh

# ── Lint ───────────────────────────────────────────────────────────────
lint: lint-shell lint-docs lint-pins lint-copyright lint-workflows \
      lint-links lint-reuse lint-spdx ## All linters

# shellcheck covers every tracked shell file, matching ci.yml.
# shfmt is scoped to the same targets as reusable-shell-lint.yml
# (`shfmt_targets`), so `make lint-shell` reproduces CI exactly rather
# than being stricter than it. Use `make lint-shell-all` for the
# repo-wide formatting check — 21 files predate that scope and are
# left alone here deliberately: reformatting them belongs in its own
# change, not bundled into unrelated work.
SHFMT_TARGETS ?= scripts plugins lib tools/ci install.sh defaults/.chezmoitemplates

# `*.sh` only, matching reusable-shell-lint.yml's `git ls-files '*.sh'`.
# Extensionless scripts (bin/dot, bin/dot-*) are covered by the
# preamble and copyright gates; some of them are Python, which
# shellcheck refuses outright.
lint-shell: ## shellcheck + shfmt, exactly as CI runs them
	git ls-files '*.sh' \
	  | xargs shellcheck -x --severity=error -e SC1091 -e SC2030 -e SC2031
	shfmt -d -i 2 -ci $(SHFMT_TARGETS)

lint-shell-all: ## shfmt over every tracked shell file (superset of CI)
	git ls-files '*.sh' | xargs shfmt -d -i 2 -ci

lint-docs: ## markdownlint-cli2, typos and codespell, as the Pre-Commit CI job runs them
	pre-commit run markdownlint-cli2 --all-files
	pre-commit run typos --all-files
	pre-commit run codespell --all-files

lint-pins: ## Reusable workflows must be pinned by 40-hex SHA
	bash ./tools/ci/lint-reusable-pins.sh

lint-copyright: ## Copyright/SPDX header present in every source file
	bash ./tools/ci/check-copyright-headers.sh

# `-shellcheck=` matches the actionlint pre-commit hook, which mutes
# shellcheck-in-script findings: 29 pre-existing style hits are tracked
# separately, and this gate is for workflow syntax, runner labels and
# event mismatches. Without the flag this target is stricter than CI
# and fails on a clean checkout.
lint-workflows: ## actionlint over .github/workflows, as CI runs it
	actionlint -shellcheck=

lint-links: ## lychee offline link check (what docs-link-check.yml gates on)
	lychee --config config/lychee.toml --offline --no-progress '**/*.md'

lint-reuse: ## REUSE compliance over the whole tree
	reuse lint

lint-spdx: ## Every SPDX header declares the project's licence grant
	bash ./tools/ci/normalize-spdx-headers.sh --check

# ── Generated artefacts ────────────────────────────────────────────────
man: ## Generate share/man/man1/dot*.1 (build products, not committed)
	bash ./tools/docs/generate-manpage.sh

completions: ## Generate share/completions/<shell>/ (build products, not committed)
	bash ./tools/docs/generate-completions.sh

generate: ## Regenerate every manifest-derived artefact
	python3 ./tools/ci/cli_command_table.py
	$(MAKE) man completions
	python3 ./tools/docs/gen_cmdlets.py
	bash ./tools/docs/generate-command-index.sh
	bash ./tools/docs/generate-command-reference.sh
	python3 ./tools/docs/gen_ecosystem.py
	python3 ./tools/docs/gen_ci_gates.py
	python3 ./tools/docs/gen_ci_systems.py
	python3 ./tools/docs/gen_settings.py
	python3 ./tools/docs/gen_windows_parity.py
	python3 ./tools/docs/gen_error_reference.py

check-drift: ## Fail if any generated artefact is stale (what doc-drift.yml runs)
	python3 ./tools/ci/check-cli-contract.py
	python3 ./tools/docs/gen_cmdlets.py --check
	bash ./tools/docs/generate-command-index.sh --check
	bash ./tools/docs/generate-command-reference.sh --check
	python3 ./tools/docs/gen_ecosystem.py --check
	python3 ./tools/release/check-family-files.py --offline
	python3 ./tools/release/pin-programs.py
	python3 ./tools/release/pin-parts.py
	python3 ./tools/docs/gen_ci_gates.py --check
	python3 ./tools/docs/gen_ci_systems.py --check
	python3 ./tools/docs/gen_settings.py --check
	python3 ./tools/docs/gen_windows_parity.py --check
	python3 ./tools/docs/gen_error_reference.py --check
	python3 ./tools/ci/check-llms-txt.py
	python3 ./tools/ci/check-implementation-plan.py
	python3 ./tools/ci/check-claims.py
	python3 ./tools/ci/check-names.py
	python3 ./tools/ci/check-part-names.py
	bash ./scripts/verify-release-versions
	bash ./scripts/release-preflight --development

verify-versions: ## Assert every version surface matches the manifest
	bash ./scripts/verify-release-versions
	bash ./scripts/release-preflight --development

# ── Docs ───────────────────────────────────────────────────────────────
docs: ## Build doc.dotfiles.io with ssg and the Opensource theme into _build/site
	bash tools/docs/build-site.sh --out _build/site

docs-serve: docs ## Build, then serve the site at http://127.0.0.1:8000/
	python3 -m http.server 8000 --bind 127.0.0.1 --directory _build/site

manual-site: ## Build doc.dotfiles.io/manual/ with ssg and the Opensource theme
	bash tools/docs/build-manual-site.sh --out _build/site/manual

manual-site-serve: manual-site ## Build, then serve the manual at http://127.0.0.1:8000/manual/
	python3 -m http.server 8000 --bind 127.0.0.1 --directory _build/site

# ── Supply chain / perf / fuzz ─────────────────────────────────────────
sbom: ## CycloneDX SBOM of the source tree (syft) into build/
	mkdir -p $(BUILDDIR)
	syft scan dir:. -o cyclonedx-json=$(BUILDDIR)/sbom.cyclonedx.json

bench: ## Smoke-run the benchmarks (kept runnable, not asserted)
	bash ./benches/benchmark_runner.sh

fuzz: ## Replay seed + regression corpus; set FUZZTIME=30s to also mutate
	cd fuzz && go vet ./... && go test -count=1 ./...
	@if [ -n "$(FUZZTIME)" ]; then \
	  cd fuzz && for h in FuzzValidateName FuzzInitURLResolver; do \
	    go test -run TestNothing -fuzz="^$$h\$$" -fuzztime=$(FUZZTIME) ./... || exit 1; \
	  done; \
	fi

# ── Proofs ─────────────────────────────────────────────────────────────
proof-check: ## Check the proofs' data and that each feature has a proof (no Lean needed)
	python3 ./tools/ci/gen_proof_table.py --check
	python3 ./tools/ci/check-proof-coverage.py --no-lean

# Needs elan, which installs the Lean version in proofs/lean-toolchain.
proofs: proof-check ## Build the Lean proofs, check their coverage and the committed vectors
	cd proofs && lake build && ./.lake/build/bin/vectors
	python3 ./tools/ci/check-proof-coverage.py
	git diff --exit-code -- proofs/vectors
	test -z "$$(git ls-files --others --exclude-standard -- proofs/vectors)"

# ── Housekeeping ───────────────────────────────────────────────────────
clean: ## Remove build products
	rm -rf $(BUILDDIR) site _build coverage dist nightly-reports

check: lint check-drift audit-palettes check-colours test examples ## Everything CI gates on, locally
