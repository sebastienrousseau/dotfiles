<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Development

The single entry point for working on this repository. If you are
*using* the dotfiles rather than changing them, you want the
[manual](https://doc.dotfiles.io/) instead. If you are about to open a
pull request, read [`CONTRIBUTING.md`](CONTRIBUTING.md) too — it covers
commit signing, DCO sign-off, and branch naming, which this file does
not repeat.

- [Toolchain setup](#toolchain-setup)
- [Repository layout](#repository-layout)
- [The test suite](#the-test-suite)
- [Reproducing every CI gate locally](#reproducing-every-ci-gate-locally)
- [Generated artefacts](#generated-artefacts)
- [The release model](#the-release-model)

---

## Toolchain setup

Three supported paths. Pick one; they are equivalent for the purposes
of `make check`.

### 1. mise (what CI and the maintainer use)

```bash
git clone https://github.com/sebastienrousseau/dotfiles
cd dotfiles
mise install          # reads mise.toml + mise.lock, pinned versions
mise exec -- make test
```

### 2. Nix

```bash
nix develop           # root flake.nix devShell: shells, linters, chezmoi, go
make test
```

`direnv allow` wires the same shell automatically via `.envrc`.

### 3. Dev container / Codespaces

Open the repository in a dev container (`.devcontainer/`) and wait for
`postCreateCommand`. It boots to a working `make`.

### Minimum host tooling

`bash`, `git`, `curl`, and `chezmoi` are enough to *run* the framework.
Contributing additionally needs `shellcheck`, `shfmt`, `go` (for the
fuzz harnesses), and `python3` (for `pre-commit`). Exact floors and the
policy for raising them: [`docs/MINIMUM-TOOLCHAIN.md`](docs/MINIMUM-TOOLCHAIN.md).

### Pre-commit hooks

```bash
GIT_CONFIG_GLOBAL=/dev/null pre-commit install --hook-type pre-commit --hook-type commit-msg --hook-type pre-push -f
pre-commit run --all-files --config config/pre-commit-config.yaml
```

`pre-commit install` refuses to run while any `core.hooksPath` is set,
and these dotfiles set a global one, hence `GIT_CONFIG_GLOBAL=/dev/null`.
See [`CONTRIBUTING.md`](CONTRIBUTING.md#pre-commit-hooks) for what the
`pre-push` type replaces.

The hook set mirrors CI: shellcheck, shfmt, hadolint, gitleaks,
detect-secrets, checkov, conventional-commits, typos, actionlint,
yamllint, markdownlint-cli2, luacheck, stylua, plus the repo-local
drift gates (command index, version surfaces).

---

## Repository layout

Full map: [`docs/architecture/REPO_LAYOUT.md`](docs/architecture/REPO_LAYOUT.md)
and [`docs/STRUCTURE.md`](docs/STRUCTURE.md). The parts you touch most:

| Path | What |
|---|---|
| `bin/dot` | CLI dispatcher. |
| `plugins/<domain>/dot-plugin.toml` | **The command names** (ADR-020): each domain's objects, commands, flags and aliases. A plugin with an `[entry]` runs its own commands through `plugins/<domain>/dot-<domain>`; a plugin without one (today `ui` and `session`) only declares planned commands. |
| `plugins/<domain>/commands.txt` | The plugin's route fragment, generated from its manifest. `bin/dot` merges the fragments (with `lib/dot/data/groups.txt`, through `lib/dot/table-merge.awk`) into its command table, cached at `$XDG_CACHE_HOME/dot/cli/commands.txt`. |
| `lib/dot/data/` | `commands.txt` and `commands.json`, generated from the manifests by `tools/ci/cli_command_table.py` (the full table: the build tools read it, and `bin/dot` falls back to it when the fragments cannot be merged); `routes.txt` (top-level word → module). `help-specs.txt` and `help-details.txt` still back `dot help <old-name>` until the old names are removed. |
| `scripts/dot/commands/` | The route modules behind `routes.txt` (`diagnostics.sh`, `manual.sh`, `meta.sh`); every domain runs from its plugin's entry. |
| `lib/dot/` | Shared bash library sourced by every subcommand. |
| `defaults/` | The chezmoi source tree (everything that lands in `$HOME`), rebased via `.chezmoiroot`. |
| `tests/` | `framework/`, `unit/`, `integration/`, `regression/`, `snapshots/`, `consumer/`, `visual/`, `fixtures/`. |
| `benches/` | Benchmarks. Smoke-run, not asserted. |
| `fuzz/` | Go fuzz harnesses, committed regression corpus, OSS-Fuzz scaffolding. |
| `pkg/` | One directory per packaging format, rendered per release. |
| `proofs/` | Lean 4 proofs about the decisions `dot` makes, and the vectors that tie them to the code. |
| `tools/` | Repo-only ops: CI helpers, doc generators, release staging. Never ships to users. |
| `supply-chain/` | Provenance policy and the allowlists CI enforces. |

Adding a `dot` command touches four places; the drift gates will tell
you if you miss one:

1. The implementation: a case in `plugins/<domain>/dot-<domain>`, which
   gets the words after the domain (and, with `fallback = true`, the bare
   domain and any word the table does not take); larger plugins keep their
   code in `plugins/<domain>/libexec/`
2. `plugins/<domain>/dot-plugin.toml` — a `[[commands]]` entry with an
   approved verb, its effect and its summary, plus `planned = true` until
   it is built, checked by `tools/ci/check-cli-contract.py`
3. `docs/reference/UTILS.md` (the docs coverage gate) and
   `docs/manual/03-reference/01-dot-cli.md` — reference prose
4. `make generate` — regenerates the command table, command index, command
   reference, man pages, completions and PowerShell cmdlets

---

## The test suite

```bash
make test              # full reliability audit (what reliability-gate.yml runs)
make test-unit         # unit only
make test-integration  # unit + integration
make test-quick        # the tests of what you changed, for the edit loop
./tests/framework/test_runner.sh --jobs auto          # the runner directly
RUN_INTEGRATION=1 ./tests/framework/test_runner.sh    # what reusable-test-suite.yml runs
bash tests/unit/dot-cli/test_dot_completion.sh        # a single file
```

Layout and conventions:

| Directory | Contains | Rule |
|---|---|---|
| `tests/framework/` | `test_runner.sh`, `assertions.sh`, `mocks.sh` | The harness itself. |
| `tests/unit/<domain>/` | `test_<feature>.sh` | One directory per domain. Fast, no network, no `$HOME` writes. |
| `tests/integration/` | End-to-end install/apply | Needs a sandbox; gated behind `RUN_INTEGRATION=1`. |
| `tests/regression/` | Guardrails for fixed bugs | **Must** carry a `# Regression for: GH-1234` header in the first 15 lines (enforced by a pre-commit hook and audited weekly). |
| `tests/snapshots/` | Golden CLI output | Fix the CLI, do not regenerate blindly. |
| `benches/` | Performance | Not asserted; see `benches/README.md`. |
| `fuzz/` | Fuzz harnesses + corpus | `make fuzz`; see `fuzz/README.md`. |

Tests execute shell source files directly, so **never** put Go template
syntax in a non-`.tmpl` file — the runner chokes on the braces.

Coverage is gated at **98%** (`MIN_COVERAGE_PCT` in `coverage.yml`), and only
tests that assert something count. The floor history is recorded there: each floor is
ratcheted deliberately from what CI measured, rather than an
aspirational number that would be permanently red.

### Proofs

`proofs/` models what `dot` decides and proves statements about the models;
the tests in `tests/unit/proofs/` replay the models' answers against the real
code. When you change a modelled function, its replay fails: change the model
too, run `make proofs` and commit the new vectors. A new command, option or
flag needs a line in `proofs/FEATURES.tsv`, which
`python3 tools/ci/check-proof-coverage.py --add` writes. `make proof-check`
needs no Lean. See [`proofs/README.md`](proofs/README.md).

---

## Reproducing every CI gate locally

Most workflows are one of a handful of scripts; the tables map each
to the command that reproduces it. `make check` runs the everyday
subset (lint + drift + test + examples) in one go.

### Local environment

Three things this table assumes, each learnt from a check that failed
locally while CI passed:

- **Load the repository's mise tools first.** Several tests start the
  tools through mise shims under a test `HOME`, where a shim cannot find
  its tool unless the environment already points at it:
  `eval "$(mise env -s bash)"` (or `zsh`) before `make test` or
  `./tests/framework/test_runner.sh`.
- **`make check-drift` needs `jsonschema`** for
  `tools/ci/check-cli-contract.py`:
  `uv run --no-project --with jsonschema make check-drift`.
- **Build the WASM verifier once** so the real-module checks of
  `test_diagnostics_attest_verify.sh` run instead of being skipped:
  `cargo build --release --target wasm32-wasip1 --manifest-path lib/wasm-tools/Cargo.toml`.

### Every job

One row per job of every workflow. The command comes from
[`docs/ci-gates.toml`](docs/ci-gates.toml); the job list, its egress
policy (Harden Runner: `blocked`, `allow-listed`, `unrestricted`, or
`reusable` for a job that calls another workflow) and the secrets it
reads come from the workflow file. `make check-drift` fails when a
workflow has no entry or a command names a make target or script that
does not exist.

<!-- BEGIN GENERATED: docs/ci-gates.toml -->
<!-- Do not edit: run `make generate` after changing docs/ci-gates.toml or a workflow. -->

| Workflow | Job | Locally | Egress | Secrets |
|---|---|---|---|---|
| `anneal.yml` | Anneal (reports only) | `bash tools/ci/anneal.sh` | unrestricted | — |
| `branch-drift-guard.yml` | Long-lived branches are not drifting | none: compares open branches with main on GitHub | unrestricted | — |
| `cflite_pr.yml` | ClusterFuzzLite / Build | `make fuzz` (the ClusterFuzzLite build itself needs Docker) | unrestricted | — |
| `ci-enforced.yml` | Lint / Shell (Zero Warnings) | `make lint-shell` | reusable | — |
| `ci-enforced.yml` | Lint / Lua (Zero Warnings) | `luacheck . && stylua --check .` | reusable | — |
| `ci-enforced.yml` | Lint / Nix (Zero Warnings) | `nix flake check` (root and nix/) | reusable | — |
| `ci-enforced.yml` | Lint / Copyright Headers (Zero Tolerance) | `make lint-copyright` | reusable | — |
| `ci-enforced.yml` | Security / Secrets Scan | `gitleaks detect --config config/gitleaks.toml` | unrestricted | — |
| `ci-enforced.yml` | Security / Dependency Audit | `python3 tools/ci/check-osv-lockfiles.py && python3 tools/ci/check-rust-supply-chain.py` | unrestricted | — |
| `ci-enforced.yml` | Security / Infrastructure Scan | `checkov -d . --framework dockerfile,yaml,secrets --skip-path fuzz/oss-fuzz/` | unrestricted | — |
| `ci-enforced.yml` | Test / ${{ matrix.os }} | `make test` | unrestricted | — |
| `ci-enforced.yml` | Test / Unit Tests | `make test-unit` | reusable | — |
| `ci-enforced.yml` | Lint / Tests run the code | `python3 tools/ci/check-source-grep-tests.py && python3 tools/ci/check-hollow-tests.py && python3 tools/ci/check-names.py && python3 tools/ci/check-part-names.py` | unrestricted | — |
| `ci-enforced.yml` | Lint / Install pins | `make lint` | unrestricted | — |
| `ci-enforced.yml` | Lint / Complexity ratchet | `python3 tools/ci/complexity.py && python3 tools/ci/complexity_polyglot.py --lang python` | unrestricted | — |
| `ci-enforced.yml` | Lint / Complexity ratchet (Go) | `python3 tools/ci/complexity_polyglot.py --lang go` | unrestricted | — |
| `ci-enforced.yml` | Test / Mutation | `python3 tools/ci/mutation-test.py --base origin/main --min-score 90` | unrestricted | — |
| `ci-enforced.yml` | Security / Policy Script | `bash plugins/security/libexec/enforce-policies.sh` | unrestricted | — |
| `ci-enforced.yml` | Toolchain / mise install (Linux) | `mise install` | unrestricted | — |
| `ci-enforced.yml` | Proofs | `make proofs` | unrestricted | — |
| `ci-enforced.yml` | Coverage | `make lint` | reusable | — |
| `ci-enforced.yml` | Contracts | `make lint` | reusable | — |
| `ci-enforced.yml` | Performance | `make lint` | reusable | — |
| `ci-enforced.yml` | CLI speed | `make lint` | reusable | — |
| `ci-enforced.yml` | Agent sandbox / ${{ matrix.os }} | `bash lib/dot/agent-sandbox.sh --workspace "$PWD" -- true` (on Ubuntu, after its step in docs/AI.md) | unrestricted | — |
| `ci-enforced.yml` | Newcomer / paths | none: path filter for the job below | unrestricted | — |
| `ci-enforced.yml` | Newcomer | `make lint` | reusable | — |
| `ci-enforced.yml` | Release rehearsal | `make lint` | reusable | — |
| `ci-enforced.yml` | Test / macOS, whole suite | `./tests/framework/test_runner.sh --jobs auto` (on macOS) | reusable | — |
| `ci-enforced.yml` | Merge Gate | none: aggregates the jobs above | unrestricted | — |
| `ci.yml` | Detect Changes | none: path filter for the jobs below | unrestricted | — |
| `ci.yml` | Lint / Shell | `make lint-shell` | reusable | — |
| `ci.yml` | Lint / Lua | `luacheck . && stylua --check .` | reusable | — |
| `ci.yml` | Lint / Fish | `fish --no-execute <file> per fish file` | unrestricted | — |
| `ci.yml` | Lint / Nushell | `nu --commands 'source <file>' per nu file` | unrestricted | — |
| `ci.yml` | Lint / Copyright | `bash tools/ci/check-copyright-headers.sh` | reusable | — |
| `ci.yml` | Lint / Reusable Workflow Pins | `bash tools/ci/lint-reusable-pins.sh` | unrestricted | — |
| `ci.yml` | Lint / Chezmoidata Schema | `bash tools/ci/validate-chezmoidata.sh` | unrestricted | — |
| `ci.yml` | Security / Secrets Scan | `gitleaks detect --config config/gitleaks.toml` | reusable | — |
| `ci.yml` | Security / Dependency Audit | `make sbom` | reusable | — |
| `ci.yml` | Security / TruffleHog | `trufflehog filesystem .` | unrestricted | — |
| `ci.yml` | Security / SBOM Generation | `make sbom` | unrestricted | — |
| `ci.yml` | Security / Link Check | `make lint-links` | unrestricted | — |
| `ci.yml` | Test / Linux | `make test` | unrestricted | — |
| `ci.yml` | Test / macOS | `make test` | unrestricted | — |
| `ci.yml` | Test / Windows | `pwsh scripts/qa/powershell-contract.ps1` | unrestricted | — |
| `ci.yml` | Test / Integration (Docker) | `docker build .` (needs Docker) | unrestricted | — |
| `ci.yml` | Quality / Performance budgets (${{ matrix.os }}) | `bash benches/test_perf_budgets.sh` | unrestricted | — |
| `ci.yml` | Quality / Nix | `nix flake check` | reusable | — |
| `ci.yml` | Benchmark / Linux | `make bench` | unrestricted | — |
| `ci.yml` | Quality Gate | none: aggregates the jobs above | unrestricted | — |
| `codeql.yml` | Security / CodeQL | none: needs the CodeQL CLI (codeql database create) | unrestricted | — |
| `compliance-guard.yml` | Verify Commit Signatures | `git log --format='%G?' origin/main..HEAD` (G on every line) | unrestricted | — |
| `compliance-guard.yml` | Scan for Insecure Patterns | `bash tools/ci/check-insecure-tls.sh && bash tools/ci/check-dangerous-chmod.sh` | unrestricted | — |
| `compliance-guard.yml` | Portability Shell Lint | `make lint-shell` | reusable | — |
| `compliance-guard.yml` | Cross-Platform Portability | `bash tools/ci/check-insecure-tls.sh && bash tools/ci/check-dangerous-chmod.sh` | unrestricted | — |
| `compliance-guard.yml` | Dockerfile Lint | `hadolint $(git ls-files '*Dockerfile*')` | unrestricted | — |
| `compliance-guard.yml` | Enforce Release Funnel | `bash tools/ci/check-insecure-tls.sh && bash tools/ci/check-dangerous-chmod.sh` | unrestricted | — |
| `compliance-guard.yml` | Compliance Summary | none: aggregates the jobs above | unrestricted | — |
| `core-contracts.yml` | Core / ${{ matrix.os }} | `python3 tools/ci/check-cli-contract.py` (with jsonschema installed) | unrestricted | — |
| `core-contracts.yml` | contracts | `python3 tools/ci/check-cli-contract.py` (with jsonschema installed) | unrestricted | — |
| `core-contracts.yml` | visual | `python3 tools/ci/check-cli-contract.py` (with jsonschema installed) | unrestricted | — |
| `core-contracts.yml` | npm-consumer | `python3 tools/ci/check-cli-contract.py` (with jsonschema installed) | unrestricted | — |
| `core-contracts.yml` | API & Schema Breakage Check | `python3 tools/ci/check-breakage.py` (needs go and the release tags) | unrestricted | — |
| `coverage.yml` | Coverage / bash 3.2 | `MIN_COVERAGE_PCT=98 bash tools/ci/run-coverage.sh && python3 tools/ci/check-unrun-lines.py --shell coverage/lcov.info` | unrestricted | — |
| `coverage.yml` | Coverage / kcov | `MIN_COVERAGE_PCT=98 bash tools/ci/run-coverage.sh && python3 tools/ci/check-unrun-lines.py --shell coverage/lcov.info` | unrestricted | — |
| `cross-platform-test.yml` | Detect Changes | none: path filter for the jobs below | unrestricted | — |
| `cross-platform-test.yml` | Test on ${{ matrix.os }} | `bash -n over every .sh, then bash plugins/doctor/libexec/health.sh` | unrestricted | — |
| `cross-platform-test.yml` | Scheduled maintenance on ${{ matrix.os }} | `bash -n over every .sh, then bash plugins/doctor/libexec/health.sh` | unrestricted | — |
| `cross-platform-test.yml` | Compatibility Report | `bash -n over every .sh, then bash plugins/doctor/libexec/health.sh` | unrestricted | — |
| `cross-platform-test.yml` | Cross-Platform Tests | none: aggregates the jobs above | unrestricted | — |
| `cross-platform-test.yml` | CLI Differential / ${{ matrix.label }} | `python3 tools/ci/diff-cli-transcripts.py record --os here --out here.json` | unrestricted | — |
| `cross-platform-test.yml` | CLI Differential / ${{ matrix.label }} | `python3 tools/ci/diff-cli-transcripts.py record --os here --out here.json` (in the container) | unrestricted | — |
| `cross-platform-test.yml` | CLI Differential / wsl2 | `python3 tools/ci/diff-cli-transcripts.py record --os wsl2 --out here.json` (inside a WSL 2) | unrestricted | — |
| `cross-platform-test.yml` | CLI Differential / Compare | `python3 tools/ci/diff-cli-transcripts.py compare linux.json here.json` | unrestricted | — |
| `dco.yml` | Check sign-off | `git log --format='%(trailers:key=Signed-off-by)' origin/main..HEAD` (no empty lines) | allow-listed | — |
| `dependency-review.yml` | Security / Dependency Review | none: pull-request only, run by GitHub | unrestricted | — |
| `deps-dev-validation.yml` | deps.dev / direct deps | `bash tools/ci/check-deps-dev.sh` | unrestricted | — |
| `devcontainer-prebuild.yml` | Time a Cold Start and the Quick Tests (${{ matrix.os }}) | `bash tools/ci/bench-devcontainer.sh` | unrestricted | — |
| `doc-drift.yml` | Generators / command-index | `make check-drift` (with jsonschema installed) | allow-listed | — |
| `doc-drift.yml` | Generators / README template | `python3 tools/ci/check-readme-template.py --enforce && python3 tools/docs/gen_ecosystem.py --check && python3 tools/docs/gen_ci_gates.py --check && python3 tools/docs/gen_windows_parity.py --check && python3 tools/docs/gen_error_reference.py --check && python3 tools/ci/check-llms-txt.py && python3 tools/ci/check-implementation-plan.py` | allow-listed | — |
| `doc-drift.yml` | Generators / version-consistency | `bash scripts/verify-release-versions && python3 tools/ci/check-readme-toolchain.py` | allow-listed | — |
| `doc-drift.yml` | Generators / man page | `make check-drift` (with jsonschema installed) | allow-listed | — |
| `doc-drift.yml` | Generators / completions | `make check-drift` (with jsonschema installed) | allow-listed | — |
| `docs-link-check.yml` | Docs / Link Check (offline, gating) | `make lint-links` | allow-listed | — |
| `docs-link-check.yml` | Docs / Link Check (online, advisory) | `make lint-links` | unrestricted | — |
| `docs-link-check.yml` | Docs / REUSE lint | `make lint-reuse` | unrestricted | — |
| `dot-cli-bench.yml` | dot CLI / ${{ matrix.os }} | `DOT_BENCH_BUDGET_MS=150 DOT_BENCH_RUNS=11 bash tools/ci/dot-cli-startup-bench.sh` | unrestricted | — |
| `dot-cli-bench.yml` | agent hook / ${{ matrix.os }} | `DOT_BENCH_BUDGET_MS=150 DOT_BENCH_RUNS=11 bash tools/ci/dot-cli-startup-bench.sh` | unrestricted | — |
| `dot-cli-bench.yml` | dot CLI sweep / ${{ matrix.os }} | `DOT_BENCH_BUDGET_MS=150 DOT_BENCH_RUNS=11 bash tools/ci/dot-cli-startup-bench.sh` | unrestricted | — |
| `drift-detection.yml` | Drift / Master | none: scheduled housekeeping | unrestricted | — |
| `drift-detection.yml` | Scripted day / ${{ matrix.os }} | `bash tools/ci/drill-day.sh --list` (the drill itself installs into $HOME: run it only on a disposable machine) | unrestricted | — |
| `drift-detection.yml` | Real areas / ${{ matrix.os }} | none: scheduled housekeeping | unrestricted | — |
| `drill-newcomer.yml` | Drill A1 / ${{ matrix.os }} | `bash tools/ci/drill-newcomer.sh --print` (the drill itself installs into $HOME: run it only on a disposable machine) | unrestricted | — |
| `flake-detector.yml` | Flakes / ${{ matrix.os }} / run ${{ matrix.pass }} | `./tests/framework/test_runner.sh --jobs auto, several times, then python3 tools/ci/flake-report.py <logs>` | unrestricted | — |
| `flake-detector.yml` | Flakes / ${{ matrix.os }} / report | `./tests/framework/test_runner.sh --jobs auto, several times, then python3 tools/ci/flake-report.py <logs>` | unrestricted | — |
| `fuzz.yml` | Fuzz / Replay corpus (${{ matrix.name }}) | `make fuzz` | unrestricted | — |
| `fuzz.yml` | Fuzz / Harness self-containment | `make fuzz FUZZTIME=60s` | unrestricted | — |
| `fuzz.yml` | Fuzz / ${{ matrix.harness }} | `make fuzz FUZZTIME=60s` | unrestricted | — |
| `go-tests.yml` | Go / ${{ matrix.module }} (go ${{ matrix.go }}) | `bash tools/ci/go-coverage.sh <module folder> cov.out -race, then python3 tools/ci/check-unrun-lines.py --go <module folder> cov.out, then in that folder go vet ./... && govulncheck ./...` | unrestricted | — |
| `go-tests.yml` | Go / ${{ matrix.dir }} / staticcheck + golangci-lint | `bash tools/ci/go-coverage.sh <module folder> cov.out -race, then python3 tools/ci/check-unrun-lines.py --go <module folder> cov.out, then in that folder go vet ./... && govulncheck ./...` | unrestricted | — |
| `go-tests.yml` | govulncheck / ${{ matrix.dir }} | `bash tools/ci/go-coverage.sh <module folder> cov.out -race, then python3 tools/ci/check-unrun-lines.py --go <module folder> cov.out, then in that folder go vet ./... && govulncheck ./...` | unrestricted | — |
| `install-fuzz.yml` | Fuzz / install.sh | `bash fuzz/install/fuzz_install.sh` | unrestricted | — |
| `install-fuzz.yml` | Open tracking issue on schedule failure | none: opens an issue when the scheduled run fails | unrestricted | — |
| `install-routes.yml` | Install routes / build | `bash tools/release/build-release.sh --version <version>` | reusable | — |
| `install-routes.yml` | Part ${{ matrix.part }} | `bash tools/release/pack-part.sh <part>, then bash tools/release/try-part.sh <part> dist/dot-<part>-*.tar.gz` | reusable | — |
| `install-routes.yml` | Install routes / Homebrew | `bash tests/unit/release/test_install_routes.sh` (the render and version-check helpers) | unrestricted | — |
| `install-routes.yml` | Install routes / upgrade, ${{ matrix.way }} on ${{ matrix.os }} | `bash tools/ci/drill-upgrade.sh --list` (the drill itself installs into $HOME: run it only on a disposable machine) | unrestricted | — |
| `install-routes.yml` | Install routes / Scoop | `bash tests/unit/release/test_install_routes.sh` (the render and version-check helpers) | unrestricted | — |
| `install-routes.yml` | Install routes / Nix | `nix flake check && nix build .#dot && ./result/bin/dot --version` | unrestricted | — |
| `install-routes.yml` | Install routes / npm | `npm pack, then npm install -g --prefix <scratch> on the tarball` | unrestricted | — |
| `install-routes.yml` | Install routes / Arch PKGBUILD | `bash tools/ci/build-aur-package.sh dot-<version>.tar.gz` (as root in an Arch container) | unrestricted | — |
| `install-routes.yml` | Install routes / for ${{ matrix.name }} | `bash tests/unit/release/test_install_routes.sh` (the render and version-check helpers) | unrestricted | — |
| `install-routes.yml` | Install routes / lint .deb and .rpm | `bash tests/unit/release/test_install_routes.sh` (the render and version-check helpers) | unrestricted | — |
| `install-routes.yml` | Install routes / ${{ matrix.name }} | `bash tools/ci/package-smoke.sh <package> <version>` (as root in a container of the system) | unrestricted | — |
| `install-routes.yml` | Install routes / packaging guide | `bash tools/ci/drill-packager.sh archive <version> dot-<version>.tar.gz` | unrestricted | — |
| `install-routes.yml` | Install routes / ${{ matrix.name }} | `bash tests/unit/release/test_install_routes.sh` (the render and version-check helpers) | unrestricted | — |
| `manual-publish.yml` | Validate Manual (fast — pandoc only) | `bash tools/docs/check-manual.sh && bash tools/docs/build-manual.sh` | unrestricted | — |
| `manual-publish.yml` | Build Manual (9 formats) | `bash tools/docs/check-manual.sh && bash tools/docs/build-manual.sh` | unrestricted | — |
| `manual-publish.yml` | Attach to Release | none: attaches the manual to a release | unrestricted | — |
| `mise-toolchain.yml` | Mise install / ${{ matrix.os }} | `mise install` | unrestricted | — |
| `mutation-nightly.yml` | Mutation / core scripts | `python3 tools/ci/mutation-test.py --full --min-score 90 $(grep -vE '^\s*(#\|$)' tools/ci/mutation-core.txt)` | unrestricted | — |
| `mutation-nightly.yml` | List the plugins and the areas | none: lists the plugins and areas for the jobs below | unrestricted | — |
| `mutation-nightly.yml` | Mutation / plugin ${{ matrix.plugin }} | `python3 tools/ci/mutation-test.py --full --min-score 80 --max-mutants 40 $(git ls-files 'plugins/<name>/*.sh')` | unrestricted | — |
| `mutation-nightly.yml` | Mutation / area ${{ matrix.area }} | `python3 tools/ci/mutation-test.py --full --min-score 80 --max-mutants 120 $(python3 tools/ci/mutation-schedule.py <area>)` | unrestricted | — |
| `nightly.yml` | Dependency Updates | `make test && make bench` | unrestricted | — |
| `nightly.yml` | Nightly / Test Suite | `make test && make bench` | reusable | — |
| `nightly.yml` | Extended OS Testing (${{ matrix.os }}) | `make test && make bench` | unrestricted | — |
| `nightly.yml` | Beta/Nightly Tools Test | `make test && make bench` | unrestricted | — |
| `nightly.yml` | Extended Security Scan | `make test && make bench` | unrestricted | — |
| `nightly.yml` | Performance Regression Tracking | `make test && make bench` | unrestricted | — |
| `nightly.yml` | Nightly Summary Report | none: aggregates the jobs above | unrestricted | — |
| `npm-publish.yml` | publish-npm | none: publishes on release | unrestricted | — |
| `npm-publish.yml` | publish-gpr | none: publishes on release | unrestricted | — |
| `pages.yml` | Build site (ssg + Opensource) | `make docs` | unrestricted | — |
| `pages.yml` | Deploy to Pages | none: deploys to GitHub Pages | unrestricted | — |
| `perf-baseline.yml` | Perf / Baseline | `bash plugins/doctor/libexec/perf.sh --json` | unrestricted | — |
| `perf-baseline.yml` | Perf / Targets / ${{ matrix.os }} | `bash plugins/doctor/libexec/perf.sh --json` | unrestricted | — |
| `policy-bundle-release.yml` | Package Policy Bundle | none: attests policy bundles, unless dry_run (bash tools/release/package-policy-bundles.sh builds them) | unrestricted | — |
| `policy-bundle-release.yml` | Attest Policy Bundle | none: attests policy bundles, unless dry_run (bash tools/release/package-policy-bundles.sh builds them) | unrestricted | — |
| `policy-bundle-release.yml` | Policy Bundle Release Summary | none: attests policy bundles, unless dry_run (bash tools/release/package-policy-bundles.sh builds them) | unrestricted | — |
| `pre-commit.yml` | Pre-Commit | `pre-commit run --all-files --config config/pre-commit-config.yaml` | unrestricted | — |
| `regression-trace-audit.yml` | audit | `bash tools/ci/check-regression-traceability.sh` | unrestricted | — |
| `release-attestation-check.yml` | Verify the latest release | `bash tools/release/verify-release.sh v<version>` | unrestricted | — |
| `release-attestation-check.yml` | Verify the family is released at one version | `python3 tools/release/check-family.py` | unrestricted | — |
| `release-build.yml` | Build the CLI archives, .deb and .rpm | `bash tools/release/build-release.sh --version <version>` | unrestricted | — |
| `release-build.yml` | Compile the helpers / ${{ matrix.part }} | `bash tools/release/build-go-helpers.sh --version <version> --targets <list>` | unrestricted | — |
| `release-build.yml` | Join the helpers' archives | `bash tools/release/build-go-helpers.sh --version <version> --checksums` | unrestricted | — |
| `release-build.yml` | Build the CLI again elsewhere and compare | `bash tools/ci/compare-release-builds.sh <first> <second>` (after two builds) | unrestricted | — |
| `release-build.yml` | Compile the helpers again and compare / ${{ matrix.part }} | `bash tools/ci/compare-release-builds.sh <first> <second>` (after two builds) | unrestricted | — |
| `release-build.yml` | Run the helpers / ${{ matrix.platform }} | `bash tools/ci/run-go-helpers.sh dot-helpers-<version>-<os>-<arch>.tar.gz <version>` | unrestricted | — |
| `release-distribute-aur.yml` | Distribute AUR Package | none: publishes to the AUR on release | allow-listed | `AUR_SSH_KEY` |
| `release-distribute-homebrew.yml` | Distribute Homebrew Formula | none: opens the tap pull request on release | allow-listed | `TAP_PUSH_TOKEN` |
| `release-distribute-scoop.yml` | Distribute Scoop Manifest | none: updates the bucket on release | allow-listed | `TAP_PUSH_TOKEN` |
| `release-install-smoke.yml` | Clean install / ${{ matrix.os }} | `bash tests/unit/release/test_install_tree.sh` (stages an archive, runs tools/ci/install-smoke.sh) | unrestricted | — |
| `release-install-smoke.yml` | Clean install / alpine-3.22 | `bash tests/unit/release/test_install_tree.sh` (stages an archive, runs tools/ci/install-smoke.sh) | unrestricted | — |
| `release-notes-audit.yml` | Release notes | `python3 tools/ci/check-release-notes.py <tag>` (add --fix to correct the Checksums section) | allow-listed | — |
| `release-package-dot.yml` | Check that a release is built from its tag | none: signs and publishes what release-build.yml builds (dry_run publishes nothing) | unrestricted | — |
| `release-package-dot.yml` | Build, compare and try | none: signs and publishes what release-build.yml builds (dry_run publishes nothing) | reusable | — |
| `release-package-dot.yml` | Sign and publish the CLI archives, .deb and .rpm | none: signs and publishes what release-build.yml builds (dry_run publishes nothing) | unrestricted | — |
| `release-package-dot.yml` | Sign and publish the compiled helpers (P1.11) | none: signs and publishes what release-build.yml builds (dry_run publishes nothing) | unrestricted | — |
| `reliability-gate.yml` | Reliability / ${{ matrix.os }} | `bash scripts/qa/reliability-audit.sh --with-integration` | unrestricted | — |
| `reliability-gate.yml` | Reliability / second half / ${{ matrix.os }} | `bash scripts/qa/reliability-audit.sh --half 2` | unrestricted | — |
| `reliability-gate.yml` | Examples Contract | `make examples` | unrestricted | — |
| `reliability-gate.yml` | Feature Matrix | `bash scripts/qa/check-feature-matrix.sh, then python3 tools/ci/feature-matrix.py --pairwise --strict` | unrestricted | — |
| `reliability-gate.yml` | WSL Contract | `bash scripts/qa/wsl-contract.sh` | unrestricted | — |
| `reliability-gate.yml` | PowerShell Contract | `pwsh scripts/qa/powershell-contract.ps1` | unrestricted | — |
| `reliability-gate.yml` | Reliability Summary | none: aggregates the jobs above | unrestricted | — |
| `reusable-copyright-lint.yml` | Copyright Headers | `make lint-copyright` | unrestricted | — |
| `reusable-lua-lint.yml` | Lua Lint | `luacheck . && stylua --check .` | unrestricted | — |
| `reusable-nix-lint.yml` | Nix Lint | `nix flake check` (root and nix/) | unrestricted | — |
| `reusable-part-check.yml` | Pack / ${{ matrix.time }} | `bash tools/release/pack-part.sh <part>, then bash tools/release/try-part.sh <part> dist/dot-<part>-*.tar.gz` | unrestricted | — |
| `reusable-part-check.yml` | Both are equal | `bash tools/release/pack-part.sh <part>, then bash tools/release/try-part.sh <part> dist/dot-<part>-*.tar.gz` | unrestricted | — |
| `reusable-part-check.yml` | Try / ${{ matrix.runner }} | `bash tools/release/pack-part.sh <part>, then bash tools/release/try-part.sh <part> dist/dot-<part>-*.tar.gz` | unrestricted | — |
| `reusable-part-release.yml` | Check | none: signs and drafts the release of a part, from a tag of its repository | reusable | — |
| `reusable-part-release.yml` | Draft for the owner | none: signs and drafts the release of a part, from a tag of its repository | unrestricted | — |
| `reusable-secrets-scan.yml` | Secrets Scan | `gitleaks detect --config config/gitleaks.toml` | unrestricted | — |
| `reusable-security-baseline.yml` | Security Baseline | `make sbom` | allow-listed | — |
| `reusable-shell-lint.yml` | Shell Lint | `make lint-shell` | unrestricted | — |
| `reusable-test-suite.yml` | Test Suite | `RUN_INTEGRATION=1 ./tests/framework/test_runner.sh --jobs auto` | unrestricted | — |
| `rust-helpers.yml` | ${{ matrix.crate }} / Rust ${{ matrix.toolchain }} / ${{ matrix.os }} | `cd defaults/dot_local/share/<dot-ui or dot-ai> && cargo test --locked` | unrestricted | — |
| `rust-helpers.yml` | ${{ matrix.crate }} / coverage >= 99.5% | `cd defaults/dot_local/share/<dot-ui or dot-ai> && cargo llvm-cov --fail-under-lines 99.5` | unrestricted | — |
| `rust-helpers.yml` | ${{ matrix.crate }} / each feature within its time | `cd defaults/dot_local/share/<dot-ui or dot-ai> && cargo bench` | unrestricted | — |
| `rust-helpers.yml` | dot-ai / fuzz / ${{ matrix.target }} | `cd defaults/dot_local/share/dot-ai && cargo +nightly fuzz run <target> -- -max_total_time=60` | unrestricted | — |
| `rust.yml` | Test / ${{ matrix.toolchain }} / ${{ matrix.os }} | `cd lib/wasm-tools && cargo test` | unrestricted | — |
| `rust.yml` | WebAssembly / wasm32-wasip1 under wasmtime | `cd lib/wasm-tools && cargo build --target wasm32-wasip1` | unrestricted | — |
| `rust.yml` | Lint / rustfmt | `cd lib/wasm-tools && cargo fmt --check` | unrestricted | — |
| `rust.yml` | Lint / clippy (pedantic) | `cd lib/wasm-tools && cargo clippy --all-targets` | unrestricted | — |
| `rust.yml` | Docs / rustdoc -D warnings | `cd lib/wasm-tools && cargo doc --no-deps` | unrestricted | — |
| `rust.yml` | Coverage / llvm-cov >= 98% | `cd lib/wasm-tools && cargo test` | unrestricted | — |
| `rust.yml` | Miri / nightly | `cd lib/wasm-tools && cargo test` | unrestricted | — |
| `rust.yml` | Fuzz / ${{ matrix.target }} | `cd lib/wasm-tools && cargo test` | unrestricted | — |
| `rust.yml` | Bench / criterion smoke | `cd lib/wasm-tools && cargo test` | unrestricted | — |
| `rust.yml` | Examples / run all | `cd lib/wasm-tools && cargo test` | unrestricted | — |
| `rust.yml` | Supply chain / cargo-deny | `cd lib/wasm-tools && cargo deny check` | unrestricted | — |
| `rust.yml` | Supply chain / cargo-audit | `cd lib/wasm-tools && cargo audit` | unrestricted | — |
| `sbom-diff.yml` | SBOM / Diff | `make sbom && grype sbom:build/sbom.cyclonedx.json` | unrestricted | — |
| `sbom-diff.yml` | SBOM / CVE Scan | `make sbom && grype sbom:build/sbom.cyclonedx.json` | unrestricted | — |
| `scorecard.yml` | Scorecard / Analysis | `scorecard --local .` (needs the OpenSSF binary) | unrestricted | `SCORECARD_TOKEN` |
| `scorecard.yml` | Scorecard / Regression Tracker | none: compares the result with the last snapshot | unrestricted | — |
| `security-enhanced.yml` | Security / Secrets Detection | `detect-secrets scan --baseline .secrets.baseline` | reusable | — |
| `security-enhanced.yml` | Security / TruffleHog OSS | `trufflehog filesystem .` | unrestricted | — |
| `security-enhanced.yml` | Security / Dependencies | `python3 tools/ci/check-dependency-baseline.py && python3 tools/ci/check-rust-supply-chain.py && python3 tools/ci/check-osv-lockfiles.py` | unrestricted | — |
| `security-enhanced.yml` | Security / Infrastructure | `checkov -d . --framework dockerfile,yaml,secrets --skip-path fuzz/oss-fuzz/` | unrestricted | — |
| `security-enhanced.yml` | Security / Container | `detect-secrets scan --baseline .secrets.baseline` | unrestricted | — |
| `security-enhanced.yml` | Security / Policy Enforcement | `bash plugins/security/libexec/enforce-policies.sh` | reusable | — |
| `security-enhanced.yml` | Security / Attestation | `detect-secrets scan --baseline .secrets.baseline` | unrestricted | — |
| `security-enhanced.yml` | Security Summary | none: aggregates the jobs above | unrestricted | — |
| `security-release.yml` | Release / SBOM | none: SBOM, signatures and provenance for a release | unrestricted | — |
| `security-release.yml` | Release / Signed Asset Manifest | none: SBOM, signatures and provenance for a release | unrestricted | — |
| `security-release.yml` | Release / SLSA Provenance | none: SBOM, signatures and provenance for a release | reusable | — |
| `security-release.yml` | Release / Verify Integrity | none: SBOM, signatures and provenance for a release | unrestricted | — |
| `sync-versions.yml` | Verify Version Sync | `./scripts/version-sync.sh --verify` | allow-listed | — |
| `sync-versions.yml` | Verify Version Sync (Protected Branch) | `./scripts/version-sync.sh --verify` | allow-listed | — |
| `sync-versions.yml` | Sync Version Numbers | `./scripts/version-sync.sh --verify` | allow-listed | — |
| `theme-contracts.yml` | Theme renders / ${{ matrix.os }} | `bash tests/unit/theme/test_render_goldens.sh && python3 plugins/theme/libexec/check-render-goldens.py` | unrestricted | — |
| `update-deps.yml` | Update Dependencies | none: scheduled dependency update | unrestricted | — |
| `update-deps.yml` | Update Neovim Plugins | none: scheduled dependency update | unrestricted | — |
| `verify-gpg-wkd.yml` | Verify in-repo ↔ WKD fingerprint | `bash scripts/security/check-disclosure-key-expiry.sh` | unrestricted | — |
| `verify-tag-signature.yml` | Signed annotated tag | `git -c gpg.ssh.allowedSignersFile=KEYS.asc tag -v <tag>` | allow-listed | — |

<!-- END GENERATED -->

### Release-only (not reproducible on a branch)

`release-package-dot.yml`, `release-distribute-{aur,homebrew,scoop}.yml`,
`release-install-smoke.yml`, `release-attestation-check.yml`,
`security-release.yml`, `npm-publish.yml`, `policy-bundle-release.yml`.

Every one of these has a `workflow_dispatch` trigger, and
`release-package-dot.yml` has a **`dry_run` input** that builds,
checksums, SBOMs and signs without publishing anything — use it
before the first run of any new release machinery. Its build,
`release-build.yml`, also runs on every release pull request. The
install contract itself *is* locally reproducible:

```bash
make DESTDIR=/tmp/stage install
make DESTDIR=/tmp/stage installcheck
make DESTDIR=/tmp/stage uninstall
```

### Maintenance-only

`update-deps.yml` and `drift-detection.yml` — scheduled housekeeping with
no local equivalent worth running by hand.

Same-repository reusable workflows use `./.github/workflows/...`, so a pull
request executes the reusable definition from its own commit and no pin-bump
workflow is needed. External actions and reusable workflows remain SHA-pinned.

---

## Generated artefacts

These are generated from the plugin manifests
(`plugins/<domain>/dot-plugin.toml`, through the command table) and
gated against drift. Never hand-edit the outputs:

| Output | Generator | Gate |
|---|---|---|
| `lib/dot/data/commands.txt`, `lib/dot/data/commands.json`, `plugins/<domain>/commands.txt` | `tools/ci/cli_command_table.py` | `core-contracts.yml` (`tools/ci/check-cli-contract.py`) |
| `docs/manual/command-index.md` | `tools/docs/generate-command-index.sh` | `doc-drift.yml` |
| `examples/command-reference.txt` | `tools/docs/generate-command-reference.sh` | `doc-drift.yml` |
| `share/powershell/DotCommands.psm1` | `tools/docs/gen_cmdlets.py` | `doc-drift.yml` |
| `proofs/Dotfiles/Table.lean` | `tools/ci/gen_proof_table.py` | `ci-enforced.yml` (`make proofs`) |
| `proofs/vectors/*.tsv` | `make proofs` | `ci-enforced.yml` (`make proofs`) |
| `AGENTS.md` and the per-harness stubs | `dot agent context apply` (from `CLAUDE.md`) | `dot agent context check` |

```bash
make generate     # regenerate everything
make check-drift  # fail if anything is stale (what CI does)
```

The man pages, `dot.1` and one `dot-<domain>.1dot` per domain, are build
products and are not committed (git ignores them).
`tools/docs/generate-manpage.sh` writes them from the command table
(prose in `tools/docs/man/dot.1.in`): `make man` into `share/man/man1`,
`make -f GNUmakefile` into `build/`, the release tarball
(`tools/release/stage-dot.sh`) into the archive, and `chezmoi apply`
into `~/.local/share/man/man1`
(`defaults/run_onchange_after_36-dot-manpages.sh.tmpl`, rerun when an
input changes). `doc-drift.yml` generates them and fails on a groff
warning.

The shell completions for bash, zsh, fish, nushell and PowerShell are
build products too (`share/completions/` is ignored).
`tools/docs/generate-completions.sh` writes all five from the command
table: `make completions` into `share/completions/<shell>/`, the release
tarball into the archive (and the bash, zsh and fish ones where an FHS
install puts them), and `chezmoi apply` where each shell looks
(`defaults/run_onchange_after_37-dot-completions.sh.tmpl`, rerun when an
input changes). PowerShell reads its own copy at the first Tab after `dot`
and regenerates it first when the command table is newer
(`scripts/dot/powershell/DotCompletion.ps1`), which is also how Windows gets
it. `dot cli completion show <shell>` generates
in a checkout and prints the staged copy in a packaged tree.
`doc-drift.yml` generates all five and checks the bash, zsh and
PowerShell ones parse. A packaged install can never ship a page or a
completion that drifted from the CLI.

---

## Fuzzing

Native Go fuzz harnesses ship under
[`fuzz/`](fuzz/) for the
user-input surfaces that were ported out of the shell so they could
be fuzzed at all, among them `FuzzValidateName` (the name validator
behind `lib/dot/utils.sh`) and `FuzzInitURLResolver` (the URL
resolver behind `dot config init`); the three Go satellites carry
their own in-module harnesses. A shell harness,
[`fuzz/install/fuzz_install.sh`](fuzz/install/fuzz_install.sh), drives
`install.sh` itself with unknown flags, garbage positionals, symlink
loops in `$HOME`, an empty `PATH`, 4 KB arguments, and NUL bytes in
the environment, and asserts every case exits cleanly or fails fast
but never hangs. It has already found two real bugs (a missing `-h`
alias; unknown positionals triggering a 30 s network fetch).

- [`fuzz.yml`](.github/workflows/fuzz.yml) runs each Go harness for
  60 s on every push to `main` and on every PR touching the parsing
  surfaces. Go replays the committed seed corpus under
  `testdata/fuzz/` before exploring, so a fixed crash cannot
  silently return.
- [`cflite_pr.yml`](.github/workflows/cflite_pr.yml) builds the
  ClusterFuzzLite fuzzers (AddressSanitizer) on PRs touching the
  harnesses or [`.clusterfuzzlite/`](.clusterfuzzlite/build.sh), so the
  build OSS-Fuzz runs cannot break unseen; the fuzzing itself runs in
  `fuzz.yml`.
- [`install-fuzz.yml`](.github/workflows/install-fuzz.yml) runs the
  `install.sh` harness weekly on Ubuntu and macOS, and on every PR
  touching `install.sh`; a scheduled failure opens a tracking issue.
- **OSS-Fuzz:** the project definition is ready in
  [`fuzz/oss-fuzz/`](fuzz/oss-fuzz/project.yaml)
  (libFuzzer, ASan + UBSan, x86_64); the upstream submission to
  `google/oss-fuzz` has not been filed yet.

```bash
cd fuzz
go test -run TestNothing -fuzz='^FuzzValidateName$' -fuzztime=60s ./...
go test -run TestNothing -fuzz='^FuzzInitURLResolver$' -fuzztime=60s ./...
```

The harness layout and the OSS-Fuzz submission steps are in
[`docs/security/FUZZING.md`](docs/security/FUZZING.md); the shared
corpus lives beside the harnesses under
[`fuzz/testdata/`](fuzz/testdata/).

## Hardening gates

- **ShellCheck at severity `error` is a hard gate** on every push
  (`reusable-shell-lint.yml`, `fail_on_shellcheck: true`), with
  `shfmt` formatting checked alongside; the same hooks run in
  pre-commit. Fish and Nushell configs have their own lint jobs.
- **Coverage by `xtrace`, not kcov.** `tools/ci/run-coverage.sh`
  turns on `set -x` through `BASH_ENV` in every bash process the
  suite spawns and aggregates the lines that executed. The floor is
  **98%** (96% for behavioural tests alone); the measured history is in the
  workflow file. A separate 100% *module-mapping* floor
  (`tests/framework/module_coverage.sh`) fails the build when an
  executable module has no test file at all.
- **Reliability Gate** runs the audit on `ubuntu-latest`,
  `macos-latest`, and `macos-15` (both Apple Silicon), then the
  examples contract, the WSL contract, and the PowerShell contract
  ([`docs/operations/RELIABILITY.md`](docs/operations/RELIABILITY.md)).
- **Cross-platform portability scan** rejects GNU-only `sed`,
  `grep`, and `date` idioms and runs the critical scripts on each OS
  ([`cross-platform-test.yml`](.github/workflows/cross-platform-test.yml)).
- **Generators cannot drift:** the command index is regenerated
  from the plugin manifests (through the command table) and diffed;
  every version surface (among them `package.json`, `bin/dot`,
  `lib/dot/bento.sh`, the README's install snippet, `CLAUDE.md` and
  [`AGENTS.md`](AGENTS.md)) is checked against
  `.chezmoidata.toml`; `.chezmoidata.toml` itself is validated
  against its JSON Schema. `dot agent context check` does the same for the
  AI-harness stubs locally.
- **Golden snapshots** pin the user-facing text of `dot --help`,
  `dot version`, `dot doctor`, `dot doctor perf show`, and `dot doctor status` after
  scrubbing paths, timings, and colours.

## CI workflows

| Workflow | Trigger | Purpose |
| :--- | :--- | :--- |
| `ci.yml` | push, PR, schedule | Shell / Lua / Fish / Nushell / copyright lint, chezmoidata schema, secrets scan, dependency audit, TruffleHog, SBOM + Grype, link check, tests on Linux, macOS, Windows, Docker |
| `ci-enforced.yml` | push, PR | The stricter enforced gate reusing the shared lint and test-suite workflows |
| `reliability-gate.yml` | push, PR | Reliability audit on three runners + examples, WSL, PowerShell contracts |
| `coverage.yml` | push, PR | xtrace line coverage with the 98% floor and delta gate |
| `cross-platform-test.yml` | push, PR | Portability scan and runtime checks per OS |
| `dot-cli-bench.yml` / `perf-baseline.yml` | push, PR / weekly + `feat/**` | Cold-start budget; shell-startup baseline and regression issues |
| `fuzz.yml` / `cflite_pr.yml` / `install-fuzz.yml` | push, PR / PR / weekly + PR | Go harnesses; ClusterFuzzLite; `install.sh` fuzz |
| `doc-drift.yml` | push, PR | Command index and version-consistency generators |
| `dco.yml` / `verify-tag-signature.yml` | PR / tag | DCO trailer, signed annotated tags |
| `scorecard.yml` / `codeql.yml` / `dependency-review.yml` / `security-enhanced.yml` / `deps-dev-validation.yml` | weekly / push, PR | OpenSSF Scorecard, CodeQL, dependency review (`fail-on-severity: high`), Checkov, deps.dev validation |
| `release-package-dot.yml` / `security-release.yml` | release | `dot-<v>.tar.gz` + `.zip` with SLSA provenance; SPDX SBOM, Cosign signature, unified `ALL_SHA256SUMS` manifest |
| `release-install-smoke.yml` / `release-distribute-*.yml` | release | Clean-install smoke on Ubuntu + macOS; Homebrew, Scoop, AUR fan-out |
| `npm-publish.yml` / `manual-publish.yml` / `pages.yml` | release, push | npm via OIDC trusted publishing; the manual in nine formats; the site |

The cadence and the composite actions are documented in
[`docs/operations/CI_CADENCE.md`](docs/operations/CI_CADENCE.md) and
[`docs/operations/CI_COMPOSITES.md`](docs/operations/CI_COMPOSITES.md).

## The release model

Versioning is SemVer-shaped (`0.2.PATCH` during 0.x), with a single
source of truth: `dotfiles_version` in `defaults/.chezmoidata.toml`.
Every human-visible version surface is checked against it by
`scripts/verify-release-versions` on every push to `main`.

`scripts/version-sync.sh` moves every reference to the release in the
docs and scripts it scans. A line that names an older release on purpose
(the version something shipped in, a pinned example tag, a third-party
tool's version) ends in a `version-sync:keep` comment
(`<!-- version-sync:keep -->` in Markdown prose, `# version-sync:keep` in
a shell block): the sync leaves that line alone and `--verify` does not
count it. Whole files are excluded only when they are history throughout
(`CHANGELOG.md`, the scorecard log, `docs/operations/`).

The stability axis and deprecation window are stated in the README;
the short version is that the `dot` CLI's *output* is part of the
contract, not just its flags.

```bash
# 1. Bump the manifest, then propagate. NEW is the version you are
#    releasing, e.g. NEW=0.2.520
$EDITOR defaults/.chezmoidata.toml
./scripts/version-sync.sh
bash scripts/verify-release-versions

# 2. Update CHANGELOG.md (Keep-a-Changelog; heading per release).

# 3. Prove it green.
make check

# 4. Tag — signed, annotated. Unsigned tags are rejected by CI.
git tag -s "v$NEW" -m "dotfiles v$NEW"

# 5. The release pull request already built and installed everything
#    ("Release rehearsal", under Merge Gate). To rehearse the signing too,
#    BEFORE pushing the tag:
gh workflow run release-package-dot.yml -f release_tag="v$NEW" -f dry_run=true

# 6. Push.
git push origin "v$NEW"
```

What happens then, in order: `release-package-dot.yml` builds the
deterministic tarball + zip, SHA256SUMS, a CycloneDX SBOM and a
sigstore bundle, and attaches SLSA build provenance;
`security-release.yml` adds the SPDX SBOM, the signed unified
`ALL_SHA256SUMS` manifest and SLSA provenance;
`release-distribute-*.yml` bump Homebrew, Scoop and AUR;
`release-install-smoke.yml` proves a clean install on Ubuntu, macOS and
Alpine, and that `make install` placed exactly the paths in
[`tests/fixtures/install-tree.txt`](tests/fixtures/install-tree.txt)
(`tools/ci/install-smoke.sh`, `tools/ci/check-install-tree.sh`), and
that `make uninstall` leaves no file behind; a checkout's `make install`
and `make uninstall` run the same archive Makefile, so both trees match.
Full diagram: [`docs/operations/RELEASE_PIPELINE.md`](docs/operations/RELEASE_PIPELINE.md).
Consumer-side verification: [`pkg/VERIFY.md`](pkg/VERIFY.md).
