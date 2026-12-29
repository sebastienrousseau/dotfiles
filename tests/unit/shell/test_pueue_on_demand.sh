#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2016
# pueue's daemon runs when somebody queues a task, never because a shell
# started: silent-run and notify-run start it when it is down, in bash, zsh,
# fish and nushell. pueue and pueued are stand-ins that log their calls, so
# that no test leaves a real daemon behind.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: chezmoi is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-pueue.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/bin" "$WORK/home" "$WORK/cache"
CONFIG="$REPO_ROOT/defaults/dot_config"

cat >"$WORK/bin/pueue" <<'EOF'
#!/bin/sh
[ "$1" = status ] && { [ -e "$WORK/up" ]; exit; }
echo "pueue $*" >>"$WORK/calls"
[ "$2" = --print-id ] && echo 7
exit 0
EOF
cat >"$WORK/bin/pueued" <<'EOF'
#!/bin/sh
echo "pueued $*" >>"$WORK/calls"
[ -e "$WORK/broken" ] || : >"$WORK/up"
EOF
chmod +x "${WORK:?}/bin/pueue" "${WORK:?}/bin/pueued"

# rendered FILE: a template of the shell configuration as a user gets it.
: >"$WORK/chezmoi.toml"
rendered() {
  env -i HOME="$WORK/home" PATH="$PATH" chezmoi --config "$WORK/chezmoi.toml" --source "$REPO_ROOT/defaults" \
    --persistent-state "$WORK/state" execute-template <"$CONFIG/$1"
}
rendered shell/51-logic-functions-extra.sh.tmpl >"$WORK/wrappers.sh"
# The start of nushell's configuration reads files that a home has.
rendered nushell/config.nu.tmpl | sed -n '/^# Pueue Background Task Wrappers/,/^# Data pipelines/p' >"$WORK/wrappers.nu"

# sealed COMMAND...: in the sandbox, with the stand-ins first.
sealed() {
  (cd "$WORK" && env -i HOME="$WORK/home" WORK="$WORK" PATH="$WORK/bin:$PATH" TMPDIR="$WORK" "$@")
}

# in_shell SHELL COMMAND: COMMAND with our wrappers; what was called, joined.
in_shell() {
  : >"$WORK/calls"
  local -a run=("$1" -c "source '$WORK/wrappers.sh'; $2")
  case "$1" in
    fish) run=(fish --no-config -c "set -p fish_function_path '$CONFIG/fish/functions'; $2") ;;
    nu) run=(nu --no-config-file -c "source '$WORK/wrappers.nu'; $2") ;;
  esac
  sealed "${run[@]}" >"$WORK/out" 2>&1
  RC=$?
  CALLS="$(paste -sd '|' - <"$WORK/calls")"
}

for shell in bash zsh fish nu; do
  # Run it: a version manager's shim is there without the shell.
  sealed "$shell" -c exit >/dev/null 2>&1 || continue
  rm -f "${WORK:?}/up" "${WORK:?}/broken"

  test_start "queueing_starts_the_daemon_once_$shell"
  in_shell "$shell" 'silent-run make'
  assert_equals "0 pueued -d|pueue add -- make" "$RC $CALLS" "a daemon that is down is started first"
  in_shell "$shell" 'silent-run make'
  assert_equals "0 pueue add -- make" "$RC $CALLS" "one that runs is left alone"

  test_start "a_daemon_that_does_not_start_is_said_$shell"
  rm -f "${WORK:?}/up"
  : >"$WORK/broken"
  in_shell "$shell" 'notify-run make'
  assert_equals "pueued -d" "$CALLS" "nothing is queued"
  assert_file_contains "$WORK/out" "its daemon did not start; run pueued to see why" "and the reason is one command away"
  assert_true "[[ $RC -ne 0 ]]" "with a failing status"
done

test_start "a_shell_start_starts_no_daemon"
if command -v fish >/dev/null 2>&1 && command -v chezmoi >/dev/null 2>&1; then
  rm -f "${WORK:?}/up" "${WORK:?}/broken"
  : >"$WORK/calls"
  : >"$WORK/chezmoi.toml"
  env -i HOME="$WORK/home" PATH="$PATH" chezmoi --config "$WORK/chezmoi.toml" --source "$REPO_ROOT/defaults" \
    --persistent-state "$WORK/state.boltdb" execute-template <"$CONFIG/fish/conf.d/init.fish.tmpl" >"$WORK/init.fish"
  env -i HOME="$WORK/home" WORK="$WORK" XDG_CACHE_HOME="$WORK/cache" PATH="$WORK/bin:/usr/bin:/bin" \
    "$(command -v fish)" --no-config -i -c 'function _cached_eval; end; source $argv[1]; _dotfiles_async_init; echo ready' \
    "$WORK/init.fish" >"$WORK/out" 2>/dev/null
  assert_file_contains "$WORK/out" "ready" "fish's start-up ran to its end"
  assert_equals "" "$(cat "$WORK/calls")" "and asked pueue for nothing"
else
  echo "SKIP: fish and chezmoi are both required"
fi

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
