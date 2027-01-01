---
render_with_liquid: false
---

# Performance — Budgets, Baselines, Regression Detection

This page documents the per-shell startup budget, the baseline
lifecycle, and the regression-alert pipeline. Managed under
[#863](https://github.com/sebastienrousseau/dotfiles/issues/863).

## Targets

| Shell | Target (median ms) | Override env var |
|---|---|---|
| **zsh** | 250 | `DOTFILES_PERF_TARGET_ZSH_MS` |
| **bash** | 60 | `DOTFILES_PERF_TARGET_BASH_MS` |
| **fish** | 200 | `DOTFILES_PERF_TARGET_FISH_MS` |
| **nu** | 500 | `DOTFILES_PERF_TARGET_NU_MS` |
| **pwsh** | 600 | `DOTFILES_PERF_TARGET_PWSH_MS` |

`dot doctor perf show` measures every installed shell and flags any whose median
exceeds its target. The numbers come from
[`plugins/doctor/libexec/perf.sh`](https://github.com/sebastienrousseau/dotfiles/blob/main/plugins/doctor/libexec/perf.sh) —
warm-up + 3 runs by default.

## The baseline

`$XDG_CACHE_HOME/dotfiles/perf-baseline.json` records the per-shell
medians at a known-good point in time. The file is a JSON object:

```json
{
  "recorded_at": "2026-05-13T00:00:00Z",
  "regression_pct": 10,
  "shells": {
    "zsh": 41,
    "bash": 28,
    "fish": 190
  }
}
```

### Recording a baseline

```bash
dot doctor perf show --baseline                 # all installed shells
dot doctor perf show --baseline --shell zsh     # just one shell
```

Do this after:

- A fresh chezmoi apply on a new machine.
- Any deliberate startup-cost change (deferred-load PRs, new plugin).
- A `mise install` that bumps a hot-path tool's version.

### Regression detection

Every subsequent `dot doctor perf show` invocation compares the current
measurement against the baseline. When any shell exceeds the
baseline by more than `DOTFILES_PERF_REGRESSION_PCT` (default 10%),
the run reports under a "Baseline regressions" section. JSON output
includes a `regressions: [...]` array and a `regression_count`
counter so dashboards can alert.

```bash
dot doctor perf show                            # warns on regression
dot doctor perf show --no-baseline-check        # skip the comparison entirely
DOTFILES_PERF_REGRESSION_PCT=5 dot doctor perf show   # tighter threshold
```

## Per-tool timings

`_cached_eval` (the zsh/fish primitive that caches expensive tool
init like `starship init zsh`) writes one JSONL row per call to
`$XDG_STATE_HOME/dot/shell/eval-timings.jsonl` when
`EVALCACHE_TIMING=1` is set in the environment. Aggregating that log
gives a per-tool breakdown of where startup time goes.

```bash
EVALCACHE_TIMING=1 zsh -i -c exit    # generate data
dot doctor perf show --by-tool                   # see the aggregation
dot doctor perf show --reset                     # clear the log
```

The aggregator reports `count / total / mean / p50 / p95 / p99`
per `_cached_eval` label. P95 + P99 surface the tail-latency cases
that mean alone misses (e.g. a cache miss after a tool upgrade
spiking from 5ms steady-state to 200ms once).

## `dot doctor` Performance section

`dot doctor` surfaces (when each data source is available):

- Whether `_cached_eval`'s on-disk tool caches are fresh vs stale
  for mise, starship, zoxide, atuin, fzf, direnv.
- Any installed slow-init tools NOT yet wrapped in `_cached_eval`
  (nvm, fnm, pyenv, pnpm, …).
- Hyperfine-measured startup latency vs target.
- Baseline age + top-3 slowest tools from the EVALCACHE_TIMING log.

## CI workflow

[`.github/workflows/perf-baseline.yml`](https://github.com/sebastienrousseau/dotfiles/blob/main/.github/workflows/perf-baseline.yml)
runs weekly on Sunday at 03:00 UTC on `ubuntu-latest`. It:

1. Finds the commit of the last recorded weekly run and its artifact.
2. Records `dot doctor perf show --json` for the freshly-applied dotfiles.
3. Applies that commit and the current one to separate homes and times each
   shell alternately on the same runner
   ([`tools/ci/perf-ab-shells.sh`](https://github.com/sebastienrousseau/dotfiles/blob/main/tools/ci/perf-ab-shells.sh)).
   It opens (or comments on) a tracking issue if a shell is over 10% and
   3 ms slower with separate 95% confidence intervals.
4. Counts instructions and peak memory of `dot` in both trees
   ([`tools/ci/perf-cost-ab.py`](https://github.com/sebastienrousseau/dotfiles/blob/main/tools/ci/perf-cost-ab.py)),
   which do not depend on the runner's load, and fails over 5%.
5. Uploads the new measurement as the next week's restore source.

A pull request runs the same comparison for zsh, bash, fish and PowerShell
against `main`, and fails when a shell is over 15% and 10 ms slower with
separate intervals.

Its `targets` job runs on Linux and macOS with starship, mise, direnv, zoxide,
fzf and atuin installed, and fails above the targets in
[`PERFORMANCE_BUDGETS.md`](PERFORMANCE_BUDGETS.md). Each figure is the median of
30 runs with its 95% interval; the last twelve weekly runs of each system are in
the job summary.

zsh-bench's command lag is Enter on an empty line, pressed again and again.
There the background prompt keeps an answer that is already on its way, so the
figure leaves out two process starts that follow a real command, about 2 ms.

To compare with another commit, for example to bisect a regression:
`gh workflow run perf-baseline.yml --ref <branch> -f base=<full sha>`.

Pull requests and `feat/**` pushes run the same comparison for zsh against
`origin/main`, and fail over 15% and 10 ms. Timings from two runs are never
compared with each other for this: runners with the same image differ in
speed by more than the threshold. Per-developer baselines live on each
developer's box and aren't synced.

## Adjusting the budget

Per-shell targets live in
[`plugins/doctor/libexec/perf.sh`](https://github.com/sebastienrousseau/dotfiles/blob/main/plugins/doctor/libexec/perf.sh)
under `shell_target_for()`. Bumping a target should always come with:

- A commit-message rationale explaining why slower is acceptable
  (e.g. "added a required Carapace completion at startup").
- A new baseline recording (`dot doctor perf show --baseline`).
- A note here under "Targets" with the new value.

## References

- [`plugins/doctor/libexec/perf.sh`](https://github.com/sebastienrousseau/dotfiles/blob/main/plugins/doctor/libexec/perf.sh)
- [`tests/unit/diagnostics/test_perf_percentiles.sh`](https://github.com/sebastienrousseau/dotfiles/blob/main/tests/unit/diagnostics/test_perf_percentiles.sh) — percentile math contract
- [`.github/workflows/perf-baseline.yml`](https://github.com/sebastienrousseau/dotfiles/blob/main/.github/workflows/perf-baseline.yml)
- ADR-002 (Shell Performance Optimization)
- Issue [#863](https://github.com/sebastienrousseau/dotfiles/issues/863)
