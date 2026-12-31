#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# benches/zsh-bench.sh — first-prompt and first-command lag of the
# interactive zsh this repo deploys, measured with romkatv/zsh-bench.
#
# `zsh -i -c exit` (perf.sh, benchmark.sh) times startup to exit; it cannot
# see work deferred to the first precmd or to the first command, which is
# where the lag a user feels lives. zsh-bench drives a real interactive
# zsh through a pty (script(1)) and reports, per iteration:
#   first_prompt_lag_ms   keypress-ready prompt after the shell starts
#   first_command_lag_ms  first command's output after it is typed
# zsh only: bash and fish stay on plugins/doctor/libexec/benchmark.sh.
#
# zsh-bench is MIT-licensed (Copyright (c) 2021 Roman Perepelitsa). It is
# fetched at a pinned commit, checked against a pinned SHA-256 of the
# codeload tarball, and never taken from a branch. Bump both together.
#
# Usage:
#   benches/zsh-bench.sh fetch                   # print the verified zsh-bench dir
#   benches/zsh-bench.sh run [--iters N]         # measure $HOME's zsh, JSON to stdout
#   benches/zsh-bench.sh summarize               # zsh-bench --raw output on stdin -> JSON
#   benches/zsh-bench.sh compare CURRENT BASELINE
#   benches/zsh-bench.sh limit CURRENT           # fail above the absolute targets
#
# limit holds the medians to the targets of docs/operations/PERFORMANCE_BUDGETS.md:
# ZSH_BENCH_MAX_PROMPT_MS (50) to the first prompt, ZSH_BENCH_MAX_COMMAND_MS (10)
# for each command. A target is the reference machine's: it is multiplied by the
# runner factor that run records (PERFORMANCE_BUDGETS.md).
#
# compare exits 1 when a gated metric's median exceeds the baseline by more
# than ZSH_BENCH_REGRESSION_PCT percent (default 25) AND by more than
# ZSH_BENCH_MIN_DELTA_MS (default 15) milliseconds; the absolute floor keeps
# runner jitter on small numbers from failing the gate.
#
# run fails (never hangs) when zsh-bench does not finish within
# ZSH_BENCH_TIMEOUT seconds (default 120 + 15 per iteration).

set -euo pipefail

# shellcheck source-path=SCRIPTDIR source=../lib/dot/probe.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib/dot/probe.sh" # dot_bounded

# pragma: allowlist nextline secret
readonly ZSH_BENCH_COMMIT="28b1b1bc888159f0a2cf50f9d29381758341aba1"
# pragma: allowlist nextline secret
readonly ZSH_BENCH_SHA256="cf6889c98513e2ced811102b2ca4ff0937466b6b8cf650967c17ab1228caf1c7"
readonly GATED_METRICS="first_prompt_lag_ms first_command_lag_ms"
readonly REPORTED_METRICS="first_prompt_lag_ms first_command_lag_ms command_lag_ms input_lag_ms exit_time_ms"

die() {
  printf 'zsh-bench: %s\n' "$1" >&2
  exit "${2:-1}"
}

_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

# fetch: download the pinned tarball once into the cache, verify it, and
# print the extracted directory. A mismatch removes the download and fails.
cmd_fetch() {
  local cache dir tarball found
  cache="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/zsh-bench"
  dir="$cache/zsh-bench-$ZSH_BENCH_COMMIT"
  if [[ -x "$dir/zsh-bench" ]]; then
    printf '%s\n' "$dir"
    return 0
  fi
  mkdir -p "$cache"
  tarball="$(mktemp "$cache/download.XXXXXX")"
  curl -fsSL --retry 3 --max-time 120 -o "$tarball" \
    "https://codeload.github.com/romkatv/zsh-bench/tar.gz/$ZSH_BENCH_COMMIT" ||
    {
      rm -f "$tarball"
      die "download failed"
    }
  found="$(_sha256 "$tarball")"
  if [[ "$found" != "$ZSH_BENCH_SHA256" ]]; then
    rm -f "$tarball"
    die "checksum mismatch for zsh-bench $ZSH_BENCH_COMMIT; refusing to run it (sha256 ${found:-unknown}, not $ZSH_BENCH_SHA256)"
  fi
  tar -xzf "$tarball" -C "$cache"
  rm -f "$tarball"
  [[ -x "$dir/zsh-bench" ]] || die "zsh-bench not found in the verified archive"
  printf '%s\n' "$dir"
}

# summarize: read `zsh-bench --raw` output (`name=( v1 v2 ... )` lines) and
# print {"iters": N, "<metric>": <median>, "<metric>_ci95": [low, high], ...}
# for REPORTED_METRICS. The interval is the binomial one for a median: the
# values at ranks n/2 -/+ 0.98 * sqrt(n).
cmd_summarize() {
  awk -v metrics="$REPORTED_METRICS" '
    function report(name, s,   n, a, i, j, t, mid, low, high) {
      n = split(s, a, " ")
      for (i = 2; i <= n; i++) { t = a[i]; for (j = i - 1; j >= 1 && a[j] + 0 > t + 0; j--) a[j + 1] = a[j]; a[j + 1] = t }
      mid = (n % 2) ? a[(n + 1) / 2] + 0 : (a[n / 2] + a[n / 2 + 1]) / 2
      low = int(n / 2 - 0.98 * sqrt(n)); if (low < 1) low = 1
      high = n + 1 - low
      printf ", \"%s\": %.3f, \"%s_ci95\": [%.3f, %.3f]", name, mid, name, a[low], a[high]
    }
    {
      line = $0
      eq = index(line, "=")
      if (eq == 0) next
      name = substr(line, 1, eq - 1)
      vals = substr(line, eq + 1)
      gsub(/[()]/, "", vals)
      gsub(/^ +| +$/, "", vals)
      if (vals != "") { values[name] = vals; count[name] = split(vals, tmp, " ") }
    }
    END {
      m = split(metrics, want, " ")
      printf "{\"iters\": %d", count[want[1]] + 0
      for (k = 1; k <= m; k++) if (want[k] in values) report(want[k], values[want[k]])
      print "}"
    }'
}

# _bench ZSH DIR ITERS OUTFILE: run zsh-bench under a deadline.
# zsh-bench waits on a fifo for the benchmarked shell to read its input; if
# that shell never comes up it waits forever, so a wall-clock budget
# (ZSH_BENCH_TIMEOUT seconds, default 120 + 15 per iteration) turns a hang
# into a loud failure. GNU timeout signals the whole process group, which
# reaches zsh-bench's helpers blocked on the fifo.
#
# SHELL is pinned to zsh: util-linux script(1) runs its -c command through
# $SHELL, and zsh-bench's command is zsh syntax (`builtin emulate ...`).
# Under the bash or sh SHELL of a CI runner it dies before the prompt, and
# zsh-bench then blocks on the fifo for good.
_bench() {
  local zsh_bin="$1" dir="$2" iters="$3" out="$4" budget
  budget="${ZSH_BENCH_TIMEOUT:-$((120 + 15 * iters))}"
  [[ "$budget" =~ ^[1-9][0-9]*$ ]] || die "ZSH_BENCH_TIMEOUT must be a positive integer" 2
  _deadline "$budget"
  local rc=0
  SHELL="$zsh_bin" ${DEADLINE[@]+"${DEADLINE[@]}"} "$zsh_bin" "$dir/zsh-bench" --raw --iters "$iters" >"$out" || rc=$?
  case "$rc" in
    0) return 0 ;;
    124 | 137)
      _probe_pty "$zsh_bin"
      die "zsh-bench timed out after ${budget}s: the interactive zsh never reached a usable prompt"
      ;;
    *) die "zsh-bench failed (exit $rc)" ;;
  esac
}

# _deadline SECONDS: set DEADLINE to a prefix that stops the command and its
# process group after SECONDS with status 124. dot_bounded needs no
# timeout(1), which macOS before 27 does not ship: without it the run used
# to go unbounded and a hung zsh-bench waited for the job timeout.
_deadline() {
  DEADLINE=(dot_bounded "$1")
}

# _probe_pty ZSH: after a timeout, show what a login interactive zsh prints
# in a pty when typed one command, so the log says why zsh-bench waited
# (a [y/n] question, an error, no prompt at all). zsh-bench's own pty
# output goes to /dev/null, so this reruns the shell the same way.
_probe_pty() {
  local zsh_bin="$1" ts
  ts="$(mktemp)"
  _deadline 20
  {
    sleep 3
    printf 'print -r -- ZB-PROBE-""ALIVE\nexit\n'
    sleep 10
  } | if grep -q util-linux < <(script -V 2>/dev/null); then
    SHELL="$zsh_bin" ${DEADLINE[@]+"${DEADLINE[@]}"} script -qfec "$zsh_bin -li" "$ts"
  else
    SHELL="$zsh_bin" ${DEADLINE[@]+"${DEADLINE[@]}"} script -q "$ts" "$zsh_bin" -li
  fi >/dev/null 2>&1 || true
  {
    printf 'zsh-bench: --- what zsh -li showed in a pty (last 3000 bytes) ---\n'
    tail -c 3000 "$ts" | cat -v
    printf '\nzsh-bench: --- end; ZB-PROBE-ALIVE on its own line means the shell ran input ---\n'
  } >&2
  rm -f "$ts"
}

# run [--iters N]: measure the current $HOME's interactive zsh.
# How many times slower than the reference machine a process starts here.
_runner_factor() {
  python3 "$(dirname "${BASH_SOURCE[0]}")/../tools/ci/perf-ab.py" runner
}

cmd_run() {
  local iters=16 dir zsh_bin
  if [[ "${1:-}" == "--iters" ]]; then
    [[ "${2:-}" =~ ^[1-9][0-9]*$ ]] || die "--iters needs a positive integer" 2
    iters="$2"
  fi
  zsh_bin="$(command -v zsh)" || die "zsh is not installed"
  dir="$(cmd_fetch)"
  RAW_OUT="$(mktemp)"
  trap 'rm -f "$RAW_OUT"' EXIT
  local before after
  before="$(_runner_factor)"
  _bench "$zsh_bin" "$dir" "$iters" "$RAW_OUT"
  after="$(_runner_factor)"
  cmd_summarize <"$RAW_OUT" |
    sed "s/}\$/, \"runner\": $(awk -v a="$before" -v b="$after" 'BEGIN { printf "%.2f", (a + b) / 2 }')}/"
}

# compare CURRENT BASELINE: gate the medians. A metric absent from the
# baseline is reported and skipped; one absent from CURRENT fails.
cmd_compare() {
  [[ -r "${1:-}" && -r "${2:-}" ]] || die "compare needs two readable JSON files" 2
  python3 - "$1" "$2" "$GATED_METRICS" \
    "${ZSH_BENCH_REGRESSION_PCT:-25}" "${ZSH_BENCH_MIN_DELTA_MS:-15}" <<'PY'
import json, sys

cur, base = (json.load(open(p)) for p in sys.argv[1:3])
pct, floor = float(sys.argv[4]), float(sys.argv[5])
failed = False
for name in sys.argv[3].split():
    if name not in cur:
        print(f"FAIL {name}: missing from the current measurement")
        failed = True
        continue
    if name not in base:
        print(f"skip {name}: not in the baseline")
        continue
    c, b = float(cur[name]), float(base[name])
    limit = max(b * (1 + pct / 100), b + floor)
    verdict = "FAIL" if c > limit else "ok"
    failed |= c > limit
    print(f"{verdict} {name}: {c:.1f} ms vs baseline {b:.1f} ms (limit {limit:.1f} ms: +{pct:g}% and +{floor:g} ms)")
sys.exit(1 if failed else 0)
PY
}

# limit CURRENT: hold the medians to the absolute targets.
cmd_limit() {
  [[ -r "${1:-}" ]] || die "limit needs a readable JSON file" 2
  python3 - "$1" "first_prompt_lag_ms=${ZSH_BENCH_MAX_PROMPT_MS:-50}" \
    "command_lag_ms=${ZSH_BENCH_MAX_COMMAND_MS:-10}" <<'PY'
import json, sys

cur = json.load(open(sys.argv[1]))
factor = max(1.0, float(cur.get("runner", 1)))
failed = factor > 4
if failed:
    print(f"FAIL this machine is {factor:g}x slower than the reference, too slow to judge")
for name, target in (arg.split("=") for arg in sys.argv[2:]):
    got, limit = float(cur.get(name, "inf")), float(target) * factor
    failed |= got > limit
    print(f"{'ok' if got <= limit else 'FAIL'} {name}: {got:.1f} ms (target {target} ms, here {limit:.0f} at {factor:g}x)")
sys.exit(1 if failed else 0)
PY
}

main() {
  local sub="${1:-}"
  shift || true
  case "$sub" in
    fetch) cmd_fetch ;;
    run) cmd_run "$@" ;;
    summarize) cmd_summarize ;;
    compare) cmd_compare "$@" ;;
    limit) cmd_limit "$@" ;;
    *) die "usage: $0 {fetch|run [--iters N]|summarize|compare CURRENT BASELINE|limit CURRENT}" 2 ;;
  esac
}

main "$@"
