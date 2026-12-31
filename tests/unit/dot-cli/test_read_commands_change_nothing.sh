#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# A command that only reads changes nothing. tests/framework/read_only.py runs
# every built command that is declared with the effect "read" in a home of its own,
# with an empty environment and stand-ins for all that could reach the
# network, and compares every file before and after. What may differ is in
# tests/fixtures/read-only-allowed.tsv, each with its reason.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
# shellcheck source=../../framework/assertions.sh
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-read-only.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
ALLOWED="$REPO_ROOT/tests/fixtures/read-only-allowed.tsv"

# What a checkout holds, without its history or anything built in it.
mkdir "$WORK/tree"
(cd "$REPO_ROOT" && tar -cf - bin defaults docs install.sh lib/dot plugins schemas scripts tools ./*.json ./*.md ./*.toml .chezmoiroot .well-known) |
  tar -xf - -C "$WORK/tree"

# read_only NAME ARG...: the check in a folder NAME of its own.
read_only() {
  local name="$1"
  shift
  mkdir "$WORK/$name"
  python3 "$REPO_ROOT/tests/framework/read_only.py" "$BASH" "$WORK/tree" "$WORK/$name" "$@" 2>&1
}

test_start "a_read_command_changes_nothing"
said="$(read_only all --allow "$ALLOWED")"
assert_equals 0 "$?" "every change is one of the allowed: $said"
assert_contains "read commands" "$said" "they were run"

test_start "each_allowance_has_its_reason"
assert_equals "" "$(awk -F'\t' '!/^#/ && (NF != 3 || length($3) < 20)' "$ALLOWED")" "command, path, reason"

test_start "a_command_that_writes_is_noticed"
printf '\nmkdir -p "$HOME/made" && chmod 700 "$HOME/Code" && echo x >>"$HOME/.zshrc"\n' >>"$WORK/tree/plugins/shell/libexec/status.sh"
said="$(read_only caught --only "shell status" --allow "$ALLOWED")"
assert_equals 1 "$?" "the check fails"
assert_contains "dot shell status: + made" "$said" "a new folder"
assert_contains "dot shell status: ~ Code" "$said" "another mode"
assert_contains "dot shell status: ~ .zshrc" "$said" "other contents"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
