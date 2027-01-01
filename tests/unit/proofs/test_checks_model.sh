#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034,SC2317,SC2329
# proofs/Dotfiles/Checks.lean says what the results of the checks add up to,
# and Version.lean which of two versions is the newer. Here the real scripts
# count and compare: each is run whole, with its checks replaced by ones that
# give the results of a row.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-checks.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/config" XDG_DATA_HOME="$WORK/data"
export XDG_STATE_HOME="$WORK/state" XDG_CACHE_HOME="$WORK/cache" NO_COLOR=1 DOTFILES_SHOW_LOGO=0
mkdir -p "$HOME"
mkdir -p "$WORK/tree/plugins/"{doctor,shell,security}/libexec "$WORK/tree/plugins/shell/data"
ln -s "$REPO_ROOT/lib" "$WORK/tree/lib"
ln -s "$REPO_ROOT/plugins/doctor/libexec/diagnose" "$WORK/tree/plugins/doctor/libexec/diagnose"
ln -s "$REPO_ROOT/plugins/doctor/libexec/check-cmd.sh" "$WORK/tree/plugins/doctor/libexec/check-cmd.sh"
ln -s "$REPO_ROOT/plugins/security/libexec/settings.sh" "$WORK/tree/plugins/security/libexec/settings.sh"

# without_main PART/SCRIPT FROM: a copy in WORK/tree without its lines from FROM on,
# which run it, so that its functions can be called.
without_main() {
  local file="plugins/${1%/*}/libexec/${1##*/}.sh"
  local copy="$WORK/tree/$file"
  cp "$REPO_ROOT/$file" "$WORK/whole"
  sed "/^$2\$/,\$d" "$WORK/whole" >"$copy"
}
without_main doctor/health _health_main
without_main doctor/diagnose _doctor_main
without_main shell/alias-governance _gov_main
without_main security/security-score print_header

health() (
  source "$WORK/tree/plugins/doctor/libexec/health.sh" --json
  run_checks() { for result in $results; do check a "$result" b; done; }
  _health_main
)
doctor() (
  source "$WORK/tree/plugins/doctor/libexec/diagnose.sh"
  for section in $(compgen -A function _doctor_); do
    case "$section" in
      _doctor_main | _doctor_summary) ;;
      _doctor_core_shells) eval "$section() { for result in \$results; do \"_\${result/#pass/ok}\" a b; done; }" ;;
      *) eval "$section() { :; }" ;;
    esac
  done
  _doctor_main
)

test_start "health_json_holds_a_message_as_it_is"
message='C:\path "quoted" \n'
got="$(
  source "$WORK/tree/plugins/doctor/libexec/health.sh" --json
  run_checks() { check 'a\b' warn "$message"; }
  _health_main 2>/dev/null
)"
assert_equals "a\\b|$message" "$(python3 -c 'import json, sys
r = json.load(sys.stdin)["results"][0]
print(r["check"] + "|" + r["message"])' <<<"$got" 2>&1)" "a backslash and a quote survive"

score_of() { sed -n 's/^ *"score": \([0-9]*\),*$/\1/p' "$1"; }
checks_row() {
  local results="$1" one=0 other=0
  health >"$WORK/out" 2>/dev/null || one=$?
  doctor >/dev/null 2>&1 || other=$?
  [[ "$one" == "$other" ]] || one="$one, and doctor $other"
  printf '%s\t%s\t%s\n' "$1" "$(score_of "$WORK/out")" "$one"
}
test_start "the_scripts_find_all_they_load"
results=pass
assert_equals "" "$({ health && doctor; } 2>&1 >/dev/null | grep -F "No such file")" "in the copy"

test_start "the_checks_add_up_as_in_the_model"
proof_replay checks checks_row

test_start "the_security_score_is_the_models"
points_row() { # inside the subshell below, so that the script loads once
  local p
  TOTAL_POINTS=0 MAX_POINTS=0 CAT_NAMES=() CAT_SCORES=()
  for p in $1; do add_points c "${p%/*}" "${p#*/}" d; done
  print_summary >"$WORK/out"
  printf '%s\t%s\t%s\n' "$1" "$(score_of "$WORK/out")" "$(sed -n 's/^ *"grade": "\(.*\)",$/\1/p' "$WORK/out")"
}
differences="$(
  source "$WORK/tree/plugins/security/libexec/security-score.sh" --json
  set +e
  proof_replay checks-points points_row 2>&1
)"
assert_contains "the code answers every row" "$differences" "it was replayed"
assert_equals "" "$(grep -A9 'Actual' <<<"$differences")" "no row differs"

version_row() { printf '%s\t%s\t%s\n' "$1" "$2" "$(version_ge "v$1" "$2" && echo yes || echo no)"; }
test_start "versions_compare_as_in_the_model"
source "$WORK/tree/plugins/shell/libexec/alias-governance.sh"
set +e
proof_replay versions version_row

print_summary
