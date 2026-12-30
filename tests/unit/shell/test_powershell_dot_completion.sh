#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016 # the quoted scripts run in pwsh
# PowerShell's dot completion is generated, not committed (WP-B3.2).
# scripts/dot/powershell/DotCompletion.ps1, dot-sourced by the profile, only
# registers itself. The first Tab after dot generates
# ~/.local/share/dot/completions/dot.ps1 from the checkout when it is missing
# or older than the command table, then loads it. Windows runs no chezmoi .sh
# script, so this is how it gets the completion too.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v pwsh >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
  echo "SKIP: pwsh or python3 is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d -t dot-pwsh-completion.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
TREE="$WORK/tree"
for f in lib/dot/data/commands.txt schemas/cli/domains.json schemas/cli/flags.json tools/docs/gen_completions.py \
  scripts/dot/powershell/DotCompletion.ps1; do
  mkdir -p "$TREE/$(dirname "$f")"
  cp "$REPO_ROOT/$f" "$TREE/$f"
done
CACHE="$WORK/cache"
OUT="$CACHE/dot.ps1"
PWSH="$(command -v pwsh)"
mkdir -p "$WORK/nopy"
ln -s "$PWSH" "$WORK/nopy/pwsh"

cat >"$WORK/run.ps1" <<'PS'
param([string]$Loader, [string]$Root, [string]$CacheDir)
. $Loader -Root $Root -CacheDir $CacheDir
(TabExpansion2 -inputScript "dot sys" -cursorColumn 7).CompletionMatches.CompletionText
"second=" + ((TabExpansion2 -inputScript "echo 1; dot ai li" -cursorColumn 17).CompletionMatches.CompletionText -join ",")
PS
# load [PATH]: dot-source the loader as the profile does, then complete `dot sys`.
load() {
  PATH="${1:-$PATH}" "$PWSH" -NoProfile -File "$WORK/run.ps1" \
    -Loader "$TREE/scripts/dot/powershell/DotCompletion.ps1" -Root "$TREE" -CacheDir "$CACHE" 2>&1
}
mtime() { python3 -c 'import os,sys; print(os.stat(sys.argv[1]).st_mtime_ns)' "$1"; }

test_start "without_python_it_loads_nothing_and_does_not_fail"
rc=0
out="$(load "$WORK/nopy")" || rc=$?
assert_equals "0" "$rc" "no python: the profile still loads ($out)"
assert_false "[[ -e '$OUT' ]]" "and nothing is written"

test_start "a_python_that_fails_is_passed_over"
mkdir -p "$WORK/shims"
printf '#!/bin/sh\nexit 1\n' >"$WORK/shims/python3"
chmod +x "${WORK:?}/shims/python3"
out="$(CACHE="$WORK/cache2" load "$WORK/shims:$PATH")"
assert_contains "second=list" "$out" "the next python on PATH generates it"
out="$(CACHE="$WORK/cache3" load "$WORK/shims:$WORK/nopy")"
assert_not_contains "second=list" "$out" "with no other there is no completion"
assert_contains "second=" "$out" "and no failure"

test_start "a_start_alone_reads_and_writes_nothing"
rc=0
LOADER="$TREE/scripts/dot/powershell/DotCompletion.ps1" ROOT="$TREE" CACHE="$CACHE" "$PWSH" -NoProfile \
  -Command '. $env:LOADER -Root $env:ROOT -CacheDir $env:CACHE' >/dev/null 2>&1 || rc=$?
assert_equals "0" "$rc" "the start succeeds"
assert_false "[[ -e '$OUT' ]]" "the completion waits for the first Tab"

test_start "first_load_generates_and_completes"
out="$(load)"
assert_file_contains "$OUT" "Register-ArgumentCompleter" "dot.ps1 is generated into the cache"
assert_contains "system" "$out" "dot sys<Tab> offers system"
assert_contains "second=list" "$out" "the next Tab is answered too, further along a line"

test_start "an_up_to_date_copy_is_not_regenerated"
python3 -c 'import os,sys,time; t=time.time()+60; os.utime(sys.argv[1],(t,t))' "$OUT"
before="$(mtime "$OUT")"
load >/dev/null
assert_equals "$before" "$(mtime "$OUT")" "a later copy than the table is reused"

test_start "a_newer_command_table_regenerates"
python3 -c 'import os,sys,time; t=time.time()+120; os.utime(sys.argv[1],(t,t))' "$TREE/lib/dot/data/commands.txt"
load >/dev/null
assert_not_equals "$before" "$(mtime "$OUT")" "the table changed, so the copy is rewritten"

# The table is made old again: it alone would have the copy rewritten.
test_start "a_newer_generator_regenerates"
touch -t 202601010000 "$TREE/lib/dot/data/commands.txt" "$TREE/tools/docs/gen_completions.py"
before="$(mtime "$OUT")"
load >/dev/null
assert_equals "$before" "$(mtime "$OUT")" "with both older the copy is reused"
python3 -c 'import os,sys,time; t=time.time()+180; os.utime(sys.argv[1],(t,t))' "$TREE/tools/docs/gen_completions.py"
load >/dev/null
assert_not_equals "$before" "$(mtime "$OUT")" "the generator changed, so the copy is rewritten"

test_start "profile_dot_sources_the_loader"
if command -v chezmoi >/dev/null 2>&1; then
  H="$WORK/home"
  mkdir -p "$H"
  ln -s "$TREE" "$H/.dotfiles"
  : >"$WORK/chezmoi.toml"
  HOME="$H" chezmoi --config "$WORK/chezmoi.toml" --source "$REPO_ROOT" --destination "$H" --cache "$WORK/cz" \
    --persistent-state "$WORK/state.db" execute-template \
    <"$REPO_ROOT/defaults/dot_config/powershell/Microsoft.PowerShell_profile.ps1.tmpl" >"$WORK/profile.ps1"
  out="$(env -i HOME="$H" XDG_CONFIG_HOME="$H/.config" XDG_DATA_HOME="$H/.local/share" XDG_CACHE_HOME="$H/.cache" \
    XDG_STATE_HOME="$H/.local/state" PATH="$(dirname "$PWSH"):$(dirname "$(command -v python3)"):/usr/bin:/bin" \
    MISE_DATA_DIR="${MISE_DATA_DIR:-$HOME/.local/share/mise}" MISE_OFFLINE=1 "$PWSH" -NoProfile -Command \
    ". '$WORK/profile.ps1'; (TabExpansion2 -inputScript 'dot sys' -cursorColumn 7).CompletionMatches.CompletionText" 2>&1)"
  assert_contains "system" "$out" "the profile, rendered and loaded, completes dot sys<Tab>"
  assert_not_empty "$(find "$H" -name dot.ps1)" "from a copy in the user's own folder"
else
  test_skip "chezmoi is not installed"
fi

print_summary
