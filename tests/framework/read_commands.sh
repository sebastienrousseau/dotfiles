#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Every read command of `dot`, run in the sandbox of cli_sandbox.sh, so a rule
# about all output is checked on all of it: a new command is in at once.
#
#   source .../cli_sandbox.sh; source .../read_commands.sh
#   read_commands_run MODE       run them all; what COMMAND printed is in
#                                $WORK/MODE/COMMAND (out), .err and .rc
#
# MODE is a word for the folder; the caller sets SANDBOX_ENV, and
# READ_RUNNER for what stands before the command (pty_run.py for a terminal).

# Not run: servers and menus that wait for a person, and what writes outside
# the sandbox or measures the machine for many seconds.
READ_SKIP=" ai gateway serve | mcp serve | session select | session open | ui select | shell alias export | doctor perf measure | security policy show | ai wait "

# read_commands: their names, one a line, from the command table.
read_commands() {
  local name
  python3 -c '
import json, sys
for domain in json.load(open(sys.argv[1]))["domains"]:
    for command in domain["commands"]:
        if command["effect"] == "read" and command["built"]:
            print(command["spelling"])' "$REPO_ROOT/lib/dot/data/commands.json" |
    while IFS= read -r name; do
      [[ "$READ_SKIP" == *" $name "* ]] || printf '%s\n' "$name"
    done
}

# What the commands ask, with answers a machine without anything would give.
read_commands_stubs() {
  local tool
  for tool in hostname whoami locale timeout git df; do
    [[ -e "$WORK/base/$tool" ]] || ln -s "$(type -P "$tool" || echo /bin/false)" "$WORK/base/$tool"
  done
  mkdir -p "$SANDBOX_HOME/source"
  sandbox_stub chezmoi <<EOF
case "\$1" in
  source-path) echo "$SANDBOX_HOME/source" ;;
  --version) echo "chezmoi version v2.75.0" ;;
esac
EOF
}

_read_one() {
  local dir="$1" name="$2"
  # shellcheck disable=SC2086 # the command is words
  env -i HOME="$SANDBOX_HOME" ZDOTDIR="$SANDBOX_HOME" XDG_CONFIG_HOME="$SANDBOX_HOME/.config" \
    XDG_DATA_HOME="$SANDBOX_HOME/.local/share" XDG_STATE_HOME="$SANDBOX_HOME/.local/state" \
    XDG_CACHE_HOME="$SANDBOX_HOME/.cache" XDG_RUNTIME_DIR="$WORK/runtime" WORK="$WORK" \
    PATH="$STUBS:$WORK/base" TMPDIR="$WORK" USER=tester TERM=xterm-256color DOTFILES_NONINTERACTIVE=1 \
    ${SANDBOX_ENV[@]+"${SANDBOX_ENV[@]}"} ${READ_RUNNER[@]+"${READ_RUNNER[@]}"} \
    "$BASH" "$REPO_ROOT/bin/dot" $name >"$dir/$name" 2>"$dir/$name.err" </dev/null
  echo "$?" >"$dir/$name.rc"
}

read_commands_run() {
  local dir="$WORK/$1" name n=0
  mkdir -p "$dir"
  while IFS= read -r name <&3; do
    _read_one "$dir" "$name" 3<&- &
    n=$((n + 1))
    ((n % 6)) || wait
  done 3< <(read_commands)
  wait
}
