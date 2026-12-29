#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034,SC2317,SC2329
# proofs/Dotfiles/Setup.lean and SetupState.lean say when a setup stops
# waiting, which scripts it starts beside which, and what it says is left and
# failed. Here install/lib/provision.sh and lib/dot/provision-state.sh answer.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-setup.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" XDG_STATE_HOME="$WORK/state" TMPDIR="$WORK"
mkdir -p "$HOME"
source "$REPO_ROOT/install/lib/provision.sh"

# The clock of the wait: one turn of the loop is one second. Unset, SECONDS is
# a plain variable: bash no longer adds the seconds that really pass.
wait_row() {
  (
    unset SECONDS
    provision_running() { [[ "$ends" == never ]] || ((SECONDS < ends)); }
    _provision_show() { :; }
    _provision_hand_over() { how="handed over"; }
    sleep() { SECONDS=$((SECONDS + 1)); }
    ends="$3" how=ended _PROVISION_DEADLINE="$1"
    SECONDS="$2"
    _provision_follow "$WORK" || true
    printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$SECONDS" "$how"
  )
}
test_start "a_wait_ends_when_the_model_says"
proof_replay setup-wait wait_row

FAKE_OS="" READY=""
uname() { echo "$FAKE_OS"; }
_provision_linux_ready() { [[ "$READY" == yes ]]; }
beside_row() {
  FAKE_OS="$1" READY="$2"
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$(_provision_beside "$3")"
}
test_start "the_same_scripts_go_beside_each_other"
proof_replay setup-beside beside_row

chezmoi() { cat; }
# run_row SYSTEM READY PLAN FAILING ...: a whole run over stub scripts with
# the real names.
run_row() {
  local name printed rc=0 src="$WORK/src" state="$WORK/run-state" work="$WORK/run-work"
  FAKE_OS="$1" READY="$2" _PROVISION_SOURCE="$src"
  rm -rf "${src:?}" "${state:?}" "${work:?}"
  mkdir -p "$src" "$state" "$work"
  for name in $3; do
    [[ " $4 " == *" $name "* ]] && echo 'exit 7' >"$src/$name" || echo 'exit 0' >"$src/$name"
  done
  : >"$state/plan"
  : >"$state/status"
  _provision_prepare "$src" "$state" 0 "$work"
  _provision_all "$src" "$state" "$work" >"$WORK/printed" 2>/dev/null || rc=$?
  printed="$(sed -n 's/^   ⇉ \([^ ]*\) .*/+\1/p; s/^   → \(.*\)/=\1/p' "$WORK/printed" |
    sed -E 's/^(.)run_(onchange|once)_([0-9]+-|install_)/\1/; s/\.sh(\.tmpl)?$//' | paste -sd' ' -)"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$printed" \
    "$(provision_left "$state")" "$(provision_failed "$state")" "$rc"
}
test_start "a_run_starts_reports_and_fails_as_the_model_does"
proof_replay setup-run run_row

# state_row PLAN STATUS ...: what doctor says of these two files.
state_row() {
  local state="$WORK/files"
  mkdir -p "$state"
  tr ' ' '\n' <<<"$1" >"$state/plan"
  [[ -z "$2" ]] || tr ' ' '\n' <<<"$2" | tr ':' ' ' >"$state/status"
  [[ -n "$2" ]] || : >"$state/status"
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$(provision_left "$state")" "$(provision_failed "$state")"
}
test_start "what_is_left_and_what_failed_is_what_the_model_says"
proof_replay setup-state state_row

# prepare_row ALL HASH RECORDED: a script whose content is number HASH (never:
# it cannot be rendered) and whose last success held number RECORDED.
prepare_row() {
  local dir="$WORK/prepare" name=run_onchange_10-x.sh.tmpl all=0 planned=no
  rm -rf "${dir:?}"
  mkdir -p "$dir/src" "$dir/state" "$dir/work"
  echo "content $2" >"$dir/src/$name"
  : >"$dir/state/plan"
  [[ "$3" == never ]] || echo "$name $(echo "content $3" | _provision_sha256 /dev/stdin)" >"$dir/state/hashes"
  [[ "$1" == no ]] || all=1
  (
    [[ "$2" != never ]] || chezmoi() { return 1; }
    _provision_prepare "$dir/src" "$dir/state" "$all" "$dir/work"
  )
  ! grep -qx "$name" "$dir/state/plan" || planned=yes
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$planned"
}
test_start "a_script_is_planned_when_the_model_says"
proof_replay setup-prepare prepare_row

print_summary
