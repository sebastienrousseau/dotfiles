#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for tools/docs/gen_api_reference.py (P1.39 / WP-R2.4).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

GEN="$REPO_ROOT/tools/docs/gen_api_reference.py"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

test_start "repo_api_reference_is_in_sync"
out="$(python3 "$GEN" --root "$REPO_ROOT" --check 2>&1)"
assert_equals 0 $? "docs/reference/API.md matches generator output"
assert_contains "OK" "$out" "reports OK"

test_start "fixture_generates_and_detects_drift"
mkdir -p "$WORK/lib/dot" "$WORK/schemas/cli" "$WORK/core"
printf '# ═══════════════════════════════════════\n# demo_fn <arg> — Run the demo helper.\n# Example:\n#   demo_fn foo && {\n#     echo done\n#   }\ndemo_fn() {\n  echo ok\n}\n' >"$WORK/lib/dot/demo.sh"
printf '{"title":"Demo","properties":{"status":{"type":"string"}}}\n' >"$WORK/schemas/cli/demo.v1.schema.json"
printf 'package core\n\ntype Engine struct{}\n\nfunc Run() error { return nil }\n' >"$WORK/core/api.go"

python3 "$GEN" --root "$WORK" >/dev/null
assert_equals 0 $? "generator writes API.md for fixture"
assert_file_contains "$WORK/docs/reference/API.md" '`demo_fn`' "includes shell SDK function"
assert_file_contains "$WORK/docs/reference/API.md" '`<arg>` — Run the demo helper.' "extracts lead docblock summary and wraps angle tokens"
assert_file_contains "$WORK/docs/reference/API.md" '`schemas/cli/demo.v1.schema.json`' "includes CLI schema"
assert_file_contains "$WORK/docs/reference/API.md" '`Run`' "includes Go exported symbol"

python3 "$GEN" --root "$WORK" --check >/dev/null
assert_equals 0 $? "--check passes when fresh"

printf '\nstale\n' >>"$WORK/docs/reference/API.md"
rc=0
python3 "$GEN" --root "$WORK" --check >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "--check fails when API.md drifts"

test_start "a_summary_is_the_whole_first_sentence"
printf '# long_fn <a> — Says a thing that needs\n# two lines, e.g. this one. And more.\nlong_fn() {\n  :\n}\n' >"$WORK/lib/dot/long.sh"
python3 "$GEN" --root "$WORK" >/dev/null
assert_file_contains "$WORK/docs/reference/API.md" 'Says a thing that needs two lines, e.g. this one. |' "it goes on to the full stop"

test_start "an_undocumented_function_fails"
printf '# head_fn <x> — Documented in the header.\n\nhead_fn() {\n  :\n}\n\nbare_fn() (\n  :\n)\n\n_private_fn() {\n  :\n}\n' >"$WORK/lib/dot/bare.sh"
rc=0
python3 "$GEN" --root "$WORK" >/dev/null 2>&1 || rc=$?
assert_equals 0 "$rc" "only --check fails: the page is written"
rc=0
out="$(python3 "$GEN" --root "$WORK" --check 2>&1)" || rc=$?
assert_equals 1 "$rc" "--check fails although API.md is fresh"
assert_equals "gen_api_reference: lib/dot/bare.sh: bare_fn has no comment: put \`# name <args> — what it does\` above it" \
  "$out" "and names that function alone, with what to write"

printf '# bare_fn — Says what it does.\nbare_fn() (\n  :\n)\n' >"$WORK/lib/dot/bare.sh"
python3 "$GEN" --root "$WORK" >/dev/null
rc=0
python3 "$GEN" --root "$WORK" --check >/dev/null 2>&1 || rc=$?
assert_equals 0 "$rc" "a comment is enough"

print_summary
