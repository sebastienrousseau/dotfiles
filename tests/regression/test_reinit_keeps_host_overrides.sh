#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# Regression for: GH-1469
# Regression: a re-init (`chezmoi init`, `dot config init`) regenerates
# ~/.config/chezmoi/chezmoi.toml from .chezmoi.toml.tmpl, which wrote only
# the keys it prompts for and a few carried over by name. Every per-host
# override the docs tell users to set there by hand was dropped: machine,
# [data.features] (gui_apps, rust_dev_tools), [data.ollama],
# [data.aliases.buckets], [data.secrets.policy]. The template now carries
# over every stored key it does not write itself, and the result is still
# one valid TOML document.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$SCRIPT_DIR/../framework/assertions.sh"

_ri_chezmoi="$(command -v chezmoi 2>/dev/null || true)"
if [[ -z "$_ri_chezmoi" ]]; then
  echo "  (skip) chezmoi not available"
  echo "RESULTS:0:0:0"
  exit 0
fi

_ri_tmp="$(mktemp -d -t dotfiles-reinit.XXXXXX)"
trap 'rm -rf "$_ri_tmp"' EXIT
cat >"$_ri_tmp/chezmoi.json" <<'EOF'
{"data": {
  "profile": "laptop", "theme": "maui-dark", "git_name": "Ada", "git_email": "ada@example.com",
  "standards_repo": "Code/x/standards", "theme_mode": "dark",
  "machine": "m3", "editor_extra": ["a", "b \"q\""],
  "features": {"gui_apps": true, "rust_dev_tools": false, "ai_theme_providers": {"ollama": true}},
  "ollama": {"memory_gb": 16},
  "aliases": {"buckets": {"k8s": true}},
  "secrets": {"policy": {"provider": "op"}}
}}
EOF
_ri_out="$("$_ri_chezmoi" --config "$_ri_tmp/chezmoi.json" --source "$REPO_ROOT/defaults" \
  --destination "$_ri_tmp/home" --cache "$_ri_tmp/cache" \
  --persistent-state "$_ri_tmp/state.boltdb" \
  execute-template --init <"$REPO_ROOT/defaults/.chezmoi.toml.tmpl" 2>&1)"
printf '%s\n' "$_ri_out" >"$_ri_tmp/out.toml"

# _ri_get <python expression over d, the parsed [data]>: its JSON value, or
# "invalid" when the output is not one valid TOML document.
_ri_get() {
  python3 -I -c 'import json, sys, tomllib
try:
    d = tomllib.load(open(sys.argv[1], "rb"))["data"]
except Exception as e:
    print("invalid:", e); sys.exit()
print(json.dumps(eval(sys.argv[2])))' "$_ri_tmp/out.toml" "$1"
}

test_start "reinit_output_is_valid_toml"
assert_equals '"laptop"' "$(_ri_get 'd["profile"]')" "the regenerated config parses, prompted keys intact"

test_start "reinit_keeps_the_source"
assert_file_contains "$_ri_tmp/out.toml" "sourceDir = \"$REPO_ROOT\"" "the dotfiles it came from, not always ~/.dotfiles"

test_start "reinit_keeps_gui_apps"
assert_equals 'true' "$(_ri_get 'd["features"]["gui_apps"]')" "gui_apps = true survives"

test_start "reinit_keeps_a_false_flag"
assert_equals 'false' "$(_ri_get 'd["features"]["rust_dev_tools"]')" "a false flag survives as false"

test_start "reinit_keeps_a_nested_feature_table"
assert_equals 'true' "$(_ri_get 'd["features"]["ai_theme_providers"]["ollama"]')" "a nested table survives"

test_start "reinit_keeps_ollama"
assert_equals '16' "$(_ri_get 'd["ollama"]["memory_gb"]')" "[data.ollama] survives, a number as a number"

test_start "reinit_keeps_alias_buckets"
assert_equals 'true' "$(_ri_get 'd["aliases"]["buckets"]["k8s"]')" "[data.aliases.buckets] survives"

test_start "reinit_keeps_secrets_policy"
assert_equals '"op"' "$(_ri_get 'd["secrets"]["policy"]["provider"]')" "[data.secrets.policy] survives"

test_start "reinit_keeps_machine"
assert_equals '"m3"' "$(_ri_get 'd["machine"]')" "machine survives"

test_start "reinit_keeps_a_list"
assert_equals '["a", "b \"q\""]' "$(_ri_get 'd["editor_extra"]')" "a list survives, quotes and all"

test_start "reinit_drops_the_retired_standards_repo"
assert_equals '"absent"' "$(_ri_get 'd.get("standards_repo", "absent")')" "standards_repo is retired: a stored value is not carried over"

test_start "reinit_writes_theme_mode_once"
assert_equals '"dark"' "$(_ri_get 'd["theme_mode"]')" "theme_mode, carried by name"

test_start "reinit_drops_chezmoi_own_data"
assert_equals 'false' "$(_ri_get '"chezmoi" in d')" "chezmoi's own data is not written back"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ $TESTS_FAILED -eq 0 ]]
