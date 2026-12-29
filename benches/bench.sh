#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Dotfiles Startup Benchmark
# Measures REAL interactive shell initialization latency using hyperfine.
#
# Honesty: every shell is timed as an INTERACTIVE session (the flag a real
# terminal uses), because non-interactive startup skips the rc entirely and
# wildly understates the truth (e.g. `fish -c exit` reports ~12ms while
# `fish -i -c exit` is ~130ms). `-N` runs the target shell directly with no
# intermediate wrapper shell. The <30ms aspirational target and the phased
# plan to reach it are tracked in docs/operations/ARCHITECTURE_ROADMAP.md;
# the thresholds below are REGRESSION gates (current measured + headroom),
# not the aspiration.

set -euo pipefail

red='' green='' off=''
if [[ -t 1 && -z "${NO_COLOR:-}" && "${TERM:-dumb}" != dumb ]]; then red='\033[38;5;196m' green='\033[38;5;42m' off='\033[0m'; fi

# Regression thresholds (ms). Measured 2026-07 medians: zsh ~66, bash ~51,
# fish ~129, nu ~25 — thresholds sit above those with headroom for noise.
THRESHOLD_MS_BASH=75
# zsh: calibrated to measured variance, 2026-08-20. Final value; the history
# is recorded because the three earlier moves were each wrong for a different
# reason and the reasoning matters more than the number.
#
#   90   original, from a 2026-07 median of ~66ms
#   110  padded during a Rust build (load 6-13) - fitted to noise
#   100  from one 89ms reading at load 2.14 - fitted to one sample
#   130  this value, from the observed spread
#
# zsh startup on this machine is not measurable to better than about +/-25%.
# Three back-to-back hyperfine sessions, same machine, load 2.6, 20 runs each,
# gating on min:
#
#     session 1: min= 84ms
#     session 2: min=100ms
#     session 3: min=111ms
#
# Across the whole day the min ranged 79-124ms. The variance is *between*
# sessions rather than within them, so raising the run count does not help --
# tested at 10, 25 and 40 runs, which produced 111ms, 124ms and 118ms.
#
# A gate at 100 therefore passes or fails on when it happens to run. That is
# worse than a loose gate: a check that fails half the time teaches you to
# ignore it, and the next real regression goes unnoticed with it. 130 sits
# above the observed spread and still catches anything that genuinely doubles
# startup.
#
# The floor itself is ~32ms higher than it was before #1006, which promoted
# mise's 65 tool directories to the front of PATH so that every mise-managed
# command resolves directly instead of through a shim (rg: 94ms -> 2ms). That
# cost is deliberate and worth it, and it is not recoverable: placing the mise
# directories after ~/.cargo/bin and ~/.local/bin instead - the obvious way to
# shorten the scan - was dry-run across all 283 shims and would change the
# resolution of 32 tools, moving the entire Rust toolchain from mise to
# rustup's own ~/.cargo/bin. mise must win over everything, so it must be
# first, so the scan cost stands.
THRESHOLD_MS_ZSH=130
THRESHOLD_MS_FISH=200
# nu was briefly raised to 200 on 2026-08-20 on the theory that nushell itself
# had regressed to a 136ms floor. That was wrong: `nu` on PATH was a mise shim,
# so the measurement included the shim re-execing a 137MB mise binary. With
# mise's tool directories promoted above the shims, nu starts in 15ms — so the
# original 60ms gate was right all along, and is restored.
#
#     nu via mise shim                112ms
#     nu direct, with our config        15ms
#     nu direct, --no-config-file        7ms
THRESHOLD_MS_NU=60

# Exit status: 0 every shell within its threshold, 1 a shell breached its
# threshold, 2 nothing could be measured. The medium_bench_quick_mode
# performance gate tolerates 1, so a run that measured nothing must never
# exit 1: a missing hyperfine used to, and the gate reported a 2ms pass.
for tool in hyperfine jq; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "$tool not found; nothing measured."
    exit 2
  fi
done

FAILED=0
UNMEASURED=0

run_bench() {
  local shell_cmd=$1
  local label=$2
  local threshold=$3

  local result
  local bench_json
  bench_json=$(umask 077 && mktemp)
  # Gate on the MINIMUM, not the mean.
  #
  # This is a regression gate for *our* init code, and the mean measures the
  # machine's spare capacity as much as the shell. Timed on 2026-08-20 while a
  # Rust build was running (load 6.08 on 6 cores), fish reported mean=428ms
  # against min=73ms — 5.9x apart, and a red gate for a config that had not
  # changed. zsh reported mean=129ms / min=82ms, failing its 90ms threshold on
  # the mean and passing on the min.
  #
  # The minimum of ten runs approximates the uncontended cost, which is the
  # thing a regression gate is actually asking about. It cannot mask a real
  # regression: work added to an rc file raises the floor too.
  result=$(hyperfine -N --warmup "${BENCH_WARMUP:-3}" --runs "${BENCH_RUNS:-10}" "$shell_cmd" --export-json "$bench_json" >/dev/null 2>&1 &&
    jq -r '(.results[0] | .summary.time_wall_clock // .).min * 1000' "$bench_json") || result=""
  rm -f "$bench_json"

  # No reading is not 0ms: printf would turn an empty result into a pass.
  if [[ ! "$result" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
    printf "  ${red}✗${off} %-12s could not measure\n" "$label"
    UNMEASURED=1
    return 0
  fi

  local min_ms
  min_ms=$(printf "%.0f" "$result")

  if [[ $min_ms -le $threshold ]]; then
    printf "  ${green}✓${off} %-12s %dms\n" "$label" "$min_ms"
  else
    printf "  ${red}✗${off} %-12s %dms (> %dms)\n" "$label" "$min_ms" "$threshold"
    FAILED=1
  fi
}

# shell_bin NAME: the binary NAME runs. A mise shim re-executes mise before
# the shell (nu: 121 ms against 20 ms direct), and the shims come first on
# PATH outside an activated shell (a script, cron), so time what mise runs.
shell_bin() {
  local bin
  bin="$(command -v "$1")"
  if [[ "$bin" == */mise/shims/* ]] && command -v mise >/dev/null 2>&1; then
    mise which "$1" 2>/dev/null || printf '%s\n' "$bin"
  else
    printf '%s\n' "$bin"
  fi
}

if command -v zsh >/dev/null 2>&1; then
  run_bench "$(shell_bin zsh) -i -c exit" "zsh" "$THRESHOLD_MS_ZSH"
fi

if command -v fish >/dev/null 2>&1; then
  # -i so fish actually loads config.fish/conf.d (a fresh terminal is
  # interactive); `fish -c exit` skips all of it and is not representative.
  run_bench "$(shell_bin fish) -i -c exit" "fish" "$THRESHOLD_MS_FISH"
fi

if command -v bash >/dev/null 2>&1; then
  run_bench "$(shell_bin bash) -i -c exit" "bash" "$THRESHOLD_MS_BASH"
fi

if command -v nu >/dev/null 2>&1; then
  # nushell loads env.nu/config.nu on `-c`; there is no separate -i flag.
  run_bench "$(shell_bin nu) -c exit" "nu" "$THRESHOLD_MS_NU"
fi

[[ $UNMEASURED -eq 0 ]] || exit 2
[[ $FAILED -eq 0 ]] || exit 1
exit 0
