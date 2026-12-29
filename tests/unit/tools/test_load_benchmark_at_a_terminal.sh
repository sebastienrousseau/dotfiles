#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# bin/dot-load-benchmark-pty types into a zsh in a terminal of its own and
# measures until that shell says it is ready. Stand-ins for zsh: one that is
# ready the second time it is asked, one that never is, one that is gone.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! PYTHON="$(python3 -c 'import sys; print(sys.executable)' 2>/dev/null)"; then
  test_start "load_benchmark_at_a_terminal"
  test_skip "python3 is not installed"
  print_summary
  exit 0
fi
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/load-pty.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/ready" "$WORK/never" "$WORK/gone" "$WORK/none"
cat >"$WORK/ready/zsh" <<END_ZSH
#!$BASH
asked=0
while read -r line; do
  echo "\$line" >>"$WORK/typed"
  case "\$line" in
    "echo "*) eval "\$line" ;;
    "dot load --status; echo "*)
      asked=\$((asked + 1))
      $(type -P sleep) 0.1
      [[ \$asked -lt 2 || "\$0" == *never* ]] && echo loading || echo ready
      eval "\${line#*; }"
      ;;
    exit) exit 0 ;;
  esac
done
END_ZSH
printf '#!%s\nexit 0\n' "$BASH" >"$WORK/gone/zsh"
chmod +x "${WORK:?}/ready/zsh" "${WORK:?}/gone/zsh"
cp "$WORK/ready/zsh" "$WORK/never/zsh"

# bench SHELL ARG...: sets OUT and RC.
bench() {
  local shell="$1"
  shift
  : >"$WORK/typed"
  RC=0
  OUT="$(HOME="$WORK" PATH="$WORK/$shell" "$PYTHON" "$REPO_ROOT/bin/dot-load-benchmark-pty" "$@" 2>&1 </dev/null)" || RC=$?
}

test_start "each_run_is_timed_until_the_shell_is_ready"
bench ready 2 5
assert_equals "0" "$RC" "it succeeds"
assert_equals "dot load readiness benchmark (pty) runs=2, timeout=5.0s
  run 1: N ms
  run 2: N ms
avg: N ms" "$(sed -E 's/[0-9]+\.[0-9]+ ms/N ms/' <<<"$OUT")" "with a line for each and the average"
assert_equals "2" "$(grep -c '^dot load --background$' "$WORK/typed")" "the layers load as they do for a person"
assert_equals "4" "$(grep -c '^dot load --status' "$WORK/typed")" "and no question is asked before the last was answered"

test_start "a_shell_that_is_never_ready_is_no_figure"
bench never 1 0.5
assert_equals "1" "$RC" "it fails"
assert_equals "  run 1: timeout" "$(tail -n 1 <<<"$OUT")" "and gives no average"

test_start "a_shell_that_ends_at_once_is_no_figure"
bench gone 1 0.5
assert_equals "1|  run 1: timeout" "$RC|$(tail -n 1 <<<"$OUT")" "nor a traceback"

test_start "what_is_missing_is_said_in_one_line"
bench none
assert_equals "1|dot-load-benchmark-pty: zsh is not installed, and this times an interactive zsh" "$RC|$OUT" "without zsh"
bench ready many
assert_equals "2|Usage: dot-load-benchmark-pty [RUNS] [SECONDS]" "$RC|$OUT" "with a number that is none"
bench ready 0
assert_equals "2|Usage: dot-load-benchmark-pty [RUNS] [SECONDS]" "$RC|$OUT" "with no run at all"

print_summary
