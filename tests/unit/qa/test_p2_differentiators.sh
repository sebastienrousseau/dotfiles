#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for P2.2 (dot cli new), P2.18 (MCP drift) and P2.20
# (transactional apply generations).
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
assert_equals 64 "$rc" "invalid plugin name exits 64"
rc=0
bash "$REPO_ROOT/plugins/cli/libexec/new.sh" --dir "$WORK/scaf" >/dev/null 2>&1 || rc=$?
assert_equals 64 "$rc" "missing plugin name exits 64"
rc=0
bash "$REPO_ROOT/plugins/cli/libexec/new.sh" "demo-x" --bogus >/dev/null 2>&1 || rc=$?
assert_equals 64 "$rc" "unknown flag exits 64"
rc=0
bash "$REPO_ROOT/plugins/cli/libexec/new.sh" "demo-x" --lang ruby --dir "$WORK/scaf" >/dev/null 2>&1 || rc=$?
assert_equals 64 "$rc" "unsupported --lang exits 64"
rc=0
bash "$REPO_ROOT/plugins/cli/libexec/new.sh" "demo-bash" --lang bash --dir "$WORK/scaf" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "duplicate plugin name exits 1"

# 2. P2.18: the MCP registry pins every server, and agrees with the lock
CONF="$REPO_ROOT/defaults/dot_config/dotfiles"
# mcp JQ: the shipped registry and lock with JQ applied to both, as {r, l};
# sets RC and OUT.
mcp() {
  jq -n --slurpfile r "$CONF/mcp-registry.json" --slurpfile l "$CONF/mcp-lock.json" \
    "{r: \$r[0], l: \$l[0]} | $1" >"$WORK/mcp.json"
  jq .r "$WORK/mcp.json" >"$WORK/registry.json"
  jq .l "$WORK/mcp.json" >"$WORK/lock.json"
  RC=0
  OUT="$(python3 "$REPO_ROOT/tools/ci/check-mcp-drift.py" "$WORK/registry.json" "$WORK/lock.json" 2>&1)" || RC=$?
}
test_start "p2_18_the_shipped_mcp_registry_is_pinned_and_matches_the_lock"
mcp .
assert_equals 0 "$RC" "$OUT"

test_start "p2_18_mcp_drift_is_refused"
mcp '.r.servers.git.package = "mcp-server-git"'
assert_contains "'git' does not pin one version" "$RC $OUT" "a package with no version"
mcp '.r.servers.memory.package = "@modelcontextprotocol/server-memory@latest"'
assert_contains "'memory' does not pin one version" "$RC $OUT" "latest is not a version"
mcp '.r.servers.git.package = "mcp-server-git==2099.1.1"'
assert_equals 1 "$RC" "a version the lock does not have fails"
assert_contains "'git' drifted" "$OUT" "and is named"
mcp 'del(.l.packages.git)'
assert_contains "'git' is called hash-pinned but is not in the lock" "$RC $OUT" "a hash nobody recorded"
mcp 'del(.r.servers.git)'
assert_contains "'git' is in the lock but not in the registry" "$RC $OUT" "a locked server nobody lists"
mcp '.r.servers["example-remote"].url = "http://mcp.example.com/v1"'
assert_contains "'example-remote' names no package and no https url" "$RC $OUT" "a remote server without https"
mcp '.r.servers = {}'
assert_contains "lists no servers" "$RC $OUT" "an empty registry is not a pass"

# 3. P2.20: Transactional apply generations (record, list, diff, rollback)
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

# Second generation increments index cleanly
g2="$(dot_gen_record "second" "$WORK/live/zshrc")"
assert_equals "gen-0002" "$g2" "records gen-0002"

# Missing generation fails diff and rollback
rc=0
dot_gen_diff "gen-9999" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "diff of missing generation returns 1"
rc=0
dot_gen_rollback "gen-9999" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "rollback of missing generation returns 1"

# Corrupt snapshot fails SHA-256 verification on rollback
printf 'tampered\n' >"$XDG_STATE_HOME/dot/generations/$g2/files/1"
rc=0
dot_gen_rollback "$g2" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "rollback detects corrupted snapshot SHA-256"

# Missing snapshot file fails rollback
rm -f "$XDG_STATE_HOME/dot/generations/$g2/files/1"
rc=0
dot_gen_rollback "$g2" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "rollback fails when snapshot file missing"

print_summary
