#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# Regression for: e4c928d3 (v0.2.553: standards_repo defaulted to Code/Public/Other/standards)
# With the default data, chezmoi's link-standards step finds a standards
# clone where the repository lives (~/Code/Public/Python/standards) and
# turns ~/Code's standard files into symlinks into it. The default once
# named ~/Code/Public/Other/standards, which no host has, so ~/Code kept
# plain copies and standards-sync took them as the canonical source.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$SCRIPT_DIR/../framework/assertions.sh"

if ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: chezmoi is needed to render the template"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d -t standards-clone.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
HOME_DIR="$WORK/home"
CLONE="$HOME_DIR/Code/Public/Python/standards"
mkdir -p "$CLONE" "$HOME_DIR/Code"
printf 'canonical\n' >"$CLONE/AGENTS.md"
printf 'stale copy\n' >"$HOME_DIR/Code/AGENTS.md"
: >"$WORK/chezmoi.toml"

env -i HOME="$HOME_DIR" PATH="$PATH" chezmoi --config "$WORK/chezmoi.toml" \
  --source "$REPO_ROOT/defaults" --persistent-state "$WORK/state" \
  execute-template <"$REPO_ROOT/defaults/run_onchange_after_35-link-standards.sh.tmpl" \
  >"$WORK/link.sh"

test_start "default_standards_repo_finds_the_clone"
assert_contains "clone present: yes" "$(cat "$WORK/link.sh")" \
  "the rendered step sees the clone at Code/Public/Python/standards"

test_start "an_identical_copy_becomes_a_link_into_it"
cp "$CLONE/AGENTS.md" "$HOME_DIR/Code/AGENTS.md"
env -i HOME="$HOME_DIR" PATH="$PATH" bash "$WORK/link.sh" >/dev/null 2>&1
assert_equals "$CLONE/AGENTS.md" "$(readlink "$HOME_DIR/Code/AGENTS.md" || echo file)" \
  "Code/AGENTS.md links into the clone"

printf 'RESULTS:%s:%s:%s\n' "$TESTS_RUN" "$TESTS_PASSED" "$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
