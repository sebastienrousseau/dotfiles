#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# dot_command_bench.sh — per-command benchmark sweep for the `dot` CLI.
#
# Times every command, each against its own budget in benches/run-cases.txt,
# so a slow one cannot hide behind the rest. Those that change something run
# in a home and a copy of the repository of their own (changing-cases.sh).
#
# What fails it
# -------------
#   * A case that does not end with the exit status its row expects: a command
#     that stops at once is fast, and its time says nothing.
#   * A case whose fastest run is over the budget of this system, twice, with
#     the budget multiplied by how much slower than usual this machine starts
#     a process (timing.sh, "The runner factor"). A slow command is slow every
#     time; a machine's slow spell is not.
#   * A machine more than four times slower than usual: nothing can be judged.
#
# Usage:
#   benches/dot_command_bench.sh                 # help sweep
#   benches/dot_command_bench.sh --full          # + the invocations
#   benches/dot_command_bench.sh --list-ids      # ids, one per line
#   benches/dot_command_bench.sh --output b.json
#   benches/dot_command_bench.sh --runs 5
#
# Every id printed by --list-ids is referenceable from the Benchmark column of
# docs/reference/FEATURE-MATRIX.md, and scripts/qa/check-feature-matrix.sh
# fails when the matrix names an id this script does not produce.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/.." && pwd)}"
# shellcheck source=timing.sh
source "$SCRIPT_DIR/timing.sh"
# shellcheck source=changing-cases.sh
source "$SCRIPT_DIR/changing-cases.sh"
DOT_BIN="$REPO_ROOT/bin/dot"

MODE="help"
OUTPUT=""
RUNS="${DOT_BENCH_RUNS:-3}"
LIST_ONLY=0

usage() {
  sed -n '5,33p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --full)
        MODE="full"
        shift
        ;;
      --help-only)
        MODE="help"
        shift
        ;;
      --list-ids)
        LIST_ONLY=1
        MODE="full"
        shift
        ;;
      --output | -o)
        OUTPUT="${2:-}"
        shift 2
        ;;
      --runs)
        RUNS="${2:-3}"
        shift 2
        ;;
      -h | --help)
        usage
        exit 0
        ;;
      *)
        printf 'Unknown option: %s\n\n' "$1" >&2
        usage >&2
        exit 2
        ;;
    esac
  done
}

parse_args "$@"

# The budget column of this system, and what starting a bash costs on GitHub's
# runner of it: the median of 171 samples in nine CI runs of December 2026.
case "$(uname -s)" in
  Darwin) BUDGET_COLUMN=5 REFERENCE_US=4400 ;;
  *) BUDGET_COLUMN=4 REFERENCE_US=1800 ;;
esac
REFERENCE_US="${PERF_CALIBRATION_REF_US:-$REFERENCE_US}"
# A relative --output is the caller's: the sweep itself runs from inside its
# sandbox, which is deleted at the end.
CALLER_DIR="$PWD"

# ---------------------------------------------------------------------------
# Case tables
# ---------------------------------------------------------------------------

# Every command the dispatcher can route, straight out of bin/dot's route
# table, minus the flag aliases (`dot --help --help` is not a case worth
# timing), plus every ADR-020 domain. One `help:<command>` case each — the
# cold-start cost a user pays on every invocation of that command.
bench_help_ids() {
  # Routes (`<name>|<module>`) and ADR-020 domains (`dom|<name>|...`).
  awk -F'|' '/^[a-z][a-z0-9-]*\|[a-z]+$/ { print $1 } $1 == "dom" { print $2 }' \
    "$REPO_ROOT/lib/dot/data/routes.txt" "$REPO_ROOT/lib/dot/data/commands.txt" | sort -u
}

# The invocations: the command doing its work, not just rendering help, as
# id|arguments|exit status|budget here. `help:` rows of the table are for the
# sweep above, and `-` rows a reason for having no case.
bench_run_cases() {
  awk -F'|' -v OFS='|' -v budget="$BUDGET_COLUMN" \
    '!/^(#|-\||help:|$)/ { print $1, $2, $3, $budget }' "$REPO_ROOT/benches/run-cases.txt"
}

# help_budget: the budget of every `--help` case here, from the help:* row.
help_budget() {
  awk -F'|' -v budget="$BUDGET_COLUMN" '$1 == "help:*" { print $budget }' "$REPO_ROOT/benches/run-cases.txt"
}

# expected_help_status <command>: the exit status of `dot <command> --help`,
# 0 unless the table has a help: row for it.
expected_help_status() {
  awk -F'|' -v id="help:$1" '$1 == id { rc = $3 } END { print (rc == "" ? 0 : rc) }' \
    "$REPO_ROOT/benches/run-cases.txt"
}

bench_all_ids() {
  {
    bench_help_ids | sed 's/^/help:/'
    if [[ "$MODE" == "full" ]]; then
      bench_run_cases | awk -F'|' 'NF >= 1 && $1 != "" { print "run:" $1 }'
    fi
  } | sort -u
}

if [[ "$LIST_ONLY" -eq 1 ]]; then
  bench_all_ids
  exit 0
fi

# ---------------------------------------------------------------------------
# Sandbox
#
# Same safety model as the FEATURE-MATRIX regression suite: a throwaway HOME,
# XDG dirs inside it, and PATH-front stubs for every host-mutating binary. A
# benchmark that rewrote the developer's dotfiles would be a bad trade for a
# timing.
# ---------------------------------------------------------------------------

# make_sandbox: a new folder, printed with no link in its path, as a home has
# none: a Mac's temporary folder is behind one, and its tar unpacks through none.
make_sandbox() {
  local folder
  folder="$(mktemp -d -t dot-bench.XXXXXX)"
  (cd "$folder" && pwd -P)
}
BENCH_SANDBOX="$(make_sandbox)"
cleanup() { rm -rf "$BENCH_SANDBOX"; }
trap cleanup EXIT

make_sandbox_dirs() {
  mkdir -p \
    "$BENCH_SANDBOX/.config" "$BENCH_SANDBOX/.local/share" \
    "$BENCH_SANDBOX/.local/state" "$BENCH_SANDBOX/.cache" \
    "$BENCH_SANDBOX/bin" "$BENCH_SANDBOX/work"
  ln -sfn "$REPO_ROOT" "$BENCH_SANDBOX/.dotfiles"
}

# stub_command <name> <exit-code>
stub_command() {
  printf '#!/usr/bin/env bash\nexit %s\n' "$2" >"$BENCH_SANDBOX/bin/$1"
  chmod +x "${BENCH_SANDBOX:?}/bin/$1"
}

stub_host_commands() {
  local stub
  for stub in chezmoi sudo osascript defaults gsettings systemctl; do
    stub_command "$stub" 0
  done
  stub_command gum 1
  # `dot config check` runs it over the whole repository, which takes minutes
  # that are not dot's.
  stub_command shellcheck 0
  # `dot attest verify` builds its verifier with it, from the network: without
  # one built before, it ends with 2, nothing verified.
  stub_command cargo 1
}

# A file:// registry so the registry cases never touch the network.
write_registry_fixture() {
  local registry="$BENCH_SANDBOX/work/registry" sha
  mkdir -p "$registry/module"
  printf 'bench payload\n' >"$registry/module/dot_bench"
  (cd "$registry" && tar -czf module.tgz module)
  sha="$(shasum -a 256 "$registry/module.tgz" 2>/dev/null | cut -d' ' -f1 || true)"
  [[ -n "$sha" ]] || sha="$(sha256sum "$registry/module.tgz" | cut -d' ' -f1)"
  cat >"$registry/index.json" <<JSON
{"version":1,"updated":"2026-01-01T00:00:00Z","modules":[
 {"name":"fm-bench-mod","description":"bench fixture","repo":"https://example.com/x",
  "tags":["bench"],"maintainer":"b@example.com","version":"1.0.0",
  "archive_url":"file://$registry/module.tgz","sha256":"$sha"}]}
JSON
}

# Fixtures the read-only cases read, so they measure the populated path
# rather than an early "nothing here" return.
write_home_fixtures() {
  mkdir -p "$BENCH_SANDBOX/.config/ai/patterns" "$BENCH_SANDBOX/.cache/dotfiles/ai"
  printf '# fm bench pattern\n' >"$BENCH_SANDBOX/.config/ai/patterns/fm-bench-pattern.md"
  printf 'claude\t1\t0.0.0-bench\n' >"$BENCH_SANDBOX/.cache/dotfiles/ai/status.tsv"
  printf ': 1700000000:0;ll\n: 1700000001:0;git status\n' >"$BENCH_SANDBOX/.zsh_history"

  # An offline manual page for the manual case.
  mkdir -p "$BENCH_SANDBOX/.local/share/dotfiles/manual"
  printf 'bench manual\n' >"$BENCH_SANDBOX/.local/share/dotfiles/manual/dotfiles.txt"

  # A fleet hosts file for the apply dry-run case.
  mkdir -p "$BENCH_SANDBOX/.config/dotfiles"
  cat >"$BENCH_SANDBOX/.config/dotfiles/fleet.toml" <<'TOML'
[hosts.bench]
ssh = "user@bench.local"
profile = "workstation"
TOML
  : >"$BENCH_SANDBOX/.gitconfig"
}

enter_sandbox() {
  # Exported by a shell these dotfiles set up, and pointing at the real ones.
  unset DOTFILES_DIR DOTF_DIR ZDOTDIR XDG_RUNTIME_DIR DBUS_SESSION_BUS_ADDRESS TMUX
  export HOME="$BENCH_SANDBOX"
  export XDG_CONFIG_HOME="$BENCH_SANDBOX/.config"
  export XDG_DATA_HOME="$BENCH_SANDBOX/.local/share"
  export XDG_STATE_HOME="$BENCH_SANDBOX/.local/state"
  export XDG_CACHE_HOME="$BENCH_SANDBOX/.cache"
  export CHEZMOI_SOURCE_DIR="$REPO_ROOT"
  export PATH="$BENCH_SANDBOX/bin:$PATH"
  export NO_COLOR=1 DOTFILES_SHOW_LOGO=0 DOTFILES_NO_TUI=1 DOTFILES_NONINTERACTIVE=1
  export EDITOR=true PAGER=cat
  export DOTFILES_REGISTRY_URL="file://$BENCH_SANDBOX/work/registry/index.json"
  export DOTFILES_REGISTRY_UNSIGNED=1
  export DOTFILES_AI_STATUS_TTL=99999
  export GIT_CONFIG_GLOBAL="$BENCH_SANDBOX/.gitconfig"
  cd "$BENCH_SANDBOX/work"
  git init -q .
}

make_sandbox_dirs
_write_calibration_workload "$BENCH_SANDBOX/calibration.sh"
stub_host_commands
write_home_fixtures
write_registry_fixture
[[ "$MODE" != full ]] || make_workshop
enter_sandbox

# ---------------------------------------------------------------------------
# Timing
# ---------------------------------------------------------------------------

# status_expected <status> <expected>: <expected> is one status, or several
# with a slash between them.
status_expected() {
  case "/$2/" in
    *"/$1/"*) return 0 ;;
    *) return 1 ;;
  esac
}

# run_once <id> <argv>: one run; print "<exit status> <ms>".
run_once() {
  local dot="$DOT_BIN" run_in=()
  if [[ "$1" == run:do-* ]]; then
    put_things_back "${1#run:}" || {
      printf 'what it needs could not be made'
      return 1
    }
    cd "$WORKSHOP/home/work"
    dot="$WORKSHOP/source/bin/dot" run_in=(in_workshop)
  fi
  # shellcheck disable=SC2086 # the argv column is split into words
  TIME_ONCE_LOG="$BENCH_SANDBOX/last.log" ${run_in[@]+"${run_in[@]}"} _time_once bash "$dot" $2 </dev/null
}

# measure_ms <id> <argv> <expected status>: print "<fastest> <median>" of RUNS
# runs in ms. Returns 1, with what was seen on stdout, when a run ends with
# another status.
measure_ms() {
  local samples=() i out
  for ((i = 0; i < RUNS; i++)); do
    out="$(run_once "$1" "$2")" || {
      printf '%s' "$out"
      return 1
    }
    if ! status_expected "${out%% *}" "$3"; then
      printf 'exit %s, expected %s' "${out%% *}" "$3"
      return 1
    fi
    samples+=("${out##* }")
  done
  printf '%s ' "$(printf '%s\n' "${samples[@]}" | sort -n | head -n 1)"
  _median "${samples[@]}"
}

# runner_pct: the runner factor now. 0 when it cannot be measured, or is past
# the cap: no budget is met on such a machine.
runner_pct() {
  local out pct=0
  if out="$(_time_once bash "$CALIBRATION_WORKLOAD" "$CALIBRATION_SPAWNS")" && [[ "${out%% *}" == 0 ]]; then
    pct="$(_runner_pct "${out##* }" "$REFERENCE_US")"
  fi
  ! _too_slow_to_judge "$pct" || pct=0
  printf '%s' "$pct"
}

# look_again <id> <argv> <expected status> <budget>: measure once more, beside
# the runner factor. Prints what was seen; 0 when the case is over budget again.
look_again() {
  local pct ms
  pct="$(runner_pct)"
  if [[ "$pct" == 0 ]]; then
    printf 'this machine is too slow to judge it, or cannot be measured'
    return 0
  fi
  ms="$(measure_ms "$1" "$2" "$3")" || {
    printf '%s' "$ms"
    return 0
  }
  printf 'then %sms, with %sms allowed at %s' "${ms%% *}" "$(($4 * pct / 100))" "$(_pct_text "$pct")"
  [[ "${ms%% *}" -gt "$(($4 * pct / 100))" ]]
}

# still_over <the same>: two more looks, as a slow spell of the machine may
# outlast the first. What is really slower is over budget in both.
still_over() {
  local round
  for round in 1 2; do
    [[ "$round" == 1 ]] || printf '; '
    look_again "$@" || return 1
  done
}

# ---------------------------------------------------------------------------
# Sweep
# ---------------------------------------------------------------------------

results_file="$(umask 077 && mktemp)"
over_budget=0 over_once=()
failed_cases=0
case_count=0

# bench_case <id> <argv> <expected status> <budget in ms>
bench_case() {
  local id="$1" argv="$2" budget="$4" ms
  case_count=$((case_count + 1))
  if ! ms="$(measure_ms "$id" "$argv" "$3")"; then
    failed_cases=$((failed_cases + 1))
    printf '::error::%s: dot %s: %s\n' "$id" "$argv" "$ms" >&2
    tail -n 5 "$BENCH_SANDBOX/last.log" | sed 's/^/    | /' >&2
    return 0
  fi
  printf '{"id":"%s","argv":"%s","fastest_ms":%s,"median_ms":%s,"budget_ms":%s}\n' \
    "$id" "$argv" "${ms%% *}" "${ms##* }" "$budget" >>"$results_file"
  printf '  %-46s %6sms  of %sms\n' "$id" "${ms%% *}" "$budget"
  [[ "${ms%% *}" -gt "$budget" ]] || return 0
  over_once+=("$id|$argv|$3|$budget|${ms%% *}")
}

# second_look: measure what was over once more, when all else is done. A runner
# that slows down for a minute would be just as slow at once.
second_look() {
  local id argv expected budget ms note
  [[ ${#over_once[@]} -gt 0 ]] || return 0
  printf '\nover once, a second look\n'
  while IFS='|' read -r id argv expected budget ms; do
    if note="$(still_over "$id" "$argv" "$expected" "$budget")"; then
      printf '::error::%s: dot %s: %sms, over its budget of %sms; %s\n' \
        "$id" "$argv" "$ms" "$budget" "$note" >&2
      over_budget=$((over_budget + 1))
    else
      printf '  %-46s over once, %s\n' "$id" "$note"
    fi
  done < <(printf '%s\n' "${over_once[@]}")
}

print_run_header() {
  printf 'dot per-command benchmark sweep\n'
  printf '  dispatcher : %s\n' "$DOT_BIN"
  printf '  mode       : %s\n' "$MODE"
  printf '  runs       : %s\n\n' "$RUNS"
}

sweep_help() {
  local cmd budget
  budget="$(help_budget)"
  printf 'help cold-start (every routed command)\n'
  while IFS= read -r cmd; do
    [[ -n "$cmd" ]] || continue
    bench_case "help:$cmd" "$cmd --help" "$(expected_help_status "$cmd")" "$budget"
  done < <(bench_help_ids)
}

sweep_read_only() {
  local id argv expected budget
  printf '\ninvocations\n'
  while IFS='|' read -r id argv expected budget; do
    bench_case "run:$id" "$argv" "$expected" "$budget"
  done < <(bench_run_cases)
}

print_run_header
sweep_help
if [[ "$MODE" == "full" ]]; then
  sweep_read_only
fi
second_look

# ---------------------------------------------------------------------------
# Report
# ---------------------------------------------------------------------------

report_json() {
  printf '{\n'
  printf '  "generated_at": "%s",\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf '  "runs": %s,\n' "$RUNS"
  printf '  "mode": "%s",\n' "$MODE"
  printf '  "cases": [\n'
  awk 'NR > 1 { printf ",\n" } { printf "    %s", $0 } END { printf "\n" }' \
    "$results_file"
  printf '  ]\n}\n'
}

write_report() {
  [[ -n "$OUTPUT" ]] || return 0
  [[ "$OUTPUT" == /* ]] || OUTPUT="$CALLER_DIR/$OUTPUT"
  report_json >"$OUTPUT"
  printf '\nWrote %s (%s cases)\n' "$OUTPUT" "$case_count"
}

write_report

rm -f "$results_file"

printf '\n%s cases benchmarked.\n' "$case_count"

if [[ "$failed_cases" -gt 0 ]]; then
  printf '::error::%s case(s) did not end as benches/run-cases.txt expects\n' "$failed_cases" >&2
  exit 1
fi
if [[ "$over_budget" -gt 0 ]]; then
  printf '::error::%s case(s) are over their budget in benches/run-cases.txt\n' "$over_budget" >&2
  exit 1
fi
exit 0
