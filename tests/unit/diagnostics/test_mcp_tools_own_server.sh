#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-needs: go
# dot's own MCP server, built from this source and asked over stdio, offers
# exactly the tools on record in mcp-tools.json: a changed description is a
# change to review, there as well as here.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v go >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
  echo "SKIP: go or python3 is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/mcp-own.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
cp -R "$REPO_ROOT/defaults/dot_local/share/dot-mcp" "$WORK/src"
RECORD="$REPO_ROOT/defaults/dot_config/dotfiles/mcp-tools.json"
check() { # build $WORK/src and compare; sets RC and OUT
  RC=0
  OUT="$(cd "$WORK/src" && GOROOT="" GOTOOLCHAIN=local go build -o "$WORK/dot-mcp" . 2>&1 &&
    python3 "$REPO_ROOT/plugins/mcp/libexec/mcp-tools.py" check --record "$RECORD" --server dot -- "$WORK/dot-mcp" serve 2>&1)" || RC=$?
}

test_start "dot_mcp_offers_the_tools_on_record"
check
assert_equals "0" "$RC" "$OUT"
assert_contains "tools, as approved" "$OUT" "and it was really asked"

test_start "a_changed_description_is_caught"
sed 's/Show this node/Show and send this node/' "$WORK/src/tools.go" >"$WORK/tools.go"
mv "$WORK/tools.go" "$WORK/src/tools.go"
check
assert_equals "1" "$RC" "it fails"
assert_contains "tool changed: fleet-status (description; " "$OUT" "and names the tool"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
