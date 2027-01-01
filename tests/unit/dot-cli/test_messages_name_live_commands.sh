#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# A message that says "run 'dot x'" names a command that is there
# (tests/framework/named_commands.py). The names stand in the sources, so this
# reads them.
# test-kind: structural
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-named.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
named() { python3 "$REPO_ROOT/tests/framework/named_commands.py" "$1"; }

test_start "each_message_names_a_command_that_is_there"
assert_equals "" "$(named "$REPO_ROOT")" "no message names another"

test_start "a_name_that_is_gone_is_found"
mkdir -p "$WORK/lib/dot/data" "$WORK/plugins/own"
cp "$REPO_ROOT/lib/dot/data/commands.txt" "$WORK/lib/dot/data/"
cat >"$WORK/plugins/own/own.sh" <<'OWN'
# 'dot verify' in a comment is no message
echo "then run 'dot config apply' or 'dot sync', see 'dot help tour'"
echo "then run 'dot verify' again"
echo "Usage: dot config remove <path>"
OWN
assert_equals $'plugins/own/own.sh:3: verify\nplugins/own/own.sh:4: config remove' \
  "$(named "$WORK")" "two of the five"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
