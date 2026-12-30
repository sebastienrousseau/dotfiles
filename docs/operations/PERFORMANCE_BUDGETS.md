---
render_with_liquid: false
---

# Performance Budgets

Every operation this repo owns falls into one of the tiers below. INSTANT, FAST, MEDIUM and GATES have **hard budgets** enforced by `benches/test_perf_budgets.sh`: if a change pushes an operation past its budget's headroom, CI fails. ACCEPTED-SLOW and OUT-OF-SCOPE operations are documented, not gated per run.

## The tiers

| Tier | Budget | What belongs here |
|---|---|---|
| **INSTANT** | ≤ **500ms** | Anything a human sees at a shell prompt |
| **FAST** | ≤ **2000ms** | Heavier gates + sandboxed CLI reads |
| **MEDIUM** | ≤ **5000ms** | Full diagnostic runs |
| **GATES** | 2× the slowest platform's median | CI quality gates and test suites (see below) |
| **ACCEPTED-SLOW** | documented | Multi-second ops that are legitimately slow (see below) |
| **OUT-OF-SCOPE** | not gated | Multi-minute ops we don't gate per-run |

## What a person waits for

Held on Linux and macOS by the `targets` job of `perf-baseline.yml`, with the
tools these dotfiles install on `PATH`:

| Operation | Target |
|---|---:|
| First prompt of a new zsh | 50 ms |
| Prompt after a command | 10 ms |
| `dot --version` | 10 ms |

These are the reference machine's. On a runner where starting a process takes
longer, the job allows as many times more ([the runner factor](#runner-calibration)):
the same commit measured 13 ms on one of GitHub's Macs and 32 ms on another.

starship and mise run in the background and complete the prompt when they
answer (`defaults/dot_config/zsh/rc.d/25-async-prompt.zsh`). A command typed
before mise has answered waits for it. `DOTFILES_PROMPT_ASYNC=0` turns this off.

The same job starts bash, fish, Nushell and PowerShell, each with its profile,
and holds them to the targets of [Performance](PERFORMANCE.md#targets), scaled
in the same way. The run's summary lists the median of each shell, in time or
not, and next to it the start of PowerShell without our profile
(`pwsh -NoProfile`): the difference is what the profile costs.

## Every command

`benches/run-cases.txt` lists every `dot` command, with the exit status it must
end with and its budget in milliseconds on Linux and on macOS, or the reason
why it is not timed. `tests/regression/test_bench_cases.sh` fails when a
command has neither. One row, `help:*`, is the budget of `--help`, which is timed for every
command. `benches/dot_command_bench.sh --full` runs the list, and the `sweep`
job of `dot-cli-bench.yml` does so on both systems for each pull request.

- A command that changes something has a `do-` case. Each run of it starts in
  a new home, writes to a copy of this repository, and finds stand-ins that do
  nothing in place of the programs that reach the network, the system or an
  agent (`benches/changing-cases.sh`). So its time is that of `dot`, not of a
  download or an upgrade.
- A budget is 2.5 times the median, and never under 50 ms: below that, noise
  alone would break it.
- The fastest run of a case counts. A case over its budget is measured twice
  more, with the budget multiplied by the [runner factor](#runner-calibration),
  and fails only when it is over that both times.
- The first budgets are estimates. They start from the medians of a sweep on
  GitHub's runners on 29 December 2026, made before the commands became faster,
  and are lowered by what the change saved on a workstation. Commands that
  sweep had no time for use the workstation's, times 2.3 on Linux and 2.9 on
  macOS, the median ratio of the others. On macOS most estimates were too low:
  since the job's first run, of 0.2.581, a budget there is 2.5 times what it
  measured, for each command that changes nothing. The first run of the job
  after a release gives the others.
- The runner factor here is measured against GitHub's own runners: 1.8 ms to
  start a bash on Linux and 4.4 ms on macOS, the medians of nine runs in
  December 2026.

The job keeps its figures as the artifacts `dot-command-bench-ubuntu-latest`
and `dot-command-bench-macos-latest`. Take a new budget from `median_ms` there,
in the pull request that needs it.

## Reference baselines (2026-08-30, `rousseau-my-workstation`, Ryzen AI 9 HX 370)

All medians in milliseconds. Budget = 2× median (or the tier ceiling, whichever is larger).

### INSTANT tier

| Operation | Baseline | Budget | Headroom |
|---|---:|---:|---:|
| `dot version` | 10 | 500 | 50× |
| `dot help` | 13 | 500 | 38× |
| `dot help <cmd>` | 15 | 500 | 33× |
| `dot help <keyword>` | 15 | 500 | 33× |
| iCloud script single-run | 15 | 500 | 33× |


### FAST tier

Currently empty.

`dot status` and `dot diff` were placed here at 2000ms against reference
medians of 1510 ms and 1420 ms — 1.3× and 1.4× headroom, short of the ≥ 2×
this document requires of every budget. They have since moved to MEDIUM; see
that section for the measurements that prompted it.

> The baselines of 28 ms and 32 ms recorded before those were not real. The
> perf sandbox never created chezmoi's source directory, so both commands
> aborted immediately with *"no such file or directory"* — and `_measure`
> discarded exit codes, so the gate timed the failure path and called it
> excellent. The sandbox now links the repo into `XDG_DATA_HOME`.

The QA gates and test suites that used to sit in this tier moved to GATES
below: they are not interactive operations, so a ceiling defined by
human-perceived latency never described them.

### MEDIUM tier

| Operation | Baseline | Budget | Headroom |
|---|---:|---:|---:|
| `dot status` (sandbox) | 2329 | 5000 | 2.1× |
| `dot diff` (sandbox) | 2157 | 5000 | 2.3× |
| `dot doctor` | 3892 | 5000 | 1.3× |
| `bench.sh --quick` | 826 | 5000 | 6× |

The `dot status` and `dot diff` baselines are the **worst** of the two hosted
runners, not the reference machine: macOS measured 2290 ms / 2157 ms and Ubuntu
2329 ms / 2136 ms, against 1139 ms / 1174 ms locally. Two unrelated platforms
agreeing within 8% is a property of the commands rather than of one slow
runner — both shell out to chezmoi, which walks the whole source tree, and that
is disk-bound. A budget taken from the faster machine would have been a gate
that only ever fired on other people's hardware.

`dot doctor` and `bench.sh --quick` are diagnostics that report findings through
their exit status — `dot doctor` exits 1 whenever it finds issues, and `bench.sh` exits 1
when a shell breaches its own startup threshold. The 1.3× of `dot doctor` is
less than the 2× asked for above: that baseline is the reference machine, and
the hosted macOS runner measured 1746 ms, 2.9× below the budget. Both are gated with
`_gate_diag`, which permits exit 1 but still fails on 2+ (not-found,
permission, signal, syntax error). That is far narrower than the blanket
`|| true` it replaced.

Exit 1 therefore has to mean a breach and nothing else. `bench.sh` exits 2
when it measured nothing (hyperfine or jq missing, or a hyperfine run with no
reading); before that, a runner without hyperfine exited 1 and the gate
reported a 2ms pass. CI installs both tools for the performance job, and a
machine without them gets a visible `SKIPPED`, never a pass.

### GATES tier (CI quality gates and test suites)

Budgets are 2× the median measured on the **slowest supported platform**,
not the fastest. Medians below: `rousseau-mbp-m1`, macOS 26 (Darwin 25.6),
2026-08-30.

| Operation | macOS median | Linux median | Budget | Headroom |
|---|---:|---:|---:|---:|
| `check-version-consistency.sh` | 68 | 14 | 500 | 7.4× |
| `docs-coverage.sh` | 969 | 148 | 2000 | 2.1× |
| iCloud regression test (12 assertions) | 494 | 94 | 1000 | 2.0× |
| iCloud unit test (29 assertions) | 1743 | 498 | 3500 | 2.0× |
| iCloud manifest test (11 assertions) | 1575 | — † | 5000 | 3.2× |
| `traceability-coverage.sh` | 2389 | 623 | 5000 | 2.1× |
| `test_dot_subcommand_smoke.sh` | 3785 | 1308 | 7500 | 2.0× |
| `test_dot_help_registry_symmetry.sh` | 4449 | 1381 | 9000 | 2.0× |

† The manifest test hashes an entire sandbox tree before and after every
scenario, so it is disk-bound in a way the other gates are not. Its budget is
set at 3.2× the macOS median rather than the 2.0× used above, deliberately:
`dot status` and `dot diff` were first budgeted at 1.3× and 1.4×, and both
breached on the first CI run that measured them. The Linux median is left
unfilled until CI reports one — guessing it would defeat the point of a table
of measurements.

These gates run **3–6× slower on macOS than on Linux** — fork/exec is markedly
more expensive there and every one of them is fork-heavy shell. CI covers both
platforms, so the original Linux-only calibration could not hold, and five of
these sat red as a result. Re-capture the Linux column when convenient; it is
carried over from the 2026-08-30 Ryzen baseline and is not the binding
constraint.

### ACCEPTED-SLOW (documented, not gated per-run)

| Operation | Baseline | Reason |
|---|---:|---|
| `test_dot_help_flag_universal.sh` | ~11s | Invokes `dot help --help` on ~100 commands via subshell each. The coverage it provides justifies the cost; regression is caught by `benches/test_help_gates_wall_clock.sh` at the suite level. |

### OUT-OF-SCOPE (not gated per-run)

| Operation | Why we don't gate |
|---|---|
| `chezmoi apply` | Fresh macOS: minutes. Depends on iCloud sync + package installs. Gated at suite level only. |
| `install.sh` full | Downloads + installs packages. Network-bound. |
| `dot system update` | Pulls and applies the dotfiles, then runs `mise install` + `mise upgrade`, the Neovim plugin sync, and (with consent) a system-package upgrade. |
| Full test suite | 15+ minutes on CI. Gated by workflow timeout, not per-run assertion. |

## Ratchet vs aspiration

The budgets above are **regression gates**, not aspirations. If a real optimisation lowers a baseline, edit the doc + the perf test to lower the budget too. If a change pushes something over the budget, the test fails and CI blocks the merge.

The aspirational shell-startup target (`<30ms`) is tracked separately in `benches/bench.sh` — that's a bench, not a budget.

## Adding a new operation

When you add a new script that runs at a shell prompt:

1. Time it 5 runs on a warm system: `for _ in {1..5}; do time bash your-script; done`
2. Take the median.
3. Place it in the tier where `budget ≥ 2 × median`. If a median is 400ms it goes in FAST (500ms is uncomfortably tight); if it's 300ms, INSTANT is fine.
4. Add it to `benches/test_perf_budgets.sh` in the correct tier section.
5. Add its baseline to this doc.

## Where the enforcement lives

- **Per-op budget test**: `benches/test_perf_budgets.sh`
- **Every command**: `benches/run-cases.txt`, run by
  `benches/dot_command_bench.sh` in the `sweep` job of `dot-cli-bench.yml`
- **Suite-level wall-clock ratchet**: `benches/test_help_gates_wall_clock.sh`
- **CI wiring**: `.github/workflows/ci.yml`, job `quality-performance` — runs on
  ubuntu-latest and macos-latest for every PR, with no `|| true` and no
  budget scaling beyond the runner factor below. On the gates the hosted macOS runner is comparable to or faster than
  the reference machine — docs-coverage 679 ms vs 969, traceability 1775 vs
  2389, help-registry 3318 vs 4449, `dot doctor` 1746 vs 4423. The exception is
  anything that drives chezmoi over the whole source tree: `dot status` and
  `dot diff` measured ~2× the local median on **both** hosted platforms, which
  is why they sit in MEDIUM rather than FAST. Budget a new operation against the
  slowest platform it will run on, not against this machine.

### How the time is measured

`_measure` uses the `time` keyword with `TIMEFORMAT='%3R'`, not `date +%s%N`.

`%N` is a GNU extension. BSD `date` — macOS 14 and earlier — copies the literal
`N` through, so every arithmetic conversion failed, `_measure` returned nothing,
and an empty median compares as `0` against any budget. The gate reported every
budget met on those machines, for any command, including one that could not
parse. `time` is a shell builtin, is millisecond-accurate in bash 3.2, and needs
no external clock at all.

Two consequences worth keeping:

- `_gate_max_rc` rejects a non-numeric median outright rather than comparing it.
  Both fields go through `-gt` / `-le`, where bash reads a non-numeric operand
  as `0` — so a gate that cannot measure would otherwise report success.
- `tests/regression/test_gate_integrity.sh` puts a `date` without `%N` first on
  `PATH` and requires the same verdicts. A future timing rewrite that
  reintroduces the dependency fails there rather than going quiet.

### Runner calibration

Every gate is fork/exec-heavy shell, so its wall clock tracks the runner's
process-spawn speed as much as the code. On shared `macos-latest` runners the
same code measured 3109–10149 ms (`test_dot_subcommand_smoke.sh`) and
3433–10293 ms (`test_dot_help_registry_symmetry.sh`) over 2026-10-22/23, and
taking five samples instead of three did not stop them failing `main`.

So each sample of each gate is paired with a sample of a fixed reference
workload, timed just before it: 30 starts of the `bash` the gates resolve from
`PATH`, each running one command substitution. The median per-spawn cost of
those samples, divided by the committed reference (`CALIBRATION_REF_US`, the
same workload on the reference machine), is the gate's **runner factor**, and
its budget is multiplied by `max(1, factor)`:

- **Paired per sample**, not measured once: the red runs had one gate over
  budget while its neighbour passed, so the runner slowed down mid-run.
- **Never below 1×**: a runner faster than the reference gets the budgets in
  the tables above, no tighter. Linux spawns cost a fraction of the macOS
  reference, so Linux runs at exactly those budgets.
- **Capped at 4×**: beyond it the gate fails with
  `runner=…x … exceeds the 4.00x cap — this runner is too slow to gate on`,
  rather than scaling every budget until nothing can fail.
- **All wall-clock gates** use it: they share the runner and are all
  spawn-heavy. The factor moves only when the reference workload slows down,
  so a change that slows one gated command past its headroom still fails.

Every gate line prints the factor it used:

```
✓ gate_dot_subcommand_smoke: median=4012ms budget=7500ms (runner=1.00x per_spawn=5400us reference=5800us)
```

The reference (`5800` µs per spawn) is the median of 7 runs of
`PERF_GATE_FILTER=instant_dot_version` on an Apple A18 Pro MacBook (8 GB,
macOS 26.6, Homebrew bash 5.3.20 first on `PATH`), 2026-10-23. Refresh it on
the machine the budgets are measured on, in the same PR as any budget change:

```bash
for i in 1 2 3 4 5 6 7; do
  PERF_GATE_FILTER=instant_dot_version bash benches/test_perf_budgets.sh |
    grep -o 'per_spawn=[0-9]*'
done   # take the median
```

`tests/regression/test_perf_gate_calibration.sh` proves the three properties
against the real gate: a simulated slow runner (a `bash` on `PATH` that pays
for an extra bash start every time) breaks the unscaled budget but passes the
calibrated one; a gated command made 3× costlier on that runner still fails;
and a runner 16× slower than the reference fails on the cap.

## Environment knobs

| Variable | Default | Effect |
|---|---|---|
| `PERF_BUDGET_PERCENT` | `100` | Scales every budget, on top of the runner factor. `0` makes them all impossible — that is how `test_gate_integrity.sh` proves the gate actually fires. |
| `PERF_GATE_FILTER` | *(unset)* | Runs only gates whose label contains this substring. Skipped gates never call `test_start`, so `TESTS_RUN == PASSED + FAILED` still holds. |
| `PERF_CALIBRATION_REF_US` | `5800` | Overrides the reference per-spawn cost for one run. Used by `test_perf_gate_calibration.sh` to measure against the machine it runs on. Must be a positive integer. |
| `DOT_CLI` | `bin/dot` | Points the `dot` gates at another binary, so breakage detection can be exercised against a deliberately corrupted CLI. |

## When a budget fires

The error looks like:

```
✗ instant_dot_help: median=612ms EXCEEDS budget=500ms (runner=1.00x per_spawn=5400us reference=5800us)
```

Steps:

1. Read the `runner=` factor. A cap failure means the runner, not the code, was
   too slow; re-run. Otherwise the budget was already scaled for the runner.
2. Bisect the change that pushed it over.
3. Fix the regression, or
4. If the increase is legitimate (real new work), move the operation to the next tier + update this doc + `test_perf_budgets.sh` in the same PR.

**Never silently bump the budget.** The tier a thing lives in is a promise to users.
