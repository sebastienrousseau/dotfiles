#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# The Git Signing section of `dot doctor` (plugins/doctor/libexec/diagnose.sh),
# which replaces `dot keys sign-check`: it reports the signing key and
# whether every commit is signed. Each case runs the real function against
# its own global git config.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

DOCTOR="$REPO_ROOT/plugins/doctor/libexec/diagnose.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/doctor-signing.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/home/.ssh" "$WORK/bin"
# A gpg that knows one key, so the result does not depend on the host. Like
# the real one it makes the folder of its keys.
printf '#!/bin/sh\nmkdir -p "$HOME/.gnupg"\n[ "$2" = KNOWN ]\n' >"$WORK/bin/gpg"
chmod +x "$WORK/bin/gpg"

# The section's two functions alone: doctor.sh runs every section.
trace_functions "$DOCTOR" "$WORK/signing.sh" _doctor_signing_key _doctor_git_signing

# signing KEY=VALUE...: the section's report lines for a global git config
# holding the given settings.
signing() {
  local cfg="$WORK/gitconfig" kv
  : >"$cfg"
  for kv in "$@"; do git config --file "$cfg" "${kv%%=*}" "${kv#*=}"; done
  HOME="$WORK/home" GIT_CONFIG_GLOBAL="$cfg" PATH="$WORK/bin:$PATH" bash -c '
    _section() { :; }
    _ok() { echo "ok $1: $2"; }
    _warn() { echo "warn $1: $2"; }
    _fail() { echo "fail $1: $2"; }
    # A tilde from a variable: bash 3.2 keeps the backslash of ${x/#a/\~}.
    pretty_path() { local t="~"; printf "%s" "${1/#$HOME/$t}"; }
    source "$1"
    _doctor_git_signing' _ "$WORK/signing.sh" | paste -sd '|' -
}

test_start "no_key_is_not_a_problem"
assert_equals "ok signing key: none configured (optional)" "$(signing)" "signing is opt-in, and nothing else is checked"

test_start "ssh_key"
touch "$WORK/home/.ssh/id_ed25519.pub"
assert_equals "ok signing key: ssh ~/.ssh/id_ed25519.pub|ok commit.gpgsign: every commit is signed" \
  "$(signing gpg.format=ssh user.signingkey="~/.ssh/id_ed25519.pub" commit.gpgsign=true)" "a key file that exists"
assert_equals "fail signing key: ssh key file not found: ~/.ssh/gone.pub|warn commit.gpgsign: off (git config --global commit.gpgsign true)" \
  "$(signing gpg.format=ssh user.signingkey="~/.ssh/gone.pub")" "a missing key file fails, and unsigned commits warn"
assert_contains "ok signing key" "$(signing gpg.format=ssh user.signingkey="ssh-ed25519 AAAAC3Nza")" "an inline public key"

test_start "gpg_key"
assert_contains "warn signing key: gpg key not in the keyring: KNOWN" "$(signing user.signingkey=KNOWN)" "gpg was never used here"
assert_false "[[ -e '$WORK/home/.gnupg' ]]" "and looking does not make its folder"
mkdir "$WORK/home/.gnupg"
assert_contains "ok signing key: gpg KNOWN" "$(signing user.signingkey=KNOWN)" "a key in the keyring"
assert_contains "warn signing key: gpg key not in the keyring: OTHER" "$(signing user.signingkey=OTHER)" "one that is not"

test_start "doctor_runs_the_section"
mkdir -p "$WORK/run"
: >"$WORK/gitconfig"
report="$(env -i HOME="$WORK/run" XDG_CONFIG_HOME="$WORK/run/.config" XDG_DATA_HOME="$WORK/run/.local/share" \
  XDG_STATE_HOME="$WORK/run/.local/state" XDG_CACHE_HOME="$WORK/run/.cache" XDG_RUNTIME_DIR="$WORK/run" ZDOTDIR="$WORK/run" \
  GIT_CONFIG_GLOBAL="$WORK/gitconfig" PATH="$WORK/bin:/usr/bin:/bin" NO_COLOR=1 TERM=dumb bash "$DOCTOR" </dev/null 2>&1)"
assert_equals "1" "$(grep -c 'signing key  *none configured (optional)' <<<"$report")" "once in the whole report"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
