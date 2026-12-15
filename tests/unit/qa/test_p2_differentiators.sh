#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for P2.2 (dot cli new), P2.18 (MCP drift), P2.19 (WCAG 2.2
# contrast), and P2.20 (transactional apply generations).
# shellcheck disable=SC1090,SC1091,SC2034
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/p2-diff.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# 1. P2.2: dot cli new plugin scaffolding (bash, go, rust)
test_start "p2_2_dot_cli_new_scaffolds_bash_go_rust_and_rejects_bad_names"
for lang in bash go rust; do
  bash "$REPO_ROOT/plugins/cli/libexec/new.sh" "demo-$lang" --lang "$lang" --dir "$WORK/scaf" >/dev/null
  assert_equals 0 $? "scaffolds $lang plugin"
  assert_file_exists "$WORK/scaf/plugins/demo-$lang/dot-plugin.toml" "$lang manifest created"
  assert_file_exists "$WORK/scaf/plugins/demo-$lang/dot-demo-$lang" "$lang entrypoint created"
done
assert_file_exists "$WORK/scaf/plugins/demo-go/go.mod" "go.mod created"
assert_file_exists "$WORK/scaf/plugins/demo-rust/Cargo.toml" "Cargo.toml created"
rc=0
bash "$REPO_ROOT/plugins/cli/libexec/new.sh" "Bad_Name" --dir "$WORK/scaf" >/dev/null 2>&1 || rc=$?
assert_equals 2 "$rc" "invalid plugin name exits 2"

# 2. P2.18: MCP supply-chain pin & tool-definition drift
test_start "p2_18_mcp_drift_detects_unpinned_and_digest_change"
cat >"$WORK/mcp-ok.json" <<'JSON'
{"servers":{"git":{"version":"2026.8.18"},"fs":{"version":"1.2.3"}}}
JSON
out="$(python3 "$REPO_ROOT/tools/ci/check-mcp-drift.py" "$WORK/mcp-ok.json" 2>&1)"
assert_equals 0 $? "pinned MCP registry passes"
sha="${out##*sha256=}"
sha="${sha%)*}"
python3 "$REPO_ROOT/tools/ci/check-mcp-drift.py" "$WORK/mcp-ok.json" --expected-sha256 "$sha" >/dev/null
assert_equals 0 $? "matching digest passes"
rc=0
python3 "$REPO_ROOT/tools/ci/check-mcp-drift.py" "$WORK/mcp-ok.json" --expected-sha256 "0000" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "digest mismatch flags tool-definition drift"

cat >"$WORK/mcp-bad.json" <<'JSON'
{"servers":{"git":{"version":"latest"}}}
JSON
rc=0
python3 "$REPO_ROOT/tools/ci/check-mcp-drift.py" "$WORK/mcp-bad.json" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "unpinned 'latest' server fails"

# 3. P2.19: WCAG 2.2 contrast ratio validation
test_start "p2_19_wcag_contrast_accepts_aa_and_rejects_low_contrast"
cat >"$WORK/pal-ok.json" <<'JSON'
{"pairs":[{"name":"body","fg":"#111111","bg":"#ffffff"},{"name":"dark","fg":"#f5f5f5","bg":"#1a1a2e"}]}
JSON
python3 "$REPO_ROOT/tools/ci/check-theme-contrast.py" "$WORK/pal-ok.json" >/dev/null
assert_equals 0 $? "AA-compliant palette passes"

cat >"$WORK/pal-bad.json" <<'JSON'
{"pairs":[{"name":"low","fg":"#999999","bg":"#aaaaaa"}]}
JSON
rc=0
python3 "$REPO_ROOT/tools/ci/check-theme-contrast.py" "$WORK/pal-bad.json" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "low-contrast pair fails WCAG 2.2 AA"

# 4. P2.20: Transactional apply generations (record, list, diff, rollback)
test_start "p2_20_generations_record_diff_and_verified_rollback"
export XDG_STATE_HOME="$WORK/state"
source "$REPO_ROOT/lib/dot/generations.sh"
mkdir -p "$WORK/live"
printf 'version-1\n' >"$WORK/live/zshrc"

g1="$(dot_gen_record "initial" "$WORK/live/zshrc")"
assert_equals "gen-0001" "$g1" "records gen-0001"
assert_contains "* gen-0001" "$(dot_gen_list)" "lists gen-0001 as current"

printf 'version-2-broken\n' >"$WORK/live/zshrc"
assert_contains "modified" "$(dot_gen_diff "$g1")" "diff detects modified file"

dot_gen_rollback "$g1"
assert_equals 0 $? "rollback succeeds with SHA-256 verification"
assert_equals "version-1" "$(cat "$WORK/live/zshrc")" "file restored to gen-0001 content"
assert_equals "" "$(dot_gen_diff "$g1")" "no diff after rollback"

print_summary
