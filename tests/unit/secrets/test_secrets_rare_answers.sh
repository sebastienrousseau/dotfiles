#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# Storing a secret when the store or the input is not as expected. The values
# are made up, and the keychain is a stand-in.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

test_start "a_keychain_that_fails_without_a_word_is_a_failure"
with_lib plugins/secret/libexec/secret/secrets_provider.sh 'echo 1 >dates
  dot_secrets_keychain_date() { cat dates; }; security() { cat >/dev/null; echo 2 >dates; return 1; }
  rc=0; dot_secrets_store_macos API_TOKEN made-up || rc=$?; echo "$rc"'
assert_equals "0|the keychain changed API_TOKEN and then reported a failure: set it again
1" "$RC|$OUT" "though the item has changed"

test_start "a_value_with_a_second_line_is_refused"
for rest in 'two' '\n' 'two\n'; do
  with_functions plugins/secret/libexec/secrets.sh _secrets_read_value 'die() { echo "$1"; exit 1; }
    printf "one\n'"$rest"'" | { _secrets_read_value KEY; echo "stored $value"; }'
  assert_equals "1|
Nothing was stored: the value for KEY has more than one line" "$RC|$OUT" "also when it is '$rest'"
done
with_functions plugins/secret/libexec/secrets.sh _secrets_read_value 'die() { echo "$1"; exit 1; }
  printf "one\n" | { _secrets_read_value KEY; echo "stored $value"; }'
assert_equals "0|
stored one" "$RC|$OUT" "one line is taken"

print_summary
