#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# view-source prints a page with curl, which it needs.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

FUNC_FILE="$REPO_ROOT/defaults/.chezmoitemplates/functions/misc/view-source.sh"
WORK="$(mktemp -d -t dot-viewsource.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/none" "$WORK/curl"
ln -s "$(type -P bash)" "$WORK/none/bash"
printf '#!/bin/sh\nprintf "%%s\\n" "$@" >"%s"\necho "<html>"\nexit 6\n' "$WORK/args" >"$WORK/curl/curl"
chmod +x "$WORK/curl/curl"
view() {
  RC=0
  OUT="$(PATH="$1" bash -c 'source "$1"; view-source "$2"' _ "$FUNC_FILE" "https://example.invalid/?a=1&b=2" 2>&1)" || RC=$?
}

test_start "view_source_needs_curl"
view "$WORK/none"
assert_equals "1:[ERROR] curl is required but not installed." "$RC:$OUT" "says so"

test_start "view_source_prints_the_page"
view "$WORK/curl:$PATH"
assert_equals "6:<html>" "$RC:$OUT" "the page, and curl's exit code"
assert_equals "https://example.invalid/?a=1&b=2" "$(tail -n 1 "$WORK/args")" "the address is passed whole"
args="$(paste -sd' ' "$WORK/args")"
assert_contains "--connect-timeout 10 --max-time 120 -L" "$args" "bounded in time, redirects followed"
assert_contains "-A Mozilla/5.0" "$args" "as a browser"

print_summary
