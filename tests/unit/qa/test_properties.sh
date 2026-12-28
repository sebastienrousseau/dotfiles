#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Runs the properties in properties.py (P1.36), then takes one anchor at a
# time from the name and version checks and expects a property to notice.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
# shellcheck source=../../framework/assertions.sh
source "$SCRIPT_DIR/../../framework/assertions.sh"

PROPERTIES="$SCRIPT_DIR/properties.py"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT

OUT="$(python3 "$PROPERTIES" -v 2>&1)"
while read -r name verdict; do
  test_start "$name"
  assert_equals "ok" "$verdict" "${name//_/ }"
done < <(sed -nE 's/^(test_[a-z_]+) .*\.\.\. (.*)$/\1 \2/p' <<<"$OUT")
grep -q '^OK$' <<<"$OUT" || printf '%s\n' "$OUT"
test_start "every_property_ran"
assert_equals "OK" "$(tail -n 1 <<<"$OUT")" "the run ends well"

# mutant <file> <sed expression> <property>: the property fails on a tree
# with that change, and the change was made.
mutant() {
  local tree="$WORK/tree" rc=0
  rm -rf "${tree:?}"
  mkdir -p "$tree/scripts"
  cp -R "$REPO_ROOT/lib" "$tree/lib"
  cp "$REPO_ROOT/scripts/version-sync.sh" "$tree/scripts/"
  cp "$tree/$1" "$tree/before"
  sed "$2" "$tree/before" >"$tree/$1"
  test_start "mutant_of_$1: $2"
  assert_equals "1" "$(cmp -s "$tree/before" "$tree/$1" && echo 0 || echo 1)" "the change applies"
  PROPERTY_ROOT="$tree" python3 "$PROPERTIES" "Validation.$3" >/dev/null 2>&1 || rc=$?
  assert_equals "1" "$rc" "$3 notices it"
}

mutant lib/dot/sdk.sh 's/=~ ^\[a-zA-Z0-9/=~ [a-zA-Z0-9/' test_a_name_holds_only_safe_characters
mutant lib/dot/sdk.sh 's/\(a-zA-Z0-9\._-\]\*\)\$ /\1 /' test_a_name_holds_only_safe_characters
mutant scripts/version-sync.sh 's/version =~ ^/version =~ /' test_a_version_is_three_numbers
mutant scripts/version-sync.sh 's/\[0-9\]+\$ \]\]/[0-9]+ ]]/' test_a_version_is_three_numbers

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
