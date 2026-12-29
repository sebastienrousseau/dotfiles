#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# `dot secret set` through stand-in stores: a store that fails is never
# reported as "Stored" and its name is not listed, the value that was there
# stays, and a value is stored whole or refused. Made-up values only.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/cli_sandbox.sh"

BOX="$WORK/box"
STORED="$BOX/store/DEMO.age"
mkdir -p "$BOX/store"
echo made-up-identity >"$WORK/identity"

# store_with PROVIDER VALUE: pipe VALUE into `dot secret set DEMO`.
store_with() {
  RC=0
  OUT="$(printf '%s' "$2" | env -i HOME="$SANDBOX_HOME" XDG_CONFIG_HOME="$SANDBOX_HOME/.config" \
    XDG_STATE_HOME="$SANDBOX_HOME/.local/state" XDG_CACHE_HOME="$SANDBOX_HOME/.cache" \
    XDG_DATA_HOME="$SANDBOX_HOME/.local/share" WORK="$WORK" PATH="$STUBS:$WORK/base" \
    NO_COLOR=1 TERM=dumb TMPDIR="$WORK" USER=tester ${COV_ENV[@]+"${COV_ENV[@]}"} \
    DOTFILES_SECRETS_PROVIDER="$1" DOT_SECRETS_HOME="$BOX" DOT_SECRETS_AGE_KEY="$WORK/identity" \
    "$BASH" "$REPO_ROOT/bin/dot" secret set DEMO 2>&1)" || RC=$?
}
listed() { { cat "$BOX/index.txt" 2>/dev/null || true; } | grep -cxF DEMO || true; }

sandbox_stub pass <<'EOF'
echo "pass: made-up failure" >&2
exit 2
EOF
sandbox_stub age-keygen <<'EOF'
echo age1made-up
EOF
# Stops half way, as a full disk makes it do.
sandbox_stub age <<'EOF'
while [ $# -gt 0 ]; do [ "$1" != -o ] || out="$2"; shift; done
cat >/dev/null
printf half >"$out"
exit 1
EOF

test_start "a_store_that_fails_is_not_reported_as_stored"
store_with pass $'made-up\n'
assert_equals "1" "$RC" "pass failed: exit 1"
assert_not_contains "Stored" "$OUT" "and no word of success"
assert_equals "0" "$(listed)" "the name is not listed"

test_start "a_write_that_stops_half_way_keeps_the_old_value"
echo old-value >"$STORED"
store_with plain-enc $'made-up\n'
assert_equals "1" "$RC" "age failed: exit 1"
assert_not_contains "Stored" "$OUT" "and no word of success"
assert_equals "old-value" "$(cat "$STORED")" "the old value is still there"
assert_equals "DEMO.age" "$(ls -A "$BOX/store")" "and no half file beside it"

test_start "a_stopped_write_leaves_nothing_behind"
sandbox_stub age <<'EOF'
while [ $# -gt 0 ]; do [ "$1" != -o ] || out="$2"; shift; done
cat >/dev/null
printf half >"$out"
kill -TERM "$PPID"
EOF
before="$(find "$WORK" -maxdepth 1 -name 'tmp.*' | sort)"
store_with plain-enc $'made-up\n'
assert_false "[[ $RC -eq 0 ]]" "it does not count as stored"
assert_equals "old-value" "$(cat "$STORED")" "the old value is still there"
assert_equals "DEMO.age" "$(ls -A "$BOX/store")" "and no half file beside it"
assert_equals "$before" "$(find "$WORK" -maxdepth 1 -name 'tmp.*' | sort)" "nor in the temporary folder"

# Keeps what it is given, in the open: this one is a stand-in.
sandbox_stub age <<'EOF'
while [ $# -gt 0 ]; do [ "$1" != -o ] || out="$2"; shift; done
cat >"$out"
EOF
sandbox_stub pass <<'EOF'
cat >"$WORK/pass-got"
EOF

test_start "a_value_is_stored_as_it_was_given"
store_with plain-enc $'  made up \n'
assert_equals "0:  made up " "$RC:$(cat "$STORED")" "spaces around it are part of it"
store_with plain-enc 'no newline at the end'
assert_equals "0:no newline at the end" "$RC:$(cat "$STORED")" "a last line without its newline counts"
assert_equals "1" "$(listed)" "the name is listed once"

test_start "a_value_of_several_lines_is_not_cut_short"
store_with plain-enc $'first\nsecond\n'
assert_equals "1" "$RC" "more than one line is refused"
assert_equals "no newline at the end" "$(cat "$STORED")" "and the old value stays"

print_summary
