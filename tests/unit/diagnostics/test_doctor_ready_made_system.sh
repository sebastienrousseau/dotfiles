#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# A computer whose files came with its system (an image such as Beonux) has no
# dotfiles source. dot doctor reports what that system leaves out as a note
# there, and still as a fault where dotfiles are set up.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/ready-made.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/home" "$WORK/bin" "$WORK/source"
# A chezmoi whose files differ from what the source says.
printf '#!/bin/sh\ncase "$1" in source-path) echo "$FAKE_SOURCE" ;; verify) exit 1 ;; esac\n' >"$WORK/bin/chezmoi"
chmod +x "${WORK:?}/bin/chezmoi"

# doctor SOURCE: what it says, with only the basic programs on PATH.
doctor() {
  env -i HOME="$WORK/home" PATH="$WORK/bin:/usr/bin:/bin" TERM=dumb NO_COLOR=1 FAKE_SOURCE="$1" \
    bash -c '
      source "$1/lib/dot/sdk.sh"
      set +e
      source "$1/plugins/doctor/libexec/diagnose/toolchain.sh"
      check_cmd() { false; }
      _section() { :; }
      _ok() { echo "ok|$1|$2"; }
      _warn() { echo "warn|$1|$2"; }
      _fail() { echo "fail|$1|$2"; }
      _doctor_chezmoi_state
      _missing atuin
      # In a variable first: bash 3.2 takes {/,/^} for a list inside "$(...)".
      two="$(sed -n -e "/^_doctor_update_tooling() [{]/,/^[}]/p" -e "/^_doctor_atuin_history_filter() [{]/,/^[}]/p" "$1/plugins/doctor/libexec/diagnose.sh")"
      eval "$two"
      _doctor_update_tooling
      _doctor_atuin_history_filter
    ' _ "$REPO_ROOT" 2>&1
}

test_start "ready_made_system_has_no_fault"
out="$(doctor "$WORK/none")"
assert_equals "" "$(grep -E '^(warn|fail)' <<<"$out")" "nothing that was left out is a fault"
for what in "chezmoi state|no dotfiles are set up" "atuin|not part of this system" "fish_plugins|not part of this system" "atuin config|atuin is not part"; do
  assert_contains "ok|$what" "$out" "${what%%|*} is still named"
done

test_start "own_dotfiles_keep_their_faults"
out="$(doctor "$WORK/source")"
for what in "fail|chezmoi state|drifted" "warn|atuin|not installed" "fail|fish_plugins|missing" "warn|atuin config|not found"; do
  assert_contains "$what" "$out" "$what"
done

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
