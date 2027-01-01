#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Where dot-policy is, which decides what an agent may do. Sourced by the
# plugins, and alone by the policy hook, which runs before each tool call: it
# loads nothing else and starts no process. Bash 3.2 compatible.
# preamble:skip (sourced library, strict mode owned by caller)
# shellcheck disable=SC2034 # the caller reads the two it sets

# dot_policy_find [BINDIR...]: set policy_program, and policy_floor, the rules
# that hold without a policy file. $DOT_POLICY_BIN, else the one an apply put
# into ~/.local/bin, else a package's. Not PATH: the folder an agent works in
# may change that, and would then choose its own judge. One in ~/.local/bin
# counts even when it is broken, so that the hook refuses.
dot_policy_find() {
  local dir home="$HOME/.local/bin/dot-policy"
  [[ $# -gt 0 ]] || set -- /usr/local/bin /usr/bin
  policy_program="${DOT_POLICY_BIN:-$home}"
  policy_floor="${DOT_AI_POLICY_FLOOR:-${XDG_DATA_HOME:-$HOME/.local/share}/dot-policy/floor.toml}"
  [[ -z "${DOT_POLICY_BIN:-}" && ! -e "$home" && ! -L "$home" ]] || return 0
  for dir in "$@"; do
    [[ -x "$dir/dot-policy" ]] || continue
    policy_program="$dir/dot-policy"
    _dot_policy_floor_of "${dir%/bin}/share/dot-policy/floor.toml"
    return 0
  done
}

# _dot_policy_floor_of FILE: a package's floor, where the home has none.
_dot_policy_floor_of() {
  [[ -n "${DOT_AI_POLICY_FLOOR:-}" || -e "$policy_floor" || -L "$policy_floor" || ! -f "$1" ]] || policy_floor="$1"
}
