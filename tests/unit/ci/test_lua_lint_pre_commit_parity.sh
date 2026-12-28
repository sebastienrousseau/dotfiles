#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Regression test: pre-commit luacheck + stylua hooks must reject
# misformatted Lua, and CI + pre-commit must pin the same versions.
#
# Regression for: GH-865

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
# shellcheck source=../../framework/assertions.sh
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/config_query.sh"

PRECOMMIT_CFG="$REPO_ROOT/config/pre-commit-config.yaml"
CI_REUSABLE="$REPO_ROOT/.github/workflows/reusable-lua-lint.yml"

# hook REPO FIELD: a field of the pre-commit entry for that repository.
hook() { config_query "$PRECOMMIT_CFG" '[r["rev"].lstrip("v") if args[1] == "rev" else h.get(args[1]) for r in d["repos"] if r["repo"].endswith("/" + args[0]) for h in r["hooks"]]' "$1" "$2"; }
# ci_version TOOL: the version CI's Lua job uses unless told otherwise.
ci_version() { config_query "$CI_REUSABLE" 'str(d["on"]["workflow_call"]["inputs"][args[0] + "_version"]["default"]).lstrip("v")' "$1"; }

for pair in "lunarmodules/luacheck luacheck" "JohnnyMorganz/StyLua stylua"; do
  read -r repo tool <<<"$pair"
  test_start "precommit_runs_${tool}_on_lua_alone"
  assert_equals '\.lua$' "$(hook "$repo" files)" "one hook, for .lua files"
  test_start "${tool}_version_matches"
  assert_not_empty "$(ci_version "$tool")" "CI pins it"
  assert_equals "$(ci_version "$tool")" "$(hook "$repo" rev)" "and pre-commit pins the same"
done

# -----------------------------------------------------------------------------
# Behavioural: deliberately-misformatted Lua is rejected by stylua.
# (Skipped automatically if stylua isn't installed locally — CI installs it.)
# -----------------------------------------------------------------------------

if command -v stylua >/dev/null 2>&1; then
  tmpfile="$(mktemp -t stylua_regression.XXXXXX.lua)"
  trap 'rm -f "$tmpfile"' EXIT
  # Intentionally bad spacing + 8-space indent (stylua default is 2 spaces / tabs)
  cat > "$tmpfile" <<'EOF'
local       function    foo(   x,y    )
        return   x   +    y
end
EOF

  test_start "stylua_rejects_misformatted"
  if stylua --check "$tmpfile" >/dev/null 2>&1; then
    assert_exit_code 0 "false  # stylua accepted misformatted Lua"
  else
    assert_exit_code 0 "true"
  fi

  # Sanity: a well-formatted file passes
  good="$(mktemp -t stylua_good.XXXXXX.lua)"
  printf 'local function foo(x, y)\n\treturn x + y\nend\n' > "$good"
  test_start "stylua_accepts_clean"
  if stylua --check "$good" >/dev/null 2>&1; then
    assert_exit_code 0 "true"
  else
    assert_exit_code 0 "false  # stylua rejected well-formatted Lua"
  fi
  rm -f "$good"
fi

if command -v luacheck >/dev/null 2>&1; then
  tmpfile2="$(mktemp -t luacheck_regression.XXXXXX.lua)"
  # Use a clear runtime issue: shadowed local — luacheck warns by default
  cat > "$tmpfile2" <<'EOF'
local x = 1
local x = 2
return x
EOF

  test_start "luacheck_rejects_problem"
  if luacheck --no-color --codes "$tmpfile2" >/dev/null 2>&1; then
    assert_exit_code 0 "false  # luacheck accepted file with obvious issues"
  else
    assert_exit_code 0 "true"
  fi
  rm -f "$tmpfile2"
fi

# -----------------------------------------------------------------------------
# Existing tree: every committed Lua file must pass both linters.
# -----------------------------------------------------------------------------

if command -v stylua >/dev/null 2>&1; then
  test_start "existing_lua_passes_stylua"
  if stylua --check "$REPO_ROOT/defaults/dot_config/nvim" >/dev/null 2>&1; then
    assert_exit_code 0 "true"
  else
    assert_exit_code 0 "false  # committed Lua tree fails stylua"
  fi
fi

if command -v luacheck >/dev/null 2>&1; then
  test_start "existing_lua_passes_luacheck"
  if luacheck --no-color "$REPO_ROOT/defaults/dot_config/nvim" >/dev/null 2>&1; then
    assert_exit_code 0 "true"
  else
    assert_exit_code 0 "false  # committed Lua tree fails luacheck"
  fi
fi

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
