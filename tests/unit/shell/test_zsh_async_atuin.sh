#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# atuin records each command without holding it back
# (rc.d/25-async-prompt.zsh).
#
# `atuin history start` ran before every command and the shell waited for it.
# Runs the hooks against an atuin that takes 0.5 s to answer and logs its calls.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v zsh >/dev/null 2>&1 || ! zsh -fc 'zmodload zsh/system' 2>/dev/null; then
  echo "SKIP: zsh with zsh/system is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

SANDBOX="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "${SANDBOX:?}"' EXIT
LOG="$SANDBOX/log"
mkdir -p "$SANDBOX/bin" "$SANDBOX/work"
cat >"$SANDBOX/bin/atuin" <<EOF
#!/bin/sh
case "\$2" in
  start)
    sleep 0.5
    echo "start \$ATUIN_SHELL \$(basename "\$PWD") [\$5]" >>"$LOG"
    [ "\$5" = " secret" ] || echo "id-of-\$5"
    ;;
  end) shift 2; echo "end \$*" >>"$LOG" ;;
esac
EOF
chmod +x "${SANDBOX:?}/bin/atuin"

# The hooks as `atuin init zsh` writes them, shortened.
cat >"$SANDBOX/drive.zsh" <<'EOF'
zmodload zsh/datetime
_atuin_preexec() {
  local id
  id=$(ATUIN_SHELL=zsh atuin history start --hook -- "$1" 2>/dev/null)
  export ATUIN_HISTORY_ID="$id"
  __atuin_preexec_time=${EPOCHREALTIME-}
}
_atuin_precmd() {
  local EXIT="$?"
  [[ -z "${ATUIN_HISTORY_ID:-}" ]] && return 0
  (atuin history end --hook --exit $EXIT -- $ATUIN_HISTORY_ID >/dev/null 2>&1 &)
  export ATUIN_HISTORY_ID=""
}
source $1
_dot_async_atuin
cd $2/work
t=$EPOCHREALTIME
_atuin_preexec 'make all'
print "held=$(( EPOCHREALTIME - t < 0.3 ? 0 : 1 ))"
print "inherited=$(/bin/sh -c "[ -e /dev/fd/${_DOT_ATUIN_FD:-none} ] && echo yes || echo no")"
cd ..
(exit 3)
_atuin_precmd
print "after=$(( EPOCHREALTIME - t < 0.4 ? 0 : 1 ))"
_atuin_preexec ' secret'
true
_atuin_precmd
true
_atuin_precmd
print "open=${_DOT_ATUIN_FD:-none}"
EOF

# drive VAR=VALUE...: run the hooks with those settings; sets out and LOG.
drive() {
  : >"$LOG"
  out="$(env PATH="$SANDBOX/bin:$PATH" "$@" zsh -f "$SANDBOX/drive.zsh" \
    "$REPO_ROOT/defaults/dot_config/zsh/rc.d/25-async-prompt.zsh" "$SANDBOX" 2>&1)"
  # The records are made after the shell has gone on, or ended.
  local n=0
  while [[ "$(grep -c '' "$LOG")" -lt 3 && $n -lt 40 ]]; do
    sleep 0.1
    n=$((n + 1))
  done
}

test_start "the_command_is_not_held_back"
drive DOTFILES_PROMPT_ASYNC=1
assert_contains "held=0" "$out" "it starts before atuin has answered"
assert_contains "after=0" "$out" "and the next prompt does not wait either"
assert_contains "inherited=no" "$out" "the command does not inherit the pipe"
assert_contains "open=none" "$out" "no pipe is left open"

test_start "atuin_records_the_same_as_before"
assert_file_contains "$LOG" "start zsh work [make all]" "the command, where it was typed"
line="$(grep '^end' "$LOG")"
assert_equals "1" "$(grep -c '^end' "$LOG")" "one end: a command atuin ignores has none"
assert_contains "--exit 3 --duration=" "$line" "with its exit status and duration"
assert_contains "-- id-of-make all" "$line" "under the id atuin gave it"

test_start "it_leaves_atuin_alone_when_told_or_unsure"
drive DOTFILES_PROMPT_ASYNC=0
assert_contains "held=1" "$out" "DOTFILES_PROMPT_ASYNC=0 waits, as before"
drive __atuin_pty_proxy_owns_tty=1
assert_contains "held=1" "$out" "so does atuin's own terminal"
sed 's/id=\$(ATUIN_SHELL=zsh atuin history start --hook/id=$(atuin history start --new --hook/' \
  "$SANDBOX/drive.zsh" >"$SANDBOX/other.zsh"
mv "$SANDBOX/other.zsh" "$SANDBOX/drive.zsh"
drive DOTFILES_PROMPT_ASYNC=1
assert_contains "held=1" "$out" "and hooks of a shape it does not know"

print_summary
