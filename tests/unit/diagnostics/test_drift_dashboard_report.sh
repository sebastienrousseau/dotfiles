#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Behavioural coverage for plugins/doctor/libexec/drift-dashboard.sh — all four
# drift classes (managed, untracked source, orphan deployed, stale source),
# both output modes and the exit contract.
#
# `chezmoi` and `git` are replaced by PATH-shadowing stubs written into the
# sandbox, so every class can be produced on demand without touching the
# host's chezmoi state.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

DRIFT="$REPO_ROOT/plugins/doctor/libexec/drift-dashboard.sh"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox

BIN="$DOTFILES_COV_TMPDIR/bin"
OUTF="$DOTFILES_COV_TMPDIR/drift-out.txt"
SRC="$DOTFILES_COV_TMPDIR/src"
# As in a real checkout: chezmoi's source is defaults/, and .git is above it.
mkdir -p "$SRC/.git" "$SRC/defaults/.chezmoitemplates"
echo defaults >"$SRC/.chezmoiroot"

# Stub chezmoi: each subcommand's answer comes from a file we rewrite per
# test, so one stub covers every drift shape.
cat >"$BIN/chezmoi" <<'STUB'
#!/usr/bin/env bash
case "${1:-}" in
  status)      cat "$DRIFT_FIX/status" 2>/dev/null; [[ ! -f "$DRIFT_FIX/fails" ]] || { echo "chezmoi: no such host" >&2; exit 1; } ;;
  source-path) cat "$DRIFT_FIX/src-dir" 2>/dev/null ;;
  diff)        echo "stub chezmoi diff $*" ;;
  *)           : ;;
esac
exit 0
STUB
chmod +x "$BIN/chezmoi"

export DRIFT_FIX="$DOTFILES_COV_TMPDIR/fix"
mkdir -p "$DRIFT_FIX"
: >"$DRIFT_FIX/status"
printf '%s\n' "$SRC/defaults" >"$DRIFT_FIX/src-dir"

# Stub git so `git -C <src> ls-files --others` reports what we choose.
cat >"$BIN/git" <<'STUB'
#!/usr/bin/env bash
for a in "$@"; do
  if [[ "$a" == "ls-files" ]]; then
    cat "$DRIFT_FIX/untracked" 2>/dev/null
    exit 0
  fi
done
exit 0
STUB
chmod +x "$BIN/git"
: >"$DRIFT_FIX/untracked"

drift() {
  bash "$DRIFT" "$@" >"$OUTF" </dev/null
  RC=$?
  return 0
}
out_has() { assert_file_contains "$OUTF" "$1" "${2:-output contains $1}"; }

test_start "script_exists_and_parses"
assert_file_exists "$DRIFT" "drift-dashboard.sh must exist"
assert_true "bash -n '$DRIFT'" "valid bash syntax"

test_start "help_exits_before_any_probing"
drift --help
assert_equals 0 "$RC" "rc"
out_has "Usage: drift-dashboard.sh" "usage"
out_has "--json" "documents json mode"

test_start "clean_tree_reports_no_drift_and_exits_0"
drift
assert_equals 0 "$RC" "rc"
out_has "Dotfiles Drift Dashboard" "header"
out_has "Managed drift" "class 1"
out_has "Untracked source" "class 2"
out_has "Orphan deployed" "class 3"
out_has "Stale source" "class 4"
out_has "no drift detected" "verdict"

test_start "clean_tree_json_is_all_zeroes"
drift --json
assert_equals 0 "$RC" "rc"
assert_equals "0" "$(jq -r .total <"$OUTF")" "total"
assert_equals "0" "$(jq -r .managed_drift <"$OUTF")" "managed"
assert_equals "0" "$(jq -r .stale_source <"$OUTF")" "stale"

test_start "nothing_compared_is_unknown_not_clean"
: >"$DRIFT_FIX/fails"
drift
assert_equals 1 "$RC" "rc"
out_has "unknown: chezmoi could not compare the files" "says so"
out_has "chezmoi: no such host" "with chezmoi's own reason"
assert_false "grep -q 'no drift detected' '$OUTF'" "and does not call it clean"
drift --json
assert_equals 1 "$RC" "rc of --json"
assert_equals "null null null 0" "$(jq -r '"\(.managed_drift) \(.stale_source) \(.total) \(.orphan_deployed)"' <"$OUTF")" "null where unknown"
rm -f "${DRIFT_FIX:?}/fails"

test_start "managed_drift_is_counted_and_listed"
printf ' M .zshrc\n A .gitconfig\n' >"$DRIFT_FIX/status"
drift
assert_equals 1 "$RC" "any drift exits 1"
out_has "2 file(s)" "count"
out_has ".zshrc" "status echoed"
out_has "Total drift signals" "summary"

test_start "managed_drift_is_counted_in_json"
drift -j
assert_equals 1 "$RC" "rc"
assert_equals "2" "$(jq -r .managed_drift <"$OUTF")" "managed count"
assert_equals "2" "$(jq -r .total <"$OUTF")" "total"

test_start "diff_flag_appends_the_chezmoi_diff"
drift --diff
assert_equals 1 "$RC" "rc"
out_has "chezmoi diff (excluding" "section"
out_has "stub chezmoi diff" "diff output included"

test_start "diff_can_be_requested_by_environment"
DOTFILES_DRIFT_SHOW_DIFF=1 drift
assert_equals 1 "$RC" "rc"
out_has "stub chezmoi diff" "env var honoured"

test_start "untracked_source_files_are_counted"
: >"$DRIFT_FIX/status"
printf 'notes.md\nwip.sh\n' >"$DRIFT_FIX/untracked"
drift
assert_equals 1 "$RC" "rc"
out_has "2 file(s) in chezmoi source not tracked by git" "warning"
out_has "wip.sh" "file listed"

test_start "a_file_of_an_older_release_is_an_orphan"
: >"$DRIFT_FIX/untracked"
printf '# about\n.local/bin/old abc def\n.local/bin/gone abc\n' >"$SRC/defaults/.chezmoitemplates/dropped-files"
mkdir -p "$HOME/.local/bin" && echo mine >"$HOME/.local/bin/old"
drift
assert_equals 1 "$RC" "rc"
out_has "1 file(s) of an older release" "the one that is there"
out_has ".local/bin/old" "by name"
rm -f "$HOME/.local/bin/old"

test_start "a_change_of_yours_that_the_next_apply_overwrites_is_stale"
printf ' M .updated\nMM .edited\nDA .deleted\nM  .same\n R scripts/x.sh\n' >"$DRIFT_FIX/status"
drift --json
assert_equals "3 2 5" "$(jq -r '"\(.managed_drift) \(.stale_source) \(.total)"' <"$OUTF")" "each file once"
drift
assert_equals 1 "$RC" "rc"
out_has "2 file(s) you changed" "stale warning"
assert_equals ".edited .deleted" "$(sed -n '/you changed/,/^$/p' "$OUTF" | grep '^\.' | paste -sd' ' -)" "with their names"

test_start "a_home_that_was_just_applied_has_no_drift"
: >"$DRIFT_FIX/status"
printf 'deployed.conf\n' >"$DRIFT_FIX/managed"
echo source >"$SRC/defaults/deployed.conf" && touch -t 202001010000 "$SRC/defaults/deployed.conf"
echo source >"$HOME/deployed.conf"
drift
assert_equals 0 "$RC" "every file is newer than its source, and that is no drift"
out_has "no drift detected" "clean"

test_start "missing_chezmoi_is_a_prerequisite_failure"
NOCM="$DOTFILES_COV_TMPDIR/nocm"
mkdir -p "$NOCM"
ln -sf "$(command -v bash)" "$NOCM/bash"
for c in jq python3 wc tr git sed grep cat head date printf uname dirname basename tty locale; do
  p="$(command -v "$c" 2>/dev/null)" && ln -sf "$p" "$NOCM/$c"
done
PATH="$NOCM" drift 2>"$OUTF.err"
assert_equals 2 "$RC" "rc"
# The error is a diagnostic: stderr only (ADR-020 N14, ui_err since v0.2.548).
assert_file_contains "$OUTF.err" "chezmoi" "error names the missing tool"
assert_true "! grep -q 'not found' '$OUTF'" "the error stays off stdout"

test_start "missing_chezmoi_reports_json_when_asked"
PATH="$NOCM" drift --json
assert_equals 2 "$RC" "rc"
assert_equals "chezmoi not found" "$(jq -r .error <"$OUTF")" "json error"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
