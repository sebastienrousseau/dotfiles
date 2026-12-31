#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# The man pages are build products (WP-B3.1): nothing under share/man/man1 is
# committed. A chezmoi install used to deploy ~/.local/share/man/man1/dot.1 as
# a `.so` stub naming {{ .chezmoi.sourceDir }}/share/man/man1/dot.1, which is
# defaults/share/... under .chezmoiroot and never existed, so `man dot` showed
# only "See the file ..." and no dot-<domain> page was installed.
# defaults/run_onchange_after_36-dot-manpages.sh.tmpl now generates every page
# there from the checkout, and reruns when an input changes.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v chezmoi >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
  echo "SKIP: chezmoi or python3 is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

TMPL=run_onchange_after_36-dot-manpages.sh.tmpl
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# A checkout with only what the script and the generator read.
TREE="$WORK/tree"
for f in lib/dot/data/commands.txt schemas/cli/flags.json tools/docs/man/dot.1.in \
  tools/docs/gen_manpages.py CHANGELOG.md defaults/.chezmoidata.toml \
  defaults/.chezmoitemplates/dotfiles-dir defaults/dot_local/share/dot-policy/man/dot-policy.1 "defaults/$TMPL"; do
  mkdir -p "$TREE/$(dirname "$f")"
  cp "$REPO_ROOT/$f" "$TREE/$f"
done
mkdir -p "$WORK/cz" "$WORK/bin" "$WORK/nopy"
version="$(sed -n 's/^dotfiles_version = "\(.*\)"/\1/p' "$TREE/defaults/.chezmoidata.toml")"
printf '[data]\ndotfiles_version = "%s"\n' "$version" >"$WORK/cz/chezmoi.toml"
for tool in chezmoi bash python3 mktemp rm mv mkdir grep sed; do
  ln -s "$(command -v "$tool")" "$WORK/bin/$tool"
  [[ "$tool" == python3 ]] || ln -s "$(command -v "$tool")" "$WORK/nopy/$tool"
done

# render <PATH>: the script as chezmoi renders it for this checkout.
render() {
  env -i HOME="$WORK/cz" PATH="$1" chezmoi --config "$WORK/cz/chezmoi.toml" \
    --source "$TREE/defaults" --working-tree "$TREE" --persistent-state "$WORK/cz/state" \
    execute-template <"$TREE/defaults/$TMPL"
}
# deploy <PATH> <home>: render, then run it as chezmoi would.
deploy() {
  render "$1" >"$WORK/script.sh"
  env -i HOME="$2" PATH="$1" bash "$WORK/script.sh"
}

H="$WORK/home"
MAN="$H/.local/share/man/man1"
mkdir -p "$MAN" "$H/.local/share/dot-policy/man"
cp "$TREE/defaults/dot_local/share/dot-policy/man/dot-policy.1" "$H/.local/share/dot-policy/man/"
# What a chezmoi install has today, a page for a domain that is gone, and
# someone else's page that happens to share the prefix.
printf '.so %s/defaults/share/man/man1/dot.1\n' "$TREE" >"$MAN/dot.1"
printf '.TH DOT-GONE 1 "2026-01-01" "dotfiles v0.0.1" "User Commands"\n' >"$MAN/dot-gone.1"
printf '.TH DOT-OTHER 1 "2026-01-01" "other 1.0" "User Commands"\n' >"$MAN/dot-other.1"
printf '.TH DOT-LATE 1 "2026-01-01" "dotfiles v0.0.2" "User Commands"\n' >"$MAN/dot-late.1dot"

test_start "deploys_dot1_and_every_domain_page"
rc=0
deploy "$WORK/bin" "$H" >"$WORK/out" 2>&1 || rc=$?
assert_equals "0" "$rc" "the script runs: $(cat "$WORK/out")"
assert_file_contains "$MAN/dot.1" ".TH DOT 1" "dot.1 is the real page, not the .so stub"
assert_file_contains "$MAN/dot.1" "\"dotfiles v$version\"" "at the checkout's version"
missing=""
while IFS='|' read -r rec key _; do
  [[ "$rec" == dom ]] || continue
  [[ -f "$MAN/dot-$key.1dot" ]] || missing="$missing dot-$key.1dot"
done <"$TREE/lib/dot/data/commands.txt"
assert_equals "" "$missing" "one dot-<domain>.1dot per domain in the command table"

test_start "a_program_that_the_apply_put_there_has_its_page"
assert_file_contains "$MAN/dot-policy.1" "\"dotfiles v$version\"" "stamped, so that an uninstall knows it"
assert_not_contains "@VERSION@" "$(cat "$MAN/dot-policy.1")" "and nothing left to fill in"

test_start "removes_only_its_own_stale_pages"
assert_false "[[ -e '$MAN/dot-gone.1' ]]" "a page for a removed domain is deleted"
assert_false "[[ -e '$MAN/dot-late.1dot' ]]" "under its present name too"
assert_true "[[ -f '$MAN/dot-other.1' ]]" "a page this project did not write stays"

test_start "reruns_when_an_input_changes"
before="$(render "$WORK/bin")"
printf '# a new comment\n' >>"$TREE/lib/dot/data/commands.txt"
after="$(render "$WORK/bin")"
assert_not_equals "$before" "$after" "editing the command table changes the rendered script"

printf '.\\" changed\n' >>"$TREE/defaults/dot_local/share/dot-policy/man/dot-policy.1"
assert_not_equals "$after" "$(render "$WORK/bin")" "so does editing a program's page"

test_start "without_python_it_skips_and_reruns_once_python_is_installed"
H2="$WORK/home2"
mkdir -p "$H2"
rc=0
deploy "$WORK/nopy" "$H2" >"$WORK/out" 2>&1 || rc=$?
assert_equals "0" "$rc" "no python3: a clean skip, never a failed apply"
assert_false "[[ -e '$H2/.local/share/man/man1/dot.1' ]]" "and nothing written"
assert_not_equals "$(render "$WORK/nopy")" "$(render "$WORK/bin")" "installing python3 changes the rendered script"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
