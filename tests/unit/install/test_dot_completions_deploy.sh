#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# The shell completions are build products (WP-B3.2): nothing under
# share/completions is committed. On chezmoi installs the zsh completion was
# a stub sourcing {{ .chezmoi.sourceDir }}/share/completions/zsh/_dot, which
# is defaults/share/... under .chezmoiroot and never existed, so `dot <Tab>`
# completed nothing in zsh. defaults/run_onchange_after_37-dot-completions.sh.tmpl
# now generates the bash, zsh, fish and nushell scripts where each shell
# looks, and reruns when an input changes.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v chezmoi >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
  echo "SKIP: chezmoi or python3 is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

TMPL=run_onchange_after_37-dot-completions.sh.tmpl
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# A checkout with only what the script and the generator read.
TREE="$WORK/tree"
for f in lib/dot/data/commands.txt schemas/cli/domains.json schemas/cli/flags.json tools/docs/gen_completions.py \
  defaults/.chezmoidata.toml defaults/.chezmoitemplates/dotfiles-dir "defaults/$TMPL"; do
  mkdir -p "$TREE/$(dirname "$f")"
  cp "$REPO_ROOT/$f" "$TREE/$f"
done
mkdir -p "$WORK/cz" "$WORK/bin" "$WORK/nopy"
printf '[data]\ndotfiles_version = "0.0.0"\n' >"$WORK/cz/chezmoi.toml"
for tool in chezmoi bash python3 mktemp rm mv mkdir; do
  ln -s "$(command -v "$tool")" "$WORK/bin/$tool"
  [[ "$tool" == python3 ]] || ln -s "$(command -v "$tool")" "$WORK/nopy/$tool"
done

render() {
  env -i HOME="$WORK/cz" PATH="$1" chezmoi --config "$WORK/cz/chezmoi.toml" \
    --source "$TREE/defaults" --working-tree "$TREE" --persistent-state "$WORK/cz/state" \
    execute-template <"$TREE/defaults/$TMPL"
}
deploy() {
  render "$1" >"$WORK/script.sh"
  env -i HOME="$2" PATH="$1" bash "$WORK/script.sh"
}

H="$WORK/home"
ZSH_DIR="$H/.local/share/zsh/completions"
mkdir -p "$ZSH_DIR"
# What a chezmoi install has today: the stub, compiled.
printf '#compdef dot\nsource "%s/defaults/share/completions/zsh/_dot"\n' "$TREE" >"$ZSH_DIR/_dot"
: >"$ZSH_DIR/_dot.zwc"

test_start "deploys_each_shells_completion_where_it_looks"
rc=0
deploy "$WORK/bin" "$H" >"$WORK/out" 2>&1 || rc=$?
assert_equals "0" "$rc" "the script runs: $(cat "$WORK/out")"
assert_true "bash -n '$H/.local/share/bash-completion/completions/dot'" "bash: ~/.local/share/bash-completion/completions/dot parses"
assert_file_contains "$H/.local/share/bash-completion/completions/dot" "complete -F _dot dot" "and registers _dot"
assert_file_contains "$ZSH_DIR/_dot" "#compdef dot" "zsh: the real _dot, not the stub"
assert_false "grep -q 'defaults/share/completions' '$ZSH_DIR/_dot'" "the stub's dead path is gone"
assert_false "[[ -e '$ZSH_DIR/_dot.zwc' ]]" "the stale compiled stub is removed"
assert_file_contains "$H/.config/fish/completions/dot.fish" "complete -c dot" "fish: ~/.config/fish/completions/dot.fish"
assert_file_contains "$H/.config/nushell/completions.nu" 'export extern "dot"' "nushell: ~/.config/nushell/completions.nu"

test_start "reruns_when_an_input_changes"
before="$(render "$WORK/bin")"
printf '# a new comment\n' >>"$TREE/lib/dot/data/commands.txt"
assert_not_equals "$before" "$(render "$WORK/bin")" "editing the command table changes the rendered script"

test_start "without_python_it_skips_and_reruns_once_python_is_installed"
H2="$WORK/home2"
mkdir -p "$H2"
rc=0
deploy "$WORK/nopy" "$H2" >"$WORK/out" 2>&1 || rc=$?
assert_equals "0" "$rc" "no python3: a clean skip, never a failed apply"
assert_false "[[ -e '$H2/.local/share/zsh/completions/_dot' ]]" "and nothing written"
assert_not_equals "$(render "$WORK/nopy")" "$(render "$WORK/bin")" "installing python3 changes the rendered script"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
