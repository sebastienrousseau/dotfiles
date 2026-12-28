#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for tools/ci/check-breakage.py (P1.33 / F5).
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CHECK="$REPO_ROOT/tools/ci/check-breakage.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/breakage.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

REPO="$WORK/repo"
mkdir -p "$REPO/plugins/demo" "$REPO/schemas/cli" "$REPO/core"
git -C "$REPO" init -q
git -C "$REPO" config user.email "test@example.com"
git -C "$REPO" config user.name "Test"
git -C "$REPO" config commit.gpgsign false
git -C "$REPO" config tag.gpgsign false

cat >"$REPO/plugins/demo/dot-plugin.toml" <<'TOML'
[[commands]]
name = "status"

[[commands]]
name = "future"
planned = true
TOML

cat >"$REPO/schemas/cli/demo.v1.schema.json" <<'JSON'
{
  "type": "object",
  "properties": {
    "status": { "type": "string", "enum": ["ok", "fail"] },
    "version": { "type": "string" }
  }
}
JSON

printf '%s\n' \
  'package core' \
  '' \
  'type Engine struct{}' \
  '' \
  'func Run() error { return nil }' >"$REPO/core/api.go"

git -C "$REPO" add -A
git -C "$REPO" commit -qm "v1"
git -C "$REPO" tag v0.1.0

test_start "clean_repo_passes_against_base_tag"
python3 "$CHECK" --repo "$REPO" --base v0.1.0 >/dev/null 2>&1
assert_equals 0 $? "unchanged tree passes"

test_start "removed_manifest_command_fails"
printf '[[commands]]\nname = "future"\nplanned = true\n' >"$REPO/plugins/demo/dot-plugin.toml"
err="$(python3 "$CHECK" --repo "$REPO" --base v0.1.0 2>&1)"
rc=$?
assert_equals 1 "$rc" "removing a command fails"
assert_contains "command 'status' removed" "$err" "names the removed command"
git -C "$REPO" checkout -- plugins/demo/dot-plugin.toml

test_start "removed_schema_property_and_enum_fails"
printf '{"type":"object","properties":{"status":{"type":"string","enum":["ok"]}}}\n' >"$REPO/schemas/cli/demo.v1.schema.json"
err="$(python3 "$CHECK" --repo "$REPO" --base v0.1.0 2>&1)"
rc=$?
assert_equals 1 "$rc" "removing a schema property or enum fails"
assert_contains "property 'version' removed" "$err" "names removed property"
assert_contains "dropped enum value 'fail'" "$err" "names dropped enum value"
git -C "$REPO" checkout -- schemas/cli/demo.v1.schema.json

test_start "removed_go_exported_symbol_fails"
printf 'package core\n\ntype Engine struct{}\n' >"$REPO/core/api.go"
err="$(python3 "$CHECK" --repo "$REPO" --base v0.1.0 2>&1)"
rc=$?
assert_equals 1 "$rc" "removing an exported Go func fails"
assert_contains "exported Go symbol 'Run' removed" "$err" "names removed Go symbol"
git -C "$REPO" checkout -- core/api.go

test_start "a_go_symbol_moved_within_its_package_passes"
printf 'package core\n\ntype Engine struct{}\n' >"$REPO/core/kept.go"
printf 'package core\n\nfunc Run() {}\n' >"$REPO/core/moved.go"
rm "$REPO/core/api.go"
out="$(python3 "$CHECK" --repo "$REPO" --base v0.1.0 2>&1)"
assert_equals 0 $? "the same names in other files of the package are no change ($out)"
mkdir -p "$REPO/core/other"
mv "$REPO/core/moved.go" "$REPO/core/other/moved.go"
err="$(python3 "$CHECK" --repo "$REPO" --base v0.1.0 2>&1)"
assert_equals 1 $? "but another package is"
assert_contains "core: exported Go symbol 'Run' removed" "$err" "which names the package it left"
rm -r "$REPO/core/other" "$REPO/core/kept.go"
git -C "$REPO" checkout -- core/api.go

test_start "real_repo_passes_against_latest_tag"
if git -C "$REPO_ROOT" tag --list 'v*' | grep -q .; then
  python3 "$CHECK" --repo "$REPO_ROOT" >/dev/null 2>&1
  assert_equals 0 $? "real repository has no breaking removals against latest tag"
else
  assert_equals 0 0 "shallow clone has no v* tags (checked in core-contracts.yml with fetch-depth: 0)"
fi

test_summary
