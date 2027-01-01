---
render_with_liquid: false
---

<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Benchmarks

The two that a user feels most are below, each with its method. The budgets of
the other commands and of the gates are in
[`PERFORMANCE_BUDGETS.md`](operations/PERFORMANCE_BUDGETS.md).

**`dot` cold start** — `tools/ci/dot-cli-startup-bench.sh` runs
`dot version` twice untimed, then eleven times under a clean `env -i`
shell, and gates on the fastest run: a slower dispatcher is slower on
every run, while noise on a shared runner only adds time. The median
is printed for reference. [`dot-cli-bench.yml`](https://github.com/sebastienrousseau/dotfiles/blob/main/.github/workflows/dot-cli-bench.yml)
fails the build above the budget on every push and PR touching
`bin/dot`, `lib/dot/` or `plugins/`.

| Runner | Budget (fastest of 11) | Observed |
|---|---:|---:|
| Linux (`ubuntu-latest`) | 150 ms | printed by each run |
| macOS | 200 ms | printed by each run |
| Local macOS (MacBook Neo), bash 5.3 | — | **23-24 ms** (2026-12-18) |

**Interactive shell startup** — `dot doctor perf show` (backed by
`plugins/doctor/libexec/perf.sh`, `hyperfine`-style warm-up plus three
runs, median) measures every installed shell against a per-shell
target, compares with a recorded baseline in
`~/.cache/dotfiles/perf-baseline.json`, and flags any shell more
than 10% slower. [`perf-baseline.yml`](https://github.com/sebastienrousseau/dotfiles/blob/main/.github/workflows/perf-baseline.yml)
records the reference weekly on Ubuntu and runs a same-runner
interleaved A/B gate (`tools/ci/perf-ab.py`) against `origin/main` on
PRs and `feat/**` pushes.

| Shell | Target (median) | Override |
|---|---:|---|
| zsh | 250 ms | `DOTFILES_PERF_TARGET_ZSH_MS` |
| bash | 60 ms | `DOTFILES_PERF_TARGET_BASH_MS` |
| fish | 200 ms | `DOTFILES_PERF_TARGET_FISH_MS` |
| nushell | 500 ms | `DOTFILES_PERF_TARGET_NU_MS` |
| PowerShell | 600 ms | `DOTFILES_PERF_TARGET_PWSH_MS` |

Measured deltas that shipped with their method in `CHANGELOG.md`:
fish startup **217 ms → 119 ms** by emitting the alias bridge as
`abbr` instead of `alias` (#963); ~140 ms saved per fish start by
shadowing Homebrew's eager `direnv` / `mise` `vendor_conf.d` hooks;
20–50 ms saved per tool by `_cached_eval`
([`docs/ARCHITECTURE.md`](ARCHITECTURE.md)).
The original threshold and the `hyperfine --warmup 3 --runs 10
"zsh -i -c exit"` recipe are in
[ADR-002](adr/ADR-002-shell-performance.md).

Numbers on your own machine:

```bash
dot doctor perf show              # every installed shell vs its target
dot doctor perf show --baseline   # record this machine's known-good point
dot doctor perf measure           # per-component startup profile
dot doctor perf --ready           # time to heavy-layer readiness
```

Budgets, baseline lifecycle, and the regression-issue pipeline are
documented in
[`docs/operations/PERFORMANCE.md`](operations/PERFORMANCE.md);
the harnesses are
[`tools/ci/dot-cli-startup-bench.sh`](https://github.com/sebastienrousseau/dotfiles/blob/main/tools/ci/dot-cli-startup-bench.sh)
and [`benches/`](https://github.com/sebastienrousseau/dotfiles/tree/main/benches/).
