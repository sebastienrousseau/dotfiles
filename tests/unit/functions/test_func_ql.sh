#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# ql opens a file in Quick Look on macOS and refuses elsewhere.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

FUNC_FILE="$REPO_ROOT/defaults/.chezmoitemplates/functions/nav/ql.sh"
WORK="$(mktemp -d -t dot-ql.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
printf '#!/bin/sh\necho "$SYSTEM"\n' >"$WORK/uname"
printf '#!/bin/sh\necho "qlmanage $1 [$2]" >"%s"\necho noise\necho noise >&2\n' "$WORK/calls" >"$WORK/qlmanage"
chmod +x "$WORK/uname" "$WORK/qlmanage"
ql() {
  RC=0
  OUT="$(SYSTEM="$1" PATH="$WORK:$PATH" bash -c 'source "$1"; shift; ql "$@"' _ "$FUNC_FILE" "two words.pdf" 2>&1)" || RC=$?
}

test_start "ql_refuses_outside_macos"
ql Linux
assert_equals "1:ql: macOS only" "$RC:$OUT" "says why"
assert_file_not_exists "$WORK/calls" "and runs nothing"

test_start "ql_previews_the_file"
ql Darwin
assert_equals "0:" "$RC:$OUT" "without qlmanage's own output"
assert_equals "qlmanage -p [two words.pdf]" "$(cat "$WORK/calls")" "a name with a blank is one file"

print_summary
