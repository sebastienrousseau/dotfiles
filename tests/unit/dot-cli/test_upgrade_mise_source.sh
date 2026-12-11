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
[[ "$1" == where ]] && printf '%s\n' "$INSTALLS/$WHERE_VERSION"
exit "${MISE_RC:-0}"
STUB
cat >"$WORK/bin/chezmoi" <<'STUB'
#!/usr/bin/env bash
if [[ "$1" == source-path ]]; then printf '%s/defaults\n' "$SOURCE"; exit 0; fi
echo "chezmoi $*" >>"$CALLS"
STUB
chmod +x "$WORK/bin/mise" "$WORK/bin/chezmoi"

# The two phase functions, from system.sh as it ships.
awk '$1 == "_upgrade_dotfiles_mise()" || $1 == "_upgrade_dotfiles()" { on = 1 }
  on { print } on && /^}$/ { on = 0 }' "$REPO_ROOT/plugins/system/libexec/system.sh" >"$WORK/phase.sh"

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
assert_equals "mise use -g --pin github:sebastienrousseau/dotfiles[asset_pattern=dot-*.tar.gz,minimum_release_age=0s]@latest
mise where github:sebastienrousseau/dotfiles
chezmoi apply --no-tty" "$(cat "$WORK/calls")" "pin the newest release, find it, apply; no git"
assert_equals "$INSTALLS/0.2.568" "$(config_source)" "chezmoi's sourceDir follows the new install"
assert_contains 'email = "me@example.invalid"' "$(cat "$CONFIG")" "the rest of the chezmoi config is kept"

test_start "a_release_without_a_chezmoi_source_is_not_applied"
printf 'sourceDir = "%s"\n' "$INSTALLS/0.2.567" >"$CONFIG"
assert_equals "1" "$(phase WHERE_VERSION=0.2.567)" "the phase fails"
assert_not_contains "chezmoi apply" "$(cat "$WORK/calls")" "nothing is applied"
assert_equals "$INSTALLS/0.2.567" "$(config_source)" "sourceDir is left alone"
assert_contains "without a chezmoi source" "$(cat "$WORK/out")" "and says why"

test_start "a_failed_mise_use_stops_the_phase"
assert_equals "1" "$(phase MISE_RC=1)" "the phase fails"
assert_not_contains "chezmoi apply" "$(cat "$WORK/calls")" "nothing is applied"

test_start "a_mise_source_without_mise_fails_with_the_reason"
rm "$WORK/bin/mise"
assert_equals "1" "$(phase PATH="$WORK/bin:/usr/bin:/bin")" "the phase fails"
assert_contains "mise is not on PATH" "$(cat "$WORK/out")" "and says why"
assert_equals "" "$(cat "$WORK/calls")" "nothing runs"

test_start "a_checkout_source_is_not_a_mise_source"
assert_equals "0|1" "$(bash -c 'source "$1/lib/dot/mise-source.sh"
  dot_source_is_mise "$2/installs/github-sebastienrousseau-dotfiles/0.2.568/defaults"; a=$?
  dot_source_is_mise "$HOME/.dotfiles/defaults"; echo "$a|$?"' _ "$REPO_ROOT" "$WORK/mise")" \
  "a mise install is detected and a checkout is not"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
