#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for P2.2 (dot cli new) and P2.18 (MCP drift).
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

print_summary
