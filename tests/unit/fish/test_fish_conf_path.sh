#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CONF_FILE="$REPO_ROOT/defaults/dot_config/fish/conf.d/env.fish.tmpl"

test_start "fish_conf_env_has_path_exists"
assert_file_exists "$CONF_FILE" "env.fish.tmpl should exist"

test_start "fish_conf_env_has_path_not_empty"
if [[ -s "$CONF_FILE" ]]; then
  ((TESTS_PASSED++))
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: not empty"
else
  ((TESTS_FAILED++))
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: should not be empty"
fi

# The system dirs end up in the order 00-core-paths.sh gives bash and zsh
# (/usr/local/bin, /usr/bin, /bin, /usr/sbin, /sbin), whatever order the parent left them in.
# On a merged-/usr distro they are one directory, but tools that record the
# path they were run from (mise writes it into every shim) must see the same
# one in every shell, or each shell's reshim breaks the other's shims.
FISH_BIN="$(command -v fish || true)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
# From the exports the dir list reads ($PIPX_BIN_DIR, $BUN_INSTALL): without
# them "$BUN_INSTALL/bin" is /bin, which would be moved ahead of /usr/bin.
PATH_BLOCK="$WORK/path-block.fish"
sed -n -e '/^{{/d' -e '/^set -gx PIPX_HOME/,/^# Promote mise/p' "$CONF_FILE" >"$PATH_BLOCK"
for start in "/bin:/usr/bin" "/sbin:/usr/sbin:/bin:/usr/bin" "/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"; do
  test_start "fish_conf_env_system_dirs_follow_core_paths_from_${start//[:\/]/_}"
  if [[ -z "$FISH_BIN" ]]; then
    test_skip "fish is not installed"
    continue
  fi
  # shellcheck disable=SC2016 # fish code, expanded by fish
  got="$(env -i HOME="$WORK" PATH="$start" "$FISH_BIN" --no-config -c \
    'source $argv[1]; for p in $PATH; contains -- $p /usr/local/bin /usr/bin /bin /usr/sbin /sbin; and echo $p; end' \
    "$PATH_BLOCK" 2>&1 | tr '\n' ' ')"
  want=""
  for d in /usr/local/bin /usr/bin /bin /usr/sbin /sbin; do
    [[ -d "$d" ]] && want+="$d "
  done
  assert_equals "$want" "$got" "system dirs from $start"
done

# User dirs the parent already put on PATH (a terminal started from a login
# session passes ~/.cargo/bin, ~/.local/bin and the mise shims in) still end
# up ahead of the system dirs. Skipping a dir because it was present left it
# wherever the parent had it, behind the /usr/bin the block above moves to the
# front: /usr/bin/rustc then shadowed rustup and every mise shim.
UHOME="$WORK/home"
mkdir -p "$UHOME/.local/share/mise/shims" "$UHOME/bin" "$UHOME/.local/bin" "$UHOME/.cargo/bin"
SHIMS="$UHOME/.local/share/mise/shims"
for start in \
  "$SHIMS:$UHOME/bin:$UHOME/.cargo/bin:$UHOME/.local/bin:/usr/bin:/bin" \
  "/usr/bin:/bin:$UHOME/.cargo/bin:$SHIMS" \
  "/usr/bin:/bin"; do
  label="${start//$UHOME/~}"
  test_start "fish_conf_env_user_dirs_ahead_of_system_from_${label//[:\/~.]/_}"
  if [[ -z "$FISH_BIN" ]]; then
    test_skip "fish is not installed"
    continue
  fi
  # shellcheck disable=SC2016 # fish code, expanded by fish
  got="$(env -i HOME="$UHOME" PATH="$start" "$FISH_BIN" --no-config -c \
    'source $argv[1]; for p in $PATH; contains -- $p $argv[2..]; and echo $p; end' \
    "$PATH_BLOCK" "$SHIMS" "$UHOME/bin" "$UHOME/.local/bin" "$UHOME/.cargo/bin" /usr/bin 2>&1 |
    tr '\n' ' ')"
  want="$SHIMS $UHOME/bin $UHOME/.local/bin $UHOME/.cargo/bin "
  [[ -d /usr/bin ]] && want+="/usr/bin "
  assert_equals "$want" "$got" "user dirs from $label"
done

# On Beonux, dot is /usr/local/bin/dot and /usr/bin/dot is graphviz. The same
# list of system dirs, moved into a folder with both, has to find ours in every
# shell, also when the parent had /usr/bin first.
BOX="$WORK/box"
mkdir -p "${BOX:?}/usr/local/bin" "${BOX:?}/usr/bin" "${BOX:?}/bin" "${BOX:?}/usr/sbin" "${BOX:?}/sbin"
printf '#!/bin/sh\necho ours\n' >"${BOX:?}/usr/local/bin/dot"
printf '#!/bin/sh\necho graphviz\n' >"${BOX:?}/usr/bin/dot"
chmod +x "${BOX:?}/usr/local/bin/dot" "${BOX:?}/usr/bin/dot"
CORE_FILE="$REPO_ROOT/defaults/dot_config/shell/00-core-paths.sh.tmpl"
sed -n -e "s#path_prepend \"/#path_prepend \"$BOX/#" -e '/^path_prepend() {/,/^# 2\. Homebrew/p' "$CORE_FILE" >"$WORK/core.sh"
sed -E "s#(^|[[:space:]])/(usr/|s?bin)#\1$BOX/\2#g" "$PATH_BLOCK" >"$WORK/core.fish"
for shell in bash zsh fish; do
  test_start "dot_is_ours_before_graphviz_in_$shell"
  SHELL_BIN="$(command -v "$shell" || true)"
  if [[ -z "$SHELL_BIN" ]]; then
    test_skip "$shell is not installed"
    continue
  fi
  file="$WORK/core.sh" quiet="-f"
  [[ "$shell" == bash ]] && quiet="--norc"
  [[ "$shell" == fish ]] && file="$WORK/core.fish" quiet="--no-config"
  got="$(env -i HOME="$WORK" PATH="$BOX/usr/bin:$BOX/usr/local/bin:/usr/bin:/bin" \
    "$SHELL_BIN" "$quiet" -c "source '$file'; dot --version" 2>&1)"
  assert_equals "ours" "$got" "$shell starts the dot in /usr/local/bin"
done

print_summary
