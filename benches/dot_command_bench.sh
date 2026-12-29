#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# dot_command_bench.sh — per-command benchmark sweep for the `dot` CLI.
#
# Complements the two performance gates that already exist:
#
#   tools/ci/dot-cli-startup-bench.sh   one command (`dot version`), asserted
#                                       against a per-OS budget.
#   benches/bench.sh          interactive shell startup, asserted
#                                       against calibrated thresholds.
#
# This script is the breadth half: it times EVERY routed subcommand rather
# than one representative, so a regression in a single command's cold start
# cannot hide behind an aggregate.
#
# What fails it
# -------------
# A case that does not end with the exit status benches/run-cases.txt expects
# fails the run: a command that stops at once is fast, and its time says
# nothing. Times are recorded, not asserted, unless --budget-ms sets a ceiling.
#
# Usage:
#   benches/dot_command_bench.sh                 # help sweep
#   benches/dot_command_bench.sh --full          # + the invocations
#   benches/dot_command_bench.sh --list-ids      # ids, one per line
#   benches/dot_command_bench.sh --output b.json
#   benches/dot_command_bench.sh --runs 5 --budget-ms 2000
#
# Every id printed by --list-ids is referenceable from the Benchmark column of
# docs/reference/FEATURE-MATRIX.md, and scripts/qa/check-feature-matrix.sh
# fails when the matrix names an id this script does not produce.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/.." && pwd)}"
# shellcheck source=timing.sh
source "$SCRIPT_DIR/timing.sh"
DOT_BIN="$REPO_ROOT/bin/dot"

MODE="help"
OUTPUT=""
RUNS="${DOT_BENCH_RUNS:-3}"
BUDGET_MS="${DOT_BENCH_BUDGET_MS:-0}"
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
      --budget-ms)
        BUDGET_MS="${2:-0}"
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

# The invocations: the command doing its work, not just rendering help. The
# table says what each column means. `help:` rows there only state an exit
# status, and `-` rows a reason for having no case.
bench_run_cases() {
  grep -vE '^(#|-\||help:|$)' "$REPO_ROOT/benches/run-cases.txt"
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

BENCH_SANDBOX="$(mktemp -d -t dot-bench.XXXXXX)"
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
  # `dot attest verify` builds its verifier with it, from the network.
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
stub_host_commands
write_home_fixtures
write_registry_fixture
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

# measure_ms <argv> <expected status>: print the median of RUNS runs in ms.
# Returns 1, with what was seen on stdout, when a run ends with another status.
measure_ms() {
  local samples=() i out
  for ((i = 0; i < RUNS; i++)); do
    # shellcheck disable=SC2086 # the argv column is split into words
    out="$(TIME_ONCE_LOG="$BENCH_SANDBOX/last.log" _time_once bash "$DOT_BIN" $1 </dev/null)" || {
      printf '%s' "$out"
      return 1
    }
    if ! status_expected "${out%% *}" "$2"; then
      printf 'exit %s, expected %s' "${out%% *}" "$2"
      return 1
    fi
    samples+=("${out##* }")
  done
  _median "${samples[@]}"
}

# ---------------------------------------------------------------------------
# Sweep
# ---------------------------------------------------------------------------

results_file="$(umask 077 && mktemp)"
over_budget=0
failed_cases=0
case_count=0

# bench_case <id> <argv> <expected status>
bench_case() {
  local id="$1" argv="$2" ms
  case_count=$((case_count + 1))
  if ! ms="$(measure_ms "$argv" "$3")"; then
    failed_cases=$((failed_cases + 1))
    printf '::error::%s: dot %s: %s\n' "$id" "$argv" "$ms" >&2
    tail -n 5 "$BENCH_SANDBOX/last.log" | sed 's/^/    | /' >&2
    return 0
  fi
  printf '{"id":"%s","argv":"%s","median_ms":%s}\n' "$id" "$argv" "$ms" \
    >>"$results_file"
  if [[ "$BUDGET_MS" -gt 0 && "$ms" -gt "$BUDGET_MS" ]]; then
    printf '  %-46s %6sms  (> %sms)\n' "$id" "$ms" "$BUDGET_MS" >&2
    over_budget=$((over_budget + 1))
  else
    printf '  %-46s %6sms\n' "$id" "$ms"
  fi
}

print_run_header() {
  printf 'dot per-command benchmark sweep\n'
  printf '  dispatcher : %s\n' "$DOT_BIN"
  printf '  mode       : %s\n' "$MODE"
  printf '  runs       : %s\n\n' "$RUNS"
}

sweep_help() {
  local cmd
  printf 'help cold-start (every routed command)\n'
  while IFS= read -r cmd; do
    [[ -n "$cmd" ]] || continue
    bench_case "help:$cmd" "$cmd --help" "$(expected_help_status "$cmd")"
  done < <(bench_help_ids)
}

sweep_read_only() {
  local id argv expected
  printf '\ninvocations\n'
  while IFS='|' read -r id argv expected; do
    bench_case "run:$id" "$argv" "$expected"
  done < <(bench_run_cases)
}

print_run_header
sweep_help
if [[ "$MODE" == "full" ]]; then
  sweep_read_only
fi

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
if [[ "$BUDGET_MS" -gt 0 && "$over_budget" -gt 0 ]]; then
  printf '::error::%s case(s) exceeded the %sms budget\n' "$over_budget" "$BUDGET_MS" >&2
  exit 1
fi
exit 0
