#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# `dot secret set` with the real macOS keychain. It runs only on a Mac that
# GitHub hosts, and only with a keychain of its own: made here, the default and
# the only one searched while this runs, deleted afterwards. The login keychain
# is never written to. Everywhere else it is a skip with its reason, on a Mac of
# yours too. Made-up values only.
#
# What no other system can show: that security(1) moves an item's date when,
# and only when, its value changes. proofs/Dotfiles/Secret.lean takes that as
# given, and "Stored" depends on it.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

test_start "a_keychain_of_our_own"
reason=""
if [[ "$(uname -s)" != Darwin ]]; then
  reason="not macOS"
elif [[ "${GITHUB_ACTIONS:-}" != true || "${RUNNER_ENVIRONMENT:-}" != github-hosted ]]; then
  reason="not a Mac that GitHub hosts"
fi
if [[ -n "$reason" ]]; then
  test_skip "$reason"
  print_summary
  exit 0
fi

SECURITY=/usr/bin/security
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/real-keychain.XXXXXX")" && pwd -P)"
BOX="$WORK/box"
KEYCHAIN="$BOX/made-up.keychain-db"
# Which keychain is the default is kept below HOME, so with a home of its own
# this changes nothing for the tests that run beside it.
export HOME="$WORK/home"
mkdir -p "$BOX" "$WORK/bin" "$HOME/Library/Preferences"

# paths: the paths that security prints, one per line, without their quotes.
paths() { sed -e 's/^ *"//' -e 's/" *$//'; }
OLD_DEFAULT="$("$SECURITY" default-keychain -d user | paths)"
OLD_LIST=()
while IFS= read -r path; do OLD_LIST+=("$path"); done < <("$SECURITY" list-keychains -d user | paths)

# shellcheck disable=SC2329 # the trap runs it
restore() {
  chmod -R u+rwX "$BOX" 2>/dev/null
  "$SECURITY" list-keychains -d user -s ${OLD_LIST[@]+"${OLD_LIST[@]}"}
  [[ -z "$OLD_DEFAULT" ]] || "$SECURITY" default-keychain -d user -s "$OLD_DEFAULT"
  "$SECURITY" delete-keychain "$KEYCHAIN" 2>/dev/null
  rm -rf "${WORK:?}"
}
trap restore EXIT

"$SECURITY" create-keychain -p made-up "$KEYCHAIN"
"$SECURITY" set-keychain-settings "$KEYCHAIN"
"$SECURITY" unlock-keychain -p made-up "$KEYCHAIN"
"$SECURITY" list-keychains -d user -s "$KEYCHAIN"
"$SECURITY" default-keychain -d user -s "$KEYCHAIN"
in_use="$("$SECURITY" default-keychain -d user | paths)"
searched="$("$SECURITY" list-keychains -d user | paths)"
assert_equals "$KEYCHAIN" "$in_use" "it is the default"
assert_equals "$KEYCHAIN" "$searched" "and the only one searched"
if [[ "$in_use" != "$KEYCHAIN" || "$searched" != "$KEYCHAIN" ]]; then
  echo "Nothing more is tried: another keychain could be written to"
  print_summary
  exit 1
fi

# An item that trusts no program cannot be read without a person who agrees.
# With READABLE=1 this security, first on PATH, lets security itself read what
# it stores; all else is the real one. -T on an item that is there changes who
# may read it, which macOS asks a person about: the item keeps what it has.
cat >"$WORK/bin/security" <<'EOF'
#!/bin/sh
if [ "$1" = -i ] && [ "$READABLE" = 1 ]; then
  read -r line
  service="${line#* -s \"}" trust=" -T /usr/bin/security"
  ! /usr/bin/security find-generic-password -s "${service%%\"*}" >/dev/null 2>&1 || trust=""
  printf '%s\n' "${line% -T \"\"}$trust" | /usr/bin/security -i
else
  exec /usr/bin/security "$@"
fi
EOF
chmod +x "$WORK/bin/security"

# store NAME VALUE: the real function; sets RC and SAID. A dialog that waits
# for a person is ended after 30 seconds, and is then no success.
store() {
  RC=0
  # shellcheck disable=SC2016 # expanded by the inner shell
  SAID="$(READABLE="${READABLE:-1}" PATH="$WORK/bin:$PATH" DOTFILES_SECRETS_PROVIDER=macos-keychain \
    DOT_SECRETS_HOME="$WORK/home/secrets" DOT_SECRETS_SERVICE_PREFIX=made-up.test USER=made-up \
    run_with_timeout 30 "${BASH:-bash}" -c 'source "$1"; dot_secrets_set "$2" "$3" || exit 1' _ \
    "$REPO_ROOT/plugins/secret/libexec/secret/secrets_provider.sh" "$1" "$2" 2>&1)" || RC=$?
  echo "    store $1: status $RC${SAID:+, said: $SAID}"
}
# value NAME: what the keychain holds.
value() { run_with_timeout 30 "$SECURITY" find-generic-password -a made-up -s "made-up.test.$1" -w "$KEYCHAIN" 2>&1; }
# date_of NAME: when the item last changed, in security's words.
date_of() { "$SECURITY" find-generic-password -a made-up -s "made-up.test.$1" "$KEYCHAIN" 2>/dev/null | grep mdat; }

test_start "a_new_value"
store DEMO first
assert_equals "0" "$RC" "is stored"
assert_equals "first" "$(value DEMO)" "as it was given"

test_start "a_changed_value"
before="$(date_of DEMO)"
store DEMO second
assert_equals "0" "$RC" "is stored"
assert_equals "second" "$(value DEMO)" "in place of the old one"
assert_not_equals "$before" "$(date_of DEMO)" "and the item's date has moved"

test_start "a_value_with_quotes_backslashes_and_blanks"
odd="  a \"b\" 'c' \\d \\\\ \$e  f  "
store ODD "$odd"
assert_equals "0" "$RC" "is stored"
assert_equals "$odd" "$(value ODD)" "to the last blank"
store ODD "$(printf '%03000d' 7)"
assert_equals "0:3000" "$RC:$(value ODD | tr -d '\n' | wc -c | tr -d ' ')" "a long one is stored whole"

test_start "a_keychain_that_cannot_be_written"
before="$(date_of DEMO)"
chmod 400 "$KEYCHAIN"
chmod 500 "$BOX"
store DEMO third
chmod 700 "$BOX"
chmod 600 "$KEYCHAIN"
assert_not_equals "0" "$RC" "is a failure"
assert_equals "second" "$(value DEMO)" "and the old value is there"
assert_equals "$before" "$(date_of DEMO)" "with its old date"
assert_not_contains "third" "$SAID" "the message does not name the value"

test_start "a_locked_keychain"
"$SECURITY" lock-keychain "$KEYCHAIN"
store DEMO fourth
"$SECURITY" unlock-keychain -p made-up "$KEYCHAIN"
assert_not_equals "0" "$RC" "is a failure"
assert_equals "second" "$(value DEMO)" "and the old value is there"

# The line exactly as people run it: the item trusts no program. A change then
# asks a person, whom CI has not; what is said must fit what happened.
test_start "an_item_that_trusts_no_program"
READABLE=0 store SEALED first
assert_equals "0" "$RC" "a new one is stored"
before="$(date_of SEALED)"
assert_contains "mdat" "$before" "and is there"
READABLE=0 store SEALED second
if [[ "$RC" -eq 0 ]]; then
  assert_not_equals "$before" "$(date_of SEALED)" "a change is called stored only when the item changed"
else
  assert_not_contains "Stored" "$SAID" "a change that nobody agreed to is a failure"
fi

print_summary
