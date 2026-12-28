#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# install/lib/logging.sh, the messages of the provisioning scripts: text or,
# with DOTFILES_JSON_LOG=1, one JSON object a line; warnings and errors go to
# stderr in both forms.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d -t dot-install-logging.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

# log JSON FUNCTION MESSAGE: call the function; OUT, ERR and RC.
log() {
  RC=0
  OUT="$(DOTFILES_JSON_LOG="$1" bash -c 'source "$1"; shift; "$@"' _ \
    "$REPO_ROOT/install/lib/logging.sh" "$2" "$3" 2>"$WORK/err")" || RC=$?
  ERR="$(cat "$WORK/err")"
}

# json LEVEL: the object for "the message", each digit of its time a 9.
json() { printf '{"time":"9999-99-99T99:99:99Z", "level":"%s", "message":"the message"}' "$1"; }
nines() { printf '%s\n' "$1" | sed 's/[0-9]/9/g'; }

test_start "text_messages"
log 0 log_info "the message"
assert_equals $'\n[INFO] the message|' "$OUT|$ERR" "information goes to stdout"
log 0 log_warn "the message"
assert_equals $'|\n[WARN] the message' "$OUT|$ERR" "a warning to stderr"
log 0 log_error "the message"
assert_equals $'|\n[ERROR] the message' "$OUT|$ERR" "an error to stderr"
assert_equals "0" "$RC" "and it does not end the script"

test_start "json_messages"
log 1 log_info "the message"
assert_equals "$(json INFO)|" "$(nines "$OUT")|$ERR" "information goes to stdout"
log 1 log_warn "the message"
assert_equals "|$(json WARN)" "$OUT|$(nines "$ERR")" "a warning to stderr"
log 1 log_error "the message"
assert_equals "|$(json ERROR)" "$OUT|$(nines "$ERR")" "an error to stderr"

test_start "die_ends_the_script"
log 0 die "the message"
assert_equals $'1|\n[ERROR] the message' "$RC|$ERR" "with the message and status 1"
log 1 die "the message"
assert_equals "1|$(json ERROR)" "$RC|$(nines "$ERR")" "in JSON too"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ $TESTS_FAILED -eq 0 ]]
