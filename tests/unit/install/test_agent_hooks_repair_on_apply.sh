#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# Up to 0.2.572 `dot cli hook install` wired agents to mise's versioned dot.
# Pruning that version stopped the AI policy check on a Mac, and no update
# repaired it. defaults/run_onchange_after_39-agent-hooks.sh.tmpl does, on
# the apply that brings a release and so before the prune.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v chezmoi >/dev/null 2>&1 || ! command -v jq >/dev/null 2>&1; then
  echo "SKIP: chezmoi or jq is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

TMPL="$REPO_ROOT/defaults/run_onchange_after_39-agent-hooks.sh.tmpl"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-hook-apply.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
H="$WORK/home"
TOOLS="$(dirname "$(command -v chezmoi)"):$(dirname "$(command -v jq)"):/usr/bin:/bin"

# render VERSION: the script as chezmoi renders it for a release.
render() {
  mkdir -p "$WORK/cz"
  printf '[data]\ndotfiles_version = "%s"\n' "$1" >"$WORK/cz/chezmoi.toml"
  env -i HOME="$WORK/cz" PATH="$TOOLS" chezmoi --config "$WORK/cz/chezmoi.toml" \
    --source "$REPO_ROOT/defaults" --working-tree "$REPO_ROOT" --persistent-state "$WORK/cz/state" \
    execute-template <"$TMPL"
}

# The launcher this apply wrote, and hooks that still name the last version,
# which mise has not pruned yet.
OLD="$H/.local/share/mise/installs/github-sebastienrousseau-dotfiles/0.2.570/bin/dot"
mkdir -p "$H/.claude" "$H/.local/bin" "${OLD%/*}"
printf '#!/bin/sh\nexec bash "%s/bin/dot" "$@"\n' "$REPO_ROOT" >"$H/.local/bin/dot"
chmod +x "$H/.local/bin/dot"
cp "$H/.local/bin/dot" "$OLD"
jq -n --arg c "'$OLD' cli hook check --agent claude" \
  '{hooks: {PreToolUse: [{hooks: [{type: "command", command: $c}]}]}}' >"$H/.claude/settings.json"

test_start "an_apply_repairs_hooks_wired_to_a_version"
render 0.0.1 >"$WORK/script.sh"
RC=0
env -i HOME="$H" PATH="$TOOLS" TERM=dumb bash "$WORK/script.sh" >"$WORK/out" 2>&1 || RC=$?
assert_equals 0 "$RC" "the script succeeds"
assert_equals "'$H/.local/bin/dot' cli hook check --agent claude" \
  "$(jq -r '.hooks.PreToolUse[0].hooks[0].command' "$H/.claude/settings.json")" "the hook calls the launcher"

test_start "it_runs_again_with_each_release"
render 0.0.2 >"$WORK/script2.sh"
assert_false "cmp -s '$WORK/script.sh' '$WORK/script2.sh'" "a new version changes the script, so chezmoi runs it"

print_summary
