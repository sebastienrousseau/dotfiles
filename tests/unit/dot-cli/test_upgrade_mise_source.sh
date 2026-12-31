#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# The Dotfiles phase of `dot system update` when mise installed the source
# (lib/dot/mise-source.sh): it moves mise's pin, points chezmoi's sourceDir
# at the new install and applies, with no git. Stub mise and chezmoi record
# their calls; the chezmoi config is a real file in a sandbox HOME.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/upgrade-mise.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
INSTALLS="$WORK/mise/installs/github-sebastienrousseau-dotfiles"
CONFIG="$WORK/home/.config/chezmoi/chezmoi.toml"
mkdir -p "$WORK/bin" "$(dirname "$CONFIG")" "$INSTALLS/0.2.567" "$INSTALLS/0.2.568"
touch "$INSTALLS/0.2.568/.chezmoiroot" # 0.2.567 is a CLI-only release
printf 'sourceDir = "%s"\n\n[data]\nemail = "me@example.invalid"\n' "$INSTALLS/0.2.567" >"$CONFIG"

cat >"$WORK/bin/mise" <<'STUB'
#!/usr/bin/env bash
echo "mise $*" >>"$CALLS"
[[ "$1" == use && -n "${USE_RC:-}" ]] && exit "$USE_RC"
[[ "$1" == where && -n "${WHERE_RC:-}" ]] && exit "$WHERE_RC"
[[ "$1" == where ]] && printf '%s\n' "$INSTALLS/$WHERE_VERSION"
[[ "$1" == latest ]] && printf '%s\n' "${LATEST-$WHERE_VERSION}"
if [[ "$1" == lock ]]; then
  { # what mise records; the provenance only of a release that is attested
    printf '[tools."github:o/r"."platforms.x"]\nchecksum = "sha256:0a"\n'
    printf 'url = "https://github.com/o/r/releases/download/v%s/dot-%s.tar.gz"\n' "$WHERE_VERSION" "$WHERE_VERSION"
    [[ -n "${UNATTESTED:-}" ]] || printf 'provenance = "github-attestations"\n'
  } >"$MISE_CONFIG_DIR/mise.lock"
fi
if [[ "$1" == install ]]; then
  echo "locked=$MISE_LOCKED $(grep checksum "$MISE_CONFIG_DIR/mise.lock")" >>"$CALLS"
  exit "${INSTALL_RC:-0}"
fi
exit "${MISE_RC:-0}"
STUB
cat >"$WORK/bin/chezmoi" <<'STUB'
#!/usr/bin/env bash
if [[ "$1" == source-path ]]; then printf '%s/defaults\n' "$SOURCE"; exit 0; fi
echo "chezmoi $*" >>"$CALLS"
STUB
chmod +x "$WORK/bin/mise" "$WORK/bin/chezmoi"
cp "$WORK/bin/mise" "$WORK/mise.stub" # restored after the no-mise case

# The phase's function, from system.sh as it ships.
trace_functions "$REPO_ROOT/plugins/system/libexec/system.sh" "$WORK/phase.sh" _upgrade_dotfiles

# phase [VAR=value...]: run _upgrade_dotfiles from system.sh; prints its
# status. Calls land in $WORK/calls, output in $WORK/out.
phase() {
  : >"$WORK/calls"
  local rc=0
  env HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/home/.config" PATH="$WORK/bin:$PATH" \
    CALLS="$WORK/calls" INSTALLS="$INSTALLS" SOURCE="$INSTALLS/0.2.567" WHERE_VERSION=0.2.568 "$@" \
    bash -c 'source "$1/lib/dot/mise-source.sh"; source "$2"; _upgrade_dotfiles' \
    _ "$REPO_ROOT" "$WORK/phase.sh" >"$WORK/out" 2>&1 || rc=$?
  printf '%s\n' "$rc"
}
config_source() { sed -n 's/^sourceDir = "\(.*\)"$/\1/p' "$CONFIG"; }

test_start "a_mise_source_moves_its_pin_and_applies"
assert_equals "0" "$(phase)" "the phase succeeds"
assert_equals "mise latest github:sebastienrousseau/dotfiles[asset_pattern=dot-*.tar.gz,minimum_release_age=0s]
mise lock --global --platform $(source "$REPO_ROOT/lib/dot/verified-download.sh" && _dot_mise_platform)
mise install
locked=1 checksum = \"sha256:0a\"
mise use -g --pin github:sebastienrousseau/dotfiles[asset_pattern=dot-*.tar.gz,minimum_release_age=0s]@0.2.568
mise where github:sebastienrousseau/dotfiles
chezmoi apply --no-tty" "$(cat "$WORK/calls")" "install the newest release from the file its attestation names, pin it, find it, apply; no git"
assert_equals "$INSTALLS/0.2.568" "$(config_source)" "chezmoi's sourceDir follows the new install"
assert_contains 'email = "me@example.invalid"' "$(cat "$CONFIG")" "the rest of the chezmoi config is kept"

test_start "a_release_that_is_not_attested_is_not_installed"
printf 'sourceDir = "%s"\n' "$INSTALLS/0.2.567" >"$CONFIG"
for bad in UNATTESTED=1 INSTALL_RC=1 LATEST=0.2.569; do
  assert_equals "1" "$(phase "$bad")" "$bad: the phase fails"
  assert_not_contains "mise use" "$(cat "$WORK/calls")" "$bad: the pin stays"
  assert_not_contains "chezmoi apply" "$(cat "$WORK/calls")" "$bad: nothing is applied"
  assert_equals "$INSTALLS/0.2.567" "$(config_source)" "$bad: sourceDir is left alone"
  assert_contains "no valid GitHub build attestation" "$(cat "$WORK/out")" "$bad: and it says why"
done
assert_equals "1" "$(phase LATEST=)" "nor when mise cannot name one"
assert_contains "could not name the newest release" "$(cat "$WORK/out")" "which it says"
assert_not_contains "attestation" "$(cat "$WORK/out")" "and nothing about a release it did not look at"
assert_equals "0" "$(phase UNATTESTED=1 DOTFILES_INSECURE=1)" "DOTFILES_INSECURE=1 goes on"
assert_contains "WARNING: DOTFILES_INSECURE=1" "$(cat "$WORK/out")" "with a warning"

test_start "a_release_without_a_chezmoi_source_is_not_applied"
printf 'sourceDir = "%s"\n' "$INSTALLS/0.2.567" >"$CONFIG"
assert_equals "1" "$(phase WHERE_VERSION=0.2.567)" "the phase fails"
assert_not_contains "chezmoi apply" "$(cat "$WORK/calls")" "nothing is applied"
assert_equals "$INSTALLS/0.2.567" "$(config_source)" "sourceDir is left alone"
assert_contains "without a chezmoi source" "$(cat "$WORK/out")" "and says why"

test_start "a_failed_mise_use_stops_the_phase"
assert_equals "1" "$(phase USE_RC=1)" "the phase fails"
assert_contains "mise use" "$(cat "$WORK/calls")" "at the pin"
assert_not_contains "chezmoi apply" "$(cat "$WORK/calls")" "nothing is applied"

test_start "a_mise_source_without_mise_fails_with_the_reason"
rm "$WORK/bin/mise"
NOMISE_BIN="$WORK/nomise-bin"
mkdir -p "$NOMISE_BIN"
for _tool in bash sh awk sed grep cat mv rm cp mktemp dirname basename env tr head tail; do
  _path="$(command -v "$_tool" 2>/dev/null || true)"
  [[ -n "$_path" ]] && ln -sfn "$_path" "$NOMISE_BIN/$_tool"
done
assert_equals "1" "$(phase PATH="$WORK/bin:$NOMISE_BIN")" "the phase fails"
assert_contains "mise is not on PATH" "$(cat "$WORK/out")" "and says why"
assert_equals "" "$(cat "$WORK/calls")" "nothing runs"

test_start "a_checkout_source_is_not_a_mise_source"
assert_equals "0|1" "$(bash -c 'source "$1/lib/dot/mise-source.sh"
  dot_source_is_mise "$2/installs/github-sebastienrousseau-dotfiles/0.2.568/defaults"; a=$?
  dot_source_is_mise "$HOME/.dotfiles/defaults"; echo "$a|$?"' _ "$REPO_ROOT" "$WORK/mise")" \
  "a mise install is detected and a checkout is not"

# lib <snippet> [VAR=value...]: run <snippet> with mise-source.sh loaded;
# prints rc=<status> after its output.
lib() {
  local snippet="$1" rc=0 out
  shift
  out="$(env HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/home/.config" PATH="$WORK/bin:$PATH" \
    CALLS="$WORK/calls" INSTALLS="$INSTALLS" WHERE_VERSION=0.2.568 "$@" \
    bash -c 'source "$1/lib/dot/mise-source.sh"; '"$snippet" _ "$REPO_ROOT" 2>&1)" || rc=$?
  printf '%s\nrc=%s\n' "$out" "$rc"
}
cp "$WORK/mise.stub" "$WORK/bin/mise"     # never the real mise from here on
NO_DIR="$WORK/a-file/chezmoi/config.toml" # its parent is a file: mkdir fails
: >"$WORK/a-file"

test_start "set_source_keeps_a_table_key_of_the_same_name"
printf '[data]\nsourceDir = "not chezmoi'"'"'s"\n' >"$CONFIG"
lib 'dot_chezmoi_set_source /new/source' >/dev/null
assert_equals "$(printf 'sourceDir = "/new/source"\n[data]\nsourceDir = "not chezmoi'"'"'s"')" "$(cat "$CONFIG")" \
  "the top-level key goes before the first table, and the table's own key is kept"

test_start "set_source_fails_without_touching_the_config"
assert_contains "rc=1" "$(lib 'dot_chezmoi_set_source /x' DOT_CHEZMOI_CONFIG_FILE="$NO_DIR")" \
  "a config directory that cannot be made is a failure"
mkdir -p "$WORK/ro" && printf 'sourceDir = "/old"\n' >"$WORK/ro/config.toml" && chmod 555 "$WORK/ro"
out="$(lib 'dot_chezmoi_set_source /x' DOT_CHEZMOI_CONFIG_FILE="$WORK/ro/config.toml")"
chmod 755 "$WORK/ro"
assert_contains "rc=1" "$out" "a directory with no room for the new file is a failure"
assert_equals 'sourceDir = "/old"' "$(cat "$WORK/ro/config.toml")" "and the config is unchanged"
printf 'sourceDir = "/old"\n' >"$WORK/unreadable.toml" && chmod 000 "$WORK/unreadable.toml"
out="$(lib 'dot_chezmoi_set_source /x' DOT_CHEZMOI_CONFIG_FILE="$WORK/unreadable.toml")"
chmod 644 "$WORK/unreadable.toml"
assert_contains "rc=1" "$out" "a config that cannot be read is a failure"
assert_equals 'sourceDir = "/old"' "$(cat "$WORK/unreadable.toml")" "and it is unchanged"
assert_equals "" "$(find "$WORK" -maxdepth 1 -name 'unreadable.toml.*')" "with no temp file left"

test_start "mise_source_install_fails_when_it_cannot_finish"
out="$(lib 'dot_mise_source_install latest' WHERE_RC=1)"
assert_contains "rc=1" "$out" "mise unable to say where the release is: a failure"
assert_not_contains "$INSTALLS" "$out" "and no directory is printed"
out="$(lib 'dot_mise_source_install latest' DOT_CHEZMOI_CONFIG_FILE="$NO_DIR")"
assert_contains "rc=1" "$out" "chezmoi's config unable to point at it: a failure"
assert_not_contains "$INSTALLS/0.2.568" "$out" "and no directory is printed"
out="$(lib 'dot_mise_source_install v0.2.568')"
assert_equals "$INSTALLS/0.2.568" "$(printf '%s\n' "$out" | head -1)" "a whole release prints its directory"
assert_contains "rc=0" "$out" "and succeeds"

echo ""
test_start "an_account_without_the_dotfiles_has_nothing_to_update"
assert_equals "75" "$(phase HOME="$WORK/none" SOURCE="$WORK/none")" "the phase is skipped"
assert_equals "" "$(cat "$WORK/calls")" "neither mise nor chezmoi is asked to update"
assert_contains "not installed in this account" "$(cat "$WORK/out")" "and it says why"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
