#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# Small entry points whose only coverage came from exercise runs that
# asserted nothing: the zsh completion script, dot-load-benchmark's option
# handling, the git pre-commit wrapper and the WSL contract runner. Each
# is run and its outcome checked.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"

WORK="$(mktemp -d -t dot-entrypoints.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

# run <cmd…> — capture combined output in OUT and the exit code in RC.
run() {
  RC=0
  OUT="$("$@" 2>&1)" || RC=$?
}

# ── dot_completion ────────────────────────────────────────────────────────
COMPLETION="$REPO_ROOT/defaults/dot_local/bin/executable_dot_completion"
test_start "completion_help"
run bash "$COMPLETION" --help
assert_equals "0" "$RC" "--help exits 0"
assert_contains "Usage: dot_completion" "$OUT" "prints its usage"

test_start "completion_prints_the_zsh_script_outside_zsh"
# Outside zsh it prints what `dot cli completion show zsh` prints: the
# script generated from the manifests.
run env PATH="$REPO_ROOT/bin:$PATH" HOME="$(mktemp -d)" bash "$COMPLETION"
assert_equals "0" "$RC" "exits 0"
assert_contains "#compdef dot" "$OUT" "prints the zsh completion"
assert_contains "'system:updates, cleanup, scheduled maintenance'" "$OUT" "with each domain and its summary"

# ── dot-load-benchmark options ────────────────────────────────────────────
BENCH="$REPO_ROOT/defaults/dot_local/bin/executable_dot-load-benchmark"
test_start "load_benchmark_help"
run bash "$BENCH" --help
assert_equals "0" "$RC" "--help exits 0"
assert_contains "Usage: dot-load-benchmark [runs]" "$OUT" "prints its usage"

test_start "load_benchmark_rejects_an_unknown_option"
run bash "$BENCH" --bogus
assert_equals "2" "$RC" "an unknown option exits 2"
assert_contains "Unknown option: --bogus" "$OUT" "and is named"

test_start "load_benchmark_rejects_a_bad_run_count"
run bash "$BENCH" 0
assert_equals "2" "$RC" "zero runs exits 2"
assert_contains "Invalid runs value: 0" "$OUT" "and says why"

test_start "load_benchmark_without_zsh"
run env PATH="$(host_path_without "$WORK/nozsh" zsh)" bash "$BENCH" 1
assert_equals "1" "$RC" "exits 1"
assert_contains "zsh is not installed" "$OUT" "and names what is missing"

# ── git pre-commit wrapper ────────────────────────────────────────────────
# A checkout with a copy of the hook and recording stubs for the two scripts
# it runs: the hook runs those of the checkout being committed, so it runs
# from inside it. (Line coverage does not credit a run of a copy; the
# behaviour is what is pinned here.)
HOOKTREE="$WORK/hooktree"
git init -q "$HOOKTREE"
mkdir -p "$HOOKTREE/scripts/git-hooks" "$HOOKTREE/scripts/diagnostics"
cp "$REPO_ROOT/scripts/git-hooks/pre-commit" "$HOOKTREE/scripts/git-hooks/pre-commit"
for s in diagnostics/secret-governance.sh git-hooks/pre-commit-audit.sh; do
  printf '#!/usr/bin/env bash\necho "ran %s"\nexit "${STUB_RC:-0}"\n' "$s" >"$HOOKTREE/scripts/$s"
  chmod +x "$HOOKTREE/scripts/$s"
done

test_start "precommit_runs_both_checks"
run bash -c 'cd "$1" && bash scripts/git-hooks/pre-commit' _ "$HOOKTREE"
assert_equals "0" "$RC" "both checks pass, the hook passes"
assert_contains "ran diagnostics/secret-governance.sh" "$OUT" "the secret check ran"
assert_contains "ran git-hooks/pre-commit-audit.sh" "$OUT" "the audit ran"

test_start "precommit_fails_when_a_check_fails"
STUB_RC=1 run bash -c 'cd "$1" && bash scripts/git-hooks/pre-commit' _ "$HOOKTREE"
assert_not_equals "0" "$RC" "a failing check fails the commit"

test_start "precommit_skips_checks_that_are_absent"
rm -f "$HOOKTREE/scripts/diagnostics/secret-governance.sh"
run bash -c 'cd "$1" && bash scripts/git-hooks/pre-commit' _ "$HOOKTREE"
assert_equals "0" "$RC" "a missing check is skipped"
assert_contains "ran git-hooks/pre-commit-audit.sh" "$OUT" "the other still runs"

# ── WSL contract runner ───────────────────────────────────────────────────
WSLTREE="$WORK/wsltree"
mkdir -p "$WSLTREE/scripts" "$WSLTREE/tests/unit/misc" "$WSLTREE/tests/unit/functions"
ln -s "$REPO_ROOT/scripts/qa" "$WSLTREE/scripts/qa"
for t in misc/test_platform_coverage.sh functions/test_platform_detection_behavior.sh; do
  printf 'echo "suite %s"\nexit "${STUB_RC:-0}"\n' "$t" >"$WSLTREE/tests/unit/$t"
done

test_start "wsl_contract_runs_both_suites"
run bash -c 'cd "$1" && bash scripts/qa/wsl-contract.sh' _ "$WSLTREE"
assert_equals "0" "$RC" "both suites pass, the contract passes"
assert_contains "suite misc/test_platform_coverage.sh" "$OUT" "the platform library ran, WSL branches included"
assert_contains "suite functions/test_platform_detection_behavior.sh" "$OUT" "platform detection ran"

test_start "wsl_contract_fails_when_a_suite_fails"
STUB_RC=1 run bash -c 'cd "$1" && bash scripts/qa/wsl-contract.sh' _ "$WSLTREE"
assert_not_equals "0" "$RC" "a failing suite fails the contract"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ $TESTS_FAILED -eq 0 ]]
