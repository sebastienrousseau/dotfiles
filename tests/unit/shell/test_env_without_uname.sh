#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# zsh's environment file renders where there is no uname, as on Windows with
# only git.exe on PATH: one template that fails stops status, diff, apply and
# sync there.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! chezmoi_bin="$(command -v chezmoi)"; then
  echo "SKIP: chezmoi is not installed"
  exit 0
fi
WORK="$(mktemp -d "${TMPDIR:-/tmp}/env-uname.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/bin" "$WORK/home"
: >"$WORK/chezmoi.toml"

# render PATH: the file, as chezmoi writes it with that PATH.
render() {
  PATH="$1" HOME="$WORK/home" "$chezmoi_bin" --config "$WORK/chezmoi.toml" --source "$REPO_ROOT" \
    execute-template <"$REPO_ROOT/defaults/dot_config/zsh/rc.d/10-env.zsh.tmpl" 2>&1
}

test_start "zsh_env_renders_without_uname"
without="$(render "$WORK/bin")"
assert_contains "export OS_VERSION=''" "$without" "the version is empty"
assert_contains "export USER_LANGUAGE=" "$without" "and the rest is there"
assert_contains "export OS_VERSION='$(uname -r)'" "$(render "$PATH")" "with uname, it is uname's"

print_summary
