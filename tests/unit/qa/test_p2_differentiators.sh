#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# P2.18 (MCP drift). P2.2, dot cli new: ../dot-cli/test_cli_new.sh.
# shellcheck disable=SC1090,SC1091,SC2034
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/p2-diff.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# P2.18: the MCP registry pins every server, and agrees with the lock
CONF="$REPO_ROOT/defaults/dot_config/dotfiles"
# mcp JQ: the shipped registry, lock and record of approved tools with JQ
# applied to all, as {r, l, t};
# sets RC and OUT.
mcp() {
  jq -n --slurpfile r "$CONF/mcp-registry.json" --slurpfile l "$CONF/mcp-lock.json" --slurpfile t "$CONF/mcp-tools.json" \
    "{r: \$r[0], l: \$l[0], t: \$t[0]} | $1" >"$WORK/mcp.json"
  jq .r "$WORK/mcp.json" >"$WORK/registry.json"
  jq .l "$WORK/mcp.json" >"$WORK/lock.json"
  jq .t "$WORK/mcp.json" >"$WORK/tools.json"
  RC=0
  OUT="$(python3 "$REPO_ROOT/tools/ci/check-mcp-drift.py" "$WORK/registry.json" "$WORK/lock.json" "$WORK/tools.json" 2>&1)" || RC=$?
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

test_start "p2_18_a_server_does_not_move_on_before_its_tools_are_read"
mcp '(.r.servers.git.package, .l.packages.git.package) = "mcp-server-git==2099.1.1"'
assert_equals 1 "$RC" "registry and lock agree on a new version, and it fails"
assert_contains "its tools were approved for 'mcp-server-git==2026.8.18', the lock has 'mcp-server-git==2099.1.1'" "$OUT" "because nobody approved its tools"
mcp 'del(.t.servers.memory)'
assert_contains "'memory': its tools were approved for None" "$RC $OUT" "a server with no record"
mcp '.t.servers.git.tools = {}'
assert_contains "'git': the record lists no tools" "$RC $OUT" "an empty record"
mcp '.t.servers.git.tools.git_add.inputSchema.properties.files.title = "Files\u200b"'
assert_contains "'git': tool 'git_add': hidden character U+200B" "$RC $OUT" "a hidden character in what was recorded"

print_summary
