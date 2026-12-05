#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# A `cargo:` tool in the base mise config compiles from source on every
# fresh install: ssg alone took 8 minutes and put the README drill over its
# 20-minute budget. The base config holds none; ssg, which only the hosts
# that build the static sites need, lives in its own conf.d file that
# chezmoi deploys only with features.static_sites.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

BASE="$REPO_ROOT/defaults/dot_config/mise/conf.d/00-dotfiles.toml"
SITES="$REPO_ROOT/defaults/dot_config/mise/conf.d/10-static-sites.toml"

# tools FILE: the [tools] table as mise reads it, one `name=version` a line.
tools() {
  python3 -c 'import sys, tomllib
for k, v in tomllib.load(open(sys.argv[1], "rb")).get("tools", {}).items():
    print(f"{k}={v}")' "$1"
}

test_start "base_mise_config_compiles_nothing"
assert_equals "" "$(tools "$BASE" | awk -F= '$1 ~ /^cargo:/ {print $1}')" "no cargo: tool in the base config"

test_start "ssg_is_pinned_in_the_static_sites_file"
assert_equals "cargo:ssg=0.0.77" "$(tools "$SITES" | awk '/^cargo:ssg=/')" "ssg keeps its pin"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-static-sites.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# ignored FLAG: "yes" when the rendered ignore list holds the sites file.
ignored() {
  printf '[data.features]\nstatic_sites = %s\n' "$1" >"$WORK/chezmoi.toml"
  chezmoi --source "$REPO_ROOT/defaults" --config "$WORK/chezmoi.toml" --destination "$WORK/home" \
    execute-template <"$REPO_ROOT/defaults/.chezmoiignore.tmpl" 2>/dev/null |
    grep -qx '\.config/mise/conf\.d/10-static-sites\.toml' && echo yes || echo no
}

if command -v chezmoi >/dev/null 2>&1; then
  test_start "static_sites_off_leaves_ssg_out"
  assert_equals "yes" "$(ignored false)" "the sites file is ignored by default"

  test_start "static_sites_on_deploys_ssg"
  assert_equals "no" "$(ignored true)" "a host with the flag gets it"
else
  echo "  chezmoi unavailable: ignore checks skipped"
fi

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
