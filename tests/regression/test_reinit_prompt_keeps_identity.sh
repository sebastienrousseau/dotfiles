#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# Regression for: d081ad73 (GH-1469 fixed only the non-interactive path)
# Regression: an interactive re-init (`chezmoi init` on a terminal) offered
# hard-coded defaults, "Your Name" and "you@example.com" among them, rather
# than the values already stored, so pressing Enter replaced a configured
# identity with placeholders. The next `chezmoi apply` wrote them into
# ~/.gitconfig, and the next commit carried an address GitHub could not tie
# to anyone: its signature showed as unverified and a required_signatures
# rule refused the pull request. Every prompt now offers the stored value
# first, and git_name and git_email fall back to empty, never a placeholder.
# GH-1469 fixed the same reset for the non-interactive path only.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$SCRIPT_DIR/../framework/assertions.sh"

_rp_chezmoi="$(command -v chezmoi 2>/dev/null || true)"
if [[ -z "$_rp_chezmoi" ]] || ! command -v script >/dev/null 2>&1; then
  echo "  (skip) chezmoi or script not available"
  echo "RESULTS:0:0:0"
  exit 0
fi

_rp_tmp="$(mktemp -d -t dotfiles-reinit-prompt.XXXXXX)"
trap 'rm -rf "$_rp_tmp"' EXIT

# _rp_pty CMD...: run CMD with a pseudo-terminal on stdin, as a user at a
# terminal would. util-linux and BSD script take their arguments differently.
_rp_pty() {
  if script --version >/dev/null 2>&1; then
    SHELL=/bin/bash script -q -e -c "$(printf '%q ' "$@")" /dev/null </dev/null
  else
    script -q /dev/null "$@" </dev/null
  fi
}

# _rp_render JSON: the config a re-init writes when every prompt is answered
# with Enter, given JSON as the stored config. execute-template returns each
# prompt's default, which is what Enter accepts.
_rp_render() {
  printf '%s' "$1" >"$_rp_tmp/chezmoi.json"
  _rp_pty "$_rp_chezmoi" --config "$_rp_tmp/chezmoi.json" --source "$REPO_ROOT/defaults" \
    --destination "$_rp_tmp/home" --cache "$_rp_tmp/cache" \
    --persistent-state "$_rp_tmp/state.boltdb" \
    execute-template --init "$(cat "$REPO_ROOT/defaults/.chezmoi.toml.tmpl")" 2>&1 |
    tr -d '\r' >"$_rp_tmp/out.toml"
}

# _rp_get KEY: the string KEY is set to, or "<absent>". A line match, not a
# TOML parse: the terminal prefixes the output with control sequences.
_rp_get() {
  python3 -I -c 'import re, sys
m = re.search(r"^\s*" + re.escape(sys.argv[2]) + r"\s*=\s*\"(.*)\"\s*$", open(sys.argv[1]).read(), re.M)
print(m.group(1) if m else "<absent>")' "$_rp_tmp/out.toml" "$1"
}

# Without a terminal the template takes its other branch and this test would
# pass without exercising the prompts at all.
_rp_tty="$(_rp_pty "$_rp_chezmoi" execute-template '{{ stdinIsATTY }}' 2>/dev/null | tr -d '\r' | grep -oE 'true|false' | tail -1)"
if [[ "$_rp_tty" != "true" ]]; then
  echo "  (skip) no pseudo-terminal available (got: ${_rp_tty})"
  echo "RESULTS:0:0:0"
  exit 0
fi

_rp_render '{"data": {"profile": "desktop", "theme": "maui-light", "git_name": "Ada Lovelace",
  "git_email": "ada@example.org", "git_signingkey": "/home/ada/.ssh/ada.pub", "git_signingformat": "openpgp"}}'

test_start "reinit_prompt_keeps_git_name"
assert_equals "Ada Lovelace" "$(_rp_get git_name)" "Enter keeps the stored name"

test_start "reinit_prompt_keeps_git_email"
assert_equals "ada@example.org" "$(_rp_get git_email)" "Enter keeps the stored email"

test_start "reinit_prompt_keeps_profile"
assert_equals "desktop" "$(_rp_get profile)" "Enter keeps the stored profile"

test_start "reinit_prompt_keeps_theme"
assert_equals "maui-light" "$(_rp_get theme)" "Enter keeps the stored theme"

test_start "reinit_prompt_keeps_signing_key"
assert_equals "/home/ada/.ssh/ada.pub" "$(_rp_get git_signingkey)" "Enter keeps the stored signing key"

test_start "reinit_prompt_keeps_signing_format"
assert_equals "openpgp" "$(_rp_get git_signingformat)" "Enter keeps the stored signing format"

# A first init, or one over a config that already holds the placeholders,
# offers nothing to accept: git then refuses to commit until an identity is
# set, rather than committing as someone else.
_rp_render '{"data": {"git_name": "Your Name", "git_email": "you@example.com"}}'

test_start "reinit_prompt_never_offers_placeholder_name"
assert_equals "" "$(_rp_get git_name)" "no placeholder name is offered"

test_start "reinit_prompt_never_offers_placeholder_email"
assert_equals "" "$(_rp_get git_email)" "no placeholder email is offered"

test_start "reinit_prompt_defaults_profile"
assert_equals "laptop" "$(_rp_get profile)" "with nothing stored, profile still defaults to laptop"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ $TESTS_FAILED -eq 0 ]]
