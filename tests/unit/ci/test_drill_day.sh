#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# tools/ci/drill-day.sh changes $HOME, so the whole day runs only in CI. Here:
# it refuses anywhere else, and a result that is not the expected one stops
# it, with a checkout whose installer and dot are stubs.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/drill-day.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
FAKE="$WORK/checkout"
mkdir -p "${FAKE:?}/tools/ci" "${FAKE:?}/bin"
trace_copy "$REPO_ROOT/tools/ci/drill-day.sh" "${FAKE:?}/tools/ci/"
printf '#!/bin/sh\necho "dot 1.2.3"\n' >"${FAKE:?}/bin/dot"
chmod +x "${FAKE:?}/bin/dot"
# The installer puts there a dot of the version in $FAKE_VERSION, which does
# nothing else.
cat >"${FAKE:?}/install.sh" <<'EOF'
echo "installer: $*"
mkdir -p "${HOME:?}/.local/bin"
printf '#!/bin/sh\necho "dot %s"\n' "$FAKE_VERSION" >"${HOME:?}/.local/bin/dot"
chmod +x "${HOME:?}/.local/bin/dot"
EOF
git -C "$FAKE" init -q
git -C "$FAKE" add -A
git -C "$FAKE" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qm test

# day HOME [VAR=VALUE…]: run the drill there; OUT and RC.
day() {
  local home="$WORK/$1"
  shift
  mkdir -p "$home"
  RC=0
  # COV_ROOT: the copy counts as the script itself when coverage is measured.
  OUT="$(env -u GITHUB_ACTIONS -u DRILL_DISPOSABLE HOME="$home" COV_ROOT="$FAKE" "$@" \
    bash "$FAKE/tools/ci/drill-day.sh" </dev/null 2>&1)" || RC=$?
}

test_start "refuses_a_machine_that_is_not_disposable"
day mine FAKE_VERSION=1.2.3
assert_equals "2" "$RC" "exit 2"
assert_contains "disposable machine" "$OUT" "and says why"
assert_equals "" "$(ls -A "$WORK/mine")" "the home is untouched"

test_start "refuses_a_home_that_has_the_dotfiles"
mkdir -p "$WORK/used/.dotfiles"
day used DRILL_DISPOSABLE=1 FAKE_VERSION=1.2.3
assert_equals "1" "$RC" "it fails"
assert_contains "exists already" "$OUT" "and says why"
assert_not_contains "installer:" "$OUT" "before anything is installed"

test_start "stops_at_the_first_unexpected_result"
day wrong DRILL_DISPOSABLE=1 FAKE_VERSION=9.9.9
assert_equals "1" "$RC" "a wrong version fails the drill"
assert_contains 'dot --version: expected "dot 1.2.3", got "dot 9.9.9"' "$OUT" "with both results"
assert_contains "stopped at the step install" "$OUT" "and the step"
assert_not_contains "== new_shell" "$OUT" "nothing after it runs"

test_start "a_step_that_passes_goes_on_to_the_next"
day right DRILL_DISPOSABLE=1 FAKE_VERSION=1.2.3
assert_contains "installer: --force --minimal" "$OUT" "the clone's own installer ran"
assert_contains "== new_shell" "$OUT" "the next step starts"
assert_not_equals "0" "$RC" "a dot that does nothing never passes the day"

test_start "lists_the_steps"
steps="$(bash "$FAKE/tools/ci/drill-day.sh" --list)"
for step in install new_shell add_file sync theme tool secret doctor update_dry_run rollback; do
  assert_contains "$step" "$steps" "the day has $step"
done

print_summary
