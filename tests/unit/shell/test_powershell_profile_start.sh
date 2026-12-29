#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016,SC2154 # the quoted scripts run in pwsh; WORK is the sandbox's
# What the PowerShell profile does at each start, rendered and loaded in a
# throwaway home with stand-in programs:
#   - it finds mise, gh and the others by a walk along PATH. Get-Command took
#     20 to 200 ms for each one that is not installed;
#   - it calls no cmdlet of a module that PowerShell would have to load first;
#   - the cached `mise activate` holds no PATH: mise prints the PATH of the
#     session that asked, and every later session got that one back.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v pwsh >/dev/null 2>&1 || ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: pwsh or chezmoi is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

source "$SCRIPT_DIR/../../framework/cli_sandbox.sh"
PWSH="$(command -v pwsh)"
PROFILE="$WORK/profile.ps1"
mkdir -p "$WORK/none" "$WORK/tools" "$WORK/mise" "$WORK/one" "$WORK/two" "$WORK/render"
: >"$WORK/chezmoi.toml"
HOME="$WORK/render" chezmoi --config "$WORK/chezmoi.toml" --source "$REPO_ROOT" \
  --destination "$WORK/render" --cache "$WORK/cz" --persistent-state "$WORK/state.db" execute-template \
  <"$REPO_ROOT/defaults/dot_config/powershell/Microsoft.PowerShell_profile.ps1.tmpl" >"$PROFILE"

# Every name PowerShell looks up while the profile loads, and the PATH before:
# PowerShell puts its own folder in front of the one it was given.
LOOKUPS='$global:Before = $env:PATH
$global:Looked = [Collections.Generic.List[string]]::new()
$ExecutionContext.InvokeCommand.PreCommandLookupAction = { param($n) $global:Looked.Add($n) };'

# start HOME PATH SCRIPT [NAME=value...]: load the profile, then run SCRIPT.
start() {
  local home="$1" path="$2" script="$3"
  shift 3
  env -i HOME="$home" XDG_CONFIG_HOME="$home/.config" XDG_DATA_HOME="$home/.local/share" \
    XDG_CACHE_HOME="$home/.cache" XDG_STATE_HOME="$home/.local/state" NO_COLOR=1 PATH="$path" "$@" \
    "$PWSH" -NoProfile -Command "$LOOKUPS . '$PROFILE'; $script" 2>&1
}
# program DIR NAME: a stand-in that says what it was called with.
program() {
  printf '#!/bin/sh\necho "%s $*"\n' "$2" >"$1/$2"
  chmod +x "${1:?}/$2"
}

test_start "a_program_that_is_missing_costs_no_search"
out="$(start "$SANDBOX_HOME" "$WORK/none" \
  '"looked=," + ($Looked -join ",") + ","; "modules=" + ((Get-Module).Name -join ",")')"
assert_contains "looked=," "$out" "the profile loads with none of its programs"
for name in mise nix just gh podman zoxide; do
  assert_not_contains ",$name," "$out" "PowerShell is not asked for $name"
done
assert_not_contains "Microsoft.PowerShell" "$out" "none of PowerShell's own modules is loaded at the start"

test_start "a_shortcut_exists_with_its_program_only"
program "$WORK/tools" gh
program "$WORK/tools" just
: >"$WORK/tools/podman" # not executable, so not a program
out="$(start "$SANDBOX_HOME" "$WORK/tools" \
  'foreach ($n in "j", "ghpr", "nx", "p", "ms") { "$n=" + (Test-Path "function:$n") }; j build')"
assert_contains "j=True" "$out" "just is there: j is defined"
assert_contains "ghpr=True" "$out" "gh is there: ghpr is defined"
assert_contains "nx=False" "$out" "nix is missing: no nx"
assert_contains "p=False" "$out" "a podman that cannot be run gives no p"
assert_contains "just build" "$out" "j runs just with its arguments"

# As mise does: it prints the PATH of the session that asks, and where mise is
# already active, the one that session began with.
cat >"$WORK/mise/mise" <<'SH'
#!/bin/sh
base="${__MISE_ORIG_PATH:-$PATH}"
case "${STYLE:-}" in
  windows) base="\\${base#/}" ;;
  other) base="$base:/more" ;;
esac
printf "\${Env:__MISE_ORIG_PATH}='%s'\n" "$base"
printf "\${Env:PATH}='/shims:%s'\n" "$base"
echo "\$env:MISE_SHELL = 'pwsh'"
SH
chmod +x "${WORK:?}/mise/mise"
SHOW='"path=$env:PATH"; "shell=$env:MISE_SHELL"
"path is own=" + ($env:PATH -eq "/shims:$Before"); "orig is own=" + ($env:__MISE_ORIG_PATH -eq $Before)'
first="$WORK/mise:$WORK/one"
second="$WORK/mise:$WORK/two"

test_start "the_cached_mise_keeps_each_session_its_own_path"
out="$(start "$SANDBOX_HOME" "$first" "$SHOW" __MISE_ORIG_PATH=/from/an/old/session MISE_SHELL=zsh)"
assert_contains "path is own=True" "$out" "the session that fills the cache has its own PATH"
out="$(start "$SANDBOX_HOME" "$second" "$SHOW")"
assert_contains "path is own=True" "$out" "a later session has its own"
assert_contains "$WORK/two" "$out" "with the folder only it has"
assert_not_contains "$WORK/one" "$out" "and not the one of the first"
assert_contains "orig is own=True" "$out" "mise is told the same"
assert_contains "shell=pwsh" "$out" "mise is active"
assert_equals "1" "$(find "$SANDBOX_HOME" -name 'mise-init-*.ps1' | wc -l | tr -d ' ')" \
  "one cached copy serves both"

# On Windows mise may write the slash of the stand-in PATH as a backslash. A
# text that still names that PATH must never be kept or run.
test_start "the_path_mise_is_asked_with_never_reaches_a_session"
out="$(start "$WORK/home3" "$first" "$SHOW" STYLE=windows)"
assert_contains "path is own=True" "$out" "a backslash is understood"
out="$(start "$WORK/home4" "$first" "$SHOW" STYLE=other)"
assert_not_contains "dotfiles_cached_path" "$out" "a text that cannot be used is not run"
assert_equals "" "$(find "$WORK/home4" -name 'mise-init-*')" "or kept"

test_start "a_copy_an_older_profile_wrote_is_not_used"
CACHE="$WORK/home2/.cache/dotfiles/evalcache/pwsh"
mkdir -p "$CACHE"
key="$(MISE="$WORK/mise/mise" "$PWSH" -NoProfile -Command '
$text = "$env:MISE|" + [IO.File]::GetLastWriteTimeUtc($env:MISE).Ticks + "|activate|pwsh"
$hash = [Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($text))
[Convert]::ToHexString($hash).ToLower().Substring(0, 16)')"
echo "\${Env:PATH}='/frozen'" >"$CACHE/mise-init-$key.ps1"
out="$(start "$WORK/home2" "$second" "$SHOW")"
assert_contains "path is own=True" "$out" "PATH is this session's own"
assert_false "[[ -e '$CACHE/mise-init-$key.ps1' ]]" "and the old copy is gone"

print_summary
[[ "$TESTS_FAILED" -eq 0 ]]
