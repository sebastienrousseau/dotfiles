#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# dot-policy of a package (/usr/bin) is found, so that an AI policy does not
# refuse every call on a system that ships it; and a PATH that somebody
# changed never names another one. The shell and the gateway agree.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/lib/dot/policy-program.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/policy-program.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
unset DOT_POLICY_BIN DOT_AI_POLICY_FLOOR XDG_DATA_HOME
export HOME="$WORK/home"
mkdir -p "$HOME/.local/bin" "$WORK/a/bin" "$WORK/b/bin" "$WORK/b/share/dot-policy" "$WORK/path"
program() { printf '#!/bin/sh\necho "%s"\n' "$1" >"$1" && chmod +x "${1:?}"; }
program "$WORK/b/bin/dot-policy"
program "$WORK/path/dot-policy"
: >"$WORK/b/share/dot-policy/floor.toml"
export PATH="$WORK/path:$PATH"

# found: what both of them find, or a complaint when they differ.
found() {
  local python
  dot_policy_find "$WORK/a/bin" "$WORK/b/bin"
  python="$(python3 - "$REPO_ROOT/defaults/dot_local/bin/executable_dot-ai-serve" "$WORK/a/bin" "$WORK/b/bin" <<'PY'
import ast, os, sys
tree = ast.parse(open(sys.argv[1]).read())
names = {"os": os}
wanted = [n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name == "policy_program"]
exec(compile(ast.Module(wanted, []), "serve", "exec"), names)
print(names["policy_program"](tuple(sys.argv[2:])))
PY
  )"
  [[ "$python" == "$policy_program" ]] || printf 'the gateway finds %s, the shell ' "$python"
  printf '%s %s\n' "${policy_program#"$WORK"/}" "${policy_floor#"$WORK"/}"
}
OWN_FLOOR=home/.local/share/dot-policy/floor.toml

test_start "a_package_has_it"
assert_equals "b/bin/dot-policy b/share/dot-policy/floor.toml" "$(found)" "the program and its floor, and not the one on PATH"
mkdir -p "$HOME/.local/share/dot-policy"
: >"$HOME/.local/share/dot-policy/floor.toml"
assert_equals "b/bin/dot-policy $OWN_FLOOR" "$(found)" "with the floor of the home, where there is one"

test_start "the_home_comes_first"
ln -s "$WORK/gone" "$HOME/.local/bin/dot-policy"
assert_equals "home/.local/bin/dot-policy $OWN_FLOOR" "$(found)" "even one that leads nowhere, which the hook refuses"

test_start "a_named_one_comes_before_all"
assert_equals "$WORK/x f" "$(DOT_POLICY_BIN="$WORK/x" DOT_AI_POLICY_FLOOR=f found | sed "s#^x #$WORK/x #")" "DOT_POLICY_BIN and DOT_AI_POLICY_FLOOR"

test_start "nobody_has_it"
rm "$HOME/.local/bin/dot-policy" "$WORK/b/bin/dot-policy"
assert_equals "home/.local/bin/dot-policy $OWN_FLOOR" "$(found)" "the place an apply puts it"

test_start "the_hook_refuses_when_it_cannot_look"
mkdir -p "$WORK/sdk"
said="$(printf '{"hook_event_name":"PreToolUse"}' | DOT_SDK="$WORK/sdk" bash "$REPO_ROOT/plugins/cli/libexec/hook-check.sh" 2>/dev/null)"
assert_contains '"permissionDecision":"deny"' "$said" "without the file that says where dot-policy is"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
