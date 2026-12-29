#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# On a Mac the Python and Go tools run beside `brew bundle`, so they cannot
# count on its go and uv: run_onchange_05 has mise install both first, and the
# two scripts take them from there. Rendered for macOS, run here with stubs.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

if ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: chezmoi is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/home" "$WORK/path" "$WORK/mise" "$WORK/src/lib/dot"
SYS="$(PATH=/usr/bin:/bin path_without "$WORK/sys" mise go uv pipx python3)"

printf '[data.features]\ngo_dev_tools = true\n' >"$WORK/chezmoi.toml"
for n in 05-runtimes 25-python-tools 27-go-tools; do
  chezmoi --config "$WORK/chezmoi.toml" --source "$REPO_ROOT/defaults" execute-template --override-data '{"chezmoi":{"os":"darwin"}}' \
    <"$REPO_ROOT/install/provision/run_onchange_$n.sh.tmpl" >"$WORK/$n.sh"
done

# stub FILE BODY: an executable that runs BODY.
stub() {
  printf '#!/bin/sh\n%s\n' "$2" >"$1"
  chmod +x "$1"
}
for t in go uv; do stub "$WORK/mise/$t" "echo \"$t \$1\" >>'$WORK/calls'"; done
MISE="case \"\$1\" in which) echo '$WORK/mise/'\$2 ;; *) echo \"mise \$*, in \$PWD\" >>'$WORK/calls' ;; esac"
cat >"$WORK/src/lib/dot/preflight.sh" <<PRE
dot_install_mise() {
  echo "get mise \$1" >>"$WORK/calls"
  cp "$WORK/mise.stub" "$WORK/path/mise"
}
PRE
stub "$WORK/mise.stub" "$MISE"

SHELL_TOOLS="go uv starship zoxide atuin aqua:junegunn/fzf bat ripgrep"

run() {
  : >"$WORK/calls"
  env -i "${TRACE_ENV[@]}" HOME="$WORK/home" PATH="$WORK/path:$SYS" DOTFILES_SOURCE_DIR="$WORK/src" \
    bash "$WORK/$1.sh" >"$WORK/out" 2>&1 </dev/null
}

test_start "without_mise_go_is_skipped_not_failed"
run 27-go-tools
assert_equals 0 "$?" "nothing to do is no failure"
assert_file_contains "$WORK/out" "go is not installed" "and it is said"

test_start "the_runtimes_come_from_mise"
run 05-runtimes
assert_equals 0 "$?" "the script passes"
assert_equals "get mise release|mise install $SHELL_TOOLS, in $WORK/home" "$(paste -sd '|' "$WORK/calls")" \
  "mise is installed, then go, uv and the shell's tools, from the home directory"

test_start "a_missing_shell_tool_does_not_cost_go_and_uv"
stub "$WORK/path/mise" "echo \"mise \$*\" >>'$WORK/calls'; [ \$# = 3 ]"
run 05-runtimes
assert_equals 0 "$?" "the script passes"
assert_equals "mise install $SHELL_TOOLS|mise install go uv" "$(paste -sd '|' "$WORK/calls")" "go and uv on their own"
stub "$WORK/path/mise" "$MISE"

test_start "python_and_go_tools_use_them"
run 25-python-tools
assert_file_contains "$WORK/calls" "uv tool" "the Python tools use mise's uv"
run 27-go-tools
assert_file_contains "$WORK/calls" "go install" "the Go tools use mise's go"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
