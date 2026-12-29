#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Regression test for #1555: tools/ci/perf-ab-shells.sh must compare the two
# trees it is given, even when the caller exports XDG_CONFIG_HOME as GitHub's
# runners do. A gate that compares a tree with itself always passes.
# shellcheck disable=SC1091
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

TOOL="$REPO_ROOT/tools/ci/perf-ab-shells.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/perf-ab-shells.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# Stand-in for chezmoi: copies the --source tree to --destination.
mkdir -p "$WORK/bin" "$WORK/runner"
cat >"$WORK/bin/chezmoi" <<'STUB'
#!/usr/bin/env bash
while [[ $# -gt 0 ]]; do
  case "$1" in
    --source) src="$2"; shift ;;
    --destination) dst="$2"; shift ;;
  esac
  shift
done
cp -R "$src/." "$dst/"
STUB
chmod +x "$WORK/bin/chezmoi"

make_tree() {
  mkdir -p "$1/.config"
  # shellcheck disable=SC2016
  echo '. "$XDG_CONFIG_HOME/rc.sh"' >"$1/.bashrc"
  echo "$2" >"$1/.config/rc.sh"
}
make_tree "$WORK/fast" ":"
make_tree "$WORK/slow" "sleep 0.1"
make_tree "$WORK/crash" "exit 3"
mkdir -p "$WORK/empty"
echo ":" >"$WORK/runner/rc.sh"

run_ab() {
  PATH="$WORK/bin:$PATH" XDG_CONFIG_HOME="$WORK/runner" ITERS=6 \
    bash "$TOOL" "$1" "$2" "$WORK/report.json" "${@:3}" >/dev/null 2>"$WORK/stderr"
}

test_start "slower_head_is_reported_despite_exported_xdg"
run_ab "$WORK/fast" "$WORK/slow" bash
assert_equals 1 $? "a slower head exits 1"
assert_equals 1 "$(jq .regression_count "$WORK/report.json")" "counts one regressed shell"
assert_equals true "$(jq .shells.bash.regressed "$WORK/report.json")" "names the shell"

test_start "faster_head_passes"
run_ab "$WORK/slow" "$WORK/fast" bash
assert_equals 0 $? "a faster head exits 0"
assert_equals 0 "$(jq .regression_count "$WORK/report.json")" "counts no regression"

test_start "failure_to_measure_is_not_a_regression"
run_ab "$WORK/fast" "$WORK/empty" bash
assert_equals 2 $? "a tree that deploys nothing exits 2"
run_ab "$WORK/fast" "$WORK/crash" bash
assert_equals 2 $? "a shell that crashes at startup exits 2"
assert_file_contains "$WORK/stderr" "no measurement for bash" "says which shell gave no measurement"
run_ab "$WORK/fast" "$WORK/fast" nosuchshell
assert_equals 2 $? "an unsupported shell exits 2"

# A stand-in for pwsh: runs its rc file, as the real one runs its profile.
test_start "powershell_is_measured_too"
cat >"$WORK/bin/pwsh" <<'STUB'
#!/bin/sh
echo "$*" >>"$PWSH_LOG"
. "$XDG_CONFIG_HOME/rc.sh"
STUB
chmod +x "$WORK/bin/pwsh"
PWSH_LOG="$WORK/pwsh.log" run_ab "$WORK/fast" "$WORK/slow" pwsh
assert_equals 1 $? "a slower head exits 1"
assert_equals true "$(jq .shells.pwsh.regressed "$WORK/report.json")" "names the shell"
assert_equals "-Command exit 0" "$(sort -u "$WORK/pwsh.log")" "it starts with its profile and exits"

print_summary
