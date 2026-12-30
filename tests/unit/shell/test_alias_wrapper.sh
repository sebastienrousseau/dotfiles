#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2016 # zsh code
# `alias` in zsh, with the alias_wrapper feature on and off. The table used to
# load whatever the flag said, and one alias with a double quote in it left
# "invalid data provided" and no aliases, in a pipe too.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
# shellcheck source=../../framework/assertions.sh
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v zsh >/dev/null 2>&1; then
  echo "SKIP: zsh is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/stubs"
# gum's table reads CSV: a stray quote is an error, as in gum 2.
cat >"$WORK/stubs/gum" <<'STUB'
#!/usr/bin/env python3
import csv, sys
sep = sys.argv[sys.argv.index("--separator") + 1] if "--separator" in sys.argv else ","
try:
    lines = sys.stdin.read().splitlines()
    for line in lines:
        if line.replace('""', "").count('"') % 2 or ('"' in line and not line.startswith('"')):
            raise ValueError
    for row in csv.reader(lines, delimiter=sep, strict=True):
        print("TABLE", " | ".join(row))
except (ValueError, csv.Error):
    sys.exit("invalid data provided")
STUB
chmod +x "${WORK:?}/stubs/gum"
cat >"$WORK/rc.zsh" <<EOF
source "$REPO_ROOT/defaults/dot_config/zsh/rc.d/99-alias-wrapper.zsh"
builtin alias plain='ls -l' quoted='git log --format="%h, %s"' two=\$'a\nb' -g G='| grep'
EOF

# say FLAG CODE [RUNNER...]: what CODE prints in a zsh with the feature FLAG.
say() {
  local flag="$1" code="$2"
  shift 2
  env -i HOME="$WORK" PATH="$WORK/stubs:$PATH" TERM=xterm DOTFILES_ALIAS_WRAPPER="$flag" \
    "$@" zsh -f -c 'source "$1"; eval "$2"' _ "$WORK/rc.zsh" "$code" 2>&1 | tr -d '\r'
}
tty() { say "$@" python3 "$REPO_ROOT/tests/framework/pty_run.py" --cols 100 --; }

own="$(say 0 'builtin alias' | grep -v '^alias=')"

test_start "alias_is_zsh_own_with_the_feature_off"
assert_contains "quoted=" "$own" "the aliases are there"
assert_equals "$own" "$(tty 0 'alias')" "on a terminal"

test_start "alias_in_a_pipe_is_zsh_own"
assert_equals "$own" "$(say 1 'alias' | grep -v '^alias=')" "with the feature on too"
assert_equals "plain='ls -l'" "$(tty 1 'alias plain')" "and so is alias with a name"

test_start "alias_table_holds_every_alias"
table="$(tty 1 'alias')"
assert_contains 'TABLE quoted | git log --format="%h, %s"' "$table" "quotes and commas are kept"
assert_contains "TABLE two | a b" "$table" "a line break becomes a space"
assert_contains "TABLE G | | grep" "$table" "global aliases are listed"

test_start "alias_falls_back_when_gum_fails"
printf '#!/bin/sh\necho "invalid data provided" >&2\nexit 1\n' >"$WORK/stubs/gum"
out="$(tty 1 'alias')"
assert_contains "plain='ls -l'" "$out" "the aliases are printed anyway"
assert_not_contains "invalid data" "$out" "without gum's error"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
