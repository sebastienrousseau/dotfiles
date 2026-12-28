#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# bin/dot puts mise's shims on PATH when nobody else has: from a background
# job, or the shell that ran install.sh, chezmoi's templates otherwise render
# as if go were missing, and dot doctor reports drift.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-shims.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
SHIMS="$WORK/home/.local/share/mise/shims"
mkdir -p "$WORK/home"
# Read by the bash that runs bin/dot: its PATH once dot is done with it.
echo 'trap '\''echo "PATH=$PATH" >"$HOME/path"'\'' EXIT' >"$WORK/env"

# path_in_dot PATH [VAR=value]: the PATH dot leaves for what it runs.
path_in_dot() {
  local path="$1"
  shift
  rm -f "$WORK/home/path"
  env -i HOME="$WORK/home" PATH="$path" NO_COLOR=1 BASH_ENV="$WORK/env" "$@" \
    "$BASH" "$REPO_ROOT/bin/dot" version >/dev/null 2>&1
  sed -n 's/^PATH=//p' "$WORK/home/path"
}

test_start "no_mise_leaves_path_alone"
assert_equals "/usr/bin:/bin" "$(path_in_dot /usr/bin:/bin)" "a directory that is not there is not added"

mkdir -p "$SHIMS" "$WORK/data/mise/shims" "$WORK/mise/shims"
test_start "mise_s_tools_are_found_last"
assert_equals "/usr/bin:/bin:$SHIMS" "$(path_in_dot /usr/bin:/bin)" "after everything else, so they override nothing"
assert_equals "$SHIMS:/usr/bin:/bin" "$(path_in_dot "$SHIMS:/usr/bin:/bin")" "and once: a shell's own order stays"

test_start "mise_s_directory_can_be_elsewhere"
assert_equals "/usr/bin:/bin:$WORK/data/mise/shims" \
  "$(path_in_dot /usr/bin:/bin XDG_DATA_HOME="$WORK/data")" "under XDG_DATA_HOME"
assert_equals "/usr/bin:/bin:$WORK/mise/shims" \
  "$(path_in_dot /usr/bin:/bin MISE_DATA_DIR="$WORK/mise")" "or MISE_DATA_DIR"

print_summary
