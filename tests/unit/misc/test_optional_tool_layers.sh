#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# A fresh setup has five minutes, so what a first shell does not need is off
# until asked for: mise's extra runtimes and its Go tools live in files of
# their own. A host that already has them must keep them: without the file
# mise would drop them from PATH, and prune them. And a system package mise
# also installs is downloaded twice, the first copy never run.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: chezmoi renders the templates"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-optional-tools.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/home"

# render FEATURES TEMPLATE: TEMPLATE rendered for $WORK/home, on Linux, with
# those features on.
render() {
  local f
  printf '[data.features]\n' >"$WORK/chezmoi.toml"
  for f in $1; do printf '%s = true\n' "$f" >>"$WORK/chezmoi.toml"; done
  env HOME="$WORK/home" chezmoi --source "$REPO_ROOT/defaults" --config "$WORK/chezmoi.toml" --destination "$WORK/home" \
    execute-template --override-data '{"chezmoi":{"os":"linux"}}' <"$REPO_ROOT/$2"
}
# left_out FEATURES: the mise files the ignore list leaves out.
left_out() {
  render "$1" defaults/.chezmoiignore.tmpl | sed -n 's|^\.config/mise/conf\.d/\(2[0-9]-.*\)\.toml$|\1|p' | paste -sd' ' -
}

test_start "a_fresh_host_gets_neither"
assert_equals "20-runtimes 21-go-tools" "$(left_out "")" "both files are left out"

test_start "each_flag_brings_its_own"
assert_equals "21-go-tools" "$(left_out extra_runtimes)" "extra_runtimes"
assert_equals "20-runtimes" "$(left_out go_dev_tools)" "go_dev_tools"

test_start "a_host_that_has_them_keeps_them"
mkdir -p "$WORK/home/.local/share/mise/installs/java"
assert_equals "21-go-tools" "$(left_out "")" "the runtimes, by Java"
mkdir -p "$WORK/home/.local/share/mise/installs/go-golang-org-x-vuln-cmd-govulncheck"
assert_equals "" "$(left_out "")" "and the Go tools, by govulncheck"

# The Linux script, run with a stand-in apt that has every package.
linux=install/provision/run_onchange_10-linux-packages.sh.tmpl
mkdir -p "$WORK/bin" "$WORK/home/.config/dotfiles"
cp "$REPO_ROOT/defaults/dot_config/dotfiles/versions.env" "$WORK/home/.config/dotfiles/"
for t in sudo apt-get apt-cache luarocks luacheck nvim aichat gh; do
  printf '#!/bin/sh\n[ "%s" != sudo ] || exec "$@"\n[ "%s" != apt-cache ] || echo "  Candidate: 1"\necho "%s $*" >>"%s/calls"\n' \
    "$t" "$t" "$t" "$WORK" >"$WORK/bin/$t"
  chmod +x "${WORK:?}/bin/$t"
done
# packages FEATURES: what apt-get install is asked for, one a line.
packages() {
  render "$1" "$linux" >"$WORK/linux.sh"
  : >"$WORK/calls"
  env HOME="$WORK/home" PATH="$WORK/bin:$PATH" bash "$WORK/linux.sh" >"$WORK/out" 2>&1 </dev/null || cat "$WORK/out"
  sed -n 's/^apt-get install -y --no-install-recommends //p' "$WORK/calls" | tr ' ' '\n'
}

test_start "linux_asks_apt_for_nothing_mise_installs"
packages "" >"$WORK/asked"
assert_true "[[ $(grep -cxE 'zsh|git|tmux' "$WORK/asked") == 3 ]]" "the shell's packages are asked for"
assert_equals "" "$(grep -xE 'bat|fzf|age|uv|starship|zoxide|lazygit|atuin|yazi|ruby|ruby-dev' "$WORK/asked")" "no second copies"

test_start "infrastructure_tools_are_opt_in"
assert_equals "" "$(grep -xE 'trivy|ansible|podman|terraform' "$WORK/asked")" "off by default"
assert_contains "features.infra_tools = true" "$(cat "$WORK/out")" "and says how to have them"
assert_equals "4" "$(packages infra_tools | grep -cxE 'trivy|ansible|podman|terraform')" "on with the flag"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
